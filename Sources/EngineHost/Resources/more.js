// SwiftOffice: undo history, viewing only, mail merge, macros, slicers, page breaks, pivot grouping, handout and notes masters.
// Loaded after office.js. Nothing here is macOS specific.
(function (g) {
	"use strict";
	var kind = native.GetEditorType(), isCell = kind === "spreadsheet", isSlide = kind === "presentation", isWord = !isCell && !isSlide, C = {};
	var api = function () { return g.__qoApi; }, doc = function () { return api().WordControl.m_oLogicDocument; }, H = function () { return AscCommon.History; };
	var sheet = function () { return api().wb.getWorksheet(); }, model = function () { return sheet().model; };

	// --- the undo list: each undo step remembers the action that made it ---
	// Everything that can change a document comes through these functions, so viewing only is enforced here as well.
	var macroAt = null, viewing = false, refused = false, looks = /^(layout$|selectAll|marks|goTo|next|previous|zoom|freeze|activate|sheet$|selectSheet|gridLines|headings|selectEffect|viewing|masterView|sheetView|mergePreview|formulas)/;
	
	function named(fn, name, view) {
		var f = g[fn]; if (!f) return;
		g[fn] = function () {
			var n = typeof name === "function" ? name.apply(null, arguments) : name;
			if (viewing && !(view && view.apply(null, arguments))) { refused = true; return isCell && /Cell/.test(fn) ? "viewing" : undefined; }
			var h = H(), at = h.Index, p = h.Points && h.Points[at], had = p && p.Items ? p.Items.length : 0;
			try { return f.apply(null, arguments); } finally {
				h = H(); for (var i = Math.max(0, at + (h.Index > at ? 1 : 0)); i <= h.Index; i++) { var q = h.Points[i]; if (q && !q.qoName && (i > at || q.Items.length > had)) q.qoName = n; }
			}
		};
	}
	var never = function () { return false; };
	named("__qoCommand", function (n) { return n; }, function (n) { return looks.test(n); });
	named("__qoText", "typing", never); named("__qoCorrect", "autoCorrect", never); named("__qoPaste", "paste", never); named("__qoPasteCells", "paste", never); named("__qoSetCell", "typing", never); named("__qoAddImage", "picture", never); named("__qoPutNotes", "typing", never);
	named("__qoKey", function (k) { return k === 8 || k === 46 ? "delete" : k === 13 ? "newParagraph" : "typing"; }, function (k) { return k >= 33 && k <= 40 || k === 27; });
	named("__qoMouse", "move", function () { return true; }); named("__qoSheetMouse", "move", function () { return true; }); named("__qoSheetKey", "delete", never);
	g.__qoHistory = function () {
		var h = H(), l = h.Points || [], name = function (p) { return p.qoName || "edit"; }, full = function (p) { return p && p.Items && p.Items.length; }, undo = [], redo = [];
		for (var i = h.Index; i >= 0 && undo.length < 100; i--) if (full(l[i])) undo.push([name(l[i]), i]); for (i = h.Index + 1; i < l.length && redo.length < 100; i++) if (full(l[i])) redo.push([name(l[i]), i]);
		return JSON.stringify({ undo: undo, redo: redo });
	};
	// Goes back until step `at` is undone too, or forward until it is done again.
	C.undoTo = function (at) { for (var n = 0; H().Index >= at && H().Can_Undo() && n < 500; n++) { var i = H().Index; g.__qoCommand("undo"); if (H().Index === i) break; } };
	C.redoTo = function (at) { for (var n = 0; H().Index < at && H().Can_Redo() && n < 500; n++) { var i = H().Index; g.__qoCommand("redo"); if (H().Index === i) break; } };
	C.viewing = function (on) { viewing = !!on; api().asc_setRestriction(on ? Asc.c_oAscRestrictionType.View : Asc.c_oAscRestrictionType.None); };
	g.__qoRefused = function () { var r = refused; refused = false; return r; };

	// --- macros: scripts for the engine's own interface, kept in the file ---
	g.__qoMacros = function () { try { var m = JSON.parse(api().asc_getMacros() || "{}"); return JSON.stringify((m.macrosArray || []).map(function (x) { return { id: x.guid || "", name: x.name || "", code: x.value || "" }; })); } catch (e) { return "[]"; } };
	C.macros = function (list) {
		var old = {}; try { old = JSON.parse(api().asc_getMacros() || "{}"); } catch (e) {} var by = {}; (old.macrosArray || []).forEach(function (m) { by[m.guid] = m; });
		old.macrosArray = list.map(function (x) { var m = by[x.id] || { guid: x.id, autostart: false }; m.name = x.name; m.value = x.code; return m; }); if (old.current === undefined) old.current = 0; api().asc_setMacros(JSON.stringify(old));
	};
	// Runs a script as one undo step. Returns what went wrong, or nothing.
	g.__qoRunMacro = function (code) {
		if (viewing) return "This document is open for viewing only.";
		var a = api(), wrong = "", h = H(), at = macroAt = h.Index, log = console.error; console.error = function (e) { wrong = wrong || String(e && e.message || e); };
		try { a.runBuilderScript(function () { a._beforeEvalCommand(); AscCommon.safePluginEval(code); a._afterEvalCommand(undefined); a.onEndBuilderScript(); }, code); } catch (e) { wrong = wrong || String(e.message || e); } finally { console.error = log; }
		h = H(); for (var i = Math.max(0, at + 1); i <= h.Index; i++) h.Points[i].qoName = "macro"; g.__qoTouch(); return wrong;
	};

	// After a script was cut off: puts the engine's counters back and undoes what it had done.
	g.__qoMacroStopped = function () {
		var h = H(); try { if (isCell) { while (h.Transaction > 0) h.EndTransaction(); } else { var d = doc(), k = 0; while (d.Action && d.Action.Start && k++ < 50) d.FinalizeAction(); if (d.UnlockPanelStyles) d.UnlockPanelStyles(true); } api().executeGroupActionsEnd && api().executeGroupActionsEnd(); } catch (e) {}
		var at = macroAt; if (at !== null) { macroAt = null; for (var n = 0; h.Index > at && h.Can_Undo() && n < 200; n++) { var i = h.Index; g.__qoCommand("undo"); if (h.Index === i) break; } } g.__qoTouch();
	};
	if (isWord) {
		// Digits in the old style (2) or lined up (1), and as wide as they are (1) or all alike (2).
		var figures = {}; AscWord_qoFigure();
	}
	function AscWord_qoFigure() {
		var on = function () {
			AscWord.qoFigure = function (shaper, item, grapheme) {
				var L = shaper.TextPr && shaper.TextPr.Look; if (!L || !L.r48 && !L.r47) return null; var code = item && (item.Value !== undefined ? item.Value : item.GetCodePoint && item.GetCodePoint()); if (!(code >= 48 && code <= 57)) return null;
				var f = [], form = parseInt(L.r48, 16), wide = parseInt(L.r47, 16); if (form === 2) f.push("onum"); else if (form === 1) f.push("lnum"); if (wide === 1) f.push("pnum"); else if (wide === 2) f.push("tnum"); if (!f.length) return null;
				var info = shaper.GetFontInfo(shaper.FontSlot), style = info.Style || 0, slot = (style & 1 ? 2 : 0) | (style & 2 ? 1 : 0), name = shaper.FontId && shaper.FontId.m_pFaceInfo ? shaper.FontId.m_pFaceInfo.family_name : info.Name, key = [name, slot, code, f.join()].join("|"), r = figures[key];
				if (r === undefined) { r = __qo.figure(name, slot, String.fromCharCode(code), f); if (r.length === 2) { AscFonts.InitGrapheme(AscCommon.FontNameMap.GetId(name), style); AscFonts.AddGlyphToGrapheme(r[0], 1, 0, 0, 0); r = [AscFonts.GetGrapheme(null), r[1]]; } else r = null; figures[key] = r; } return r;
			};
		}; var boot = g.__qoOpen; g.__qoOpen = function () { on(); return boot.apply(this, arguments); };
	}
	if (isWord) {
		// All the text of the document, a line for each paragraph and tabs between cells.
		g.__qoWholeText = function () { var walk = function (c) { return c.Content.map(function (e) { if (e.IsTable && e.IsTable()) return e.Content.map(function (r) { return r.Content.map(function (x) { return walk(x.Content).replace(/\n+$/, ""); }).join("\t"); }).join("\n"); if (e.IsBlockLevelSdt && e.IsBlockLevelSdt()) return walk(e.Content); return e.GetText ? e.GetText({ ParaEndToSpace: false }).replace(/[\r\n]+$/, "") : ""; }).join("\n"); }; return walk(doc()); };
		g.__qoMergeRows = function () { return JSON.stringify(records || []); };
		// --- layouts: "print", or the text in one column as wide as the window ("web") or as the page's own text ("draft") ---
		var layout = { mode: "print", width: 0 };
		C.layout = function (v) {
			var d = doc(), s = d.SectPr; layout = { mode: v.mode, width: v.width || 0 };
			if (v.mode === "print") d.SetDocumentPrintMode(); else { var w = v.mode === "draft" ? s.GetContentFrame(0).Right - s.GetContentFrame(0).Left + 20 : Math.max(60, v.width); d.SetDocumentReadMode(w, 1000, 1, 10, 0, 10, 0); }
			d.Document_UpdateSelectionState(); g.__qoTouch();
		};
		g.__qoLayoutMode = function () { return layout.mode; };
		// Printing, saving as PDF and page numbers need real pages.
		g.__qoOnPages = function (on) { if (layout.mode === "print") return; if (on) doc().SetDocumentPrintMode(); else C.layout(layout); };
		// How far down the last long page its text goes, so the rest of it is not shown.
		g.__qoTextEnd = function () { var d = doc(), e = d.Content[d.Content.length - 1], p = e.GetPagesCount ? e.GetPagesCount() - 1 : 0, b = e.GetPageBounds ? e.GetPageBounds(p) : null; return b ? b.Bottom : 0; };
		// --- outline view: every paragraph with its level, 9 for body text ---
		g.__qoOutlineRows = function () {
			return JSON.stringify(doc().Content.map(function (p, i) { var para = p.GetOutlineLvl, l = para ? p.GetOutlineLvl() : undefined, t = para ? p.GetText({ ParaEndToSpace: false }).replace(/[\r\n]+/g, " ").trim() : "[Table]"; return { at: i, id: p.GetId(), level: l === undefined || l === null || l > 8 ? 9 : l, text: t.slice(0, 400), table: !para }; }));
		};
		var one = function (fn) { var d = doc(); d.StartAction(1); try { fn(d); d.Recalculate(); if (d.UpdateInterface) d.UpdateInterface(); } finally { d.FinalizeAction(); } };
		var levelAt = function (i) { var p = doc().Content[i], l = p && p.GetOutlineLvl ? p.GetOutlineLvl() : undefined; return l === undefined || l === null || l > 8 ? 9 : l; };
		// A heading moves with everything under it, past the part before or after it.
		var block = function (i) { var n = 1, l = levelAt(i), all = doc().Content; if (l < 9) while (i + n < all.length && levelAt(i + n) > l) n++; return n; };
		C.outlineMove = function (v) {
			var all = doc().Content, i = -1; all.forEach(function (p, k) { if (p.GetId() === v.id) i = k; }); if (i < 0) return; var n = block(i), l = levelAt(i), to;
			if (v.by < 0) { if (i === 0) return; to = i - 1; if (l < 9) while (to > 0 && levelAt(to) > l) to--; } else { if (i + n >= all.length) return; to = i + block(i + n); }
			for (var k = i; k < i + n; k++) if (all[k].Get_SectionPr && all[k].Get_SectionPr()) return;
			one(function (d) { var part = d.Content.slice(i, i + n); d.Remove_FromContent(i, n, false); part.forEach(function (p, k) { d.Add_ToContent(to + k, p, false); }); });
		};
		C.outlineLevel = function (v) { g.__qoCommand("goToParagraph", v.id); g.__qoCommand("style", v.level > 8 ? "Normal" : "Heading " + (v.level + 1)); };
		C.outlineText = function (v) {
			var p = AscCommon.g_oTableId.Get_ById(v.id); if (!p) return;
			one(function () { var first = null; p.CheckRunContent(function (r) { if (!first && r.GetText && r.GetText()) first = r; else if (r.IsParaEndRun && r.IsParaEndRun()) return; else if (r.ClearContent && r !== first) r.ClearContent(); }); if (first) { first.ClearContent(); first.AddText(v.text); } else { var r = new AscWord.ParaRun(p); r.AddText(v.text); p.Add_ToContent(0, r); } });
		};
		// --- mail merge: `v` is a list of { field: value } ---
		var records = null, shown = -1;
		C.mergeRecords = function (v) { if (shown >= 0) C.mergePreview(-1); records = v && v.rows.length ? v.rows.map(function (r) { var o = {}; v.fields.forEach(function (f, i) { o[f] = r[i]; }); return o; }) : null; api().WordControl.m_oLogicDocument.Start_MailMerge(records, records ? Object.keys(records[0]) : []); if (records) doc().Set_HighlightMailMergeFields(false); };
		C.mergeField = function (n) { if (shown >= 0) C.mergePreview(-1); api().asc_AddMailMergeField(n); };
		C.mergeHighlight = function (on) { api().asc_SetHighlightMailMergeFields(on); };
		C.mergePreview = function (i) { if (!records) return; if (i < 0) { api().asc_EndPreviewMailMergeResult(); shown = -1; } else { shown = Math.min(i, records.length - 1); api().asc_PreviewMailMergeResult(shown); } };
		g.__qoMerge = function () { return JSON.stringify({ count: records ? records.length : 0, shown: shown, fields: records ? Object.keys(records[0]) : [], highlight: !!doc().MailMergeFieldsHighlight }); };
		// The letters, one after another, as a document of their own. Nothing here changes.
		g.__qoMerged = function (from, to) {
			var was = shown; if (was >= 0) C.mergePreview(-1); var d = doc().Get_MailMergedDocument(from, to); if (!d) return null;
			var w = new AscCommonWord.BinaryFileWriter(d, undefined, undefined, undefined, undefined, undefined), m = w.memory; w.Write(true);
			var out = m.data.slice(0, m.GetCurPosition()); if (was >= 0) C.mergePreview(was); return out;
		};
		// --- styles ---
		C.updateStyle = function (name) { var s = api().asc_GetStyleFromFormatting(); s.put_Name(name); var all = doc().GetStyles(), o = all.Style[all.GetStyleIdByName(name)]; if (o) { var b = o.BasedOn && all.Style[o.BasedOn], n = o.Next && all.Style[o.Next]; if (b) s.put_BasedOn(b.Name); if (n) s.put_Next(n.Name); } api().asc_AddNewStyle(s); };
		g.__qoStyleList = function () {
			var S = doc().GetStyles(), out = []; for (var id in S.Style) { var s = S.Style[id]; if (s.Type !== 1 || s.hidden) continue; var b = s.BasedOn && S.Style[s.BasedOn]; out.push({ name: s.Name, based: b ? b.Name : "", custom: !!(api().asc_IsStyleDefault && !api().asc_IsStyleDefault(s.Name)), used: !(s.semiHidden && s.unhideWhenUsed) }); }
			out.sort(function (a, b) { return a.name.localeCompare(b.name); }); return JSON.stringify(out);
		};
		// Moves a heading up or down a level.
		C.headingLevel = function (v) { var p = AscCommon.g_oTableId.Get_ById(v.id); if (!p) return; var l = p.GetOutlineLvl(), n = Math.max(0, Math.min(8, l + v.by)); if (n === l) return; g.__qoCommand("goToParagraph", v.id); g.__qoCommand("style", "Heading " + (n + 1)); };
	}

	if (isCell) {
		// --- page break preview: 0 normal, 1 page breaks ---
		C.sheetView = function (v) { api().asc_SetSheetViewType(v); };
		// The cells on each printed page, in printing order.
		g.__qoPages = function () {
			var p = new Asc.asc_CAdjustPrint(); p.asc_setPrintType(Asc.c_oAscPrintType.ActiveSheets);
			return JSON.stringify(api().wb.calcPagesPrint(p).arrPages.map(function (x) { var r = x.pageRange; return r ? [r.c1, r.r1, r.c2, r.r2] : null; }).filter(Boolean));
		};
		// Moves a page break to another row or column. One the engine made by itself has no earlier place, so it becomes a break of its own.
		C.moveBreak = function (v) { var m = model(), h = H(); h.Create_NewPoint(); h.StartTransaction(); try { var had = v.columns ? m.colBreaks : m.rowBreaks; m.changeRowColBreaks(had && had.getBreak(v.from) ? v.from : null, v.to || null, null, !!v.columns, true); } finally { h.EndTransaction(); } };
		// Excel's 18 patterns by the engine's numbers: [pattern or null, its color, the color behind it].
		C.cellPattern = function (v) {
			var F = new AscCommonExcel.Fill(), P = new AscCommonExcel.PatternFill(), c = function (x) { return x ? AscCommonExcel.CorrectAscColor(g.__qoColor(x)) : null; };
			if (v[0] === null) { api().asc_setCellFill(null); return; } P.patternType = v[0]; P.fgColor = c(v[1] || [0, 0, 0]); P.bgColor = c(v[2]); F.patternFill = P; api().asc_setCellFill(F);
		};
		// --- calculated fields ---
		C.pivotCalculated = function (v) { var a = model().getSelection().activeCell, p = model().getPivotTable(a.col, a.row); if (p) p.asc_addCalculatedField(api(), v.name, v.formula.replace(/^\s*=/, "")); };
		// --- Page Layout view: each printed page's size in millimetres and where the chosen cell is on it ---
		var layoutPages = [], MM = 25.4 / 96;
		g.__qoSheetPages = function () {
			g.__qoPrintCount(); var p = new Asc.asc_CAdjustPrint(), w = sheet(), a = model().getSelection().activeCell; p.asc_setPrintType(Asc.c_oAscPrintType.ActiveSheets); layoutPages = api().wb.calcPagesPrint(p).arrPages;
			return JSON.stringify(layoutPages.map(function (x) {
				var r = x.pageRange, box = null, k = x.scale || 1; if (r && a.col >= r.c1 && a.col <= r.c2 && a.row >= r.r1 && a.row <= r.r2) box = [(x.leftFieldInPx + (w._getColLeft(a.col) - w._getColLeft(r.c1)) * k) * MM, (x.topFieldInPx + (w._getRowTop(a.row) - w._getRowTop(r.r1)) * k) * MM, (w._getColLeft(a.col + 1) - w._getColLeft(a.col)) * k * MM, (w._getRowTop(a.row + 1) - w._getRowTop(a.row)) * k * MM];
				return { w: x.pageWidth, h: x.pageHeight, box: box };
			}));
		};
		g.__qoPageCell = function (i, x, y) {
			var p = layoutPages[i], r = p && p.pageRange; if (!r) return []; var w = sheet(), k = p.scale || 1, X = (x / MM - p.leftFieldInPx) / k + w._getColLeft(r.c1), Y = (y / MM - p.topFieldInPx) / k + w._getRowTop(r.r1), c = r.c1, l = r.r1;
			while (c < r.c2 && w._getColLeft(c + 1) <= X) c++; while (l < r.r2 && w._getRowTop(l + 1) <= Y) l++; return [c, l];
		};
		// Headers and footers in three parts, with Excel's codes such as &P.
		var three = function (d) { var s = d && d.getStr ? d.getStr() : d && d.str || "", o = ["", "", ""], at = 1; s.split(/(&[LCR])/).forEach(function (x) { if (/^&[LCR]$/.test(x)) at = "LCR".indexOf(x.charAt(1)); else o[at] += x; }); return o; }, joined = function (l) { return ["&L", "&C", "&R"].map(function (c, i) { return l[i] ? c + l[i] : ""; }).join("") || null; };
		g.__qoHeaderFooter = function () { var h = model().headerFooter; return JSON.stringify({ header: three(h.getOddHeader()), footer: three(h.getOddFooter()) }); };
		C.headerFooter = function (v) { var H0 = H(), h = model().headerFooter; H0.Create_NewPoint(); H0.StartTransaction(); try { h.setOddHeader(joined(v.header)); h.setOddFooter(joined(v.footer)); } finally { H0.EndTransaction(); } };
		// --- slicers ---
		g.__qoSlicerFields = function () { return api().asc_beforeInsertSlicer() || []; };
		// They go beside the table they filter, not over it, each a little lower than the one before.
		C.slicers = function (names) {
			var m = model(), a = m.getSelection().activeCell, had = m.Drawings.length, pv = m.inPivotTable(m.selectionRange.getLast().clone()), t = m.autoFilters.getTableByActiveCell(), r = pv ? pv.getRange() : t && t.table.Ref; var h = H(); h.Create_NewPoint(); h.StartTransaction();
			try {
				api().asc_insertSlicer(names.slice()); var w = sheet(), px = 25.4 / 96, x = r ? (w._getColLeft(r.c2 + 1) - w._getColLeft(0)) * px + 4 : 4, y = r ? (w._getRowTop(r.r1) - w._getRowTop(0)) * px : 4;
				m.Drawings.slice(had).forEach(function (d, i) { var o = d.graphicObject; o.spPr.xfrm.setOffX(x + i * 8); o.spPr.xfrm.setOffY(y + i * 8); o.checkDrawingBaseCoords(); o.recalculate(); });
			} finally { h.EndTransaction(); }
		};
		// --- pivot grouping: the engine says what the field can be grouped by ---
		var asked = null, listening = false;
		g.__qoPivotGroup = function () {
			if (!api().asc_canGroupPivot()) return "null"; if (!listening) { listening = true; api().asc_registerCallback("asc_onShowPivotGroupDialog", function (a, b, c) { asked = [a, b, c]; }); }
			asked = null; var at = H().Index; api().asc_groupPivot(); if (!asked) return JSON.stringify({ done: H().Index !== at }); var r = asked[0], date = r.getFieldGroupType() === Asc.c_oAscGroupType.Date;
			return JSON.stringify({ done: false, date: date, start: date ? r.asc_getStartDateText() : String(r.asc_getStartNum()), end: date ? r.asc_getEndDateText() : String(r.asc_getEndNum()), by: r.asc_getGroupInterval() || 1, kinds: (asked[1] || []).slice() });
		};
		C.pivotGroup = function (v) {
			if (!asked) return; var r = asked[0]; asked = null; if (r.getFieldGroupType() === Asc.c_oAscGroupType.Date) { r.asc_setGroupInterval(v.days || 1); api().asc_groupPivot(r, v.kinds); return; }
			if (v.start !== undefined) { r.asc_setStartNum(v.start); r.asc_setAutoStart(false); } if (v.end !== undefined) { r.asc_setEndNum(v.end); r.asc_setAutoEnd(false); } r.asc_setGroupInterval(v.by); api().asc_groupPivot(r, null);
		};
		C.pivotUngroup = function () { api().asc_ungroupPivot(); };
		// The first sheet as text, for a mail merge.
		g.__qoRows = function () {
			var m = api().wbModel.getWorksheet(0), rows = Math.min(m.getRowsCount(), 20000), cols = Math.min(m.getColsCount(), 200), out = [];
			for (var r = 0; r < rows; r++) { var l = [], any = false; for (var c = 0; c < cols; c++) { var t = m.getRange3(r, c, r, c).getValueWithFormat(); l.push(t); if (t !== "") any = true; } if (any) out.push(l); }
			return JSON.stringify(out);
		};
	}

	if (isSlide) {
		C.viewMode = function (n) { api().asc_changePresentationViewMode(Asc.c_oAscPresentationViewMode[n]); g.__qoTouch(); };
		g.__qoViewMode = function () { var M = Asc.c_oAscPresentationViewMode, t = api().presentationViewManager.type; for (var k in M) if (M[k] === t) return k; return "normal"; };
		C.handoutCount = function (n) { api().asc_setHandoutPageCount(n); };
		// --- Animation Painter: copies the effects of the selected object to the next one clicked ---
		var copied = null, from = "";
		var chosen = function () { var s = doc().GetCurrentSlide(), l = s && s.graphicObjects.selectedObjects || []; return l.length ? l[0].Get_Id() : ""; };
		C.copyEffects = function () { var id = chosen(); copied = id ? JSON.parse(g.__qoEffects()).effects.filter(function (e) { return e.object === id; }) : null; if (copied && !copied.length) copied = null; from = id; };
		C.stopEffects = function () { copied = null; };
		C.pasteEffects = function () {
			if (!copied) return; var l = copied, d = doc(); copied = null; d.StartAction(0);
			try { l.forEach(function (e, i) { d.AddAnimation(e.cls, e.preset, e.variation, null, i === 0, false); g.__qoCommand("effect", { start: e.start, duration: e.duration, delay: e.delay }); }); } finally { d.FinalizeAction(); }
		};
		g.__qoEffectsCopied = function () { return !!copied; };
		var mouse = g.__qoMouse; g.__qoMouse = function (type) { var r = mouse.apply(null, arguments); if (type === 2 && copied) { var id = chosen(); if (id && id !== from) g.__qoCommand("pasteEffects"); } return r; };
		// Titles and text of every slide, for the outline.
		// The text boxes of a slide's own layout: the title, then the others.
		function boxes(s) { var t = null, l = []; s.cSld.spTree.forEach(function (o) { var F = AscFormat, k = o.isPlaceholder && o.isPlaceholder() ? o.getPlaceholderType() : null; if (!o.isPlaceholder || !o.isPlaceholder() || !o.getDocContent || [F.phType_dt, F.phType_ftr, F.phType_sldNum, F.phType_pic, F.phType_chart, F.phType_tbl, F.phType_media].indexOf(k) >= 0 || o.getObjectType() !== AscDFH.historyitem_type_Shape) return; if (!t && (k === F.phType_title || k === F.phType_ctrTitle)) t = o; else l.push(o); }); return { title: t, rest: l }; }
		var said = function (p) { return p.GetText ? p.GetText({ ParaEndToSpace: false, Numbering: false }).replace(/[\r\n]+/g, " ").replace(/\s+$/, "") : ""; }, level = function (p) { return p.PropLvl || p.Pr && p.Pr.Lvl || 0; };
		g.__qoSlideOutline = function () {
			return JSON.stringify(doc().Slides.map(function (s) {
				var b = boxes(s), c = b.title && b.title.getDocContent(), lines = []; b.rest.forEach(function (o, i) { var d = o.getDocContent(); if (d) d.Content.forEach(function (p, j) { lines.push({ level: level(p), text: said(p), box: i, at: j }); }); else lines.push({ level: 0, text: "", box: i, at: 0 }); });
				return { title: c ? c.Content.map(said).filter(Boolean).join(" ") : "", titled: !!b.title, lines: lines };
			}));
		};
		// Typing in the outline. v: slide, box (-1 for the title), at; text to write, or add, remove or level.
		C.outlineEdit = function (v) {
			var s = doc().Slides[v.slide], b = s && boxes(s), o = b && (v.box < 0 ? b.title : b.rest[v.box]); if (!o) return; var d = doc(); d.StartAction(0);
			try {
				if (!o.getDocContent()) { if (o.createTextBody) o.createTextBody(); else o.checkTextBody && o.checkTextBody(); } var c = o.getDocContent(), p = c && c.Content[v.at || 0]; if (!p) return;
				if (v.level !== undefined) { p.Set_PresentationLevel(Math.max(0, Math.min(8, v.level))); } else if (v.remove) { if (c.Content.length > 1) c.Remove_FromContent ? c.Remove_FromContent(v.at, 1) : c.Internal_Content_Remove(v.at, 1); }
				else if (v.add) { var n = p.Copy(c); n.Clear_Content && 0; for (var k = n.Content.length - 2; k >= 0; k--) n.Remove_FromContent(k, 1); c.Internal_Content_Add(v.at + 1, n); n.Set_PresentationLevel(level(p)); }
				else if (v.box < 0 || said(p) !== v.text) {
					if (v.box < 0) while (c.Content.length > 1) c.Internal_Content_Remove(1, 1); p = c.Content[v.box < 0 ? 0 : v.at]; var first = null; p.Content.forEach(function (r) { if (!first && r.IsRun && r.IsRun() && r.Content.length) first = r; }); var pr = first ? first.Pr.Copy() : null; for (var i = p.Content.length - 2; i >= 0; i--) p.Remove_FromContent(i, 1);
					if (v.text) { var r = new (AscCommonWord.ParaRun || AscWord.ParaRun || AscWord.CRun)(p, false); if (pr) r.Set_Pr(pr); r.AddText(v.text); p.Add_ToContent(0, r); }
				}
				d.Recalculate();
			} finally { d.FinalizeAction(); d.Document_UpdateInterfaceState(); }
		};
	}
	// The paragraph the caret is in, for reading aloud.
	g.__qoReading = function () {
		if (isCell) return "{}"; var d = doc(), p = d.GetCurrentParagraph && d.GetCurrentParagraph(); if (!p) return JSON.stringify({ text: "", at: 0, chosen: "", page: 0 }); var b = g.__qoBefore();
		var t = p.GetText({ ParaEndToSpace: false }).replace(/[\r\n]+$/, ""), c = g.__qoSelectedText() || ""; return JSON.stringify({ text: t, at: Math.min(t.length, (b || "").length), chosen: c.slice(0, 2000), page: d.CurPage || 0 });
	};
	g.__qoAddCommands(C);
})(this);
