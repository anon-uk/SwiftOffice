// SwiftOffice animations: editing the effects on a slide, and describing each moment of a slide show.
// The engine's own player decides what every object does; the native side draws the objects as layers. Nothing here is macOS specific.
(function (g) {
	"use strict";
	if (native.GetEditorType() !== "presentation") return;
	var api = function () { return g.__qoApi; }, doc = function () { return api().WordControl.m_oLogicDocument; };
	var timing = function () { return doc().GetCurTiming(); };
	var draws = function (d) { return d && d.getObjectType && d.GetId; };

	// --- editing ---
	// What is selected: the chosen effects, or those of the selected objects.
	function chosen() { var t = timing(); if (!t) return []; var l = t.getSelectedEffects(); return l || []; }
	// `v` = [class, preset, variation, add to the ones it has]. Class 0 is emphasis, 1 entrance, 2 exit, 4 motion path; null removes.
	g.__qoAddCommands({
		animate: function (v) {
			var d = doc();
			if (!v) { var t = timing(); if (!t) return; selectOwn(t); d.StartAction(0); try { t.removeSelectedEffects(); d.Recalculate(); } finally { d.FinalizeAction(); } return; }
			d.AddAnimation(v[0], v[1], v[2], null, !v[3], false);
		},
		// The engine applies one setting at a time, so each goes in on its own, all inside one undo step.
		effect: function (v) {
			var t = timing(), d = doc(); if (!t) return; selectOwn(t);
			var set = function (name, x) { if (x === undefined) return; var p = timing().getAnimProperties(); if (!p) return; p[name](x); d.SetAnimationProperties(p, false); };
			d.StartAction(0);
			try { set("asc_putStartType", v.start); set("asc_putDuration", v.duration); set("asc_putDelay", v.delay); set("asc_putRepeatCount", v.repeat); set("asc_putSubtype", v.variation); if (v.trigger !== undefined) { var q = timing().getAnimProperties(); if (q) { q.asc_putTriggerClickSequence(!v.trigger); q.asc_putTriggerObjectClick(v.trigger || undefined); d.SetAnimationProperties(q, false); } } } finally { d.FinalizeAction(); }
		},
		moveEffect: function (earlier) { var t = timing(); if (!t) return; selectOwn(t); if (doc().CanMoveAnimation(earlier)) doc().MoveAnimation(earlier); },
		selectEffect: function (i) { var t = timing(), l = t && t.getAllAnimEffects() || []; if (!l[i]) return; doc().GetCurrentSlide().graphicObjects.resetSelection(); t.resetSelection(); l[i].select(); },
		removeEffect: function (i) { var t = timing(), l = t && t.getAllAnimEffects() || [], d = doc(); if (!l[i]) return; t.resetSelection(); l[i].select(); d.StartAction(0); try { t.removeSelectedEffects(); d.Recalculate(); } finally { d.FinalizeAction(); } },
		transitionTiming: function (v) {
			var s = doc().GetCurrentSlide(), t = s.transition ? s.transition.createDuplicate() : new Asc.CAscSlideTransition();
			if (v.duration !== undefined) t.put_TransitionDuration(v.duration); if (v.option !== undefined) t.put_TransitionOption(v.option); if (v.click !== undefined) t.put_SlideAdvanceOnMouseClick(v.click);
			if (v.after !== undefined) { t.put_SlideAdvanceAfter(v.after !== null); if (v.after !== null) t.put_SlideAdvanceDuration(v.after); }
			var p = new Asc.CAscSlideProps(); p.put_transition(t); api().SetSlideProps(p);
		}
	});
	// Tools act on the effects of the selected object when no effect was picked in the list.
	function selectOwn(t) {
		if (t.getSelectedEffects().length) return;
		var c = doc().GetCurrentSlide().graphicObjects; (c.selectedObjects || []).forEach(function (o) { t.getObjectEffects(o.Get_Id()).forEach(function (e) { e.select(); }); });
	}
	function about(e) {
		var id = e.getObjectId ? e.getObjectId() : null, o = id && AscCommon.g_oTableId.Get_ById(id), n = o && (o.getObjectName ? o.getObjectName() : ""), d = e.asc_getDuration(), l = e.asc_getDelay();
		return { cls: e.asc_getClass(), preset: e.asc_getType(), variation: e.asc_getSubtype() || 0, start: e.asc_getStartType(), duration: typeof d === "number" ? d : 0, delay: typeof l === "number" ? l : 0, name: n || "Object", object: id || "", trigger: !e.asc_getTriggerClickSequence() && e.asc_getTriggerObjectClick() || "", selected: !!e.isSelected() };
	}
	g.__qoEffects = function () {
		var t = timing(), s = doc().GetCurrentSlide(), r = s && s.transition, own = [], l = t ? t.getAllAnimEffects().map(about) : [];
		if (s) (s.graphicObjects.selectedObjects || []).forEach(function (o) { own.push(o.Get_Id()); });
		return JSON.stringify({ effects: l.map(function (e) { if (own.indexOf(e.object) >= 0) e.selected = true; return e; }),
			transition: { type: r && r.TransitionType || 0, option: r && r.TransitionOption || 0, duration: r && r.TransitionDuration || 0, click: !r || r.SlideAdvanceOnMouseClick !== false, after: r && r.SlideAdvanceAfter ? r.SlideAdvanceDuration || 0 : null } });
	};

	// --- playing ---
	var player = null, slide = null, layers = [], byId = {}, onlyBehind = { drawObject: function () {} };
	// Effects on "style.color" are about the text of a shape. The engine gave their color to the fill, so plain text did not change at all.
	var wrapped = false;
	function textFill(o) { o = o.formatDrawing || o; var c = o.getDocContent && o.getDocContent(), pr = null; if (!c) return null; c.Content.some(function (p) { return p.Content && p.Content.some(function (r) { if (r.IsRun && r.IsRun() && r.Content.length && r.GetText && r.GetText()) { pr = r.Get_CompiledPr(false); return true; } }); }); if (!pr) return null;
		var k = null; if (pr.Unifill) { try { pr.Unifill.check(slide.Get_Theme(), slide.Get_ColorMap()); k = pr.Unifill.getRGBAColor(); } catch (e) {} } if (!k && pr.Color) k = pr.Color.Auto ? { R: 0, G: 0, B: 0 } : { R: pr.Color.r, G: pr.Color.g, B: pr.Color.b }; if (!k) return null;
		var f = AscFormat.CreateUnfilFromRGB(k.R, k.G, k.B); f.fill.color.RGBA = { R: k.R, G: k.G, B: k.B, A: 255 }; return f; }
	function wrap() {
		if (wrapped || !AscFormat.CAnimClr) return; wrapped = true; var P = AscFormat.CAnimClr.prototype, real = P.calculateAttributes;
		P.calculateAttributes = function (t, all, id) {
            var n = this.getAttributes(), target = this.getTargetObject;
            if (!n.length || n[0].text !== "style.color") return real.call(this, t, all, id);
            // Native-only text wrappers may have an off_* ID that is not in the global drawing table.
            // The actual wrapper is already retained by the slide's layer list.
            var o = target.call(this, id) || byId[id], f = o && slide && textFill(o);
            if (!o || !f) return real.call(this, t, all, id);
            var one = {}, brush = this.getTargetObjectBrush, ownTarget = Object.prototype.hasOwnProperty.call(this, "getTargetObject"), ownBrush = Object.prototype.hasOwnProperty.call(this, "getTargetObjectBrush");
            this.getTargetObject = function (key) { return target.call(this, key) || byId[key] || o; };
            this.getTargetObjectBrush = function () { return f; };
            try { real.call(this, t, one, id); } finally {
                if (ownTarget) this.getTargetObject = target; else delete this.getTargetObject;
                if (ownBrush) this.getTargetObjectBrush = brush; else delete this.getTargetObjectBrush;
            }
            if (one["style.color"]) all.qoText = one["style.color"];
        };
	}
	// The color an effect gives the text of the shape that a layer belongs to, or null.
	function inkOf(o) { if (!player) return null; var id = o.GetId ? o.GetId() : o.Get_Id(), s = sandwich(id); if (!s || !s.animations[id]) return null; var u = s.getAttributesMap(id).qoText; if (!u) return null; try { u.Calculate(slide.Get_Theme(), slide, slide.Layout, slide.Layout && slide.Layout.Master, { R: 0, G: 0, B: 0, A: 255 }); } catch (e) {} return u.RGBA ? [Math.round(u.RGBA.R), Math.round(u.RGBA.G), Math.round(u.RGBA.B)] : null; }
	// Gets a slide ready and lists its objects from back to front. `still` leaves out the effects, for printing and previews.
	g.__qoShowBegin = function (index) {
		g.__qoShowEnd(); wrap();
		slide = doc().Slides[index]; if (!slide) return "null";
		var r = slide.transition, moves = !!(slide.timing && (slide.timing.hasEffects() || JSON.parse(g.__qoMedia(index)).length));
		layers = []; byId = {};
		if (moves) {
			player = new AscFormat.CAnimationPlayer(slide, null); player.setVirtualTime(0); player.start(); player.onFrame();
			var w = player.animationDrawer;
			// Objects that never move are drawn together, which saves memory and time.
			var moving = {}; w.traverseTimeNodes(function (n) { if (!n.getDrawingObjects) return; try { (n.getDrawingObjects(w) || []).forEach(function (o) { o.forEachAnimationDrawing(function (a) { moving[a.GetId()] = true; }); }); } catch (e) {} });
			var unseen = {}; JSON.parse(g.__qoMedia(index)).forEach(function (m) { if (m.hide && !m.video) unseen[m.id] = true; });
			slide.cSld.spTree.forEach(function (o) {
				if (unseen[o.Get_Id()]) return; var own = !!w.docStructureByDrawing[o.Get_Id()];
				w.getAllAnimationDrawingObjects(o).forEach(function (a, i) {
                    byId[a.GetId()] = a;
					var l = [a, own && i === 0, !!moving[a.GetId()]], last = layers[layers.length - 1];
					if (!l[2] && last && !last[2]) last[3].push(l); else { l[3] = [l]; layers.push(l); }
				});
			});
		}
		return JSON.stringify({ animated: moves, layers: layers.map(function (l) { if (!l[2]) return [0, 0, 0, 0]; var b = l[0].getBoundsByDrawing(); return [b.x, b.y, b.w, b.h]; }), hidden: slide.show === false,
			transition: { type: r && r.TransitionType || 0, option: r && r.TransitionOption || 0, duration: r && r.TransitionDuration || 0, click: !r || r.SlideAdvanceOnMouseClick !== false, after: r && r.SlideAdvanceAfter ? r.SlideAdvanceDuration || 0 : null } });
	};
	g.__qoNotesOf = function (i) { var s = doc().Slides[i], n = s && s.notes && s.notes.getBodyShape && s.notes.getBodyShape(), b = n && n.getDocContent(); return b ? b.Content.map(function (p) { return p.GetText ? p.GetText({ ParaEndToSpace: false }) : ""; }).join("\n").replace(/[\r\n]+$/, "") : ""; };
	// Which layer of the show holds an object, or -1.
	g.__qoShowPlace = function (id) { for (var i = 0; i < layers.length; i++) if (layers[i][3].some(function (l) { return l[0].Get_Id() === id; })) return i; return -1; };
	g.__qoShowHidden = function (i) { var s = doc().Slides[i]; return !!s && s.show === false; };
	g.__qoShowEnd = function () { if (player) { player.stop(); player = null; } layers = []; byId = {}; slide = null; };
	function record(fn) {
		return g.__qoRecord(function (gr) {
			var w = doc().GetWidthMM ? doc().GetWidthMM() : doc().Width, h = doc().GetHeightMM ? doc().GetHeightMM() : doc().Height;
			gr.BeginPage(w, h); gr.IsNoDrawingEmptyPlaceholder = true; gr.IsDemonstrationMode = true; gr.IsPrintMode = true; fn(gr); gr.EndPage();
		});
	}
	// The slide without its own objects, then each object by itself.
	g.__qoShowBehind = function () { return record(function (gr) { gr.animationDrawer = onlyBehind; slide.draw(gr); }); };
	g.__qoShowLayer = function (i) {
		return record(function (gr) {
			layers[i][3].forEach(function (l) {
				var o = l[0], text = o.txBody, b = o.brush, p = o.pen, colors = look(o); if (l[1]) o.txBody = null; if (colors) { o.brush = colors.brush; o.pen = colors.pen; }
				var ink = inkOf(o), r = gr.Native || gr;
				try {
					if (!ink) o.draw(gr); else if (o.formatDrawing) { r.ink = ink; o.draw(gr); }
					// Shape and text in one layer: the shape first, then only its text in the new color.
					else { var held = o.txBody; o.txBody = null; o.draw(gr); if (held) { o.txBody = held; o.brush = null; o.pen = null; r.ink = ink; o.draw(gr); } }
				} finally { r.ink = null; o.txBody = text; o.brush = b; o.pen = p; }
			});
		});
	};
	function sandwich(id) { var all = player.animationDrawer.sandwiches; if (all[id]) return all[id]; for (var k in all) if (all[k].animations[id]) return all[k]; return null; }
	// Effects such as Fill Color change how an object is painted, so it is drawn again with the new colors.
	function look(o) { if (!player) return null; var s = sandwich(o.GetId()); if (!s || !s.animations[o.GetId()]) return null; var a = s.getAttributesMap(o.GetId()); return a.fillcolor || a["style.color"] || a["stroke.color"] || a["fill.on"] !== undefined || a["stroke.on"] !== undefined ? s.getBrushPen(o) : null; }
	function tint(a) { var c = a.fillcolor || a["style.color"], s = a["stroke.color"], f = function (u) { if (!u) return ""; try { u.Calculate(slide.Get_Theme ? slide.Get_Theme() : null, slide, slide.Layout, slide.Layout && slide.Layout.Master, { R: 0, G: 0, B: 0, A: 255 }); } catch (e) {} return u.RGBA ? [u.RGBA.R, u.RGBA.G, u.RGBA.B].join() : ""; }; return f(c) + "/" + f(s) + "/" + a["fill.on"] + "/" + a["stroke.on"]; }
	// The state of every object `ms` after the slide appeared, as a flat list of numbers for each:
	// shown, opacity, 1 if moved, a, b, c, d, tx, ty, filter (-1 for none), how far the filter is, entering 0 or leaving 1, paint changes.
	var paints = {}, painted = 0;
	g.__qoShowFrame = function (ms) {
		if (!player) return [];
		player.setVirtualTime(ms); player.onFrame();
		var w = player.animationDrawer, out = [];
		layers.forEach(function (l) {
			var o = l[0], id = o.GetId(), s = sandwich(id), has = s && s.animations[id], a = has ? s.getAttributesMap(id) : {}, shown = w.isDrawingVisible(id, s) && (!has || s.isDrawingVisible(id));
			var m = has && shown ? s.getTransform(o) : null, f = a.effect, op = a["style.opacity"], k = has ? tint(a) : "", n = 0;
			var ink = inkOf(o); if (ink) k += "/" + ink.join(); if (k && k !== "//undefined/undefined") { n = paints[k] || (paints[k] = ++painted); }
			// The engine places an object by the corner of its bounds. Layers here are as large as the slide, so that corner is taken out again.
			var b = m && o.getBoundsByDrawing(), tx = m ? m.tx - (m.sx * b.x + m.shx * b.y) : 0, ty = m ? m.ty - (m.shy * b.x + m.sy * b.y) : 0, q = f ? o.getBoundsByDrawing() : null;
			out.push(shown ? 1 : 0, op === undefined ? 1 : 1 - op, m ? 1 : 0, m ? m.sx : 1, m ? m.shy : 0, m ? m.shx : 0, m ? m.sy : 1, tx, ty, f && f.filters.length ? f.filters[0] : -1, f ? f.data.time : 1, f && f.data.transition === 1 ? 1 : 0, n, q ? q.x : 0, q ? q.y : 0, q ? q.w : 0, q ? q.h : 0);
		});
		return out;
	};
	// A click, or the next key. False when the slide has nothing left to do.
	g.__qoShowNext = function () { return !!(player && player.onNextSlide()); };
	// A click on an object that starts effects of its own. False when nothing there does.
	g.__qoShowClick = function (x, y) {
		if (!player || !slide) return false; var l = slide.cSld.spTree;
		for (var i = l.length - 1; i >= 0; i--) if (l[i].hit && l[i].hit(x, y)) return player.isSpClickTrigger(l[i]) && !!player.onSpClick(l[i]); return false;
	};
	// Selects one object of a slide by its place in the stack.
	g.__qoPick = function (i, n) { var s = doc().Slides[i], o = s && s.cSld.spTree[n]; if (o) { s.graphicObjects.resetSelection(); s.graphicObjects.selectObject(o, i); } };
	// The objects of this slide, for choosing what a click on starts an effect.
	g.__qoObjects = function () { var s = doc().GetCurrentSlide(); return s ? s.cSld.spTree.map(function (o) { return o.getObjectName ? o.getObjectName() : ""; }).filter(Boolean) : []; };
	g.__qoShowFinish = function () { if (player) player.goToEnd(); };
	g.__qoShowDone = function () { return !player || player.isMainSequenceFinished(); };
})(this);
