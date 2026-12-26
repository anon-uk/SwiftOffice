// SwiftOffice: page setup, borders, styles, sorting, validation, goal seek, pivot tables, sections, masters, ink and SmartArt.
// Loaded after commands.js. Nothing here is macOS specific.
(function (g) {
	"use strict";
	var kind = native.GetEditorType(), isCell = kind === "spreadsheet", isSlide = kind === "presentation", isWord = !isCell && !isSlide;
	var api = function () { return g.__qoApi; }, doc = function () { return api().WordControl.m_oLogicDocument; };
	var sheet = function () { return api().wb.getWorksheet(); }, model = function () { return sheet().model; };
	var rgb = function (v) { return g.__qoColor(v); };
	var PT = 25.4 / 72, IN = 25.4, r2 = function (v) { return Math.round(v * 100) / 100; }, C = {};
	function one(fn) { // one undo step in a document or presentation
		var d = doc(); d.StartAction(1); try { fn(d); d.Recalculate(); if (d.UpdateInterface) d.UpdateInterface(); } finally { d.FinalizeAction(); }
	}
	function step(fn) { var H = AscCommon.History; H.Create_NewPoint(); H.StartTransaction(); try { return fn(); } finally { H.EndTransaction(); } }

	// --- drawing by hand and SmartArt, in every kind of document ---
	// `v` = { color, width in points, clear in percent }, "erase", or null to put the pen away.
	C.ink = function (v) {
		if (!v) { api().asc_StopInkDrawer(); return; } if (v === "erase") { api().asc_StartInkEraser(); return; }
		var s = new Asc.asc_CStroke(); s.asc_putType(Asc.c_oAscStrokeType.STROKE_COLOR); s.asc_putColor(rgb(v.color)); s.asc_putWidth(v.width * PT); s.asc_putTransparent(Math.round(255 * (1 - (v.clear || 0) / 100))); api().asc_StartDrawInk(s);
	};
	g.__qoInk = function () { var i = api().inkDrawer; return !i || !i.isOn() ? "" : i.isErase() ? "erase" : "draw"; };
	// The layouts are files beside the engine, read only when one is first used.
	C.smartArt = function (key) {
		var B = AscCommon.g_oBinarySmartArts, type = Asc.c_oAscSmartArtTypes[key], name = key.replace(/([a-z])([A-Z])/g, "$1_$2"); if (type === undefined) return;
		if (!B.drawingBin.bin) B.initDrawingFromBin(__qo.sdkFile("common/SmartArts/SmartArtDrawing/SmartArtDrawings.bin"));
		if (!B.dataBin[type]) B.initDataFromBin(type, __qo.sdkFile("common/SmartArts/SmartArtData/" + name + ".bin"));
		// Everything is loaded already, so the engine need not wait for it.
		var now = { then: function (f) { var r = f(); return r && r.then ? r : now; } }; B.checkLoadDrawing = B.checkLoadData = function () { return now; };
		api().asc_createSmartArt(type);
	};

	if (isWord) {
		var sect = function () { return doc().GetCurrentSectPr ? doc().GetCurrentSectPr() : doc().SectPr; };
		g.__qoPageProps = function () {
			var p = api().asc_GetSectionProps(), s = sect(), b = function (x) { return x && x.Value !== 0 ? { style: x.Type || 0, size: r2(x.Size / PT), space: r2(x.Space / PT), color: [x.Color.r, x.Color.g, x.Color.b] } : null; };
			return JSON.stringify({ w: r2(p.W / IN), h: r2(p.H / IN), top: r2(p.Top / IN), bottom: r2(p.Bottom / IN), left: r2(p.Left / IN), right: r2(p.Right / IN), header: r2(p.Header / IN), footer: r2(p.Footer / IN), gutter: r2((p.Gutter || 0) / IN), mirror: !!p.MirrorMargins,
				start: s.Get_Type(), first: !!s.Get_TitlePage(), oddEven: !!doc().qoOddEven, columns: s.GetColumnCount(), between: r2(s.GetColumnSpace(0) / IN), line: !!s.GetColumnSep(), widths: [s.GetColumnWidth(0), s.GetColumnCount() > 1 ? s.GetColumnWidth(1) : 0].map(function (x) { return r2(x / IN); }),
				border: { Top: b(s.Get_Borders_Top()), Bottom: b(s.Get_Borders_Bottom()), Left: b(s.Get_Borders_Left()), Right: b(s.Get_Borders_Right()) } });
		};
		C.pageProps = function (v) {
			one(function (d) {
				var p = new Asc.CDocumentSectionProps(), s = sect(), put = function (k, n) { if (v[k] !== undefined) p[n](v[k] * IN); };
				put("w", "put_W"); put("h", "put_H"); put("top", "put_TopMargin"); put("bottom", "put_BottomMargin"); put("left", "put_LeftMargin"); put("right", "put_RightMargin"); put("header", "put_HeaderDistance"); put("footer", "put_FooterDistance"); put("gutter", "put_Gutter");
				if (v.mirror !== undefined) p.put_MirrorMargins(v.mirror); if (v.w !== undefined) p.put_Orientation(v.w > v.h ? 1 : 0);
				var all = v.all ? d.SectionsInfo.Elements.map(function (e) { return e.SectPr; }) : [s];
				all.forEach(function (x) {
					if (v.w !== undefined) x.SetPageSize(v.w * IN, v.h * IN); x.SetPageMargins(v.left === undefined ? undefined : v.left * IN, v.top === undefined ? undefined : v.top * IN, v.right === undefined ? undefined : v.right * IN, v.bottom === undefined ? undefined : v.bottom * IN);
					if (v.start !== undefined) x.Set_Type(v.start); if (v.first !== undefined) x.Set_TitlePage(v.first);
				});
				d.Set_SectionProps(p); if (v.oddEven !== undefined) d.Set_DocumentEvenAndOddHeaders(v.oddEven);
			});
		};
		C.columnProps = function (v) {
			var p = new Asc.CDocumentColumnsProps(); p.put_Num(v.count); p.put_Space(v.between * IN); p.put_Sep(!!v.line); p.put_EqualWidth(!v.widths);
			if (v.widths) for (var i = 0; i < v.count; i++) p.put_ColByValue(i, v.widths[i] * IN, i < v.count - 1 ? v.between * IN : 0); api().asc_SetColumnsProps(p);
		};
		// Border styles by the engine's numbers. `v` = { sides: { Top: { style, size, space, color } or null } }.
		var line = function (b) { var x = new AscWord.CBorder(); if (!b) { x.Value = 0; return x; } x.Value = 1; x.Type = b.style || 1; x.Size = b.size * PT; x.Space = (b.space === undefined ? 24 : b.space) * PT; x.Color = new AscWord.CDocumentColor(b.color[0], b.color[1], b.color[2]); return x; };
		C.pageBorders = function (v) {
			one(function (d) {
				(v.all === false ? [sect()] : d.SectionsInfo.Elements.map(function (e) { return e.SectPr; })).forEach(function (s) {
					s.SetBordersOffsetFrom(v.fromText ? 0 : 1);
					["Top", "Bottom", "Left", "Right"].forEach(function (n) { if (v.sides[n] !== undefined) s["Set_Borders_" + n](line(v.sides[n])); });
				});
			});
		};
		g.__qoParaBorders = function () { var p = doc().GetCalculatedParaPr(), o = {}, B = p && p.Brd || {}; ["Top", "Bottom", "Left", "Right"].forEach(function (n) { var x = B[n]; if (x && x.Value !== 0) o[n] = { style: x.Type || 1, size: r2(x.Size / PT), space: r2(x.Space / PT), color: x.Color ? [x.Color.r, x.Color.g, x.Color.b] : [0, 0, 0] }; }); return JSON.stringify(o); };
		C.paraBorders = function (v) {
			one(function (d) { var o = {}; for (var n in v.sides) { var b = v.sides[n]; o[n] = line(b ? { style: b.style, size: b.size, space: b.space === undefined ? 1 : b.space, color: b.color } : null); } d.SetParagraphBorders(o); });
		};
		// Makes a style from the paragraph at the caret, or changes the one with that name.
		C.newStyle = function (v) { var s = api().asc_GetStyleFromFormatting(); s.put_Name(v.name); if (v.basedOn) s.put_BasedOn(v.basedOn); s.put_Next(v.next || v.name); api().asc_AddNewStyle(s); };
		C.removeStyle = function (name) { api().asc_RemoveStyle(name); };
		C.restartList = function (v) { api().asc_RestartNumbering(v || 1); }; C.continueList = function () { api().asc_ContinueNumbering(); };
		// What the ruler shows for the caret's paragraph, in inches from the left edge of the page.
		g.__qoRuler = function () {
			var p = api().asc_GetSectionProps(), q = doc().GetCalculatedParaPr() || {}, i = q.Ind || {}, t = [];
			(q.Tabs && q.Tabs.Tabs || []).forEach(function (x) { t.push([x.Pos / IN, x.Value, x.Leader === undefined ? 4 : x.Leader]); });
			return JSON.stringify({ width: p.W / IN, left: p.Left / IN, right: p.Right / IN, indentLeft: (i.Left || 0) / IN, first: (i.FirstLine || 0) / IN, indentRight: (i.Right || 0) / IN, tabs: t });
		};
	}
	if (!isCell) C.goToPage = function (n) { if (isSlide) g.__qoGoto(n - 1); else { doc().GoToPage(n - 1); g.__qoTouch(true); } };

	if (isSlide) {
		// --- sections: patch 0006 keeps each slide's section, so editing them is changing that note ---
		var slides = function () { return doc().Slides; };
		g.__qoSections = function () {
			var out = []; slides().forEach(function (s, i) { var q = s.qoSection, last = out[out.length - 1]; if (q && (!last || last.q !== q)) out.push({ q: q, name: q.name || "", at: i, count: 1 }); else if (last) last.count++; });
			return JSON.stringify(out.map(function (x) { return { name: x.name, at: x.at, count: x.count }; }));
		};
		C.addSection = function (v) {
			var l = slides(), at = v.at, old = l[at].qoSection, id = "{" + "xxxxxxxx-xxxx-4xxx-8xxx-xxxxxxxxxxxx".replace(/x/g, function () { return Math.floor(Math.random() * 16).toString(16); }).toUpperCase() + "}", q = { name: v.name, id: id };
			if (at > 0 && !l[0].qoSection) { var first = { name: "Default Section", id: id.replace(/^..../, "{0A1") }; for (var k = 0; k < at; k++) l[k].qoSection = first; }
			for (var i = at; i < l.length && l[i].qoSection === old; i++) l[i].qoSection = q; mark();
		};
		C.renameSection = function (v) { var q = slides()[v.at].qoSection; if (q) q.name = v.name; mark(); };
		C.removeSection = function (at) { var l = slides(), q = l[at].qoSection, before = at > 0 ? l[at - 1].qoSection : undefined; l.forEach(function (s) { if (s.qoSection === q) s.qoSection = before; }); mark(); };
		C.removeSections = function () { slides().forEach(function (s) { s.qoSection = undefined; }); mark(); };
		var marks = 0, mark = function () {
			// The file is written from this list, in slide order.
			var P = doc().pres, l = []; slides().forEach(function (s) { if (s.qoSection && l.indexOf(s.qoSection) < 0) l.push(s.qoSection); }); if (P) P.sections = l; marks++; g.__qoTouch(true);
		}; g.__qoSectionMarks = function () { return marks; };
		// --- Slide Master view: the engine swaps its list of slides for masters and layouts ---
		C.masterView = function (on) { api().asc_changePresentationViewMode(on ? Asc.c_oAscPresentationViewMode.masterSlide : Asc.c_oAscPresentationViewMode.normal); g.__qoTouch(); };
		C.addMaster = function () { api().asc_AddMasterSlide(); }; C.addLayout = function () { api().asc_AddSlideLayout(); };
		g.__qoMaster = function () { if (!api().asc_IsMasterSlideMode()) return "null"; return JSON.stringify(doc().GetAllSlides().map(function (s) { var m = s instanceof AscCommonSlide.MasterSlide; return { name: (s.cSld && s.cSld.name) || (m ? "Slide Master" : "Layout"), master: m }; })); };
	}

	if (isCell) {
		// --- sorting by several columns ---
		g.__qoSortProps = function () { var p = api().asc_getSortProps(true); if (!p) return "null"; var l = p.sortList || []; return JSON.stringify({ headers: p.asc_getHasHeaders() !== false, columns: l.map(function (x) { return typeof x === "string" ? x : String(x && x.name || x); }), fixed: !!p.asc_getLockChangeHeaders() }); };
		C.sortBy = function (v) {
			var p = api().asc_getSortProps(true); if (!p) return; p.asc_setHasHeaders(v.headers); p.asc_setCaseSensitive(!!v.caseSensitive); p.asc_setColumnSort(true);
			p.asc_setLevels(v.levels.map(function (x) { var l = new Asc.CSortPropertiesLevel(); l.asc_setIndex(x.column); l.asc_setSortBy(Asc.c_oAscSortOptions.ByValue); l.asc_setDescending(x.descending ? Asc.c_oAscSortOptions.Descending : Asc.c_oAscSortOptions.Ascending); return l; })); api().asc_setSortProps(p);
		};
		// --- paste special: only what was asked for ---
		C.pasteSpecial = function (v) {
			var p = new Asc.SpecialPasteProps(), h = AscCommon.g_specialPasteHelper; h.Api = api();
			p.asc_setProps(v.what); if (v.operation) p.asc_setOperation(v.operation); if (v.skipBlanks) p.asc_setSkipBlanks(true); if (v.transpose) p.asc_setTranspose(true);
			h.specialPasteStart = true; h.specialPasteProps = p; try { g.__qoPaste(v.data, ""); } finally { h.specialPasteStart = false; h.specialPasteProps = null; }
		};
		// --- data validation ---
		g.__qoValidation = function () {
			var d = api().asc_getDataValidationProps(); if (!d || typeof d === "number") d = api().asc_getDataValidationProps(false); if (!d || typeof d === "number") return JSON.stringify({ type: 0 });
			var f = function (x) { return x ? x.asc_getValue() : ""; };
			return JSON.stringify({ type: d.asc_getType() || 0, op: d.asc_getOperator() || 0, a: (f(d.asc_getFormula1()) || "").replace(/^="?(.*?)"?$/, d.asc_getType() === Asc.EDataValidationType.List && /^="/.test(f(d.asc_getFormula1())) ? "$1" : "$&"), b: f(d.asc_getFormula2()) || "", blank: d.asc_getAllowBlank() !== false, dropDown: !d.asc_getShowDropDown(), inputTitle: d.asc_getPromptTitle() || "", input: d.asc_getPrompt() || "", errorTitle: d.asc_getErrorTitle() || "", error: d.asc_getError() || "", style: d.asc_getErrorStyle() || 0 });
		};
		C.validation = function (v) {
			var d = new AscCommonExcel.CDataValidation(), F = AscCommonExcel.CDataFormula || Asc.CDataFormula, T = Asc.EDataValidationType, f = function (x) { x = String(x).trim(); return new F(x.charAt(0) === "=" && v.type !== T.List ? x.slice(1) : x); };
			d.type = v.type; d.operator = v.op || 0; d.allowBlank = v.blank !== false; d.showDropDown = v.dropDown === false; d.showErrorMessage = true; d.errorStyle = v.style || 0;
			if (v.a !== undefined && v.a !== "") d.formula1 = f(v.a); if (v.b !== undefined && v.b !== "") d.formula2 = f(v.b);
			if (v.input || v.inputTitle) { d.showInputMessage = true; d.prompt = v.input || null; d.promptTitle = v.inputTitle || null; } if (v.error) d.error = v.error; if (v.errorTitle) d.errorTitle = v.errorTitle; api().asc_setDataValidation(d);
		};
		// --- goal seek: the engine tries values from a timer; here it runs through them at once ---
		g.__qoGoalSeek = function (cell, goal, changing) {
			var run = null, old = g.setInterval, stop = g.clearInterval, over = false, best = null, a = api(), send = a.sendEvent;
			g.setInterval = function (f) { run = f; return 1; }; g.clearInterval = function () { over = true; };
			a.sendEvent = function (n, x, y) { if (n === "asc_onGoalSeekStop") over = true; if (n === "asc_onGoalSeekUpdate") best = [x, y]; return send.apply(a, arguments); };
			try { a.asc_StartGoalSeek(cell, String(goal), changing); for (var i = 0; i < 5000 && run && !over; i++) run(); } finally { g.setInterval = old; g.clearInterval = stop; a.sendEvent = send; }
			if (!run) return JSON.stringify({ error: "The set cell must hold a formula, and the changing cell a number." });
			var p = changing.replace(/\$/g, "").match(/^([A-Za-z]+)(\d+)$/), v = model().getRange2(changing).getValue(), y = model().getRange2(cell).getNumberValue();
			return JSON.stringify({ found: y !== null && Math.abs(y - Number(goal)) <= Math.max(0.001, Math.abs(goal) * 1e-4), value: v, result: y });
		};
		g.__qoGoalSeekEnd = function (keep) { api().asc_CloseGoalClose(keep); g.__qoTouch(); };
		// --- names ---
		g.__qoNames = function () { return JSON.stringify((api().asc_getDefinedNames(Asc.c_oAscGetDefinedNamesList.All) || []).map(function (n) { return [n.asc_getName(), n.asc_getRef(), n.asc_getScope() === null || n.asc_getScope() === undefined ? "" : String(n.asc_getScope()), n.asc_getType ? n.asc_getType() : 0]; })); };
		C.removeName = function (name) { (api().asc_getDefinedNames(Asc.c_oAscGetDefinedNamesList.All) || []).forEach(function (n) { if (n.asc_getName() === name) api().asc_delDefinedNames(n); }); };
		// Replaces in values and formulas, on this sheet or in the whole workbook. `v` may be limited to the selection.
		C.replaceAll = function (v) {
			var e = v.find.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), R = new RegExp(v.whole ? "^" + e + "$" : e, v.matchCase ? "g" : "gi"), list = []; replaced = 0;
			var book = api().wbModel, sheets = v.workbook ? book.aWorksheets : [model()], sel = v.selection ? model().getSelection().getLast() : null;
			sheets.forEach(function (m) { m._forEachCell(function (c) { if (sel && !sel.contains(c.nCol, c.nRow) || g.__qoLockedCells(m, c.nCol, c.nRow, c.nCol, c.nRow)) return; var t = c.getValueForEdit ? c.getValueForEdit() : c.getValue(); if (t && R.test(t)) { R.lastIndex = 0; list.push([m, c.nCol, c.nRow, t.replace(R, function () { return v.replace; })]); } R.lastIndex = 0; }); });
			step(function () { list.forEach(function (x) { x[0].getRange3(x[2], x[1], x[2], x[1]).setValue(x[3]); replaced++; }); }); g.__qoTouch();
		};
		var replaced = 0; g.__qoReplaced = function () { return replaced; };
		// Without a password, as a guard against accidents.
		// With a password the engine makes or checks the hash, which is worked out natively. `v` is true, false, or { on, password }.
		C.protectSheet = function (v) {
			if (v && typeof v === "object") { var q = api().asc_getProtectedSheet(); if (!!q.sheet !== !!v.on) { q.asc_setSheet(v.password); api().asc_setProtectedSheet(q); } return; }
			var on = v; step(function () { var p = api().asc_getProtectedSheet(); if (!on && locked()) return; p.asc_setSheet(on);
			// Without a password there is nothing to verify, and Excel rejects a salt that has no hash.
			if (!locked()) p.algorithmName = p.saltValue = p.spinCount = p.hashValue = p.password = null; model().setProtectedSheet(p, true); }); };
		var locked = function () { var p = model().sheetProtection; return !!(p && (p.hashValue || p.password)); }; g.__qoLocked = locked; g.__qoProtected = function () { return !!api().asc_isProtectedSheet(); };
		C.sparkline = function (v) { api().asc_addSparklineGroup(v.type, v.data, v.at); };
		// --- pivot tables ---
		var pivot = function () { var a = model().getSelection().activeCell; return model().getPivotTable(a.col, a.row) || (model().pivotTables || [])[0]; };
		C.pivotTable = function (name) { var m = model(), s = m.getSelection().getLast(), r = s; if (s.isOneCell()) r = m.autoFilters.expandRange(s, true) || s; var ref = "'" + m.getName().replace(/'/g, "''") + "'!" + r.getAbsName(); api().asc_insertPivotNewWorksheet(ref, name); };
		g.__qoPivot = function () {
			var p = pivot(); if (!p) return "null"; var fields = (p.asc_getCacheFields() || []).map(function (f) { return f.asc_getName(); }), at = function (l) { return (l || []).map(function (f) { return f.asc_getIndex(); }).filter(function (i) { return i >= 0; }); };
			return JSON.stringify({ name: p.asc_getName(), fields: fields, rows: at(p.asc_getRowFields()), columns: at(p.asc_getColumnFields()), filters: at(p.asc_getPageFields()), values: (p.asc_getDataFields() || []).map(function (d) { return [d.asc_getIndex(), d.asc_getName(), d.asc_getSubtotal()]; }) });
		};
		C.pivotField = function (v) {
			var p = pivot(), a = api(); if (!p) return;
			if (v.to === "none") { if (v.data !== undefined) p.asc_removeDataField(a, v.field, v.data); else p.asc_removeNoDataField(a, v.field); }
			else if (v.to === "rows") p.asc_addRowField(a, v.field); else if (v.to === "columns") p.asc_addColField(a, v.field); else if (v.to === "filters") p.asc_addPageField(a, v.field); else p.asc_addDataField(a, v.field);
		};
		C.pivotTotal = function (v) { var p = pivot(), d = p && p.asc_getDataFields()[v.data]; if (!d) return; var n = d.clone ? d.clone() : new Asc.CT_DataField(); n.asc_setSubtotal(v.by); d.asc_set(api(), p, v.data, n); };
		C.refreshPivots = function () { api().asc_refreshAllPivots(); };
	}
	g.__qoAddCommands(C);
})(this);
