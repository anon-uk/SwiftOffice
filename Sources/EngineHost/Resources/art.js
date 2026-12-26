// SwiftOffice: SmartArt text and layouts, icons as shapes, recording macros.
// Loaded after motion.js. Nothing here is macOS specific.
(function (g) {
	"use strict";
	var kind = native.GetEditorType(), isCell = kind === "spreadsheet", isSlide = kind === "presentation", isWord = !isCell && !isSlide, C = {};
	var api = function () { return g.__qoApi; }, doc = function () { return api().WordControl.m_oLogicDocument; };
	var control = function () { return isCell ? api().wb.getWorksheet().objectRender.controller : isSlide ? (doc().GetCurrentSlide() || {}).graphicObjects : doc().DrawingObjects; };
	var one = function (fn) { if (isCell) { var h = AscCommon.History; h.Create_NewPoint(); h.StartTransaction(); try { return fn(); } finally { h.EndTransaction(); } } var d = doc(); d.StartAction(1); try { return fn(); } finally { d.Recalculate(); d.FinalizeAction(); } };
	var F = function () { return AscFormat; }, id = function () { return AscCommon.CreateGUID(); };

	// --- SmartArt ---
	function chosen() { var c = control(), l = c && c.selectedObjects || [], s = l[0]; if (c && c.selection && c.selection.groupSelection) s = c.selection.groupSelection; while (s && s.group) s = s.group; return s && s.getObjectType && s.getObjectType() === AscDFH.historyitem_type_SmartArt ? s : null; }
	g.__qoIsSmartArt = function () { return !!chosen(); };
	var NODE = 0, MAIN = 2, PRES = 3, PAR = 4, SIB = 5; // kinds of points in the diagram's data
	function model(s) { var m = s.getDataModel(); return m && m.dataModel ? m.dataModel : m && m.getDataModel ? m.getDataModel() : m; }
	var textOf = function (p) { var c = p.t && p.t.content; return c && c.Content ? c.Content.map(function (x) { return x.GetText({ ParaEndToSpace: false }).replace(/[\r\n]+$/, ""); }).join("\n") : ""; };
	// The points that hold text, in order, each with how deep it is.
	function tree(m) {
		var pts = {}, kids = {}, main = null, out = []; m.ptLst.list.forEach(function (p) { pts[p.modelId] = p; if (p.type === MAIN) main = p; });
		m.cxnLst.list.forEach(function (c) { if ((c.type || 0) !== 0) return; (kids[c.srcId] = kids[c.srcId] || []).push(c); });
		(function walk(at, level) { (kids[at] || []).sort(function (a, b) { return (a.srcOrd || 0) - (b.srcOrd || 0); }).forEach(function (c) { var p = pts[c.destId]; if (!p) return; out.push({ level: level, text: textOf(p), point: p }); walk(c.destId, level + 1); }); })(main && main.modelId, 0);
		return out;
	}
	function keyOf(type) { for (var k in Asc.c_oAscSmartArtTypes) if (Asc.c_oAscSmartArtTypes[k] === type) return k; return ""; }
	g.__qoSmartArt = function () { var s = chosen(); if (!s) return "null"; var t = tree(model(s)); return JSON.stringify({ type: keyOf(s.getTypeOfSmartArt()), can: !!s.isCanGenerateSmartArt(), items: t.map(function (x) { return { level: x.level, text: x.text === "[Text]" ? "" : x.text }; }) }); };
	function load(type) {
		var B = AscCommon.g_oBinarySmartArts, name = keyOf(type).replace(/([a-z])([A-Z])/g, "$1_$2");
		if (!B.drawingBin.bin) B.initDrawingFromBin(__qo.sdkFile("common/SmartArts/SmartArtDrawing/SmartArtDrawings.bin")); if (!B.dataBin[type]) B.initDataFromBin(type, __qo.sdkFile("common/SmartArts/SmartArtData/" + name + ".bin"));
	}
	// `v` = { items: [{ level, text }], type }: new text, new shapes, another layout, or all of them.
	C.smartArtSet = function (v) {
		var s = chosen(); if (!s) return; var type = v.type ? Asc.c_oAscSmartArtTypes[v.type] : s.getTypeOfSmartArt(); if (type === undefined || type === null) return; load(type);
		// Not part of the undo list, but known by number, so that undo can find it again.
		var quietly = function (fn) { var h = AscCommon.History; h.TurnOff(); try { return fn(); } finally { h.TurnOn(); } }, donor = quietly(function () { return new AscFormat.SmartArt().fillByPreset(type); }); if (!donor.isCanGenerateSmartArt()) return;
		var items = v.items || tree(model(s)).map(function (x) { return { level: x.level, text: x.text }; }); if (!items.length) items = [{ level: 0, text: "" }];
		one(function () {
			quietly(function () {
				var m = model(donor), P = m.ptLst.list, first = tree(m)[0].point, find = function (k) { return P.filter(function (p) { return p.type === k; })[0]; }, main = find(MAIN), par = find(PAR), sib = find(SIB), link = m.cxnLst.list.filter(function (c) { return (c.type || 0) === 0; })[0];
				var copy = function (p) { var q = p.createDuplicate(); q.setModelId(id()); return q; }, pts = [main], links = [], above = [main.modelId], count = {};
				items.forEach(function (x) {
					var l = Math.max(0, Math.min(x.level, above.length - 1)), n = copy(first), a = copy(par), b = copy(sib), c = link.createDuplicate(), up = above[l]; above.length = l + 1; above.push(n.modelId);
					if (x.text) { n.setT(AscFormat.CreateTextBodyFromString(x.text, api().getDrawingDocument(), n)); if (n.prSet && n.prSet.setPhldr) n.prSet.setPhldr(false); }
					c.setModelId(id()); c.setSrcId(up); c.setDestId(n.modelId); c.setSrcOrd(count[up] = count[up] === undefined ? 0 : count[up] + 1); c.setParTransId(a.modelId); c.setSibTransId(b.modelId); a.setCxnId && a.setCxnId(c.modelId); b.setCxnId && b.setCxnId(c.modelId); pts.push(n, a, b); links.push(c);
				});
				while (m.ptLst.list.length) m.ptLst.removeFromLst ? m.ptLst.removeFromLst(0) : m.ptLst.list.shift(); while (m.cxnLst.list.length) m.cxnLst.removeFromLst ? m.cxnLst.removeFromLst(0) : m.cxnLst.list.shift();
				pts.forEach(function (p, i) { m.ptLst.addToLst(i, p); }); links.forEach(function (c, i) { m.cxnLst.addToLst(i, c); }); m.ptLst.ptMap = null; m.cxnLst.cxnMap = null;
			});
			s.setLayoutDef(donor.getLayoutDef()); s.setStyleDef(donor.getStyleDef()); s.setColorsDef(donor.getColorsDef()); s.setDataModel(donor.dataModel); if (s.setType) s.setType(donor.type); s.smartArtTree = null; s.generateDrawingPart(); s.checkDataModel(); s.setRecalculateInfo && s.setRecalculateInfo(); s.recalculate();
			var c = control(); c.resetSelection(); c.selectObject(s, s.selectStartPage || 0);
		});
		g.__qoTouch();
	};
	// Which layouts the engine can work out by itself.
	g.__qoSmartArtLayouts = function () { var T = Asc.c_oAscSmartArtTypes, f = AscFormat.SmartArt.prototype.isCanGenerateSmartArt, out = []; for (var k in T) if (typeof T[k] === "number" && f.call({ getTypeOfSmartArt: function () { return T[k]; } })) out.push(k); return out; };

	// --- 3-D: kept in the file's own form (MS-PPTX's scene3d and sp3d), read into plain settings and written back ---
	var EMU = 12700, BEVELS = ["angle", "artDeco", "circle", "convex", "coolSlant", "cross", "divot", "hardEdge", "relaxedInset", "riblet", "slope", "softRound"];
	function parts(b) { // attributes by number, then records by number
		var o = { a: {}, r: {} }, i = 1, int = function (k) { return b[k] | b[k + 1] << 8 | b[k + 2] << 16 | b[k + 3] << 24; }; if (!b || b[0] !== 0xFA) return o;
		return { bytes: b, at: function () { return i; }, next: function (n) { var v = n === 4 ? int(i) : b[i]; i += n; return v; }, more: function () { return i < b.length; }, int: int, o: o, seek: function (k) { i = k; } };
	}
	function read(b, sizes) { var p = parts(b); if (!p.next) return p; while (p.more()) { var k = p.next(1); if (k === 0xFB) break; p.o.a[k] = p.next(sizes[k] || 4); } while (p.more()) { var t = p.next(1), n = p.next(4), from = p.at(); p.o.r[t] = b.slice(from, from + n); p.seek(from + n); } return p.o; }
	function colorOf(b, s) { if (!b || b.length < 6) return null; try { var l = new AscCommon.BinaryPPTYLoader(); var t = new Uint8Array(b.length + 4); t.set(b, 4); for (var k = 0; k < 4; k++) t[k] = b.length >> 8 * k & 255; l.stream = new AscCommon.FileStream(t, t.length); var c = l.ReadUniColor ? l.ReadUniColor() : null; if (!c) return null; c.Calculate(s.Get_Theme(), null, null, null, { R: 0, G: 0, B: 0, A: 255 }, s.Get_ColorMap && s.Get_ColorMap()); return [c.RGBA.R, c.RGBA.G, c.RGBA.B]; } catch (e) { return null; } }
	g.__qoThree = function (s) {
		var e = s && s.spPr && s.spPr.effectProps; if (!e || !e.scene3d && !e.sp3d) return null; if (e.qoThree) return e.qoThree;
		var c = e.scene3d && read(e.scene3d, {}).r[0], cam = c ? read(c, { 0: 1 }) : { a: {}, r: {} }, rot = cam.r[0] ? read(cam.r[0], {}).a : {}, S = e.sp3d ? read(e.sp3d, { 2: 1 }) : { a: {}, r: {} };
		var deg = function (v) { return Math.round((v || 0) / 60000 * 10) / 10; }, bevel = function (r) { if (!r) return null; var a = read(r, { 2: 1 }).a; return { kind: BEVELS[a[2] === undefined ? 2 : a[2]], w: (a[0] === undefined ? 76200 : a[0]) / EMU, h: (a[1] === undefined ? 76200 : a[1]) / EMU }; };
		// Cameras by number that turn the shape without saying by how much.
		var set = { 0: [35.3, 314.7, 0], 1: [324.7, 314.7, 0], 2: [35.3, 45, 0], 3: [324.7, 45, 0], 16: [324.7, 315, 0], 17: [35, 315, 0], 18: [301.3, 314.7, 0], 19: [324.6, 314.7, 0], 48: [340, 0, 0], 50: [20, 0, 0], 57: [0, 20, 0], 59: [310, 0, 0], 60: [325, 0, 0], 61: [0, 340, 0] }[cam.a[0]] || [0, 0, 0], own = !!cam.r[0], p = cam.a[0] >= 47;
		return e.qoThree = { rx: own ? deg(rot[1]) : set[1], ry: own ? deg(rot[0]) : set[0], rz: own ? deg(rot[2]) : set[2], fov: p ? (cam.a[1] !== undefined ? deg(cam.a[1]) : 45) : 0, camera: cam.a[0] === undefined ? 46 : cam.a[0], top: bevel(S.r[0]), bottom: bevel(S.r[1]), depth: (S.a[1] || 0) / EMU, contour: (S.a[0] || 0) / EMU, material: S.a[2] === undefined ? 14 : S.a[2], depthColor: colorOf(S.r[2], s), contourColor: colorOf(S.r[3], s) };
	};
	function pack(fn) { var w = new AscCommon.CBinaryFileWriter(); fn(w); var d = w.data || w.GetData && w.GetData(); return d.slice(0, w.pos); }
	C.shape3D = function (v) {
		var pick = function (k) { return AscFormat.CorrectUniColor(g.__qoColor(k), null, isCell ? 0 : 1); };
		one(function () {
			(control().selectedObjects || []).forEach(function (s) {
				if (!s.spPr) return; var P = s.spPr.effectProps ? s.spPr.effectProps.createDuplicate() : new AscFormat.CEffectProperties(), n = { rx: 0, ry: 0, rz: 0, fov: 0, top: null, bottom: null, depth: 0, contour: 0, material: 14 }, was = g.__qoThree(s) || {}, k, keep = P.sp3d ? read(P.sp3d, { 2: 1 }).r : {}; for (k in was) n[k] = was[k]; for (k in v) n[k] = v[k];
				var turn = function (d) { return Math.round((((d % 360) + 360) % 360) * 60000); }, start = function (w) { w.WriteUChar(0xFA); }, end = function (w) { w.WriteUChar(0xFB); }, bev = function (w, t, b) { if (!b) return; w.StartRecord(t); start(w); w._WriteInt2(0, Math.round(b.w * EMU)); w._WriteInt2(1, Math.round(b.h * EMU)); w.WriteUChar(2); w.WriteUChar(Math.max(0, BEVELS.indexOf(b.kind))); end(w); w.EndRecord(); };
				var color = function (w, t, c, old) { if (c === undefined && old) { w.StartRecord(t); w.WriteBuffer(old, 0, old.length); w.EndRecord(); } else if (c) w.WriteRecord1(t, pick(c), w.WriteUniColor); };
				if (n.rx || n.ry || n.rz || n.fov || n.top || n.bottom || n.depth || n.contour) {
					P.scene3d = pack(function (w) { start(w); end(w); w.StartRecord(0); start(w); w.WriteUChar(0); w.WriteUChar(n.fov ? 53 : 46); if (n.fov) w._WriteInt2(1, Math.round(n.fov * 60000)); end(w); w.StartRecord(0); start(w); w._WriteInt2(0, turn(n.ry)); w._WriteInt2(1, turn(n.rx)); w._WriteInt2(2, turn(n.rz)); end(w); w.EndRecord(); w.EndRecord(); w.StartRecord(1); start(w); w.WriteUChar(0); w.WriteUChar(6); w.WriteUChar(1); w.WriteUChar(25); end(w); w.EndRecord(); });
					P.sp3d = pack(function (w) { start(w); if (n.contour) w._WriteInt2(0, Math.round(n.contour * EMU)); if (n.depth) w._WriteInt2(1, Math.round(n.depth * EMU)); w.WriteUChar(2); w.WriteUChar(n.material); end(w); bev(w, 0, n.top); bev(w, 1, n.bottom); color(w, 2, v.depthColor, keep[2]); color(w, 3, v.contourColor, keep[3]); });
				} else { P.scene3d = P.sp3d = undefined; }
				s.spPr.setEffectPr(P); if (s.handleUpdateFill) s.handleUpdateFill(); if (s.addToRecalculate) s.addToRecalculate();
			});
		});
		if (isCell) { control().startRecalculate(); api().wb.getWorksheet().objectRender.showDrawingObjects(); } g.__qoTouch();
	};
	// --- icons: outlines on a grid of 24, drawn as one shape that can be filled and resized like any other ---
	// `v` = { name, path, color }. Path letters: M, L, C, Z with absolute numbers.
	C.icon = function (v) {
		var size = 25.4, make = function () {
			var geo = new AscFormat.Geometry(), U = 1000, n = v.path.match(/[MLCZ]|-?[\d.]+/g), i = 0, num = function () { return String(Math.round(Number(n[i++]) * U)); };
			geo.AddPathCommand(0, undefined, undefined, undefined, 24 * U, 24 * U);
			while (i < n.length) switch (n[i++]) { case "M": geo.AddPathCommand(1, num(), num()); break; case "L": geo.AddPathCommand(2, num(), num()); break; case "C": geo.AddPathCommand(5, num(), num(), num(), num(), num(), num()); break; case "Z": geo.AddPathCommand(6); break; }
			geo.AddRect("l", "t", "r", "b"); return geo;
		};
		one(function () {
			var fill = Api.CreateSolidFill(Api.CreateRGBColor(v.color[0], v.color[1], v.color[2])), none = Api.CreateStroke(0, Api.CreateNoFill()), w = 36000 * size, a, s;
			if (isWord) { a = Api.CreateShape("rect", w, w, fill, none); s = a.Shape || a.Drawing.GraphicObj; }
			else if (isSlide) { a = Api.CreateShape("rect", w, w, fill, none); a.SetPosition(Math.round((doc().GetWidthMM() - size) * 18000), Math.round((doc().GetHeightMM() - size) * 18000)); s = a.Shape || a.Drawing; }
			else { var c = api().wb.getWorksheet().model.getSelection().activeCell; a = Api.GetActiveSheet().AddShape("rect", w, w, fill, none, c.col, 0, c.row, 0); s = a.Shape || a.Drawing; }
			s.spPr.setGeometry(AscCommon.History.Is_On() ? make() : make()); if (s.nvSpPr && s.nvSpPr.cNvPr) s.nvSpPr.cNvPr.setName(v.name);
			if (isWord) Api.GetDocument().GetCurrentParagraph().AddDrawing(a); else if (isSlide) Api.GetPresentation().GetCurrentSlide().AddObject(a);
			if (s.recalculate) s.recalculate(); if (!isWord) { var k = control(); k.resetSelection(); k.selectObject(s, isSlide ? doc().CurPage : 0); }
		}); g.__qoTouch();
	};

	// --- recording macros ---
	C.macroRecord = function (name) { var r = api().macroRecorder; if (name) r.start(name); else r.stop(); };
	g.__qoRecording = function () { return !!api().macroRecorder.isInProgress(); };
	g.__qoAddCommands(C);
})(this);
