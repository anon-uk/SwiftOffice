// SwiftOffice: video, sound and narration on slides, with the timing that plays them.
// Loaded after motion.js. Nothing here is macOS specific.
(function (g) {
	"use strict";
	if (native.GetEditorType() !== "presentation") return;
	var F = AscFormat, HOLD, NEXT, CLICK, api = function () { return g.__qoApi; }, doc = function () { return api().WordControl.m_oLogicDocument; }, C = {}, queue = [];
	// The engine's constants are not there yet while this file loads.
	function names() { F = AscFormat; HOLD = F.NODE_FILL_HOLD; NEXT = F.NODE_TYPE_AFTEREFFECT; CLICK = F.NODE_TYPE_CLICKEFFECT; api().callMediaPlayerCommand = heard; }
	// The engine asks a player to play, pause or stop while a show runs. The stage collects these.
	function heard(cmd, data) { var o = data && data.getDrawing && data.getDrawing(); if (o && !/MediaControl|update/.test(cmd)) queue.push({ cmd: String(cmd), id: o.Get_Id() }); }
	g.__qoMediaCalls = function () { var q = queue; queue = []; return JSON.stringify(q); };

	function each(l, f) { l.forEach(function (o) { if (o.spTree) each(o.spTree, f); else if (o.getMediaFileName && o.getMediaFileName()) f(o); }); }
	function all(s) { var l = []; each(s.cSld.spTree, function (o) { l.push(o); }); return l; }
	function root(t) { return t && t.getTimingRootNode && t.getTimingRootNode(); }
	function node(s, o) { var r = root(s.timing), n = null; if (r) r.traverseTimeNodes(function (x) { if (!n && (x.isVideo() || x.isAudio()) && x.cMediaNode && x.cMediaNode.getTargetObjectId() === o.Get_Id()) n = x; }); return n; }
	function plays(s, o) { return s.timing ? s.timing.getAllAnimEffects().filter(function (e) { return e.isMediaCallEffect() && e.getObjectId() === o.Get_Id(); }) : []; }
	function about(s, o) {
		var n = node(s, o), m = n && n.cMediaNode, e = plays(s, o)[0], u = o.getUniMedia(), t = e && e.cTn.nodeType, r = m && m.cTn && m.cTn.repeatCount;
		return { id: o.Get_Id(), name: o.getObjectName ? o.getObjectName() || "" : "", file: o.getMediaFileName(), video: u.type === 7, x: o.x, y: o.y, w: o.extX, h: o.extY, rot: o.rot || 0,
			start: !e ? "object" : t === CLICK ? "click" : "auto", loop: r === "indefinite" || Number(r) > 1000, hide: !!m && m.showWhenStopped === false, mute: !!(m && m.mute), volume: m && m.vol !== null && m.vol !== undefined ? m.vol / 100000 : 0.5, narration: !!(n && n.isNarration), from: Number(u.start) || 0, trim: Number(u.end) || 0 };
	}
	g.__qoMedia = function (i) { names(); var s = i === undefined || i < 0 ? doc().GetCurrentSlide() : doc().Slides[i]; return JSON.stringify(s && s.cSld ? all(s).map(function (o) { return about(s, o); }) : []); };
	function chosen() { var s = doc().GetCurrentSlide(), l = s && s.graphicObjects ? s.graphicObjects.selectedObjects : []; return l.length === 1 && l[0].getMediaFileName && l[0].getMediaFileName() ? l[0] : null; }
	g.__qoMediaChosen = function () { var o = chosen(); return o ? JSON.stringify(about(doc().GetCurrentSlide(), o)) : ""; };

	function target(id) { var t = new F.CTgtEl(), s = new F.CSpTgt(); s.setSpid(id); t.setSpTgt(s); return t; }
	function call(id, type, seconds) {
		var T = F.CTiming.prototype, p = T.createPar(HOLD, "0"), c = new F.CCmd(), b = new F.CCBhvr(); p.cTn.setNodeType(type); p.cTn.setPresetClass(F.PRESET_CLASS_MEDIACALL); p.cTn.setPresetID(1); p.cTn.setPresetSubtype(0);
		c.setType(0); c.setCmd("playFrom(0.0)"); b.setCTn(T.createCCTn(String(Math.max(1, Math.round((seconds || 0) * 1000))), HOLD, null)); b.setTgtEl(target(id)); c.setCBhvr(b); p.pushToChildTnLst(c); return p;
	}
	function ready(s) { if (!s.timing) s.setTiming(new F.CTiming()); s.timing.checkMainSequence(); return s.timing; }
	function schedule(s, o, start, seconds) {
		var t = ready(s), mine = plays(s, o), l = t.getEffectsSequences(); if (!seconds && mine[0]) { mine[0].traverseTimeNodes(function (n) { if (n.cmd && n.cBhvr) seconds = Number(n.cBhvr.cTn.dur) / 1000 || 0; }); }
		l.forEach(function (q) { for (var i = q.length - 1; i > 0; i--) if (mine.indexOf(q[i]) >= 0) q.splice(i, 1); });
		var main = l.filter(function (q) { return q[0] === null; })[0]; if (!main) { main = [null]; l.unshift(main); }
		// What starts by itself comes first, or it would wait for the clicks before it.
		if (start === "auto") main.splice(1, 0, call(o.Get_Id(), NEXT, seconds)); else if (start === "click") main.push(call(o.Get_Id(), CLICK, seconds));
		t.buildTree(l);
	}
	function mediaNode(s, o) {
		var n = node(s, o); if (n) return n; var video = o.getUniMedia().type === 7, T = F.CTiming.prototype, m = new F.CCMediaNode(), t = T.createCCTn(null, HOLD, "indefinite"); ready(s); n = video ? new F.CVideo() : new F.CAudio();
		t.setDisplay(false); m.setVol(80000); m.setCTn(t); m.setTgtEl(target(o.Get_Id()));
		if (!video) { var l = new F.CCondLst(), c = new F.CCond(), w = new F.CTgtEl(); c.setEvt(F.COND_EVNT_ON_STOPAUDIO); c.setDelay("0"); c.setTgtEl(w); l.addToLst(0, c); t.setEndCondLst(l); }
		n.setCMediaNode(m); root(s.timing).pushToChildTnLst(n); s.timing.updateNodesIDs(); return n;
	}
	function known(name, w, h) { var a = api(), I = new AscFonts.CImage(name); I.Image = { width: w, height: h, src: name }; I.Status = AscFonts.ImageLoadStatus.Complete; a.ImageLoader.map_image_index[name] = I; }
	function edit(f) { names(); var d = doc(); d.StartAction(0); try { f(d); d.Recalculate(); } finally { d.FinalizeAction(); d.Document_UpdateInterfaceState(); } }
	// v: the picture shown for it, that picture's size, the kind of file, and how long it runs.
	C.addMedia = function (v) {
		var s = doc().GetCurrentSlide(); if (!s) return; known(v.name, v.width, v.height); edit(function (d) {
			var c = s.graphicObjects, k = v.video ? Math.min(1, d.GetWidthMM() * 0.7 / (v.width * AscCommon.g_dKoef_pix_to_mm), d.GetHeightMM() * 0.7 / (v.height * AscCommon.g_dKoef_pix_to_mm)) : 1, w = v.video ? v.width * AscCommon.g_dKoef_pix_to_mm * k : 16, h = v.video ? v.height * AscCommon.g_dKoef_pix_to_mm * k : 16, f = "media." + v.ext;
			var o = c.createImage(v.name, (d.GetWidthMM() - w) / 2, (d.GetHeightMM() - h) / 2, w, h, v.video ? f : undefined, v.video ? undefined : f); o.setParent(s); o.addToDrawingObjects(); if (v.title && o.setTitle) o.nvPicPr.cNvPr.setName(v.title); c.resetSelection(); c.selectObject(o, 0);
			mediaNode(s, o); schedule(s, o, v.start || "click", v.seconds);
		});
	};
	C.mediaSet = function (v) {
		var o = chosen(), s = doc().GetCurrentSlide(); if (!o) return; edit(function () {
			var m = mediaNode(s, o).cMediaNode; if (v.loop !== undefined) m.cTn.setRepeatCount(v.loop ? "indefinite" : null); if (v.hide !== undefined) m.setShowWhenStopped(v.hide ? false : null); if (v.mute !== undefined) m.setMute(v.mute ? true : null); if (v.volume !== undefined) m.setVol(Math.round(v.volume * 100000));
			if (v.start !== undefined) schedule(s, o, v.start, v.seconds);
		});
	};
	// A recording for each slide given: it starts with the slide and its symbol is hidden while the show runs. An earlier one is replaced.
	function silence(s) { all(s).filter(function (o) { return about(s, o).narration; }).forEach(function (o) { var id = o.Get_Id(), t = s.timing, n = node(s, o); t.removeEffects(plays(s, o)); n = node(s, o); if (n) { var l = root(t).cTn.childTnLst, i = l.list.indexOf(n); if (i >= 0) l.removeFromLst(i); } s.removeFromSpTreeById(id); }); }
	C.narrate = function (l) {
		edit(function (d) { l.forEach(function (v) {
			var s = d.Slides[v.slide]; if (!s) return; silence(s); if (!v.name) return; known(v.name, v.width, v.height);
			var o = s.graphicObjects.createImage(v.name, d.GetWidthMM() - 20, d.GetHeightMM() - 20, 14, 14, undefined, "media." + v.ext); o.setParent(s); o.addToDrawingObjects(); o.nvPicPr.cNvPr.setName("Narration " + (v.slide + 1));
			var n = mediaNode(s, o); n.setIsNarration(true); n.cMediaNode.setShowWhenStopped(false); schedule(s, o, "auto", v.seconds);
		}); });
	};
	C.stopNarration = function () { edit(function (d) { d.Slides.forEach(silence); }); };
	g.__qoAddCommands(C);
})(this);
