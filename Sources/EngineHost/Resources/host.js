// SwiftOffice host layer. Loaded after ONLYOFFICE's native.js and before the SDK.
// Implements the native objects the engine asks for, on top of the `__qo` functions
// that EngineHost.swift provides. Nothing here is macOS specific.
(function (g) {
	"use strict";

	// --- timers: native.js stubs these out, but the editors rely on them ---
	var timers = new Map(), nextTimer = 1;
	function arm(fn, ms, args, every) {
		var id = nextTimer++;
		timers.set(id, { fn: fn, ms: ms, args: args, every: every });
		__qo.schedule(id, ms || 0);
		return id;
	}
	g.setTimeout = function (fn, ms) { return arm(fn, ms, Array.prototype.slice.call(arguments, 2), false); };
	g.setInterval = function (fn, ms) { return arm(fn, Math.max(ms || 0, 10), Array.prototype.slice.call(arguments, 2), true); };
	g.clearTimeout = g.clearInterval = function (id) { timers.delete(id); };
	g.requestAnimationFrame = function (fn) { return arm(function () { fn(performance.now()); }, 16, [], false); };
	g.cancelAnimationFrame = g.clearTimeout;
	g.__qoFireTimer = function (id) {
		var t = timers.get(id);
		if (!t) return;
		if (t.every) __qo.schedule(id, t.ms); else timers.delete(id);
		if (typeof t.fn === "function") t.fn.apply(g, t.args);
	};

	// --- the font module loads its WebAssembly through fetch() ---
	g.fetch = function (url) {
		var bytes = __qo.resource(String(url));
		if (!bytes) return Promise.reject(new Error("missing resource " + url));
		return Promise.resolve({ ok: true, arrayBuffer: function () { return Promise.resolve(bytes.buffer); } });
	};
	if (g.WebAssembly) {
		// Compile synchronously, so the font engine is ready before the first document opens.
		g.WebAssembly.instantiateStreaming = undefined;
		g.WebAssembly.instantiate = function (bytes, imports) {
			var module = new WebAssembly.Module(bytes);
			return Promise.resolve({ module: module, instance: new WebAssembly.Instance(module, imports) });
		};
	}

	// --- zip ---
	function Zip() { this.id = 0; }
	Zip.prototype = {
		open: function (data) { this.id = __qo.zipOpen(data); return this.id ? __qo.zipPaths(this.id) : []; },
		create: function () { this.id = __qo.zipCreate(); return !!this.id; },
		save: function () { return __qo.zipSave(this.id); },
		getFile: function (path) { return __qo.zipGet(this.id, path) || null; },
		addFile: function (path, data) { __qo.zipAdd(this.id, path, data); return true; },
		removeFile: function (path) { __qo.zipRemove(this.id, path); return true; },
		close: function () { __qo.zipClose(this.id); this.id = 0; return true; },
		getPaths: function () { return __qo.zipPaths(this.id); },
		getImageType: function (data) { return imageType(data); },
		getImageBuffer: function (path) {
			var data = this.getFile(path);
			return data ? { type: imageType(data), data: data } : null;
		}
	};
	// Type codes follow ONLYOFFICE's CxImage numbering.
	function imageType(d) {
		if (d[0] === 0xFF && d[1] === 0xD8) return 3;
		if (d[0] === 0x89 && d[1] === 0x50) return 4;
		if (d[0] === 0x47 && d[1] === 0x49) return 2;
		if (d[0] === 0x42 && d[1] === 0x4D) return 1;
		if ((d[0] === 0x49 && d[1] === 0x49) || (d[0] === 0x4D && d[1] === 0x4D)) return 5;
		if (d[0] === 0xD7 && d[1] === 0xCD) return 21;
		if (d[0] === 0x01 && d[40] === 0x20 && d[41] === 0x45) return 20;
		if (d[0] === 0x3C) return 24;
		return 0;
	}

	// --- display list recorder ---
	// One Float32 stream per page: an opcode, then its operands. Lengths are in
	// millimetres. Keep in step with DisplayList.swift.
	var OP = { transform: 1, move: 2, line: 3, curve: 4, close: 5, begin: 6, fill: 7, stroke: 8,
		brush: 9, pen: 10, dash: 11, font: 12, glyph: 13, unicode: 14, text: 15, image: 16,
		clipRect: 17, clipPath: 18, clipPop: 19, hline: 20, vline: 21, fillRect: 22,
		texture: 23, gradient: 24, layerBegin: 25, layerEnd: 26, effect: 27, effectEnd: 28 };
	var MM = 25.4 / 96;

	// Word writes symbols with the codes of its Symbol font: F0B7 is a bullet. Apple's Symbol font has the same characters under their Unicode numbers.
	var SYMBOL = " !∀#∃%&∋()∗+,−./0123456789:;<=>?≅ΑΒΧΔΕΦΓΗΙϑΚΛΜΝΟΠΘΡΣΤΥςΩΞΨΖ[∴]⊥_‾αβχδεφγηιϕκλμνοπθρστυϖωξψζ{|}∼", SYMBOL2 = "€ϒ′≤⁄∞ƒ♣♦♥♠↔←↑→↓°±″≥×∝∂•÷≠≡≈…⏐⎯↵ℵℑℜ℘⊗⊕∅∩∪⊃⊇⊄⊂⊆∈∉∠∇®©™∏√⋅¬∧∨⇔⇐⇑⇒⇓◊〈®©™∑⎛⎜⎝⎡⎢⎣⎧⎨⎩⎪ 〉∫⌠⎮⌡⎞⎟⎠⎤⎥⎦⎫⎬⎭";
	function symbolCode(code) {
		var c = code >= 0xF020 && code <= 0xF0FF ? code - 0xF000 : code;
		return c >= 0x20 && c <= 0x7E ? SYMBOL.charCodeAt(c - 0x20) : c >= 0xA0 && c <= 0xFE ? SYMBOL2.charCodeAt(c - 0xA0) : 0;
	}
	function Recorder() { this.start(0, 0); }
	Recorder.prototype = {
		start: function (w, h) {
			this.buf = new Float32Array(4096); this.n = 0; this.strings = []; this.ids = new Map();
			this.w = w; this.h = h; this.grid = false; this.alpha = 1;
			this.m = [1, 0, 0, 1, 0, 0]; this.off = [0, 0]; this.clips = 0; this.stack = []; this.pens = [];
			this.m_oBaseTransform = null; this.stretch = 1; this.pen = { r: 0, g: 0, b: 0, a: 255, w: 0, join: 1 }; this.br = { r: 0, g: 0, b: 0, a: 255 };
			this.sent = -1; this.fontKey = ""; this.fontName = ""; this.lines = 0; this.unknown = {};
		},
		emit: function (op) {
			var c = arguments.length;
			if (this.n + c > this.buf.length) {
				var bigger = new Float32Array(this.buf.length * 2 + c);
				bigger.set(this.buf); this.buf = bigger;
			}
			for (var i = 0; i < c; i++) this.buf[this.n++] = arguments[i];
		},
		str: function (s) {
			var id = this.ids.get(s);
			if (id === undefined) { id = this.strings.length; this.strings.push(s); this.ids.set(s, id); }
			return id;
		},
		create: function (native, wpx, hpx, wmm, hmm) { this.start(wmm, hmm); },
		// The integer grid applies to path points only. Text, borders, images and clip
		// rectangles always use the current transform, as in ONLYOFFICE's own renderer.
		sendMatrix: function () { this.sent = -1; },
		use: function (path) {
			var grid = path && this.grid ? 1 : 0;
			if (this.sent === grid) return;
			this.sent = grid;
			if (grid) this.emit(OP.transform, MM, 0, 0, MM, 0, 0);
			else {
				var m = this.m, b = this.m_oBaseTransform;
				// Sheets place charts, pictures and shapes from the first cell, then move them to the part of the sheet being drawn.
				if (b) m = [b.sx * m[0] + b.shx * m[1], b.shy * m[0] + b.sy * m[1], b.sx * m[2] + b.shx * m[3], b.shy * m[2] + b.sy * m[3], b.sx * m[4] + b.shx * m[5] + b.tx, b.shy * m[4] + b.sy * m[5] + b.ty];
				this.emit(OP.transform, m[0], m[1], m[2], m[3], m[4] + this.off[0], m[5] + this.off[1]);
			}
		},
		m_oBaseTransform: null, SetBaseTransform: function (m) { this.m_oBaseTransform = m || null; this.sendMatrix(); }, ResetBaseTransform: function () { this.SetBaseTransform(null); },
		transform: function (sx, shy, shx, sy, tx, ty) { this.m = [sx, shy, shx, sy, tx, ty]; this.sendMatrix(); },
		reset: function () { this.transform(1, 0, 0, 1, 0, 0); },
		CalculateFullTransform: function () {},
		CoordTransformOffset: function (tx, ty) { this.off = [tx * MM, ty * MM]; this.sendMatrix(); },
		GetTransform: function () { var m = this.m; return { sx: m[0], shy: m[1], shx: m[2], sy: m[3], tx: m[4], ty: m[5] }; },
		TransformPointX: function (x, y) { return (x * this.m[0] + y * this.m[2] + this.m[4]) / MM; },
		TransformPointY: function (x, y) { return (x * this.m[1] + y * this.m[3] + this.m[5]) / MM; },
		SetIntegerGrid: function (on) { on = !!on; if (on !== this.grid) { this.grid = on; this.sendMatrix(); } },
		GetIntegerGrid: function () { return this.grid; },

		_s: function () { this.emit(OP.begin); }, _e: function () { this.emit(OP.begin); },
		_z: function () { this.emit(OP.close); },
		_m: function (x, y) { this.x = x; this.y = y; this.use(true); this.emit(OP.move, x, y); },
		_l: function (x, y) { this.x = x; this.y = y; this.use(true); this.emit(OP.line, x, y); },
		_c: function (a, b, c, d, x, y) { this.x = x; this.y = y; this.use(true); this.emit(OP.curve, a, b, c, d, x, y); },
		_c2: function (a, b, x, y) {
			var px = this.x, py = this.y;
			this._c(px + (a - px) * 2 / 3, py + (b - py) * 2 / 3, x + (a - x) * 2 / 3, y + (b - y) * 2 / 3, x, y);
		},
		// Boxes come in millimetres even while path points are in pixels.
		rect: function (x, y, w, h) {
			if (this.grid) {
				var self = this, P = function (a, b, f) { f.call(self, self.TransformPointX(a, b), self.TransformPointY(a, b)); };
				this._s(); P(x, y, this._m); P(x + w, y, this._l); P(x + w, y + h, this._l); P(x, y + h, this._l); this._z(); return;
			}
			this._s(); this._m(x, y); this._l(x + w, y); this._l(x + w, y + h); this._l(x, y + h); this._z(); },
		TableRect: function (x, y, w, h) { this.use(false); this.emit(OP.fillRect, x, y, w, h); },
		AddSmartRect: function (x, y, w, h) { this.rect(x, y, w, h); },
		ds: function () { this.use(true); this.emit(OP.stroke); }, df: function () { this.use(true); this.emit(OP.fill); },
		DrawPath: function (kind) { if (kind & 0xFF00) this.df(); if (kind & 0x01) this.ds(); },

		sendPen: function () { var p = this.pen; this.emit(OP.pen, p.r, p.g, p.b, p.a * this.alpha, p.w, p.join); },
		sendBrush: function () { var b = this.br; this.emit(OP.brush, b.r, b.g, b.b, b.a * this.alpha); },
		// `ink`, when set, is the color everything is drawn in: text whose color an animation changes.
		p_color: function (r, g, b, a) { if (this.ink) { r = this.ink[0]; g = this.ink[1]; b = this.ink[2]; } var p = this.pen; p.r = r; p.g = g; p.b = b; p.a = a; this.sendPen(); },
		p_width: function (w) { this.pen.w = w / 1000; this.sendPen(); },
		p_dash: function (d) { d = d || []; this.emit.apply(this, [OP.dash, d.length].concat(Array.from(d))); },
		put_LineJoin: function (j) { this.pen.join = j; this.sendPen(); }, get_LineJoin: function () { return this.pen.join; },
		GetlineWidth: function () { return this.pen.w; },
		b_color1: function (r, g, b, a) { if (this.ink) { r = this.ink[0]; g = this.ink[1]; b = this.ink[2]; } this.br = { r: r, g: g, b: b, a: a }; this.sendBrush(); }, b_color2: function () {},
		GetPenColor: function () { var p = this.pen; return { R: p.r, G: p.g, B: p.b, A: p.a }; },
		GetBrushColor: function () { var b = this.br; return { R: b.r, G: b.g, B: b.b, A: b.a }; },
		put_GlobalAlpha: function (on, a) { this.alpha = on ? a : 1; this.sendPen(); this.sendBrush(); },
		End_GlobalAlpha: function () { this.put_GlobalAlpha(false, 1); },
		put_brushTexture: function (src, mode) { this.emit(OP.texture, this.image(src), mode | 0, 255 * this.alpha); },
		put_brushTextureMode: function () {}, put_BrushTextureAlpha: function () {}, put_TextureBounds: function () {},
		put_BrushGradient: function (c, transparent, x0, y0, x1, y1, r0, r1) {
			var radial = typeof r0 === "number" && typeof r1 === "number" && !isNaN(r0) && !isNaN(r1);
			var a = (transparent === null || transparent === undefined ? 1 : transparent / 255) * this.alpha;
			var out = [OP.gradient, radial ? 1 : 0, x0, y0, x1, y1, radial ? r0 : 0, radial ? r1 : 0, c.length / 5];
			for (var i = 0; i < c.length; i += 5) out.push(c[i] / 100000, c[i + 1], c[i + 2], c[i + 3], c[i + 4] * a);
			this.use(true); this.emit.apply(this, out);
		},

		// Pen and brush stacks, then graphics state (which also scopes clips).
		SavePen: function () { this.pens.push([Object.assign({}, this.pen), null]); },
		SaveBrush: function () { this.pens.push([null, Object.assign({}, this.br)]); },
		SavePenBrush: function () { this.pens.push([Object.assign({}, this.pen), Object.assign({}, this.br)]); },
		RestorePenBrush: function () {
			var s = this.pens.pop(); if (!s) return;
			if (s[0]) { this.pen = s[0]; this.sendPen(); }
			if (s[1]) { this.br = s[1]; this.sendBrush(); }
		},
		save: function () { this.stack.push([this.m, this.clips, this.grid]); },
		restore: function () {
			var s = this.stack.pop(); if (!s) return;
			this.popClips(this.clips - s[1]); this.m = s[0]; this.grid = s[2]; this.sendMatrix();
		},
		popClips: function (k) { if (k > 0) { this.emit(OP.clipPop, k); this.clips -= k; } },
		clip: function () { this.emit(OP.clipPath); this.clips++; },
		StartClipPath: function () {}, EndClipPath: function () { this.clip(); },
		AddClipRect: function (x, y, w, h) { this.use(false); this.emit(OP.clipRect, x, y, w, h); this.clips++; },
		RemoveClipRect: function () { this.popClips(1); },
		SetTextClipRect: function () {},
		StartCheckTableDraw: function () {
			var m = this.m, plain = m[1] === 0 && m[2] === 0 && m[0] === 1 && m[3] === 1;
			if (!plain) this.save();
			return !plain;
		},

		SetFont: function (name, index, size, flags) {
			var key = name + "|" + size + "|" + (flags & 3);
			this.fontName = name;
			if (key === this.fontKey) return;
			this.fontKey = key;
			var info = AscFonts.g_fontApplication.GetFontInfo(name, flags & 3);
			var need = info.GetNeedInfo(flags & 3), file = AscFonts.g_font_files[need.index];
			if (file.Id === "ASC.ttf" && !Recorder.symbolsSent) {
				Recorder.symbolsSent = true;
				__qo.fontData(file.Id, AscFonts.g_fonts_streams[file.stream_index].data);
			}
			this.apple = /^\/System\/.*\/Symbol\.ttf$/.test(file.Id);
			this.emit(OP.font, this.str(file.Id), need.faceIndex, size, need.needB ? 1 : 0, need.needI ? 1 : 0);
		},
		GetFont: function () { return this.fontName; }, font: function () {},
		// `stretch` widens or narrows letters, for Word's character scale.
		tg: function (gid, x, y) {
			var k = this.stretch; if (!k || k === 1) { this.use(false); this.emit(OP.glyph, gid, x, y); return; }
			var m = this.m; this.m = [m[0] * k, m[1] * k, m[2], m[3], m[4] + m[0] * x * (1 - k), m[5] + m[1] * x * (1 - k)]; this.sendMatrix(); this.use(false); this.emit(OP.glyph, gid, x, y); this.m = m; this.sendMatrix();
		},
		FillText: function (x, y, code) { this.use(false); this.emit(OP.unicode, this.apple ? symbolCode(code) || code : code, x, y); },
		FillTextCode: function (x, y, code) { this.FillText(x, y, code); }, FillText2: function (x, y, code) { this.FillText(x, y, code); },
		t: function (x, y, s) { this.use(false); if (this.apple) s = String(s).split("").map(function (c) { return String.fromCharCode(symbolCode(c.charCodeAt(0)) || c.charCodeAt(0)); }).join(""); this.emit(OP.text, this.str(s), x, y); }, t2: function (x, y, s) { this.t(x, y, s); },
		DrawStringASCII: function (s, x, y) { this.t(x, y, s); }, DrawStringASCII2: function (s, x, y) { this.t(x, y, s); },

		image: function (src) {
			src = typeof src === "string" ? src : (src && src.src) || "";
			if (!Recorder.images[src]) {
				Recorder.images[src] = 1;
				var blob = AscCommon.g_oDocumentBlobUrls && AscCommon.g_oDocumentBlobUrls.blobUrl2Data[src];
				if (blob) __qo.imageData(src, blob.data);
			}
			return this.str(src);
		},
		drawImage: function (img, x, y, w, h, alpha, crop) {
			var a = (alpha === undefined || alpha === null ? 255 : alpha) * this.alpha;
			var l = crop ? crop.l : 0, t = crop ? crop.t : 0, r = crop ? crop.r : 100, b = crop ? crop.b : 100;
			this.use(false); this.emit(OP.image, this.image(img), x, y, w, h, a, l / 100, t / 100, r / 100, b / 100);
		},

		drawHorLine: function (align, y, x, r, w) { this.lines++; this.use(false); this.emit(OP.hline, align, y, x, r, w); },
		drawHorLine2: function (align, y, x, r, w) { this.drawHorLine(1, y - w, x, r, w); this.drawHorLine(1, y + w, x, r, w); },
		// `border` is passed by our patch to the engine, so dashed, dotted and double borders look like themselves.
		styled: function (op, align, at, from, to, w, border) {
			var t = border && border.getValue ? border.getValue() : 1, self = this;
			var part = function (off, a, b, size) { self.emit(op, 0, at + (align === 0 ? 0 : align === 1 ? -w / 2 : -w) + off, a, b, size); };
			this.lines++; this.use(false);
			var P = { 4: [1, 1], 5: [3.5, 3.5], 6: [3.5, 1.5, 1, 1.5], 7: [3.5, 1.5, 1, 1.5, 1, 1.5], 20: [3.5, 1] }[t];
			if (P && w > 0) {
				var u = Math.max(w, 0.26), i = 0, a = from;   // hairlines would otherwise blur into a grey line
				while (a < to) { var len = P[i % P.length] * u; if (i % 2 === 0) part(0, a, Math.min(a + len, to), w); a += len; i++; }
			} else if (t === 3) { part(-w, from, to, w); part(w, from, to, w); }
			else if (t === 8) { part(-2 * w, from, to, w); part(0, from, to, w); part(2 * w, from, to, w); }
			else this.emit(op, align, at, from, to, w);
		},
		drawHorLineExt: function (align, y, x, r, w, lw, rw, border) { this.styled(OP.hline, align, y, x + lw, r + rw, w, border); },
		drawVerLine: function (align, x, y, b, w, border) { this.styled(OP.vline, align, x, y, b, w, border); },
		DrawEmptyTableLine: function () {}, // Red dots under misspelled words. On screen only, never in print, PDF or a slide show.
		DrawSpellingLine: function (y, x0, x1) { if (!g.__qoMarks) return; var s = 0.75; this.p_color(255, 59, 48, 255); for (var x = x0; x < x1; x += 2 * s) this.drawHorLine(0, y + 0.35, x, Math.min(x + s, x1), 0.4); }, DrawHeaderEdit: function () {},
		DrawFooterEdit: function () {}, DrawLockParagraph: function () {}, DrawLockObjectRect: function () {},
		DrawFootnoteRect: function () {}, drawMailMergeField: function () {}, drawSearchResult: function () {},
		drawFlowAnchor: function () {},
		// Draws `fn` through an effect. `p` has up to eight settings; `box` is the shape's place on the page.
		effect: function (kind, p, box, fn) {
			this.sent = -1; this.fontKey = ""; this.emit(OP.effect, kind, 0); var len = this.n - 1; for (var i = 0; i < 8; i++) this.emit(p[i] || 0); var B = this.m_oBaseTransform; if (B) box = [box[0] * B.sx + B.tx, box[1] * B.sy + B.ty, box[2] * B.sx, box[3] * B.sy];
			this.emit(box[0], box[1], box[2], box[3]); var from = this.n; fn(); this.emit(OP.effectEnd); this.buf[len] = this.n - from; this.sent = -1; this.fontKey = "";
		},
		CreateLayer: function (o) { this.emit(OP.layerBegin, o); }, BlendLayer: function () { this.emit(OP.layerEnd); },
		toDataURL: function () { return ""; }, Destroy: function () {}
	};
	Recorder.prototype.SetClip = Recorder.prototype.AddClipRect;
	Recorder.prototype.RemoveClip = Recorder.prototype.RemoveClipRect;
	Recorder.prototype.drawImage2 = Recorder.prototype.drawImage;
	Recorder.prototype.RestorePen = Recorder.prototype.RestoreBrush = Recorder.prototype.RestorePenBrush;
	Recorder.prototype.SaveGrState = Recorder.prototype.save;
	Recorder.prototype.RestoreGrState = Recorder.prototype.restore;
	Recorder.images = {};

	g.CreateEmbedObject = function (name) {
		switch (name) {
			case "CZipEmbed": return new Zip();
			case "CGraphicsEmbed": return new Recorder();
			case "CHashEmbed": return { hash: __qo.hash, hash2: __qo.hash2 };
		}
		throw new Error("SwiftOffice host has no " + name);
	};

	// --- called from Swift ---
	function symbolCodes() {
		var find = AscFonts.FT_SetCMapForCharCode, known = {};
		if (!find || find.symbols) return;
		// A font with Greek letters and card suits but no "a" can only be Apple's Symbol.
		var apple = function (f) { return known[f] !== undefined ? known[f] : (known[f] = !(find(f, 0x61) > 0) && !(find(f, 0xF061) > 0) && find(f, 0x3B1) > 0 && find(f, 0x2663) > 0); };
		AscFonts.FT_SetCMapForCharCode = function (face, code) {
			var id = find(face, code); if (id > 0) return id;
			var u = symbolCode(code); return u && apple(face) ? find(face, u) : id;
		};
		AscFonts.FT_SetCMapForCharCode.symbols = true;
	}
	// The engine keeps glow, soft edges, reflections and inner shadows but does not draw them, and draws shadows with hard edges. They are drawn here.
	function drawEffects() {
		var F = AscFormat; if (F.CShape.prototype.qoDraw) return;
		var recorder = function (gr) { var r = gr && gr.Native; return r && r.effect ? r : null; }, mm = function (v) { return (v || 0) / 36000; };
		var color = function (s, c, d) { if (!c) return d; c.Calculate(s.Get_Theme && s.Get_Theme(), null, null, null, { R: 0, G: 0, B: 0, A: 255 }, s.Get_ColorMap && s.Get_ColorMap()); var k = c.RGBA; return [k.R / 255, k.G / 255, k.B / 255, k.A / 255]; };
		var hide = function (s, names, fn) { var was = names.map(function (n) { return s[n]; }); names.forEach(function (n) { s[n] = null; }); try { fn(); } finally { names.forEach(function (n, i) { s[n] = was[i]; }); } };
		// Pattern fills need a browser canvas in the engine, so shapes that had one drew nothing.
		var df = AscCommon.CShapeDrawer.prototype.df;
		AscCommon.CShapeDrawer.prototype.df = function (mode) {
			var gr = this.Graphics, r = recorder(gr), f = this.UniFill && this.UniFill.fill; if (!r || !f || f.type !== Asc.c_oAscFill.FILL_TYPE_PATT || mode === "none" || this.bIsNoFillAttack) return df.apply(this, arguments);
			var on = gr.GetIntegerGrid(), c = f.fgClr && f.fgClr.RGBA || { R: 0, G: 0, B: 0, A: 255 }, b = f.bgClr && f.bgClr.RGBA || { R: 255, G: 255, B: 255, A: 255 }, k = this.UniFill.transparent, a = function (x) { return typeof k === "number" ? Math.round(x * k / 255) : x; }; if (on) gr.SetIntegerGrid(false);
			var h = AscCommon.GetHatchBrush(AscCommon.global_hatch_names[f.ftype] || "cross", c.R, c.G, c.B, a(c.A), b.R, b.G, b.B, a(b.A)); r.put_brushTexture(h.toDataURL(), 1); gr.df(); gr.m_bBrushColorInit = false; if (on) gr.SetIntegerGrid(true);
		};
		[F.CShape, F.CImageShape].forEach(function (K) {
			var draw = K.prototype.qoDraw = K.prototype.draw;
			K.prototype.draw = function (gr) {
				var r = recorder(gr), s = this, args = arguments; if (!r || s.isShadowSp || r.inEffect || !s.spPr) return draw.apply(s, args);
				var L = s.spPr.effectProps && s.spPr.effectProps.EffectLst || {}, out = s.getOuterShdw && s.getOuterShdw(), t = args[1] || s.transform, T = g.__qoThree && g.__qoThree(s); if (T && !(T.rx || T.ry || T.rz || T.fov || T.top || T.depth)) T = null; if (!t || !(T || out || L.glow || L.softEdge || L.reflection || L.innerShdw)) return draw.apply(s, args);
				var w = s.extX, h = s.extY, xs = [], ys = []; [[0, 0], [w, 0], [w, h], [0, h]].forEach(function (p) { xs.push(t.TransformPointX(p[0], p[1])); ys.push(t.TransformPointY(p[0], p[1])); });
				var x0 = Math.min.apply(null, xs), y0 = Math.min.apply(null, ys), box = [x0, y0, Math.max.apply(null, xs) - x0, Math.max.apply(null, ys) - y0];
				var full = function () { draw.apply(s, args); }, filled = s.brush && s.brush.fill && s.brush.fill.type !== 2 || K === F.CImageShape, body = function () { if (filled) hide(s, ["txBody", "textBoxContent"], full); else full(); };
				var fx = function (kind, p, fn) { r.inEffect = true; try { r.effect(kind, p, box, fn); } finally { r.inEffect = false; } }, move = function (e) { var a = (e.dir || 0) / 60000 * Math.PI / 180, d = mm(e.dist); return [d * Math.cos(a), d * Math.sin(a)]; };
				if (out) { var m = move(out); fx(1, [mm(out.blurRad), m[0], m[1]].concat(color(s, out.color, [0, 0, 0, 0.4])), body); }
				if (L.glow) fx(2, [mm(L.glow.rad)].concat(color(s, L.glow.color, [1, 0.8, 0, 0.6])), body);
				if (L.reflection) { var q = L.reflection, pc = function (v, d) { return v === null || v === undefined ? d : v / 100000; }; fx(4, [pc(q.stA, 0.5), pc(q.endA, 0), pc(q.endPos, 0.35), mm(q.dist), mm(q.blurRad)], full); }
				if (T) {
					// Depth, bevel width and height in millimetres, the three turns, how strong the perspective is (with a thousand for each step in the list of bevels), and the color of the sides.
					var c = T.depthColor || (function () { var f = s.brush && s.brush.fill && s.brush.getRGBAColor ? s.brush.getRGBAColor() : { R: 128, G: 128, B: 128 }; return [f.R, f.G, f.B]; })(), pt = 25.4 / 72, B = T.top || { w: 0, h: 0 };
					fx(6, [T.depth * pt, B.w * pt, B.h * pt, T.rx, T.ry, T.rz, T.fov + 1000 * Math.max(0, ["angle", "artDeco", "circle", "convex", "coolSlant", "cross", "divot", "hardEdge", "relaxedInset", "riblet", "slope", "softRound"].indexOf(B.kind || "circle")), c[0] * 65536 + c[1] * 256 + c[2]], full); return;
				}
				r.inEffect = true; try {
					if (L.softEdge && L.softEdge.rad) { r.inEffect = false; fx(3, [mm(L.softEdge.rad)], body); r.inEffect = true; if (filled && K === F.CShape) hide(s, ["brush", "pen"], full); } else full();
				} finally { r.inEffect = false; }
				if (L.innerShdw) { var n = move(L.innerShdw); fx(5, [mm(L.innerShdw.blurRad), -n[0], -n[1]].concat(color(s, L.innerShdw.color, [0, 0, 0, 0.5])), body); }
			};
			var old = K.prototype.drawShdw; K.prototype.drawShdw = function (gr) { if (!recorder(gr)) old.call(this, gr); };
		});
	}
	g.__qoBoot = function () { symbolCodes(); drawEffects();
		AscCommon.calculateProtectHash = function (list, done) { var names = {}, A = AscCommon.HashAlgs; for (var n in A) names[A[n]] = n; done(list.map(function (x) { return __qo.hash(x.password, x.salt, Number(x.spinCount) || 0, String(names[x.alg] || x.alg)); })); };
		// Empty placeholders say what PowerPoint's say.
		if (AscFormat.pHText) { var H = AscFormat.pHText; [["body", "text"], ["obj", "text"], ["title", "title"], ["ctrTitle", "title"], ["subTitle", "subtitle"], ["pic", "picture"], ["chart", "chart"], ["tbl", "table"], ["media", "media"], ["dgm", "SmartArt"]].forEach(function (x) { H[AscFormat["phType_" + x[0]]] = "Click to add " + x[1]; }); }
		var F = AscFonts;
		for (var i = 0; i < 4 && !F.isEngineReady; i++) F.onLoadModule();
		InitNativeEditors();
	};
	g.__qoOpen = function (data) {
		// The engine keeps "different odd and even pages" to itself, so it is noted as it is set.
		var D = g.AscCommonWord && AscCommonWord.CDocument, was = D && D.prototype.Set_DocumentEvenAndOddHeaders;
		if (was) D.prototype.Set_DocumentEvenAndOddHeaders = function (v) { this.qoOddEven = !!v; return was.call(this, v); };
		NativeOpenFileData(data, undefined, undefined, {});
		var api = Asc.editor || g.editor;
		g.__qoApi = api;
		api.asc_nativeCalculateFile({});
		return api.asc_nativePrintPagesCount();
	};
	// Outside a browser the engine's canvas is empty, so its test for "is this point inside the shape?" always said no.
	// This keeps the outline as points and answers it, by the non-zero winding rule a browser uses.
	g.__qoHitTests = function () {
		var c = document.createElement("canvas").getContext("2d"), P = c && Object.getPrototypeOf(c); if (!P || P === Object.prototype) return false;
		P.beginPath = function () { this._p = []; this._x = this._y = 0; };
		P.moveTo = function (x, y) { (this._p || (this._p = [])).push([x, y]); this._x = x; this._y = y; };
		P.lineTo = function (x, y) { if (!this._p || !this._p.length) return this.moveTo(x, y); this._p[this._p.length - 1].push(x, y); this._x = x; this._y = y; };
		P.closePath = function () { var s = this._p && this._p[this._p.length - 1]; if (s) this.lineTo(s[0], s[1]); };
		P.quadraticCurveTo = function (a, b, x, y) { var x0 = this._x, y0 = this._y; for (var i = 1; i <= 12; i++) { var t = i / 12, u = 1 - t; this.lineTo(u * u * x0 + 2 * u * t * a + t * t * x, u * u * y0 + 2 * u * t * b + t * t * y); } };
		P.bezierCurveTo = function (a, b, c, d, x, y) { var x0 = this._x, y0 = this._y; for (var i = 1; i <= 16; i++) { var t = i / 16, u = 1 - t, k0 = u * u * u, k1 = 3 * u * u * t, k2 = 3 * u * t * t, k3 = t * t * t; this.lineTo(k0 * x0 + k1 * a + k2 * c + k3 * x, k0 * y0 + k1 * b + k2 * d + k3 * y); } };
		P.isPointInPath = function (x, y) {
			var w = 0, all = this._p || [];
			for (var k = 0; k < all.length; k++) {
				var s = all[k], n = s.length;
				for (var i = 0; i < n; i += 2) {
					var x1 = s[i], y1 = s[i + 1], x2 = s[(i + 2) % n], y2 = s[(i + 3) % n], side = (x2 - x1) * (y - y1) - (x - x1) * (y2 - y1);
					if (y1 <= y) { if (y2 > y && side > 0) w++; } else if (y2 <= y && side < 0) w--;
				}
			}
			return w !== 0;
		};
		c.beginPath(); c.moveTo(0, 0); c.lineTo(4, 0); c.lineTo(4, 4); c.lineTo(0, 4); c.closePath(); return c.isPointInPath(1, 1) && !c.isPointInPath(5, 1);
	};
	// Runs `draw(graphics)` and returns what it drew as a display list.
	g.__qoRecord = function (draw) {
		var gr = new AscCommon.CNativeGraphics(), rec = gr.Native, size = { w: 0, h: 0 };
		gr.BeginPage = function (w, h) { size = { w: w, h: h }; gr.create(null, w / MM, h / MM, w, h); };
		gr.EndPage = function () {};
		gr.setTextScale = function (k) { rec.stretch = k; };
		gr.SetBaseTransform = function (m) { gr.m_oBaseTransform = m; rec.SetBaseTransform(m); }; gr.ResetBaseTransform = function () { gr.SetBaseTransform(null); };
		draw(gr);
		return { w: size.w, h: size.h, data: rec.buf.slice(0, rec.n), strings: rec.strings };
	};
	g.__qoPage = function (index) {
		return g.__qoRecord(function (gr) {
			// In Slide Master view the pages are masters and layouts, which printing does not know about.
			var a = __qoApi; if (a.presentationViewManager && !(a.asc_IsNormalMode ? a.asc_IsNormalMode() : a.presentationViewManager.type === Asc.c_oAscPresentationViewMode.normal)) { var d = a.WordControl.m_oLogicDocument, sz = a.presentationViewManager.getSizesMM(); gr.BeginPage(sz.width, sz.height); var thin = gr.p_width; gr.p_width = function (w) { thin.call(gr, w > 0 && w < 200 ? 200 : w); }; gr.AddSmartRect = function (x, y, w, h) { this.p_width(200); this.rect(x, y, w, h); this.ds(); }; gr.IsNoDrawingEmptyPlaceholder = false; d.GetSlide(index).draw(gr); gr.EndPage(); }
			else {
				// "Click to add title" and "[Text]" are hints for editing. Print, PDF, thumbnails and slide shows leave them out.
				gr.IsNoDrawingEmptyPlaceholderText = g.__qoMarks === false;
				// Like PowerPoint, no outline around an empty placeholder. The engine strokes one 0.07 mm wide just for that.
				var ds = gr.ds, pw = gr.p_width, pc = gr.p_color, t3 = gr.transform3, step = 0; gr.p_width = function (w) { step = w === 70 ? 1 : 0; pw.call(gr, w); }; gr.transform3 = function (m, i) { step = step === 1 ? 2 : 0; t3.call(gr, m, i); };
				gr.p_color = function (r, g, b, a) { step = step === 2 && !r && !g && !b && a === 255 ? 3 : 0; pc.call(gr, r, g, b, a); }; gr.ds = function () { if (step === 3) { step = 0; return; } ds.call(gr); };
				a.asc_nativePrint(gr, index, {});
			}
		});
	};
})(this);
