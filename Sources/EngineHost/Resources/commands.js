// SwiftOffice commands: everything the toolbar, menus and inspector can do, by name.
// Loaded after edit.js. Nothing here is macOS specific.
(function (g) {
	"use strict";
	var kind = native.GetEditorType(), isCell = kind === "spreadsheet", isSlide = kind === "presentation", isWord = !isCell && !isSlide;
	var api = function () { return g.__qoApi; }, doc = function () { return api().WordControl.m_oLogicDocument; };
	var sheet = function () { return api().wb.getWorksheet(); }, model = function () { return sheet().model; };
	// A color is [red, green, blue], or [red, green, blue, n] for a theme color: n is its column in the color menu times 6, plus its shade.
	// A theme color stays linked, so it changes when the document's theme does.
	var THEME = [12, 8, 13, 9, 0, 1, 2, 3, 4, 5];
	function themeOf() { return isCell ? api().wbModel.theme : isSlide ? slideTheme() : doc().theme; }
	function slideTheme() { var s = doc().GetCurrentSlide() || doc().Slides[0] || {}, m = s.Layout && s.Layout.Master || s.Master || s; return m.Theme || doc().slideMasters[0].Theme; }
	function themeBase() { var t = themeOf(), c = t.themeElements.clrScheme.colors; return THEME.map(function (i) { var u = c[i]; if (!u) return { r: 0, g: 0, b: 0 }; u.Calculate(t, null, null, null, { R: 0, G: 0, B: 0, A: 255 }); return { r: u.RGBA.R, g: u.RGBA.G, b: u.RGBA.B }; }); }
	var rgb = g.__qoColor = function (v) {
		var c = AscCommon.CreateAscColorCustom(v[0], v[1], v[2]); if (v.length < 4 || v[3] < 0) return c;
		if (!isCell) doc().DrawingDocument.GuiControlColorsMap = themeBase();
		c.asc_putType(Asc.c_oAscColor.COLOR_TYPE_SCHEME); c.asc_putValue(v[3]); return c;
	};
	var controller = function () { return isCell ? sheet().objectRender.controller : isSlide ? (doc().GetCurrentSlide() || {}).graphicObjects : doc().DrawingObjects; };
	var C = {}, placing = false;

	function solid(v) {
		var f = new Asc.asc_CShapeFill();
		if (!v) { f.asc_putType(Asc.c_oAscFill.FILL_TYPE_NOFILL); return f; }
		if (!Array.isArray(v)) return special(v);
		var s = new Asc.asc_CFillSolid(); s.asc_putColor(rgb(v)); f.asc_putType(Asc.c_oAscFill.FILL_TYPE_SOLID); f.asc_putFill(s); return f;
	}
	// { stops: [{ pos: 0-100, color, clear }], angle, radial } or { pattern, fg, bg } or { picture, tile }.
	function whole(u) { u.asc_getType = function () { return u.fill.type; }; return u; }
	function special(v) {
		var F = AscFormat, u = new F.CUniFill();
		if (v.stops) {
			var gr = new F.CGradFill(); v.stops.slice().sort(function (a, b) { return a.pos - b.pos; }).forEach(function (s) {
				var c = new F.CGs(), k = F.CorrectUniColor(rgb(s.color), null, isCell ? 0 : 1); if (s.clear) { if (!k.Mods) k.setMods(new F.CColorModifiers()); var m = new F.CColorMod(); m.setName("alpha"); m.setVal(Math.round((100 - s.clear) * 1000)); k.addColorMod(m); }
				c.setPos(Math.round(s.pos * 1000)); c.setColor(k); gr.addColor(c); });
			if (v.radial) { var p = new F.GradPath(); p.setPath(v.radial === "rect" ? 2 : 0); var r = new F.CSrcRect(); r.setLTRB(50, 50, 50, 50); p.setRect(r); gr.setPath(p); } else { var l = new F.GradLin(); l.setAngle(Math.round((v.angle || 0) * 60000)); l.setScale(true); gr.setLin(l); }
			u.setFill(gr); return whole(u);
		}
		var f = new Asc.asc_CShapeFill();
		if (v.picture) { var I = new AscFonts.CImage(v.picture); I.Image = { width: v.width || 100, height: v.height || 100, src: v.picture }; I.Status = AscFonts.ImageLoadStatus.Complete; api().ImageLoader.map_image_index[v.picture] = I; f.asc_putType(Asc.c_oAscFill.FILL_TYPE_BLIP); var b = new F.CBlipFill(); b.setRasterImageId(v.picture); if (v.tile) b.setTile(new F.CBlipFillTile()); else b.setStretch(new F.CBlipFillStretch()); u.setFill(b); return whole(u); }
		f.asc_putType(Asc.c_oAscFill.FILL_TYPE_PATT); var h = new Asc.asc_CFillHatch(); h.asc_putPatternType(AscCommon.global_hatch_offsets[v.pattern] || 0); h.asc_putColorFg(rgb(v.fg)); h.asc_putColorBg(rgb(v.bg)); f.asc_putFill(h); return f;
	}
	function applyShape(p) {
		if (isWord) { var i = new Asc.asc_CImgProperty(); i.asc_putShapeProperties(p); api().ImgApply(i); }
		else if (isSlide) api().ShapeApply(p);
		else { var o = new Asc.asc_CImgProperty(); o.asc_putShapeProperties(p); api().asc_setGraphicObjectProps(o); }
	}
	function comment(v) {
		var now = new Date(), D = isWord ? Asc.asc_CCommentDataWord : isSlide ? (Asc.asc_CCommentDataSlide || Asc.asc_CCommentData) : Asc.asc_CCommentData, c = new D();
		c.asc_putText(v.text); c.asc_putUserName(v.author || ""); c.asc_putUserId(v.author || "");
		c.asc_putTime(String(now.getTime() - now.getTimezoneOffset() * 60000)); c.asc_putOnlyOfficeTime(String(now.getTime()));
		if (c.asc_putDocumentFlag) c.asc_putDocumentFlag(false);
		return c;
	}

	// --- every kind of document ---
	C.shape = function (v) { placing = true; if (isCell) api().asc_startAddShape(v); else api().StartAddShape(v, true); };
	C.cancelShape = function () { placing = false; if (isCell) api().asc_endAddShape(); else api().StartAddShape("", false); };
	C.shapeFill = function (v) { var p = new Asc.asc_CShapeProperty(); p.asc_putFill(solid(v)); applyShape(p); };
	C.shapeLine = function (v) {
		var p = new Asc.asc_CShapeProperty(), s = new Asc.asc_CStroke();
		if (v) { s.asc_putType(Asc.c_oAscStrokeType.STROKE_COLOR); s.asc_putColor(rgb(v)); s.asc_putPrstDash(0); } else s.asc_putType(Asc.c_oAscStrokeType.STROKE_NONE);
		p.asc_putStroke(s); applyShape(p);
	};
	C.shapeLineWidth = function (v) {
		var p = new Asc.asc_CShapeProperty(), s = new Asc.asc_CStroke();
		s.asc_putType(Asc.c_oAscStrokeType.STROKE_COLOR); s.asc_putWidth(v * 25.4 / 72); s.asc_putPrstDash(0); p.asc_putStroke(s); applyShape(p);
	};
	C.wordArt = function (v) { isCell ? api().asc_addTextArt(v) : api().AddTextArt(v); };
	C.equation = function (v) { api().asc_AddMath(v); };
	C.textCase = function (v) { api().asc_ChangeTextCase(v); };
	C.colorScheme = function (v) { api().asc_ChangeColorSchemeByIdx(v); };

	if (!isCell) {
		C.superscript = function (v) { api().put_TextPrBaseline(v ? 1 : 0); };
		C.subscript = function (v) { api().put_TextPrBaseline(v ? 2 : 0); };
		C.highlight = function (v) { if (v) api().SetMarkerFormat ? doc().SetParagraphHighlight(true, v[0], v[1], v[2]) : doc().SetParagraphHighlight(true, v[0], v[1], v[2]); else doc().SetParagraphHighlight(false); };
		C.clearFormat = function () { api().ClearFormating(); };
		C.lineSpacing = function (v) { api().put_PrLineSpacing(Asc.linerule_Auto === undefined ? 1 : Asc.linerule_Auto, v); };
		C.spaceBefore = function (v) { api().put_LineSpacingBeforeAfter(0, v * 25.4 / 72); };
		C.spaceAfter = function (v) { api().put_LineSpacingBeforeAfter(1, v * 25.4 / 72); };
		C.link = function (v) { api().add_Hyperlink(new Asc.CHyperlinkProperty({ Text: v.text || null, Value: v.url, ToolTip: "" })); };
		C.comment = function (v) { api().asc_addComment(comment(v)); };
		C.chart = function (v) { api().asc_addChartDrawingObject(v, undefined, false); };
		C.rowAbove = function () { api().addRowAbove(1); }; C.rowBelow = function () { api().addRowBelow(1); };
		C.columnLeft = function () { api().addColumnLeft(1); }; C.columnRight = function () { api().addColumnRight(1); };
		C.removeRow = function () { api().remRow(); }; C.removeColumn = function () { api().remColumn(); }; C.removeTable = function () { api().remTable(); };
		C.mergeCells = function () { api().MergeCells(); }; C.splitCell = function (v) { api().SplitCell(v[0], v[1]); };
		C.tableFill = function (v) { doc().StartAction(0); try { var t = new Asc.CTableProp(); t.put_CellsBackground(shade(v)); t.put_CellSelect(true); api().tblApply(t); } finally { doc().FinalizeAction(); } };
		C.cellAlign = function (v) { var t = new Asc.CTableProp(); t.put_CellsVAlign(v); t.put_CellSelect(true); api().tblApply(t); };
		C.tableStyle = function (v) { var t = new Asc.CTableProp(); t.put_TableStyle(v); api().tblApply(t); };
		C.shapeOrder = function (v) { if (isSlide) [api().shapes_bringToFront, api().shapes_bringForward, api().shapes_bringToBack, api().shapes_bringBackward][v].call(api()); else { var i = new Asc.asc_CImgProperty(); i.asc_putChangeLevel([0, 1, 2, 3][v]); api().ImgApply(i); } };
		C.group = function () { api().groupShapes(); }; C.ungroup = function () { api().unGroupShapes(); };
	}
	function shade(v) {
		var b = new Asc.CBackground(); if (v) { b.put_Value(0); b.put_Color(rgb(v)); } else b.put_Value(1); return b;
	}

	if (!isCell) {
		C.multilevel = function (v) { api().put_ListType(2, v); };
		// One click copies the look of the text at the caret; the next selection gets it. 0 off, 1 once, 2 until stopped.
		C.painter = function (v) { api().SetPaintFormat(v); };
		C.indentLeft = function (v) { api().put_PrIndent(v * 25.4); }; C.indentRight = function (v) { api().put_PrIndentRight(v * 25.4); };
	}
	if (isSlide) C.resetSlide = function () { api().ResetSlide(); };
	if (isWord) {
		C.lineNumbers = function (v) { api().asc_SetLineNumbersProps(Asc.c_oAscSectionApplyType.All, v === null || v === undefined ? null : new AscWord.SectionLnNumType(1, undefined, undefined, v)); };
		C.textBorders = function (v) {
			var on = function (yes) { var b = new Asc.asc_CTextBorder(); b.put_Value(yes ? 1 : 0); b.put_Color(rgb([0, 0, 0])); b.put_Size(0.5 * 25.4 / 72); b.put_Space(v === "none" ? 0 : 1 * 25.4 / 72); return b; };
			var p = new Asc.asc_CParagraphBorders(), all = v === "box", none = v === "none";
			if (all || none || v === "top") p.put_Top(on(!none)); if (all || none || v === "bottom") p.put_Bottom(on(!none)); if (all || none || v === "left") p.put_Left(on(!none)); if (all || none || v === "right") p.put_Right(on(!none));
			if (none) p.put_Between(on(false)); api().put_Borders(p);
		};
		// Sorts the selected paragraphs, or the whole run of paragraphs around the caret when nothing is selected.
		C.sortParagraphs = function (up) {
			var d = doc(), sel = d.GetSelectedParagraphs ? d.GetSelectedParagraphs() : [], top = d.Content, idx = sel.map(function (p) { return top.indexOf(p); }).filter(function (i) { return i >= 0; });
			if (idx.length < 2) return; var a = Math.min.apply(null, idx), b = Math.max.apply(null, idx), list = top.slice(a, b + 1); if (list.some(function (p) { return !p.GetText; })) return;
			var key = function (p) { return p.GetText({ ParaEndToSpace: false }).trim(); }, order = list.slice().sort(function (x, y) { return key(x).localeCompare(key(y), undefined, { numeric: true, sensitivity: "base" }) * (up ? 1 : -1); });
			d.RemoveSelection(); d.StartAction(AscDFH.historydescription_Document_SetParagraphAlign);
			try { d.Internal_Content_Remove(a, list.length); order.forEach(function (p, i) { d.Internal_Content_Add(a + i, p); }); d.Recalculate(); } finally { d.FinalizeAction(); }
		};
		C.hyphenation = function (v) { api().asc_setAutoHyphenation(v); };
		C.pageColor = function (v) { api().asc_putPageColor(v ? rgb(v) : null); };
		C.watermark = function (text) {
			var w = new Asc.CAscWatermarkProperties(); w.put_Type(text ? Asc.c_oAscWatermarkType.Text : Asc.c_oAscWatermarkType.None);
			if (text) { var t = new Asc.CTextProp(); t.put_FontSize(-1); t.put_FontFamily(new AscCommon.asc_CTextFontFamily({ Name: "Arial", Index: -1 })); t.put_Color(rgb([192, 192, 192])); w.put_Text(text); w.put_TextPr(t); w.put_Opacity(127); w.put_IsDiagonal(true); }
			doc().SetWatermarkProps(w);
		};
		C.tableOfFigures = function (v) { var p = new Asc.CTableOfContentsPr(); p.put_Caption(v); p.put_IncludeLabelAndNumber(true); p.put_Hyperlink(true); p.put_ShowPageNumbers(true); p.put_RightAlignTab(true); p.put_TabLeader(Asc.c_oAscTabLeader.Dot); api().asc_AddTableOfFigures(p); };
		C.sectionBreak = function (v) { api().add_SectionBreak(v); };
		C.columnBreak = function () { api().put_AddColumnBreak(); }; C.blankPage = function () { api().asc_AddBlankPage(); };
		C.header = function () { api().GoToHeader(doc().CurPage); }; C.footer = function () { api().GoToFooter(doc().CurPage); };
		C.closeHeader = function () { doc().EndHdrFtrEditing(true); };
		C.pageNumber = function (v) { api().put_PageNum(v[0], v[1]); };
		C.pageNumberHere = function () { api().put_PageNum(-1); };
		C.footnote = function () { api().asc_AddFootnote(); }; C.endnote = function () { api().asc_AddEndnote(); };
		C.contents = function () { var p = new Asc.CTableOfContentsPr(); p.put_OutlineRange(1, 3); p.put_Hyperlink(true); p.put_ShowPageNumbers(true); p.put_RightAlignTab(true); p.put_TabLeader(Asc.c_oAscTabLeader.Dot); api().asc_AddTableOfContents(null, p); };
		C.updateContents = function () { api().asc_UpdateTableOfContents(false); };
		C.caption = function (v) { var p = new Asc.CAscCaptionProperties(); p.put_Label(v); p.put_Before(false); p.put_Format(Asc.c_oAscNumberingFormat.Decimal); p.updateName(); api().asc_AddObjectCaption(p); };
		C.dropCap = function (v) { v ? api().asc_addDropCap(true) : api().removeDropcap(true); };
		C.marks = function (v) { api().put_ShowParaMarks(v); };
		C.paragraphFill = function (v) { v ? api().put_ParagraphShade(true, rgb(v), true) : api().put_ParagraphShade(false, null, true); };
		C.orientation = function (v) { api().change_PageOrient(v); };
		C.pageSize = function (v) { api().change_DocSize(v[0], v[1]); };
		C.margins = function (v) { var p = new Asc.CDocumentSectionProps(); p.put_TopMargin(v[0]); p.put_LeftMargin(v[1]); p.put_BottomMargin(v[2]); p.put_RightMargin(v[3]); api().asc_SetSectionProps(p); };
		C.columns = function (v) { var p = new Asc.CDocumentColumnsProps(); p.put_EqualWidth(true); p.put_Num(v); p.put_Space(12.7); api().asc_SetColumnsProps(p); };
		C.track = function (v) { api().asc_SetGlobalTrackRevisions(v); };
		C.accept = function () { api().asc_AcceptChangesBySelection(true); }; C.reject = function () { api().asc_RejectChangesBySelection(true); };
		C.acceptAll = function () { api().asc_AcceptAllChanges(); }; C.rejectAll = function () { api().asc_RejectAllChanges(); };
		C.nextChange = function () { api().asc_GetNextRevisionsChange(); }; C.previousChange = function () { api().asc_GetPrevRevisionsChange(); };
		C.distributeRows = function () { api().asc_DistributeTableCells(false); }; C.distributeColumns = function () { api().asc_DistributeTableCells(true); };
		C.wrapText = function (v) { var i = new Asc.asc_CImgProperty(); i.asc_putWrappingStyle(v); api().ImgApply(i); };
	}

	if (isSlide) {
		var slideProps = function () { return new Asc.CAscSlideProps(); };
		C.layout = function (v) { api().ChangeLayout(v); };
		C.newSlide = function (v) { api().AddSlide(v); };
		C.hideSlide = function (v) { api().asc_HideSlides(v); };
		C.moveSlide = function (v) { doc().shiftSlides(v[1] > v[0] ? v[1] + 1 : v[1], [v[0]]); };
		C.slideSize = function (v) { api().changeSlideSize(v[0] * 36000, v[1] * 36000, v[2], 1); };
		C.backgroundClear = function (v) { var p = slideProps(), s = doc().GetCurrentSlide(), f = s.backgroundFill ? s.backgroundFill.createDuplicate() : null; if (!f) return; f.setTransparent(Math.round(255 * (1 - v / 100))); p.put_background(whole(f)); api().SetSlideProps(p); };
		C.background = function (v) { var p = slideProps(); if (v) p.put_background(solid(v)); else p.put_ResetBackground(true); api().SetSlideProps(p); };
		C.backgroundAll = function () { var p = slideProps(); p.put_ApplyBackgroundToAll(true); api().SetSlideProps(p); };
		C.transition = function (v) {
			var t = new Asc.CAscSlideTransition(); t.put_TransitionType(v); t.put_TransitionOption({ 1: 0, 2: 5, 3: 4, 4: 11, 5: 4, 6: 4, 7: 14, 8: 17, 11: 23, 12: 26, 13: 27, 15: 31, 16: 32, 17: 33, 18: 34, 19: 36 }[v] || 0);
			t.put_TransitionDuration(v ? 800 : 500); t.put_SlideAdvanceOnMouseClick(true);
			var p = slideProps(); p.put_transition(t); api().SetSlideProps(p);
		};
		C.transitionAll = function () { api().SlideTransitionApplyToAll(); };
		C.slideNumbers = function (v) { footers(function (s) { s.put_ShowSlideNum(v); }); };
		C.slideFooter = function (v) { footers(function (s) { s.put_ShowFooter(!!v); s.put_Footer(v || ""); }); };
		C.valign = function (v) { api().setVerticalAlign(v); };
		C.alignShapes = function (v) { api().put_ShapesAlign(v, api().asc_getSelectedDrawingObjectsCount() > 1 ? Asc.c_oAscObjectsAlignType.Selected : Asc.c_oAscObjectsAlignType.Slide); };
		C.distributeShapes = function (v) { v ? api().DistributeHorizontally() : api().DistributeVertically(); };
		C.notes = function (v) { setNotes(v); };
	}
	function footers(change) {
		var p = api().asc_getHeaderFooterProperties(), s = p.get_Slide(); change(s); p.put_Slide(s); api().asc_setHeaderFooterProperties(p, true);
	}
	function notesBody() { var s = doc().GetCurrentSlide(); return s && s.notesShape; }
	function setNotes(text, inside) {
		var s = notesBody(); if (!s) return;
		var body = s.getDocContent(), put = function () { body.ClearContent ? body.ClearContent(true) : body.Clear_Content(); AscFormat.AddToContentFromString(body, text); };
		if (inside) return put(); doc().StartAction(0); try { put(); } finally { doc().FinalizeAction(); }
	}
	g.__qoPutNotes = function (text) { setNotes(text, true); };
	g.__qoNotes = function () {
		if (!isSlide) return "";
		var s = notesBody(), b = s && s.getDocContent(); if (!b) return "";
		return b.Content.map(function (p) { return p.GetText ? p.GetText({ ParaEndToSpace: false }) : ""; }).join("\n").replace(/[\r\n]+$/, "");
	};
	g.__qoLayouts = function () {
		if (!isSlide) return [];
		var s = doc().GetCurrentSlide(); if (!s || !s.Layout) return [];
		return s.Layout.Master.sldLayoutLst.map(function (l) { return l.cSld.name || "Layout"; });
	};
	g.__qoTableStyles = function () {
		if (isCell) return [];
		var all = (isWord ? doc().GetStyles() : doc().globalTableStyles).Style, out = [];
		for (var id in all) if (all[id].Type === 3 || isSlide) out.push([id, all[id].Name]);
		return out;
	};

	if (isCell) {
		C.painter = function (v) { api().asc_formatPainter(v); };
		C.cellIndent = function (v) { api().asc_setCellIndent(Math.max(0, (api().asc_getCellInfo().asc_getXfs().asc_getIndent() || 0) + v)); };
		C.printHeadings = function (v) { api().asc_SetPrintHeadings(v); };
		C.showFormulas = function (v) { api().asc_setShowFormulas(v); };
		C.printTitles = function (v) { var s = model().getSelection().getLast(); v ? api().asc_changePrintTitles(null, "$" + (s.r1 + 1) + ":$" + (s.r2 + 1)) : api().asc_changePrintTitles(null, null); };
		C.pageBreak = function (v) { if (v === 1) api().asc_InsertPageBreak(); else if (v === 0) api().asc_RemovePageBreak(); else api().asc_ResetAllPageBreaks(); };
		C.defineName = function (v) { api().asc_setDefinedNames(new Asc.asc_CDefName(v, model().getName().replace(/^(.*[^A-Za-z0-9_].*)$/, "'$1'") + "!" + model().getSelection().getLast().getAbsName())); };
		// A drop-down list in the selected cells: "Yes, No" or a range such as =A1:A5.
		C.dropDown = function (v) {
			var d = new AscCommonExcel.CDataValidation(), F = AscCommonExcel.CDataFormula || Asc.CDataFormula;
			d.type = v ? Asc.EDataValidationType.List : Asc.EDataValidationType.None; d.allowBlank = true; d.showErrorMessage = !!v;
			if (v) d.formula1 = new F(v.charAt(0) === "=" ? v.slice(1) : '"' + v.split(",").map(function (x) { return x.trim(); }).filter(Boolean).join(",").replace(/"/g, '""') + '"');
			api().asc_setDataValidation(d);
		};
		// Splits text in the first selected column into the columns beside it.
		C.textToColumns = function (sep) {
			var m = model(), s = m.getSelection().getLast(), H = AscCommon.History, last = Math.min(s.r2, m.getRowsCount() - 1); H.Create_NewPoint(); H.StartTransaction();
			try { for (var r = s.r1; r <= last; r++) { var t = m.getRange3(r, s.c1, r, s.c1).getValueWithFormat(); if (t.indexOf(sep) < 0) continue; t.split(sep).forEach(function (x, i) { g.__qoSetCell(s.c1 + i, r, x.trim()); }); } } finally { H.EndTransaction(); }
		};
		C.superscript = function (v) { api().asc_setCellSuperscript(v); }; C.subscript = function (v) { api().asc_setCellSubscript(v); };
		C.valign = function (v) { api().asc_setCellVertAlign(v); }; C.angle = function (v) { api().asc_setCellAngle(v); };
		C.moreDecimals = function () { api().asc_increaseCellDigitNumbers(); }; C.fewerDecimals = function () { api().asc_decreaseCellDigitNumbers(); };
		C.cellStyle = function (v) { api().asc_setCellStyle(v); };
		C.borders = function (v) {
			var B = Asc.c_oAscBorderOptions, thin = new Asc.asc_CBorder(v === "thick" ? Asc.c_oAscBorderStyles.Medium : Asc.c_oAscBorderStyles.Thin, rgb([0, 0, 0])), b = [];
			var sides = { all: ["Top", "Right", "Bottom", "Left", "InnerV", "InnerH"], outside: ["Top", "Right", "Bottom", "Left"], thick: ["Top", "Right", "Bottom", "Left"], inside: ["InnerV", "InnerH"], top: ["Top"], bottom: ["Bottom"], left: ["Left"], right: ["Right"] }[v] || [];
			sides.forEach(function (s) { b[B[s]] = thin; }); api().asc_setCellBorders(b);
		};
		C.insertCells = function (v) { api().asc_insertCells(v ? Asc.c_oAscInsertOptions.InsertCellsAndShiftDown : Asc.c_oAscInsertOptions.InsertCellsAndShiftRight); };
		C.deleteCells = function (v) { api().asc_deleteCells(v ? Asc.c_oAscDeleteOptions.DeleteCellsAndShiftTop : Asc.c_oAscDeleteOptions.DeleteCellsAndShiftLeft); };
		C.clearAll = function () { api().asc_emptyCells(Asc.c_oAscCleanOptions.All); }; C.clearFormat = function () { api().asc_emptyCells(Asc.c_oAscCleanOptions.Format); };
		C.fillDown = function () { api().asc_FillCells(Asc.c_oAscFillType.fillDown); }; C.fillRight = function () { api().asc_FillCells(Asc.c_oAscFillType.fillRight); };
		C.fillUp = function () { api().asc_FillCells(Asc.c_oAscFillType.fillUp); }; C.fillLeft = function () { api().asc_FillCells(Asc.c_oAscFillType.fillLeft); };
		C.clearComments = function () { api().asc_emptyCells(Asc.c_oAscCleanOptions.Comments); }; C.clearLinks = function () { api().asc_emptyCells(Asc.c_oAscCleanOptions.Hyperlinks); };
		C.autoFitRows = function () { api().asc_autoFitRowHeight(); };
		C.hideRows = function () { api().asc_hideRows(); }; C.showRows = function () { api().asc_showRows(); }; C.hideColumns = function () { api().asc_hideColumns(); }; C.showColumns = function () { api().asc_showColumns(); };
		C.hideSheet = function () { api().asc_hideWorksheet(); }; C.showSheet = function (v) { api().asc_showWorksheet(v); };
		C.duplicateSheet = function (v) { api().asc_copyWorksheet(api().asc_getActiveWorksheetIndex() + 1, [v]); };
		C.freezeRow = function () { api().asc_freezePane(Asc.c_oAscFrozenPaneAddType.firstRow); }; C.freezeColumn = function () { api().asc_freezePane(Asc.c_oAscFrozenPaneAddType.firstCol); };
		C.gridLines = function (v) { api().asc_setDisplayGridlines(v); }; C.headings = function (v) { api().asc_setDisplayHeadings(v); };
		C.filter = function () { model().AutoFilter ? api().asc_changeAutoFilter(null, Asc.c_oAscChangeFilterOptions.filter, false) : api().asc_addAutoFilter(); };
		C.clearFilter = function () { api().asc_clearFilter(); };
		C.formatTable = function (v) { api().asc_addAutoFilter(v, api().asc_getAddFormatTableOptions()); };
		C.group = function (v) { api().asc_group(v); }; C.ungroup = function (v) { api().asc_ungroup(v); };
		// Totals the selection just below it, or the numbers next to a single cell, as Excel does.
		C.sum = function (fn) {
			var m = model(), s = m.getSelection().getLast(), H = AscCommon.History, W = { r1: s.r1, c1: s.c1, r2: s.r2, c2: s.c2 };
			var number = function (c, r) { if (c < 0 || r < 0) return false; var x = m.getRange3(r, c, r, c); return x.getValueWithFormat() !== "" && x.getNumberValue() !== null && !isNaN(x.getNumberValue()); };
			var name = function (c1, r1, c2, r2) { return new Asc.Range(c1, r1, c2, r2).getName(); }, puts = [];
			if (W.r1 === W.r2 && W.c1 === W.c2) {
				var r = W.r1 - 1, c = W.c1 - 1;
				if (number(W.c1, r)) { while (number(W.c1, r - 1)) r--; puts.push([W.c1, W.r1, name(W.c1, r, W.c1, W.r1 - 1)]); }
				else if (number(c, W.r1)) { while (number(c - 1, W.r1)) c--; puts.push([W.c1, W.r1, name(c, W.r1, W.c1 - 1, W.r1)]); }
			} else if (W.r1 === W.r2) puts.push([W.c2 + 1, W.r1, name(W.c1, W.r1, W.c2, W.r1)]);
			else for (var k = W.c1; k <= Math.min(W.c2, m.getColsCount()); k++) puts.push([k, W.r2 + 1, name(k, W.r1, k, W.r2)]);
			H.Create_NewPoint(); H.StartTransaction();
			try { puts.forEach(function (p) { g.__qoSetCell(p[0], p[1], "=" + (fn || "SUM") + "(" + p[2] + ")"); }); } finally { H.EndTransaction(); }
		};
		C.recalculate = function () { api().asc_calculate(Asc.c_oAscCalculateType.All); };
		C.link = function (v) { var h = new Asc.asc_CHyperlink(); h.asc_setType(Asc.c_oAscHyperlinkType.WebLink); h.asc_setHyperlinkUrl(v.url); h.asc_setText(v.text || g.__qoCellText(model().getSelection().activeCell.col, model().getSelection().activeCell.row) || v.url); api().asc_insertHyperlink(h); };
		C.comment = function (v) { api().asc_addComment(comment(v)); };
		C.chart = function (v) { g.__qoLeaveShapes(); var s = api().asc_getChartSettings(true); s.putType(v); s.putTitle(Asc.c_oAscChartTitleShowSettings.noOverlay); api().asc_addChartDrawingObject(s); };
		C.orientation = function (v) { api().asc_changePageOrient(v); }; C.pageSize = function (v) { api().asc_changeDocSize(v[0], v[1]); };
		C.margins = function (v) { var m = new Asc.asc_CPageMargins(); m.asc_setTop(v[0]); m.asc_setLeft(v[1]); m.asc_setBottom(v[2]); m.asc_setRight(v[3]); api().asc_changePageMargins(m); };
		C.printArea = function (v) { api().asc_ChangePrintArea(v ? Asc.c_oAscChangePrintAreaType.set : Asc.c_oAscChangePrintAreaType.clear); };
		C.printGrid = function (v) { api().asc_SetPrintGridlines(v); };
		C.removeDuplicates = function () { var p = api().asc_getRemoveDuplicates(true); api().asc_setRemoveDuplicates(p); };
		C.highlightRule = function (v) {
			var r = new AscCommonExcel.CConditionalFormattingRule(), T = Asc.ECfType; r.priority = 1; // It covers the selection. The newest rule comes first, as in Excel, and the others move down.
			model().forEachConditionalFormattingRules(function (o) { o.priority++; });
			if (v.kind === "scale") { r.asc_setType(T.colorScale); r.asc_setColorScaleOrDataBarOrIconSetRule(preset(Asc.c_oAscCFRuleTypeSettings.colorScale, 0)); }
			else if (v.kind === "bar") { r.asc_setType(T.dataBar); r.asc_setColorScaleOrDataBarOrIconSetRule(preset(Asc.c_oAscCFRuleTypeSettings.dataBar, 0)); }
			else {
				var x = new Asc.asc_CellXfs ? new Asc.asc_CellXfs() : new AscCommonExcel.CellXfs(); x.asc_setFillColor(rgb([255, 199, 206])); x.asc_setFontColor ? x.asc_setFontColor(rgb([156, 0, 6])) : x.asc_setTextColor(rgb([156, 0, 6])); r.asc_setDxf(x);
				if (v.kind === "duplicate") r.asc_setType(T.duplicateValues); else { r.asc_setType(T.cellIs); r.asc_setOperator(v.kind === "less" ? AscCommonExcel.ECfOperator.Operator_lessThan : v.kind === "equal" ? AscCommonExcel.ECfOperator.Operator_equal : AscCommonExcel.ECfOperator.Operator_greaterThan); r.asc_setValue1(String(v.value)); }
			}
			var l = []; l[api().wbModel.getActive()] = [r]; api().asc_setCF(l, []);
		};
		C.clearRules = function () { api().asc_clearCF(Asc.c_oAscSelectionForCFType.selection); };
		C.shapeOrder = function (v) { api().asc_setSelectedDrawingObjectLayer(v); };
		C.moveSheet = function (v) { api().asc_moveWorksheet(v[1] > v[0] ? v[1] + 1 : v[1], [v[0]]); };
	}
	function preset(type, i) {
		if (type === Asc.c_oAscCFRuleTypeSettings.dataBar) { var d = new AscCommonExcel.CDataBar(); d.asc_setInterfaceDefault(); d.asc_setColor(rgb([99, 142, 198])); d.asc_setNegativeColor(rgb([255, 0, 0])); d.asc_setAxisColor(rgb([0, 0, 0])); d.asc_setCFVOs([AscCommonExcel.ECfvoType.AutoMin, AscCommonExcel.ECfvoType.AutoMax].map(function (t) { var v = new AscCommonExcel.CConditionalFormatValueObject(); v.asc_setType(t); return v; })); return d; }
		var c = new AscCommonExcel.CColorScale(), O = AscCommonExcel.ECfvoType, V = AscCommonExcel.CConditionalFormatValueObject, a = [O.Minimum, O.Percentile, O.Maximum].map(function (t, n) { var v = new V(); v.asc_setType(t); if (n === 1) v.asc_setVal("50"); return v; });
		c.asc_setCFVOs(a); c.asc_setColors([rgb([248, 105, 107]), rgb([255, 235, 132]), rgb([99, 190, 123])]); return c;
	}

	// After a selection on a sheet: gives it the copied format when the painter is on.
	g.__qoPaint = function () { if (!isCell || !api().isFormatPainterOn()) return; sheet().applyFormatPainter(); if (!api().isFormatPainterMultiple()) api().asc_formatPainter(0); g.__qoTouch(); };
	// Dragging the fill handle: continues the selected series into the larger range `v` = [c1, r1, c2, r2].
	if (isCell) C.fillTo = function (v) {
		var w = sheet(), s = w.model.getSelection().getLast().clone(), h = new Asc.Range(v[0], v[1], v[2], v[3]);
		if (v[1] !== s.r1 || v[3] !== s.r2) {
			w.fillHandleDirection = 1;
			if (v[1] < s.r1) { h.r2 = v[1]; h.r1 = s.r2; w.fillHandleArea = 1; } else if (v[3] < s.r2) { h.r2 = v[3] + 1; h.r1 = s.r2; w.fillHandleArea = 2; } else { h.r1 = s.r1; h.r2 = v[3]; w.fillHandleArea = 3; }
		} else {
			w.fillHandleDirection = 0;
			if (v[0] < s.c1) { h.c2 = v[0]; h.c1 = s.c2; w.fillHandleArea = 1; } else if (v[2] < s.c2) { h.c2 = v[2] + 1; h.c1 = s.c2; w.fillHandleArea = 2; } else { h.c1 = s.c1; h.c2 = v[2]; w.fillHandleArea = 3; }
		}
		w.activeFillHandle = h; w.applyFillHandle(null, null, null, true);
	};
	// Shapes, pictures and charts on a sheet. Coordinates are sheet millimetres.
	g.__qoSheetMouse = function (type, x, y, clicks, mods) {
		var c = controller(), e = AscCommon.global_mouseEvent;
		e.ShiftKey = !!(mods & 1); e.CtrlKey = !!(mods & 10); e.AltKey = !!(mods & 4); e.Button = e.button = 0; e.ClickCount = clicks; e.X = x; e.Y = y; e.Type = type === 1 ? 2 : type === 2 ? 1 : 0; e.IsLocked = e.isLocked = type !== 2;
		if (type === 0) {
			if (!placing && !g.__qoInk() && !c.isPointInDrawingObjects(x, y)) { g.__qoLeaveShapes(); return false; }
			sheet().setSelectionShape(true); c.onMouseDown(e, x, y);
		} else if (type === 1) c.onMouseMove(e, x, y); else { c.onMouseUp(e, x, y); placing = false; }
		g.__qoTouch(type === 1); return true;
	};
	g.__qoSheetKey = function (code, mods) {
		var c = controller(); if (!c.selectedObjects.length) return false;
		if (code === 8 || code === 46) { if (!c.selection.textSelection) { c.remove(-1); g.__qoTouch(); return true; } }
		return false;
	};

	// --- dialogs: everything one dialog holds is read at once and applied as one undo step ---
	var PT = 25.4 / 72, r2 = function (v) { return Math.round(v * 100) / 100; };
	function grouped(fn) {
		if (isCell) { var H = AscCommon.History; H.Create_NewPoint(); H.StartTransaction(); try { fn(); } finally { H.EndTransaction(); } return; }
		var d = doc(); d.StartAction(AscDFH.historydescription_Document_SetParagraphPr || 1); try { fn(); if (d.Recalculate) d.Recalculate(); if (d.UpdateInterface) d.UpdateInterface(); } finally { d.FinalizeAction(); }
	}
	var run = function (n, v) { g.__qoCommand(n, v); };
	var rgbOf = function (c) { return c && c.asc_getR ? [c.asc_getR(), c.asc_getG(), c.asc_getB()] : null; };
	g.__qoFontProps = function () {
		var o = {};
		if (isCell) {
			var x = api().asc_getCellInfo().asc_getXfs();
			o = { font: x.asc_getFontName(), size: x.asc_getFontSize(), bold: !!x.asc_getFontBold(), italic: !!x.asc_getFontItalic(), underline: !!x.asc_getFontUnderline(), strike: !!x.asc_getFontStrikeout(), superscript: !!x.asc_getFontSuperscript(), subscript: !!x.asc_getFontSubscript(), color: rgbOf(x.asc_getFontColor()) || [0, 0, 0] };
		} else {
			var t = doc().GetCalculatedTextPr() || {}, n = t.RFonts && t.RFonts.Ascii || t.FontFamily;
			o = { font: n ? n.Name : "", size: t.FontSize || 0, bold: !!t.Bold, italic: !!t.Italic, underline: !!t.Underline, strike: !!t.Strikeout, dstrike: !!t.DStrikeout, superscript: t.VertAlign === 1, subscript: t.VertAlign === 2,
				caps: !!t.Caps, smallCaps: !!t.SmallCaps, hidden: !!t.Vanish, spacing: r2((t.Spacing || 0) / PT), position: r2((t.Position || 0) / PT) };
			var f = t.Unifill; o.color = t.Color && !t.Color.Auto ? [t.Color.r, t.Color.g, t.Color.b] : [0, 0, 0];
			if (f && f.fill) try { f.check(isSlide ? doc().GetCurrentSlide().Get_Theme() : doc().Get_Theme(), isSlide ? doc().GetCurrentSlide().Get_ColorMap() : doc().Get_ColorMap()); var k = f.getRGBAColor(); o.color = [k.R, k.G, k.B]; } catch (e) {}
		}
		if (isWord) { var L = t.Look || {}; o.u = t.Underline ? (L.u === undefined ? 12 : L.u) : 11; o.uc = L.uc && L.uc !== "auto" ? [0, 2, 4].map(function (i) { return parseInt(L.uc.substr(i, 2), 16); }) : null; o.scale = L.w || 100; o.kern = (L.kern || 0) / 2; o.em = L.em || "none"; ["outline", "shadow", "emboss", "imprint"].forEach(function (k) { o[k] = !!L[k]; }); o.lig = t.Ligatures || 0; o.numForm = L.r48 ? parseInt(L.r48, 16) : 0; o.numSpacing = L.r47 ? parseInt(L.r47, 16) : 0; }
		return JSON.stringify(o);
	};
	C.fontProps = function (v) {
		grouped(function () {
			["font", "size", "color", "bold", "italic", "underline"].forEach(function (n) { if (v[n] !== undefined) run(n, v[n]); });
			if (isCell) { ["strike", "superscript", "subscript"].forEach(function (n) { if (v[n] !== undefined) run(n, v[n]); }); return; }
			var p = {}, any = false, set = function (k, x) { p[k] = x; any = true; };
			if (v.strike !== undefined) set("Strikeout", v.strike); if (v.dstrike !== undefined) set("DStrikeout", v.dstrike);
			if (v.caps !== undefined) set("Caps", v.caps); if (v.smallCaps !== undefined) set("SmallCaps", v.smallCaps); if (v.hidden !== undefined && isWord) set("Vanish", v.hidden);
			if (v.superscript !== undefined || v.subscript !== undefined) set("VertAlign", v.superscript ? 1 : v.subscript ? 2 : 0);
			if (v.spacing !== undefined) set("Spacing", v.spacing * PT); if (v.position !== undefined) set("Position", v.position * PT);
			if (isWord) {
				var L = {}, look = function (k, x) { L[k] = x; }, more = false, b2 = function (n) { return (256 + n).toString(16).substr(1); }, h6 = function (c) { return c.slice(0, 3).map(b2).join(""); };
				if (v.u !== undefined) { set("Underline", v.u !== 11); look("u", v.u === 11 ? null : v.u); if (v.u === 11) look("uc", null); } if (v.uc !== undefined) { look("uc", v.uc ? h6(v.uc) : null); look("ut", null); }
				if (v.scale !== undefined) look("w", v.scale === 100 ? null : Math.round(v.scale)); if (v.kern !== undefined) look("kern", v.kern ? Math.round(v.kern * 2) : null); if (v.em !== undefined) look("em", v.em === "none" ? null : v.em);
				["outline", "shadow", "emboss", "imprint"].forEach(function (k) { if (v[k] !== undefined) look(k, v[k] ? "1" : null); }); if (v.numForm !== undefined) look("r48", v.numForm ? b2(v.numForm) : null); if (v.numSpacing !== undefined) look("r47", v.numSpacing ? b2(v.numSpacing) : null);
				if (v.lig !== undefined) set("Ligatures", v.lig); for (var k in L) more = true; if (more) set("Look", L);
			}
			if (any) doc().AddToParagraph(new AscCommonWord.ParaTextPr(p));
		});
	};
	if (!isCell) {
		g.__qoParaProps = function () {
			var p = doc().GetCalculatedParaPr() || {}, i = p.Ind || {}, s = p.Spacing || {}, first = i.FirstLine || 0, left = i.Left || 0, tabs = [];
			var list = p.Tabs && p.Tabs.Tabs || []; list.forEach(function (t) { tabs.push([r2(t.Pos / 25.4), t.Value, t.Leader || 0]); });
			return JSON.stringify({ align: p.Jc, outline: p.OutlineLvl === undefined || p.OutlineLvl === null ? -1 : p.OutlineLvl, left: r2((first < 0 ? left + first : left) / 25.4), right: r2((i.Right || 0) / 25.4), special: first > 0.001 ? 1 : first < -0.001 ? 2 : 0, by: r2(Math.abs(first) / 25.4),
				before: r2((s.Before || 0) / PT), after: r2((s.After || 0) / PT), rule: s.LineRule === undefined ? 1 : s.LineRule, line: s.LineRule === 1 || s.LineRule === undefined ? r2(s.Line || 1) : r2(s.Line / PT),
				contextual: !!p.ContextualSpacing, widow: !!p.WidowControl, keepNext: !!p.KeepNext, keepLines: !!p.KeepLines, pageBreak: !!p.PageBreakBefore, suppress: !!p.SuppressLineNumbers, tabs: tabs });
		};
		C.paraProps = function (v) {
			var p = new Asc.asc_CParagraphProperty(), has = function () { for (var i = 0; i < arguments.length; i++) if (v[arguments[i]] !== undefined) return true; return false; };
			for (var k in p) if (typeof p[k] !== "function") p[k] = undefined;
			if (has("align")) p.Jc = v.align;
			if (has("left", "right", "special", "by")) { var by = (v.by || 0) * 25.4; p.Ind = { Left: (v.left || 0) * 25.4 + (v.special === 2 ? by : 0), Right: (v.right || 0) * 25.4, FirstLine: v.special === 1 ? by : v.special === 2 ? -by : 0 }; }
			if (has("before", "after", "rule", "line")) { p.Spacing = {}; if (has("before")) p.Spacing.Before = v.before * PT; if (has("after")) p.Spacing.After = v.after * PT; if (has("rule", "line")) { p.Spacing.LineRule = v.rule; p.Spacing.Line = v.rule === 1 ? v.line : v.line * PT; } }
			if (has("contextual")) p.ContextualSpacing = v.contextual; if (has("widow")) p.WidowControl = v.widow; if (has("keepNext")) p.KeepNext = v.keepNext; if (has("keepLines")) p.KeepLines = v.keepLines;
			if (has("pageBreak")) p.PageBreakBefore = v.pageBreak; if (has("suppress")) p.SuppressLineNumbers = v.suppress; if (has("outline")) p.OutlineLvl = v.outline < 0 ? undefined : v.outline;
			if (has("outline") && v.outline < 0) p.OutlineLvl = null;
			if (has("tabs")) { var t = new Asc.asc_CParagraphTabs(); v.tabs.forEach(function (x) { t.asc_addTab(new Asc.asc_CParagraphTab(x[0] * 25.4, x[1], x[2])); }); p.Tabs = t; }
			api().paraApply(p);
		};
	} else {
		g.__qoCellProps = function () {
			var a = model().getSelection().activeCell, x = api().asc_getCellInfo().asc_getXfs(), c = model().getRange3(a.row, a.col, a.row, a.col), b = c.getBorderFull ? c.getBorderFull() : null, sides = {};
			if (b) [["Top", b.t], ["Bottom", b.b], ["Left", b.l], ["Right", b.r], ["DiagD", b.dd ? b.d : null], ["DiagU", b.du ? b.d : null]].forEach(function (s) { if (s[1] && s[1].s) sides[s[0]] = s[1].s; });
			var v = c.getNumberValue && c.getNumberValue();
			return JSON.stringify({ format: x.asc_getNumFormat(), align: x.asc_getHorAlign(), valign: x.asc_getVertAlign(), wrap: !!x.asc_getWrapText(), shrink: !!x.asc_getShrinkToFit(), indent: x.asc_getIndent() || 0, angle: x.asc_getAngle() || 0, locked: x.asc_getLocked() !== false, hidden: !!x.asc_getHidden(),
				merged: !!c.hasMerged(), sides: sides, text: c.getValueWithFormat(), number: typeof v === "number" && !isNaN(v) ? v : null, pattern: (function () { var F = c.getFill(), P = F && F.patternFill; return P && P.patternType < 17 ? P.patternType : null; })(), fill: c.getFillColor && c.getFillColor() ? rgbOf(x.asc_getFillColor()) : null });
		};
		// How a value looks in a number format, for the sample in Format Cells.
		g.__qoSample = function (format, value) { try { return api().asc_getLocaleExample(format, value) || ""; } catch (e) { return ""; } };
		C.cellProps = function (v) {
			var a = api();
			grouped(function () {
				if (v.format !== undefined) run("format", v.format); if (v.align !== undefined) run("align", v.align); if (v.valign !== undefined) run("valign", v.valign); if (v.wrap !== undefined) run("wrap", v.wrap);
				if (v.shrink !== undefined) a.asc_setCellTextShrink(v.shrink); if (v.indent !== undefined) a.asc_setCellIndent(v.indent); if (v.angle !== undefined) run("angle", v.angle);
				if (v.merged !== undefined) run(v.merged ? "merge" : "unmerge"); if (v.fill !== undefined) run("fill", v.fill); if (v.pattern) run("cellPattern", v.pattern);
				if (v.locked !== undefined) a.asc_setCellLocked(v.locked); if (v.hidden !== undefined) a.asc_setCellHiddenFormulas(v.hidden);
				if (v.sides) { var B = Asc.c_oAscBorderOptions, S = Asc.c_oAscBorderStyles, b = []; for (var n in v.sides) b[B[n]] = v.sides[n] ? new Asc.asc_CBorder(v.sides[n][0], rgb(v.sides[n][1])) : new Asc.asc_CBorder(S.None, rgb([0, 0, 0])); a.asc_setCellBorders(b); }
				if (v.text) C.fontProps(v.text);
			});
		};
	}
	// The selected shape or picture, for the Format pane.
	g.__qoPattern = function (name) { return AscCommon.GetHatchBrush(name, 30, 30, 30, 255, 255, 255, 255, 255).toDataURL(); };
	g.__qoBackground = function () { var s = isSlide && doc().GetCurrentSlide(); if (!s) return "null"; return look({ brush: s.backgroundFill, Get_Theme: function () { return s.Get_Theme ? s.Get_Theme() : slideTheme(); }, Get_ColorMap: function () { return s.Get_ColorMap ? s.Get_ColorMap() : null; }, extX: 0, extY: 0 }); };
	g.__qoShapeProps = function () { var c = controller(), s = c && c.selectedObjects && c.selectedObjects[0]; return s ? look(s) : "null"; };
	function look(s) {
		var color = function (f) { if (!f || !f.fill || f.fill.type === Asc.c_oAscFill.FILL_TYPE_NOFILL) return null; try { f.check(s.Get_Theme(), s.Get_ColorMap()); var k = f.getRGBAColor(); return [k.R, k.G, k.B]; } catch (e) { return null; } };
		var fill = s.brush, pen = s.pen, sh = s.getOutterShdw ? s.getOutterShdw() : s.spPr && s.spPr.effectProps && s.spPr.effectProps.EffectLst && s.spPr.effectProps.EffectLst.outerShdw;
		var B = fill && fill.fill, more = {}, plain = function (k) { if (!k) return [0, 0, 0]; k.Calculate(s.Get_Theme(), null, null, null, { R: 0, G: 0, B: 0, A: 255 }, s.Get_ColorMap()); return [k.RGBA.R, k.RGBA.G, k.RGBA.B]; };
		if (B && B.type === 4) { more.stops = B.colors.map(function (c) { var a = c.color.Mods && c.color.Mods.Mods.filter(function (m) { return m.name === "alpha"; })[0]; return { pos: c.pos / 1000, color: plain(c.color), clear: a ? Math.round(100 - a.val / 1000) : 0 }; }); more.angle = B.lin ? Math.round((B.lin.angle || 0) / 60000) : 0; more.radial = B.path ? (B.path.path === 2 ? "rect" : "circle") : null; }
		if (B && B.type === 5) { for (var hn in AscCommon.global_hatch_offsets) if (AscCommon.global_hatch_offsets[hn] === B.ftype) more.pattern = hn; more.fg = plain(B.fgClr); more.bg = plain(B.bgClr); }
		if (B && B.type === 1) more.tile = !!B.tile;
		var L = s.spPr && s.spPr.effectProps && s.spPr.effectProps.EffectLst || {}, pt = function (e) { return r2((e || 0) / 12700); }, cl = function (k) { if (!k) return 0; plain(k); return Math.round((1 - k.RGBA.A / 255) * 100); }, sd = function (o) { return o ? { color: plain(o.color), clear: cl(o.color), blur: pt(o.blurRad), distance: pt(o.dist), angle: Math.round((o.dir || 0) / 60000), size: o.sx ? Math.round(o.sx / 1000) : 100 } : null; };
		more.shadow = sd(sh); more.inner = sd(L.innerShdw); more.glow = L.glow ? { color: plain(L.glow.color), clear: cl(L.glow.color), size: pt(L.glow.rad) } : null; more.soft = L.softEdge ? pt(L.softEdge.rad) : 0;
		more.reflection = L.reflection ? { clear: Math.round(100 - (L.reflection.stA === null ? 100000 : L.reflection.stA) / 1000), size: Math.round((L.reflection.endPos === null ? 100000 : L.reflection.endPos) / 1000), blur: pt(L.reflection.blurRad), distance: pt(L.reflection.dist) } : null;
		more.three = g.__qoThree && g.__qoThree(s) || null; return JSON.stringify({ more: more, kind: g.__qoContext().object || "shape", fill: fill && fill.fill ? fill.fill.type : 0, color: color(fill), clear: fill && typeof fill.transparent === "number" ? Math.round((1 - fill.transparent / 255) * 100) : 0,
			line: pen && pen.Fill ? color(pen.Fill) : null, width: pen && pen.Fill && color(pen.Fill) ? r2((pen.w || 12700) / 12700) : 0, dash: pen && pen.prstDash || 0, shadow: !!sh, w: r2(s.extX / 25.4), h: r2(s.extY / 25.4), x: r2((s.x || 0) / 25.4), y: r2((s.y || 0) / 25.4), rot: Math.round((s.rot || 0) * 180 / Math.PI) });
	}
	// Effects: { shadow, inner, glow, soft, reflection }, each null to remove it. Lengths in points, angles in degrees, `clear` in percent.
	C.shapeEffects = function (v) {
		var F = AscFormat, E = 12700, pick = function (k) { var c = F.CorrectUniColor(rgb(k.color), null, isCell ? 0 : 1); if (k.clear) { if (!c.Mods) c.setMods(new F.CColorModifiers()); var m = new F.CColorMod(); m.setName("alpha"); m.setVal(Math.round((100 - k.clear) * 1000)); c.addColorMod(m); } return c; };
		var work = function () {
			(controller().selectedObjects || []).forEach(function (s) {
				if (!s.spPr) return; var P = s.spPr.effectProps ? s.spPr.effectProps.createDuplicate() : new F.CEffectProperties(); if (!P.EffectLst) P.EffectLst = new F.CEffectLst(); var L = P.EffectLst;
				if (v.shadow !== undefined) { if (!v.shadow) L.outerShdw = null; else { var o = L.outerShdw = new F.COuterShdw(); o.color = pick(v.shadow); o.blurRad = Math.round(v.shadow.blur * E); o.dist = Math.round(v.shadow.distance * E); o.dir = Math.round(v.shadow.angle * 60000); o.algn = 1; o.rotWithShape = false; if (v.shadow.size && v.shadow.size !== 100) o.sx = o.sy = Math.round(v.shadow.size * 1000); } }
				if (v.inner !== undefined) { if (!v.inner) L.innerShdw = null; else { var n = L.innerShdw = new F.CInnerShdw(); n.color = pick(v.inner); n.blurRad = Math.round(v.inner.blur * E); n.dist = Math.round(v.inner.distance * E); n.dir = Math.round(v.inner.angle * 60000); } }
				if (v.glow !== undefined) { if (!v.glow || !v.glow.size) L.glow = null; else { var w = L.glow = new F.CGlow(); w.color = pick(v.glow); w.rad = Math.round(v.glow.size * E); } }
				if (v.soft !== undefined) { if (!v.soft) L.softEdge = null; else { L.softEdge = new F.CSoftEdge(); L.softEdge.rad = Math.round(v.soft * E); } }
				if (v.reflection !== undefined) { if (!v.reflection) L.reflection = null; else { var r = L.reflection = new F.CReflection(), q = v.reflection; r.blurRad = Math.round((q.blur || 0) * E); r.stA = Math.round((100 - q.clear) * 1000); r.stPos = 0; r.endA = 300; r.endPos = Math.round(q.size * 1000); r.dist = Math.round(q.distance * E); r.dir = 5400000; r.fadeDir = 5400000; r.sx = 100000; r.sy = -100000; r.algn = 1; r.rotWithShape = false; } }
				s.spPr.setEffectPr(P); if (s.handleUpdateFill) s.handleUpdateFill(); if (s.addToRecalculate) s.addToRecalculate();
			});
		};
		if (isCell) { var H = AscCommon.History; H.Create_NewPoint(); H.StartTransaction(); try { work(); } finally { H.EndTransaction(); } controller().startRecalculate(); sheet().objectRender.showDrawingObjects(); }
		else { var d = doc(); d.StartAction(0); try { work(); d.Recalculate(); } finally { d.FinalizeAction(); } }
		g.__qoTouch();
	};
	C.shapeProps = function (v) {
		var p = new Asc.asc_CShapeProperty(), i = new Asc.asc_CImgProperty(), box = false;
		if (v.fill !== undefined || v.clear !== undefined) { var f = v.fill !== undefined ? solid(v.fill) : new Asc.asc_CShapeFill(); if (v.clear !== undefined) f.asc_putTransparent(Math.round(255 * (1 - v.clear / 100))); p.asc_putFill(f); }
		if (v.line !== undefined || v.width !== undefined || v.dash !== undefined) {
			var s = new Asc.asc_CStroke(); if (v.line === null) s.asc_putType(Asc.c_oAscStrokeType.STROKE_NONE); else { s.asc_putType(Asc.c_oAscStrokeType.STROKE_COLOR); if (v.line) s.asc_putColor(rgb(v.line)); }
			if (v.width !== undefined) s.asc_putWidth(v.width * PT); if (v.dash !== undefined) s.asc_putPrstDash(v.dash); p.asc_putStroke(s);
		}
		if (v.shadow !== undefined) { var h = null; if (v.shadow) { h = new Asc.asc_CShadowProperty(); h.putPreset("tl"); } p.asc_putShadow(h); }
		if (v.rot !== undefined) p.asc_putRot(v.rot * Math.PI / 180);
		if (v.w !== undefined || v.h !== undefined) {
			var o = controller().selectedObjects[0], w = v.w !== undefined ? v.w * 25.4 : o.extX, t = v.h !== undefined ? v.h * 25.4 : o.extY;
			if (isSlide) { p.asc_putWidth(w); p.asc_putHeight(t); } else { i.asc_putWidth(w); i.asc_putHeight(t); box = true; }
		}
		if (isSlide && (v.x !== undefined || v.y !== undefined)) { var q = controller().selectedObjects[0]; p.asc_putPosition(new Asc.CPosition({ X: v.x !== undefined ? v.x * 25.4 : q.x, Y: v.y !== undefined ? v.y * 25.4 : q.y })); }
		if (box) { if (isWord) api().ImgApply(i); else api().asc_setGraphicObjectProps(i); } else applyShape(p);
	};
	// The ten theme colors in Office's order, for the color menus.
	g.__qoTheme = function () {
		return JSON.stringify(themeBase().map(function (b, i) {
			return [0, 1, 2, 3, 4, 5].map(function (n) {
				if (isCell) { var k = AscCommonExcel.CorrectAscColor(rgb([0, 0, 0, i * 6 + n])); return [k.getR(), k.getG(), k.getB(), i * 6 + n]; }
				var u = AscFormat.CorrectUniColor(rgb([0, 0, 0, i * 6 + n]), null, 1), t = themeOf(); u.Calculate(t, null, null, null, { R: 0, G: 0, B: 0, A: 255 }, isSlide ? undefined : null); return [u.RGBA.R, u.RGBA.G, u.RGBA.B, i * 6 + n];
			});
		}));
	};
	// How large a millimetre is on screen, so that handles can be grabbed where they are drawn.
	g.__qoScale = function (points) {
		var set = function (d) { if (!d) return; d.GetMMPerDot = function (v) { return v / points; }; d.GetDotsPerMM = function (v) { return v * points; }; };
		if (isCell) { var o = sheet().objectRender; if (o) { o.convertPixToMM = o.controller.convertPixToMM = function (v) { return v / points; }; } } else set(doc().DrawingDocument);
	};

	// What is selected, for choosing which tools to show.
	g.__qoContext = function () {
		var o = { placing: placing, style: !!copied, painter: api().isFormatPainterOn && api().isFormatPainterOn() }, c = controller(), sel = c && c.selectedObjects || [];
		if (placing && !(isCell ? api().isStartAddShape : isWord ? api().isStartAddShape : c && c.checkTrackDrawings && (c.checkTrackDrawings() || c.curState && c.curState.preset !== undefined))) placing = o.placing = false;
		if (sel.length) {
			var t = sel[0].getObjectType ? sel[0].getObjectType() : 0, I = AscDFH;
			o.object = t === I.historyitem_type_ImageShape ? "picture" : t === I.historyitem_type_ChartSpace ? "chart" : t === I.historyitem_type_GraphicFrame ? "table" : "shape"; o.objects = sel.length;
		}
		if (isWord) { var s = doc().GetSelectedElementsInfo(); o.table = !!s.IsInTable(); o.header = doc().GetDocPosType() === AscCommonWord.docpostype_HdrFtr; o.track = !!api().asc_IsTrackRevisions(); o.marks = !!api().ShowParaMarks; o.hyphens = !!api().asc_isAutoHyphenation(); var sp = doc().Get_SectionProps(); if (sp) o.portrait = sp.get_H() >= sp.get_W(); }
		if (isSlide) { var info = c && c.getSelectionState && AscFormat.getTargetTextObject(c); o.table = o.object === "table" || !!(info && info.getObjectType() === AscDFH.historyitem_type_GraphicFrame); var sl = doc().GetCurrentSlide(); o.hidden = !!(sl && sl.show === false); o.text = !!info || sel.some(function (s) { return s.getObjectType && [AscDFH.historyitem_type_ImageShape].indexOf(s.getObjectType()) < 0; }); o.transition = sl && sl.transition ? sl.transition.TransitionType || 0 : 0; }
		if (isCell) { var v = model().getSheetView(); o.gridLines = !v || v.asc_getShowGridLines() !== false; o.headings = !v || v.asc_getShowRowColHeaders() !== false; o.filter = !!model().AutoFilter; o.frozen = !!sheet().topLeftFrozenCell; var po = model().PagePrintOptions; o.printGrid = !!(po && po.asc_getGridLines()); o.printHeadings = !!(po && po.asc_getHeadings()); o.formulas = !!(api().asc_getShowFormulas && api().asc_getShowFormulas()); o.table = !!model().autoFilters.getTableContainActiveCell(model().getSelection().activeCell); }
		if (isWord) { try { var TR = doc().TrackRevisionsManager; o.changes = TR && TR.IsAllChecked() ? Object.keys(TR.Changes).length > 0 : undefined; } catch (e) {} } o.smartArt = !!(g.__qoIsSmartArt && g.__qoIsSmartArt());
		if (g.__qoInk) o.ink = g.__qoInk(); if (isSlide) { var mm = g.__qoMediaChosen && g.__qoMediaChosen(); if (mm) { mm = JSON.parse(mm); o.media = mm.video ? "video" : "audio"; o.mediaStart = mm.start; o.mediaLoop = mm.loop; o.mediaHide = mm.hide; o.mediaMute = mm.mute; } o.master = !!api().asc_IsMasterSlideMode(); o.view = g.__qoViewMode(); o.effects = g.__qoEffectsCopied(); } if (isCell) { var ac = model().getSelection().activeCell; o.pivot = !!model().getPivotTable(ac.col, ac.row); o.locked = !!g.__qoProtected(); o.breaks = api().asc_GetSheetViewType() === 1; o.paged = api().asc_GetSheetViewType() === 2; }
		return o;
	};
	g.__qoTracks = function () {
		var c = controller(), out = [], dd = sheet().objectRender.drawingDocument, old = dd.AutoShapesTrack; if (!c || !c.selectedObjects.length && !c.arrTrackObjects.length) return out;
		c.selectedObjects.forEach(function (s) { var m = s.transform; out.push([0, 0, 0, 0, s.extX, s.extY, s.canRotate && s.canRotate() ? 2 : 0, m.sx, m.shy, m.shx, m.sy, m.tx, m.ty]); });
		c.arrTrackObjects.forEach(function (t) { var b = t.getBounds && t.getBounds(); if (b) out.push([9, 0, b.min_x, b.min_y, b.max_x - b.min_x, b.max_y - b.min_y, 0, 1, 0, 0, 1, 0, 0]); });
		return out;
	};

	g.__qoComments = function () {
		var out = [], add = function (id, text, author, time, solved, where, replies) { out.push({ id: String(id), text: text || "", author: author || "", time: Number(time) || 0, solved: !!solved, where: where || "", replies: (replies || []).map(function (r) { return { text: r.m_sText || r.sText || "", author: r.m_sUserName || r.sUserName || "" }; }) }); };
		if (isWord) { var all = doc().Comments.m_arrCommentsById || doc().Comments.m_aComments; for (var id in all) { var d = all[id].Data; add(id, d.m_sText, d.m_sUserName, d.m_sOOTime || d.m_sTime, d.m_bSolved, d.m_sQuoteText, d.m_aReplies); } }
		else if (isSlide) doc().Slides.forEach(function (s, i) { (s.slideComments ? s.slideComments.comments : []).forEach(function (c) { var d = c.Data; add(c.Id, d.m_sText, d.m_sUserName, d.m_sOOTime || d.m_sTime, d.m_bSolved, "Slide " + (i + 1), d.m_aReplies); }); });
		else model().aComments.forEach(function (c) { add(c.nId, c.sText, c.sUserName, c.sOOTime || c.sTime, c.bSolved, new Asc.Range(c.nCol, c.nRow, c.nCol, c.nRow).getName(), c.aReplies); });
		return JSON.stringify(out);
	};
	C.removeComment = function (id) { api().asc_removeComment(id); };
	C.showComment = function (id) { if (isCell) { var c = model().aComments.filter(function (c) { return c.nId === id; })[0]; if (c) g.__qoSelect(c.nCol, c.nRow, c.nCol, c.nRow, c.nCol, c.nRow); } else api().asc_selectComment(id); };

	g.__qoColorSchemes = function () { return api().getColorSchemes(api().getCurrentTheme()).schemes.map(function (s) { return [s.name || s.get_name()]; }); };
	// Style copy and paste, as Option-Command-C and V do elsewhere on the Mac.
	var copied = null;
	C.copyStyle = function () { if (isCell) { var a = model().getSelection().activeCell, x = model().getRange3(a.row, a.col, a.row, a.col); copied = { font: x.getFont(), xfs: x.getXfs ? x.getXfs() : null }; } else { var d = doc(); copied = { text: d.GetDirectTextPr ? d.GetCalculatedTextPr().Copy() : d.GetCalculatedTextPr().Copy(), para: d.GetCalculatedParaPr().Copy() }; } };
	C.pasteStyle = function () {
		if (!copied || isCell) return; var t = copied.text, p = copied.para, A = api();
		A.put_TextPrBold(!!t.Bold); A.put_TextPrItalic(!!t.Italic); A.put_TextPrUnderline(!!t.Underline); A.put_TextPrStrikeout(!!t.Strikeout); if (t.FontSize) A.put_TextPrFontSize(t.FontSize);
		var n = t.RFonts && t.RFonts.Ascii; if (n && n.Name) A.put_TextPrFontName(n.Name); if (t.Color && !t.Color.Auto) A.put_TextColor(rgb([t.Color.r, t.Color.g, t.Color.b])); if (p && p.Jc !== undefined) A.put_PrAlign(p.Jc);
	};
	// The part of the sheet on screen, in sheet pixels. New charts, pictures and shapes go in its middle.
	g.__qoView = function (x, y, w, h) { if (!isCell) return; var o = sheet().objectRender; o.getContextWidth = function () { return w; }; o.getContextHeight = function () { return h; }; o.getScrollOffset = function () { return { getX: function () { return -x; }, getY: function () { return -y; } }; }; };
	g.__qoOutline = function () {
		if (!isWord) return []; var out = [];
		doc().GetAllParagraphs().forEach(function (p, i) { var l = p.GetOutlineLvl ? p.GetOutlineLvl() : undefined; if (l === undefined || l === null || l > 5) return; var t = p.GetText({ ParaEndToSpace: false }).trim(); if (t) out.push([l, t.slice(0, 120), p.GetId()]); });
		return out;
	};
	C.goToParagraph = function (id) { var p = AscCommon.g_oTableId.Get_ById(id); if (!p) return; doc().RemoveSelection(); p.MoveCursorToStartPos(); p.Document_SetThisElementCurrent(true); doc().Document_UpdateSelectionState(); };
	g.__qoCount = function () {
		var o = { words: 0, characters: 0, all: 0, paragraphs: 0 };
		// As Word counts: the body and tables, not headers and footers. A line break separates words.
		doc().GetAllParagraphs({ OnlyMainDocument: true, All: true }).forEach(function (p) {
			var t = p.GetText({ ParaEndToSpace: false, NewLineSeparator: " ", TabSymbol: " " }).replace(/[\r\n]+/g, " ").replace(/\s+$/, ""); if (!t.trim()) return;
			o.paragraphs++; o.all += t.length; o.characters += t.replace(/\s/g, "").length; o.words += t.trim().split(/\s+/).length;
		});
		return o;
	};
	g.__qoFunctions = function () { return (api().asc_getFormulasInfo() || []).map(function (gr) { return [gr.asc_getGroupName(), gr.asc_getFormulasArray().map(function (f) { return f.asc_getName(); })]; }); };
	// The paragraph being typed in, or null when there is a selection.
	function typing() { if (isCell || isWord && doc().IsSelectionUse()) return null; var p = doc().GetCurrentParagraph(); return p && !p.IsSelectionUse() ? p : null; }
	// The current paragraph up to the caret, or null when text is selected.
	g.__qoBefore = function () {
		var p = typing(); if (!p) return null;
		var state = p.SaveSelectionState(), end = p.Get_ParaContentPos(false, false); p.Selection.Use = true; p.Set_SelectionContentPos(p.Get_StartPos(), end);
		var t = p.GetSelectedText(true, { Numbering: false }); p.LoadSelectionState(state); return (t || "").slice(-400);
	};
	// Replaces text just typed, as an undo step of its own.
	g.__qoCorrect = function (old, now) { var ok = api().asc_correctEnterText(old, now); g.__qoTouch(true); return !!ok; };
	g.__qoWord = function () { var p = typing(); return p ? p.GetCurrentWord() : ""; };
	C.replaceWord = function (v) { var d = doc(); d.StartAction(AscDFH.historydescription_Document_CorrectEnterText); try { d.GetCurrentParagraph().ReplaceCurrentWord(0, v); d.Recalculate(); } finally { d.FinalizeAction(); } };
	g.__qoSpelling = function (on) { if (isCell) return; api().asc_setSpellCheck(on); if (on) { api().asc_restartCheckSpelling(); g.__qoSpellSoon(); } g.__qoTouch(); };
	// The name on comments and tracked changes.
	g.__qoAuthor = function (name) { var i = new Asc.asc_CDocInfo(), u = new Asc.asc_CUserInfo(); u.put_Id(name); u.put_FullName ? u.put_FullName(name) : 0; if (u.asc_putFullName) u.asc_putFullName(name); i.put_UserInfo(u); if (!api().DocInfo) api().DocInfo = i; else api().DocInfo.put_UserInfo(u); };
	// Font of the Normal style in a new document.
	C.defaultFont = function (v) { var s = doc().GetStyles(), n = s.Get(s.GetDefaultParagraph()), t = n.TextPr.Copy(); if (v[0]) { var f = { Name: v[0], Index: -1 }; t.RFonts.Ascii = t.RFonts.HAnsi = t.RFonts.CS = t.RFonts.EastAsia = f; delete t.RFonts.AsciiTheme; delete t.RFonts.HAnsiTheme; } t.FontSize = t.FontSizeCS = v[1]; doc().StartAction(0); try { n.SetTextPr ? n.SetTextPr(t) : n.Set_TextPr(t); s.Document_Get_AllParagraphs; doc().RecalculateFromStart ? doc().RecalculateFromStart() : doc().Recalculate(true); } finally { doc().FinalizeAction(); } };
	g.__qoAddCommands(C);
})(this);
