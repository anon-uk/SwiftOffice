// SwiftOffice editing layer: turns native input into engine calls, and reports the caret,
// selection, formatting and changed pages back. Nothing here is macOS specific.
(function (g) {
	"use strict";
	var kind = native.GetEditorType(), isCell = kind === "spreadsheet", isSlide = kind === "presentation";
	var state = { caret: null, matrix: null, caretOn: false, size: 4, dirty: {}, all: true, version: 0, fmt: {}, undo: false, redo: false, changed: false, error: null };
	var rects = null, tracks = null, trackPage = 0;
	var api = function () { return g.__qoApi; };
	var doc = function () { return api().WordControl.m_oLogicDocument; };
	var plain = function (m) { return m ? [m.sx, m.shy, m.shx, m.sy, m.tx, m.ty] : null; };
	var identity = function (m) { return !m || (m.sx === 1 && m.sy === 1 && !m.shx && !m.shy && !m.tx && !m.ty); };

	function touch(page) { if (page === undefined || page === null) state.all = true; else state.dirty[page] = 1; state.version++; }

	// Called once per document, after it has been opened and laid out.
	g.__qoStartEditing = function () {
		g.__qoMarks = true; g.__qoHitTests();
		var a = api(), on = function (name, fn) { a.asc_registerCallback(name, fn); }, f = state.fmt;
		on("asc_onDocumentModifiedChanged", function () { state.changed = !!(a.asc_isDocumentModified || a.isDocumentModified).call(a); });
		on("asc_onError", function (id, level) { state.error = [id, level]; });
		on("asc_onCanUndo", function (v) { state.undo = !!v; });
		on("asc_onCanRedo", function (v) { state.redo = !!v; });
		on("asc_onCanUndoChanged", function (v) { state.undo = !!v; });
		on("asc_onCanRedoChanged", function (v) { state.redo = !!v; });
		if (isCell) return startCells();
		var d = a.WordControl.m_oDrawingDocument;
		d.TargetStart = d.TargetShow = function () { state.caretOn = true; };
		d.TargetEnd = function () { state.caretOn = false; };
		d.showTarget = d.DrawTarget = d.CheckTargetDraw = function () {};
		d.SetTargetSize = function (s) { state.size = s; };
		d.UpdateTargetTransform = function (m) { state.matrix = identity(m) ? null : plain(m); this.TextMatrix = identity(m) ? null : m; };
		d.UpdateTarget = function (x, y, page) { state.caret = [isSlide ? doc().CurPage : page, x, y]; this.m_dTargetX = x; this.m_dTargetY = y; this.m_lTargetPage = page; };
		d.UpdateTargetNoAttack = function () {};
		d.AddPageSelection = function (page, x, y, w, h) { if (rects) rects.push([isSlide ? doc().CurPage : page, x, y, w, h].concat(plain(this.TextMatrix) || [])); };
		d.OnUpdateOverlay = d.SelectShow = d.SelectClear = d.OnSelectEnd = d.FirePaint = function () { state.version++; };
		d.SelectEnabled = function (v) { this.m_bIsSelection = v; state.version++; };
		d.DrawAdjustment = function (m, x, y) { if (tracks) tracks.push([8, trackPage, x, y, 0, 0, 0].concat(plain(m) || [1, 0, 0, 1, 0, 0])); };
		d.DrawTrack = function (type, m, x, y, w, h, isLine, canRotate, noMove, handles) { if (tracks) tracks.push([type, trackPage, x, y, w, h, (isLine ? 1 : 0) + (canRotate ? 2 : 0) + (handles === false ? 4 : 0)].concat(plain(m) || [1, 0, 0, 1, 0, 0])); };
		var recalc = d.OnRecalculatePage, end = d.OnEndRecalculate;
		d.OnRecalculatePage = function (i) { touch(i); state.changed = true; return recalc.apply(this, arguments); };
		d.OnEndRecalculate = function () { state.version++; return end.apply(this, arguments); };
		d.OnRepaintPage = d.ChangePageAttack = function (i) { touch(i); };
		d.ClearCachePages = function () { touch(); };
		// Correcting while typing is done natively (see __qoBefore). The engine keeps automatic lists and links.
		["asc_SetAutoCorrectSmartQuotes", "asc_SetAutoCorrectHyphensWithDash", "asc_SetAutoCorrectFirstLetterOfSentences", "asc_SetAutoCorrectDoubleSpaceWithPeriod"].forEach(function (n) { if (a[n]) a[n](false); });
		if (a.asc_updateFlagAutoCorrectMathSymbols) a.asc_updateFlagAutoCorrectMathSymbols(false);
		// Spell checking: words go to the system's checker, which answers at once.
		a.SpellCheckApi = { checkDictionary: function () { return true; }, disconnect: function () {}, restart: function () {}, spellCheck: function (d) {
			if (d.type === "spell") { d.usrCorrect = g.__qo.spell(d.usrWords, d.usrLang); setTimeout(function () { a.SpellCheck_CallBack(d); state.version++; }, 0); } } };
		var spelling = false;
		g.__qoSpellSoon = function () { if (spelling) return; spelling = true; setTimeout(function step() { var l = doc(), before = state.version; l.ContinueSpellCheck(); var more = Object.keys(l.Spelling.CheckPara || {}).length; spelling = false; if (more) g.__qoSpellSoon(); }, 60); };
		g.__qoSpellSoon();
		if (isSlide) {
			// The page views are native, so the engine must not paint its own canvases.
			d.OnRecalculateSlide = function (i) { touch(i); state.changed = true; };
			var w = a.WordControl, off = function () {};
			w.OnScroll = w.CalculateDocumentSize = w.OnPaintMain = w.OnUpdateOverlay = off;
			if (w.SlideDrawer) w.SlideDrawer.CheckSlide = w.SlideDrawer.DrawSlide = off;
			if (w.Thumbnails) ["OnRecalculateSlide", "RecalculateAll", "OnPaint", "CheckSizes", "onCheckUpdate", "OnUpdateOverlay"].forEach(function (n) { if (w.Thumbnails[n]) w.Thumbnails[n] = off; });
		}
	};

	function modifiers(e, mods) {
		e.ShiftKey = !!(mods & 1); e.CtrlKey = !!(mods & 2); e.AltKey = !!(mods & 4); e.MacCmdKey = !!(mods & 8);
		if (e.MacCmdKey) e.CtrlKey = true;
		return e;
	}
	g.__qoKey = function (code, mods) {
		var e = modifiers(AscCommon.global_keyboardEvent, mods);
		e.KeyCode = code; e.CharCode = 0; e.Sender = null;
		e.preventDefault = e.stopPropagation = function () {};
		doc().OnKeyDown(e); e.Up(); state.version++;
	};
	g.__qoText = function (s) {
		doc().EnterText(Array.from(s).map(function (c) { return c.codePointAt(0); })); state.version++;
	};
	// type: 0 down, 1 drag or move, 2 up. Coordinates are page millimetres.
	g.__qoMouse = function (type, page, x, y, clicks, mods) {
		var e = modifiers(AscCommon.global_mouseEvent, mods), d = doc();
		e.Button = 0; e.ClickCount = clicks; e.KoefPixToMM = 25.4 / 96; e.X = x; e.Y = y;
		if (type === 0) {
			e.Type = 0; e.IsPressed = e.IsLocked = true;
			if (isSlide && d.CurPage !== page) g.__qoGoto(page);
			d.OnMouseDown(e, x, y, page);
		} else if (type === 1) { e.Type = 1; d.OnMouseMove(e, x, y, page); }
		else { e.Type = 2; e.IsPressed = e.IsLocked = false; d.OnMouseUp(e, x, y, page); }
		state.version++;
	};
	g.__qoGoto = function (page) {
		if (!isSlide) return;
		var d = doc(), dd = d.DrawingDocument;
		d.CurPage = page; dd.SlideCurrent = page;
		if (d.Set_CurPage) d.Set_CurPage(page);
		state.caret = null; state.version++;
	};

	var commands = {
		undo: function () { api().asc_Undo ? api().asc_Undo() : api().Undo(); if (!isCell) touch(); },
		redo: function () { api().asc_Redo ? api().asc_Redo() : api().Redo(); if (!isCell) touch(); },
		selectAll: function () { isCell ? api().asc_selectAll && api().asc_selectAll() : (doc().SelectAll || doc().Select_All).call(doc()); },
		bold: function (v) { api().put_TextPrBold(v); },
		italic: function (v) { api().put_TextPrItalic(v); },
		underline: function (v) { api().put_TextPrUnderline(v); },
		strike: function (v) { api().put_TextPrStrikeout(v); },
		font: function (v) { api().put_TextPrFontName(v); },
		size: function (v) { api().put_TextPrFontSize(v); },
		align: function (v) { api().put_PrAlign(v); },
		color: function (v) { api().put_TextColor(g.__qoColor(v)); },
		style: function (v) { api().put_Style(v); },
		bullets: function (v) { api().put_ListType(0, v); },
		numbering: function (v) { api().put_ListType(1, v); },
		indent: function () { api().IncreaseIndent(); },
		outdent: function () { api().DecreaseIndent(); },
		pageBreak: function () { api().put_AddPageBreak(); },
		table: function (v) { api().put_Table(v[0], v[1]); },
		addSlide: function () { api().AddSlide(); },
		deleteSlide: function () { api().DeleteSlide(); },
		duplicateSlide: function () { var d = doc(), n = d.Slides.length, i = d.CurPage; api().DublicateSlide(); if (d.Slides.length > n && d.CurPage === i && g.__qoGoto) g.__qoGoto(i + d.Slides.length - n); }
	};
	var cellReady = false;
	g.__qoAddCommands = function (more) { if (isCell && !cellReady) { g.__qoCellCommands(commands); cellReady = true; } for (var n in more) commands[n] = more[n]; };
	g.__qoCommandNames = function () { return Object.keys(commands); };
	g.__qoTouch = function (light) { if (!light) touch(); state.version++; };
	g.__qoCommand = function (name, value) {
		if (isCell && !cellReady) { g.__qoCellCommands(commands); cellReady = true; }
		var f = commands[name];
		if (!f) throw new Error("unknown command " + name);
		f(value); if (isCell) touch(); state.version++;
	};
	g.__qoSelectedText = function () { return isCell ? g.__qoCellsText() : (doc().GetSelectedText(false, { NewLine: true, ParaSeparator: "\n", TableCellSeparator: "\t", TableRowSeparator: "\n" }) || ""); };

	// --- spreadsheets: the native view owns scrolling, hit testing and the in-cell editor ---
	var sheet = function () { return api().wb.getWorksheet(); };
	function startCells() {
		// Formulas saved without a result (many programs do that) are calculated on open, as in Excel.
		var book = api().wbModel, missing = false;
		book.forEach(function (ws) { if (!missing) ws._forEachCell && ws._forEachCell(function (c) { if (c.isFormula() && c.isNullTextString()) missing = true; }); });
		if (missing) book.dependencyFormulas.calcTree(null, true);
		var a = api(), V = AscCommonExcel.WorksheetView.prototype;
		// Views are drawn natively, one tile at a time, so skip the engine's own canvas.
		V.draw = function () { this._recalculate(); state.version++; return this; };
		V.drawSelection = V._drawSelection = V.cleanSelection = V._scrollToRange = function () { state.version++; return this; };
	}
	function format(cell) {
		var f = cell.getFont(), a = cell.getAlign();
		return { bold: !!f.getBold(), italic: !!f.getItalic(), underline: f.getUnderline() !== Asc.EUnderline.underlineNone, strike: !!f.getStrikeout(),
			size: f.getSize(), font: f.getName(), align: a ? a.getAlignHorizontal() : null, wrap: !!(a && a.getWrap()), valign: a ? a.getAlignVertical() : null, format: cell.getNumFormatStr() };
	}
	// Column lefts and row tops in sheet pixels at 100%, for the used part of the sheet.
	g.__qoLayout = function () {
		sheet()._recalculate();
		var w = sheet(), m = w.model, x0 = w._getColLeft(0), y0 = w._getRowTop(0), i, cols = [], rows = new Float32Array(w.rows.length + 1);
		for (i = 0; i <= w.cols.length; i++) cols.push(w._getColLeft(i) - x0);
		for (i = 0; i <= w.rows.length; i++) rows[i] = w._getRowTop(i) - y0;
		var view = m.getSheetView(), pane = view && view.pane, top = view && view.topLeftCell;
		return { cols: cols, rows: new Uint8Array(rows.buffer), colWidth: w._getColumnWidth(w.cols.length + 1), rowHeight: w._getRowHeight(w.rows.length + 1),
			frozenCols: pane && pane.xSplit > 0 ? (top ? top.c1 : 0) + pane.xSplit : 0, frozenRows: pane && pane.ySplit > 0 ? (top ? top.r1 : 0) + pane.ySplit : 0,
			gridLines: !view || view.asc_getShowGridLines() !== false };
	};
	g.__qoTile = function (c1, r1, c2, r2, lines) {
		var w = sheet(), wb = api().wb, px = 25.4 / 96, p = new AscCommonExcel.CPagePrint();
		var width = w._getColLeft(c2 + 1) - w._getColLeft(c1), height = w._getRowTop(r2 + 1) - w._getRowTop(r1);
		p.pageWidth = width * px; p.pageHeight = height * px;
		p.pageClipRectWidth = width; p.pageClipRectHeight = height;
		p.pageRange = new Asc.Range(c1, r1, c2, r2); p.scale = 1; p.pageGridLines = !!lines; p.indexWorksheet = api().wbModel.getActive();
		w._prepareCellTextMetricsCache(p.pageRange);
		var headerFooter = w.drawHeaderFooter; w.drawHeaderFooter = function () {};
		try {
			return g.__qoRecord(function (gr) {
				var out = new AscCommonExcel.CPdfPrinter(wb.fmgrGraphics[3], wb.m_oFont.clone());
				out.DocumentRenderer = gr;
				w.drawForPrint(out, p, 0, [p]);
			});
		} finally { w.drawHeaderFooter = headerFooter; }
	};
	// Drops any selected chart or picture. The engine parks the cell selection while one is selected.
	g.__qoLeaveShapes = function () {
		var w = sheet(), c = w.objectRender.controller;
		if (c.selectedObjects.length || w.isSelectOnShape) { c.resetSelection(); w.setSelectionShape(false); }
		if (w.model.copySelection) w.model.cloneSelection(false);
	};
	g.__qoSelect = function (c1, r1, c2, r2, ac, ar) {
		g.__qoLeaveShapes(); var w = sheet();
		w.setSelection(new Asc.Range(c1, r1, c2, r2)); w.model.selectionRange.setActiveCell(ar, ac); state.version++;
	};
	g.__qoEdge = function (c, r, dc, dr) {
		var m = sheet().model, maxC = dc > 0 ? m.getColsCount() : 0, maxR = dr > 0 ? m.getRowsCount() : 0;
		var full = function (c, r) { return m.getRange3(r, c, r, c).getValueWithFormat() !== ""; };
		var inside = function (c, r) { return c >= 0 && r >= 0 && (dc <= 0 || c < maxC) && (dr <= 0 || r < maxR); };
		var run = full(c, r) && inside(c + dc, r + dr) && full(c + dc, r + dr);
		var x = c + dc, y = r + dr;
		if (run) { while (inside(x + dc, y + dr) && full(x + dc, y + dr)) { x += dc; y += dr; } return [x, y]; }
		while (inside(x, y) && !full(x, y)) { x += dc; y += dr; }
		if (inside(x, y)) return [x, y];
		return dc < 0 ? [0, r] : dr < 0 ? [c, 0] : dc > 0 ? [16383, r] : [c, 1048575];
	};
	g.__qoCellText = function (c, r) { return sheet().model.getRange3(r, c, r, c).getValueForEdit(); };
	function setCell(w, c, r, text) {
		w._saveCellValueAfterEdit(w.model.getRange3(r, c, r, c), [new AscCommonExcel.Fragment({ text: text, format: w.model.getRange3(r, c, r, c).getFont ? w.model.getRange3(r, c, r, c).getFont() : null })], {}, false, true);
	}
	// Cells of a protected sheet that are not unlocked, as in Excel. The engine checks this for its own commands.
	g.__qoLockedCells = function (m, c1, r1, c2, r2) {
		if (!m.getSheetProtection || !m.getSheetProtection()) return false; var a = new Asc.Range(c1, r1, c2, r2);
		return m.isLockedRange(a) !== false && !m.protectedRangesContainsRange(a);
	};
	g.__qoSetCell = function (c, r, text) {
		var w = sheet(); if (g.__qoLockedCells(w.model, c, r, c, r)) return "locked";
		if (text === "") { w.model.getRange3(r, c, r, c).cleanText(); refresh(w, c, r, c, r); }
		else setCell(w, c, r, text);
		state.changed = true; touch();
	};
	function refresh(w, c1, r1, c2, r2) { w._updateRange(new Asc.Range(c1, r1, c2, r2)); }
	g.__qoCellsText = function () {
		var w = sheet(), s = w.model.getSelection().getLast(), out = [];
		var r2 = Math.min(s.r2, w.model.getRowsCount()), c2 = Math.min(s.c2, w.model.getColsCount());
		for (var r = s.r1; r <= r2; r++) {
			var row = [];
			for (var c = s.c1; c <= c2; c++) row.push(w.model.getRange3(r, c, r, c).getValueWithFormat());
			out.push(row.join("\t"));
		}
		return out.join("\n");
	};
	g.__qoPasteCells = function (text) {
		var w = sheet(), a = w.model.getSelection().getLast(), rows = text.replace(/\r\n?/g, "\n").replace(/\n$/, "").split("\n"), wide = 0, H = AscCommon.History;
		rows.forEach(function (l) { wide = Math.max(wide, l.split("\t").length); }); if (g.__qoLockedCells(w.model, a.c1, a.r1, a.c1 + wide - 1, a.r1 + rows.length - 1)) return "locked"; wide = 0;
		H.Create_NewPoint(); H.StartTransaction();
		try {
			rows.forEach(function (line, r) { var cells = line.split("\t"); wide = Math.max(wide, cells.length); cells.forEach(function (t, c) { w.model.getRange3(a.r1 + r, a.c1 + c, a.r1 + r, a.c1 + c).setValue(t); }); });
		} finally { H.EndTransaction(); }
		refresh(w, a.c1, a.r1, a.c1 + wide - 1, a.r1 + rows.length - 1);
		g.__qoSelect(a.c1, a.r1, a.c1 + wide - 1, a.r1 + rows.length - 1, a.c1, a.r1);
		state.changed = true; touch();
	};
	if (isCell) g.__qoCellCommands = function (c) {
		var A = api;
		c.bold = function (v) { A().asc_setCellBold(v); }; c.italic = function (v) { A().asc_setCellItalic(v); };
		c.underline = function (v) { A().asc_setCellUnderline(v ? Asc.EUnderline.underlineSingle : Asc.EUnderline.underlineNone); };
		c.strike = function (v) { A().asc_setCellStrikeout(v); };
		c.font = function (v) { A().asc_setCellFontName(v); }; c.size = function (v) { A().asc_setCellFontSize(v); };
		c.align = function (v) { A().asc_setCellAlign(v); }; c.wrap = function (v) { A().asc_setCellTextWrap(v); };
		c.color = function (v) { A().asc_setCellTextColor(g.__qoColor(v)); };
		c.fill = function (v) { A().asc_setCellBackgroundColor(v ? g.__qoColor(v) : null); };
		c.format = function (v) { A().asc_setCellFormat(v); };
		c.merge = function () { A().asc_mergeCells(Asc.c_oAscMergeOptions.MergeCenter); };
		c.unmerge = function () { A().asc_mergeCells(Asc.c_oAscMergeOptions.Disabled); };
		c.clear = function () { A().asc_emptyCells(Asc.c_oAscCleanOptions.Text); };
		c.sheet = function (v) { A().asc_showWorksheet(v); };
		c.addSheet = function (v) { A().asc_addWorksheet(v); };
		c.renameSheet = function (v) { A().asc_renameWorksheet(v); };
		c.deleteSheet = function () { A().asc_deleteWorksheet(); };
		c.insertRows = function () { A().asc_insertCells(Asc.c_oAscInsertOptions.InsertRows); };
		c.insertColumns = function () { A().asc_insertCells(Asc.c_oAscInsertOptions.InsertColumns); };
		c.deleteRows = function () { A().asc_deleteCells(Asc.c_oAscDeleteOptions.DeleteRows); };
		c.deleteColumns = function () { A().asc_deleteCells(Asc.c_oAscDeleteOptions.DeleteColumns); };
		c.columnWidth = function (v) { A().asc_setColumnWidth(v); };
		c.rowHeight = function (v) { A().asc_setRowHeight(v); };
		c.autoFit = function () { A().asc_autoFitColumnWidth(); };
		c.freeze = function () { A().asc_freezePane(); };
		c.sum = function (v) { A().asc_insertInCell(v || "SUM", Asc.c_oAscPopUpSelectorType.Func, true); };
		c.sort = function (v) { A().asc_sortColFilter(v ? Asc.c_oAscSortOptions.Ascending : Asc.c_oAscSortOptions.Descending, "", undefined, undefined, true); };
	};
	// Formatted copy and paste use the engine's own clipboard format.
	g.__qoCopy = function () {
		var F = AscCommon.c_oAscClipboardDataFormat, out = { text: "", html: "", internal: "" };
		api().asc_CheckCopy({ pushData: function (f, d) { if (f === F.Text) out.text = d || ""; else if (f === F.Html) out.html = d || ""; else if (f === F.Internal) out.internal = d && d.sBase64 || (typeof d === "string" ? d : ""); } }, F.Text | F.Html | F.Internal);
		return out;
	};
	g.__qoPaste = function (internal, text) {
		var F = AscCommon.c_oAscClipboardDataFormat;
		if (internal) api().asc_PasteData(F.Internal, internal); else api().asc_PasteData(F.Text, text);
		state.changed = true; touch();
	};

	// Sum, average and count of the selection. Very large selections are skipped to stay responsive.
	function summarize(m, r, out) {
		var r2 = Math.min(r.r2, m.getRowsCount() - 1), c2 = Math.min(r.c2, m.getColsCount() - 1), sum = 0, nums = 0, count = 0;
		if (r.r1 === r2 && r.c1 === c2 || r2 < r.r1 || c2 < r.c1 || (r2 - r.r1 + 1) * (c2 - r.c1 + 1) > 50000) return;
		m.getRange3(r.r1, r.c1, r2, c2)._foreachNoEmpty(function (cell) {
			if (cell.isNullTextString && cell.isNullTextString()) return;
			count++;
			var n = cell.getNumberValue(); if (n !== null && cell.getType() === AscCommon.CellValueType.Number) { sum += n; nums++; }
		});
		if (count < 2) return;
		var show = function (v) { return String(parseFloat(v.toPrecision(12))); };
		out.count = String(count); if (nums) { out.sum = show(sum); out.average = show(sum / nums); }
	}
	function textFormat(d) {
		var f = {}, t = d.GetCalculatedTextPr(), p = d.GetCalculatedParaPr();
		if (t) {
			f.bold = !!t.Bold; f.italic = !!t.Italic; f.underline = !!t.Underline; f.strike = !!t.Strikeout; f.superscript = t.VertAlign === 1; f.subscript = t.VertAlign === 2; f.size = t.FontSize; if (t.Lang && t.Lang.Val) f.lang = t.Lang.Val;
			var n = t.RFonts && t.RFonts.Ascii || t.FontFamily; f.font = n ? n.Name : "";
		}
		if (p) {
			f.align = p.Jc; if (p.Ind) { f.left = Math.round(p.Ind.Left / 25.4 * 100) / 100; f.right = Math.round(p.Ind.Right / 25.4 * 100) / 100; } if (p.Spacing) { f.before = Math.round(p.Spacing.Before * 7200 / 254) / 10; f.after = Math.round(p.Spacing.After * 7200 / 254) / 10; } if (p.Spacing) f.lineSpacing = p.Spacing.LineRule === 1 ? p.Spacing.Line : null;
			if (!isSlide) { var s = d.GetStyles(), id = p.PStyle || s.GetDefaultParagraph(), st = s.Get(id); f.style = st ? st.Name : ""; }
		}
		return f;
	}
	// Paragraph styles to offer: the ones Word marks as quick styles, plus any in use.
	g.__qoStyles = function () {
		if (isCell || isSlide) return [];
		var styles = doc().GetStyles(), all = styles.Style, base = styles.GetDefaultParagraph(), out = all[base] ? [[-1, all[base].Name]] : [];
		for (var id in all) { var s = all[id]; if (id !== base && s.Type === 1 && s.qFormat && !s.hidden && !(s.semiHidden && s.unhideWhenUsed)) out.push([s.uiPriority || 0, s.Name]); }
		out.sort(function (a, b) { return a[0] - b[0]; });
		return out.map(function (x) { return x[1]; });
	};
	g.__qoFind = function (text, forward, matchCase) {
		var s;
		if (isCell) {
			s = new Asc.asc_CFindOptions(); s.asc_setFindWhat(text); s.asc_setScanForward(forward); s.asc_setIsMatchCase(matchCase);
			s.asc_setIsWholeCell(false); s.asc_setScanOnOnlySheet(Asc.c_oAscSearchBy.Sheet); s.asc_setScanByRows(true); s.asc_setLookIn(Asc.c_oAscFindLookIn.Formulas);
			return api().asc_findText(s) ? 1 : 0;
		}
		s = new AscCommon.CSearchSettings(); s.put_Text(text); s.put_MatchCase(matchCase);
		state.version++;
		return api().asc_findText(s, forward) || 0;
	};
	g.__qoReplaceAll = function (text, other, matchCase) {
		var s = new AscCommon.CSearchSettings(); s.put_Text(text); s.put_MatchCase(matchCase);
		api().asc_findText(s, true); api().asc_replaceText(s, other, true); touch();
	};
	g.__qoEndFind = function () { if (!isCell) api().asc_endFindText(); state.version++; };
	// `url` names a file the app has already put in the document's media folder.
	g.__qoAddImage = function (url, width, height) {
		var a = api(), I = new AscFonts.CImage(url);
		I.Image = { width: width, height: height, src: url }; I.Status = AscFonts.ImageLoadStatus.Complete;
		a.ImageLoader.map_image_index[url] = I;
		if (isCell) sheet().objectRender.addImageDrawingObject([url], null); else a.AddImageUrlAction(url);
		touch();
	};
	var printPages = null, printSetup = null;
	g.__qoPrintCount = function () {
		if (!isCell) return api().asc_nativePrintPagesCount();
		printSetup = new Asc.asc_CAdjustPrint(); printSetup.asc_setPrintType(Asc.c_oAscPrintType.ActiveSheets);
		api().wbModel.dependencyFormulas.calcTree(null, true);
		printPages = api().wb.calcPagesPrint(printSetup).arrPages;
		return printPages.length;
	};
	g.__qoPrintPage = function (i) {
		if (!isCell) { g.__qoMarks = false; try { return g.__qoPage(i); } finally { g.__qoMarks = true; } }
		return g.__qoRecord(function (gr) { api().wb.printSheets({ arrPages: [printPages[i]] }, gr, printSetup); });
	};

	var sentPages = "", spelledAt = "";
	// `first` and `last` limit the selection report to the pages on screen.
	g.__qoState = function (first, last) {
		var out = { version: state.version, undo: !!AscCommon.History.Can_Undo(), redo: !!AscCommon.History.Can_Redo(), changed: state.changed, fmt: state.fmt, error: state.error, all: state.all, dirty: Object.keys(state.dirty).map(Number) };
		state.all = false; state.dirty = {}; state.error = null;
		// Changes whenever the document's content does; undoing back gives the earlier value again.
		var H = AscCommon.History, point = H.Points && H.Points[H.Index];
		out.edits = H.Index + ":" + (point && point.Items ? point.Items.length : 0);
		if (isCell) {
			var A = api(), m = sheet().model, sel = m.getSelection(), sheets = [];
			for (var k = 0; k < A.asc_getWorksheetsCount(); k++) sheets.push({ name: A.asc_getWorksheetName(k), hidden: !!A.asc_isWorksheetHidden(k), locked: !!A.asc_isProtectedSheet(k) });
			out.sheets = sheets; out.sheet = A.asc_getActiveWorksheetIndex();
			out.active = [sel.activeCell.col, sel.activeCell.row];
			out.ranges = sel.ranges.map(function (r) { return [r.c1, r.r1, r.c2, r.r2]; });
			out.edit = g.__qoCellText(sel.activeCell.col, sel.activeCell.row);
			out.fmt = format(m.getRange3(sel.activeCell.row, sel.activeCell.col, sel.activeCell.row, sel.activeCell.col));
			out.changed = state.changed || !!A.asc_isDocumentModified();
			out.undo = A.asc_getCanUndo ? A.asc_getCanUndo() : AscCommon.History.Can_Undo(); out.redo = A.asc_getCanRedo ? A.asc_getCanRedo() : AscCommon.History.Can_Redo();
			summarize(m, sel.getLast(), out); out.context = g.__qoContext(); out.tracks = g.__qoTracks();
			return JSON.stringify(out);
		}
		var d = doc(), dd = d.DrawingDocument; rects = []; tracks = [];
		if (isSlide) {
			var slide = d.GetCurrentSlide();
			trackPage = d.CurPage;
			if (slide) { dd.UpdateTargetTransform(null); slide.drawSelect(1); slide.drawSelect(2); }
		} else {
			var caretMatrix = state.matrix;
			for (var i = Math.max(0, first || 0), n = Math.min(dd.m_lPagesCount - 1, last === undefined ? 1e9 : last); i <= n; i++) { trackPage = i; d.DrawSelectionOnPage(i); }
			state.matrix = caretMatrix;
		}
		// Outlines of shapes while they are being dragged.
		var control = isSlide ? (d.GetCurrentSlide() || {}).graphicObjects : d.DrawingObjects;
		(control && control.arrTrackObjects || []).forEach(function (t) {
			var b = t.getBounds && t.getBounds();
			if (b) tracks.push([9, t.pageIndex >= 0 ? t.pageIndex : d.CurPage, b.min_x, b.min_y, b.max_x - b.min_x, b.max_y - b.min_y, 0, 1, 0, 0, 1, 0, 0]);
		});
		out.rects = rects.filter(function (r) { return r[3] > 0; }); out.tracks = tracks; rects = tracks = null;
		if (state.caretOn && state.caret && !out.rects.length) out.caret = { page: state.caret[0], x: state.caret[1], y: state.caret[2], h: state.size, m: state.matrix };
		if (out.edits !== spelledAt) { spelledAt = out.edits; g.__qoSpellSoon(); }
		out.page = d.CurPage; out.context = g.__qoContext();
		out.fmt = textFormat(d); out.pageCount = isSlide ? d.GetSlidesCount() : dd.m_lPagesCount;
		out.selecting = d.IsSelectionUse ? !!d.IsSelectionUse() : false;
		var size = isSlide && api().presentationViewManager.getSizesMM(); var pages = isSlide ? Array(d.GetSlidesCount()).fill([size.width, size.height])
			: dd.m_arrPages.slice(0, dd.m_lPagesCount).map(function (p) { return [p.width_mm, p.height_mm]; });
		var key = pages.join(";") + (isSlide || g.__qoLayoutMode() === "print" ? "" : g.__qoTextEnd()); if (key !== sentPages) { sentPages = key; out.pages = pages; if (!isSlide && g.__qoLayoutMode() !== "print") { var end = g.__qoTextEnd(), l = pages[pages.length - 1]; if (l && end > 0) l[1] = Math.min(l[1], end + 25); } }
		return JSON.stringify(out);
	};
})(this);
