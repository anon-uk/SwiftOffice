// SwiftOffice: Morph, smooth starts and ends, drawn motion paths, slide sounds and timings.
// Loaded after more.js. Nothing here is macOS specific.
(function (g) {
	"use strict";
	if (native.GetEditorType() !== "presentation") return;
	var api = function () { return g.__qoApi; }, doc = function () { return api().WordControl.m_oLogicDocument; }, C = {}, marks = 0;
	var timing = function () { return doc().GetCurTiming(); };

	// --- Morph: the engine pairs the objects of two slides and moves their outlines. It mixes everything else as pictures, which are drawn directly here. ---
	var effect = null;
	function paint(o, gr, alpha, m, bare) {
		if (!o || alpha <= 0.002) return; var text = o.txBody; if (alpha < 0.998) gr.CreateLayer(alpha); if (m) gr.SetBaseTransform(m); if (bare) o.txBody = null;
		try { o.draw(gr); } finally { if (bare) o.txBody = text; if (m) gr.SetBaseTransform(null); if (alpha < 0.998) gr.BlendLayer(); }
	}
	var box = function (o) { return o.getBoundsByDrawing ? o.getBoundsByDrawing(true) : o.bounds; };
	// Maps where an object is onto where it should be now.
	function onto(b, x, y, w, h) { var m = new AscCommon.CMatrix(); m.sx = b.w > 0.01 ? w / b.w : 1; m.sy = b.h > 0.01 ? h / b.h : 1; m.tx = x - b.x * m.sx; m.ty = y - b.y * m.sy; return m; }
	// Two pictures of one thing: the new one fades in over the old, so it never turns see-through halfway.
	function between(self, a, b, gr, bare) {
		var p = box(a), q = box(b), t = self.relTime, mix = function (u, v) { return u + (v - u) * t; }, x = mix(p.x, q.x), y = mix(p.y, q.y), w = mix(p.w, q.w), h = mix(p.h, q.h);
		paint(a, gr, t < 0.5 ? 1 : 2 - 2 * t, onto(p, x, y, w, h), bare); paint(b, gr, t < 0.5 ? 2 * t : 1, onto(q, x, y, w, h), bare);
	}
	function prepare(m) {
		if (m.morphedObjects) { m.morphedObjects.forEach(prepare); return; }
		// Outlines are moved by the engine. Fills it cannot mix, such as two gradients, fade from one to the other.
		if (m.geometry1 !== undefined) {
			m.draw = function (gr) {
				if (!this.isValid()) return; var o = this.drawObject, t = this.relTime, b = this.morphBrush(this.brush1, this.brush2, 1), pen = this.morphPen(this.pen1, this.pen2); o.pen = pen;
				if (b || !this.brush1 && !this.brush2) { o.brush = b; o.draw(gr); return; } o.brush = this.brush1; paint(o, gr, t < 0.5 ? 1 : 2 - 2 * t); o.brush = this.brush2; paint(o, gr, t < 0.5 ? 2 * t : 1);
			}; return;
		}
		if (m.drawing1) m.draw = function (gr) { between(this, this.drawing1, this.drawing2, gr, this.bNoText); };
		else if (m.shape1) m.draw = function (gr) { between(this, this.shape1, this.shape2, gr, false); };
		else if (m.drawing) m.drawWithAlpha = function (gr, alpha, at) { paint(this.drawing, gr, alpha, at && this.drawingParams ? shift(this, at) : null, this.bNoText); };
	}
	function shift(self, at) { var b = self.drawingParams.bounds, m = new AscCommon.CMatrix(); AscCommon.global_MatrixTransformer.TranslateAppend(m, -b.l, -b.t); AscCommon.global_MatrixTransformer.MultiplyAppend(m, at); return m; }
	// `how`: 20 objects, 21 words, 22 letters.
	g.__qoMorphBegin = function (from, to, how) {
		var s = doc().Slides; effect = null; if (!s[from] || !s[to]) return false;
		try { effect = new AscCommonSlide.CSlideMorphEffect(s[from], s[to], how || 20); effect.texturesCache.checkMorphTexture = function () { return null; }; effect.morphObjects.forEach(prepare); } catch (e) { effect = null; native.ConsoleLog("morph: " + e + " " + e.stack); } return !!effect;
	};
	g.__qoMorphFrame = function (t) {
		return g.__qoRecord(function (gr) {
			var d = doc(), w = d.GetWidthMM(), h = d.GetHeightMM(); gr.BeginPage(w, h); gr.IsNoDrawingEmptyPlaceholder = true; gr.IsDemonstrationMode = true; gr.IsPrintMode = true;
			AscFormat.ExecuteNoHistory(function () { effect.morph(t); effect.morphObjects.forEach(function (m) { m.draw(gr); }); }, null, []); gr.EndPage();
		});
	};
	g.__qoMorphEnd = function () { effect = null; };

	// --- effects that start or stop gently: each a part of the duration, from 0 to 1 ---
	C.smooth = function (v) {
		var t = timing(), d = doc(), l = t && t.getSelectedEffects() || []; if (!l.length) return; d.StartAction(0);
		try { l.forEach(function (e) { e.traverse(function (c) { var n = c.cBhvr && c.cBhvr.cTn; if (n) { if (v.start !== undefined) n.setAccel(v.start > 0 ? Math.round(v.start * 100000) : null); if (v.end !== undefined) n.setDecel(v.end > 0 ? Math.round(v.end * 100000) : null); } return false; }); }); } finally { d.FinalizeAction(); }
	};
	g.__qoSmooth = function () { var t = timing(), e = t && (t.getSelectedEffects() || [])[0], o = { start: 0, end: 0 }; if (e) e.traverse(function (c) { var n = c.cBhvr && c.cBhvr.cTn; if (n && (n.accel || n.decel)) { o = { start: (n.accel || 0) / 100000, end: (n.decel || 0) / 100000 }; return true; } return false; }); return JSON.stringify(o); };
	// The next drag draws the path the selected object will follow: 0 straight lines, 1 a curve, 2 freehand.
	C.drawPath = function (kind) { doc().AddAnimation(4, AscFormat.MOTION_CUSTOM_PATH, [AscFormat.MOTION_CUSTOM_PATH_LINE, AscFormat.MOTION_CUSTOM_PATH_CURVE, AscFormat.MOTION_CUSTOM_PATH_SCRIBBLE][kind], null, true, false); };

	// --- sounds: one file for each slide, by name. The app keeps the files and puts them into the presentation ---
	C.slideSound = function (v) { (v.all ? doc().Slides : [doc().GetCurrentSlide()]).forEach(function (s) { if (s) s.qoSound = v.name || null; }); marks++; };
	C.slideSounds = function (l) { doc().Slides.forEach(function (s, i) { if (l[i] !== undefined) s.qoSound = l[i] || null; }); marks++; };
	g.__qoSounds = function () { return doc().Slides.map(function (s) { return s.qoSound || ""; }); };
	g.__qoLoadSounds = function (l) { doc().Slides.forEach(function (s, i) { s.qoSound = l[i] || null; }); };
	g.__qoSound = function () { var s = doc().GetCurrentSlide(); return s && s.qoSound || ""; };
	var others = g.__qoSectionMarks; g.__qoSectionMarks = function () { return marks + (others ? others() : 0); };
	g.__qoTimings = function () { return doc().Slides.map(function (s) { var t = s.transition; return t && t.SlideAdvanceAfter ? t.SlideAdvanceDuration || 0 : null; }); };
	// When each slide moves on by itself, in milliseconds; null waits for a click.
	C.slideTimings = function (l) {
		var d = doc(); d.StartAction(0); try { d.Slides.forEach(function (s, i) { if (l[i] === undefined) return; var t = s.transition ? s.transition.createDuplicate() : new Asc.CAscSlideTransition(); if (!s.transition) t.setDefaultParams(); t.SlideAdvanceAfter = l[i] !== null; if (l[i] !== null) t.SlideAdvanceDuration = Math.round(l[i]); s.applyTransition(t); }); } finally { d.FinalizeAction(); }
	};
	g.__qoAddCommands(C);
})(this);
