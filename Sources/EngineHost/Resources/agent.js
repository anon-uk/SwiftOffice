// SwiftOffice: what an assistant can do in a document. Every change is one undo step, and nothing here opens, saves or closes files.
// Uses the engine's own scripting interface. Nothing here is macOS specific.
(function (g) {
	"use strict";
	var kind = native.GetEditorType(), isCell = kind === "spreadsheet", isSlide = kind === "presentation", isWord = !isCell && !isSlide, T = {};
	var api = function () { return g.__qoApi; }, doc = function () { return api().WordControl.m_oLogicDocument; };
	function fail(m) { throw { agent: m }; }
	function list(v) { return Array.isArray(v) ? v : v === undefined || v === null ? [] : [v]; }
	function whole(v, name, low, high) { var n = Number(v); if (!isFinite(n) || Math.floor(n) !== n || n < low || n > high) fail(name + " must be a whole number from " + low + " to " + high + "."); return n; }
	function hex(c, name) { var m = /^#?([0-9a-f]{6})$/i.exec(String(c)); if (!m) fail(name + " must be a color such as #1F4E79."); var n = parseInt(m[1], 16); return [n >> 16, n >> 8 & 255, n & 255]; }
	function edit(fn) {
		var a = api(), out, mark = AscCommon.History.Index, broke = null; a._beforeEvalCommand();
		if (isCell) { var H = AscCommon.History; H.Create_NewPoint(); H.StartTransaction(); try { out = fn(); } catch (e) { broke = e; } H.EndTransaction(); }
		else { var d = doc(); d.StartAction(1); try { out = fn(); d.Recalculate(); } catch (e) { broke = e; } d.FinalizeAction(); }
		a._afterEvalCommand(undefined); g.__qoTouch();
		// Nothing half done is left behind.
		if (broke) { g.__qoAgentBack(mark); throw broke; } return out;
	}

	if (isWord) {
		var D = function () { return Api.GetDocument(); }, clean = function (s) { return String(s).replace(/[\r\n]+$/, ""); };
		var looks = function (p) { for (var i = 0, n = p.GetElementsCount(); i < n; i++) { var r = p.GetElement(i); if (r && r.Run && r.Run.Pr && r.Run.Pr.Copy) return r.Run.Pr.Copy(); } return null; };
		var styleOf = function (name) { var s = D().GetStyle(name); if (!s) { var want = String(name).toLowerCase(); g.__qoStyles().forEach(function (n) { if (n.toLowerCase() === want) s = D().GetStyle(n); }); } if (!s) fail("There is no style called \"" + name + "\". Use one of: " + g.__qoStyles().slice(0, 30).join(", ") + "."); return s; };
		// A paragraph like its neighbour, so new text fits in, unless a style is asked for.
		var make = function (x, near) {
			if (typeof x === "string") x = { text: x }; if (!x || typeof x.text !== "string") fail("Each paragraph needs a \"text\".");
			var p = Api.CreateParagraph(), like = !x.style && near && near.GetClassType() === "paragraph" && !(near.GetStyle && near.GetStyle() && /heading|title|toc/i.test(near.GetStyle().GetName())) ? near : null; if (like && like.Paragraph && like.Paragraph.Pr) p.Paragraph.Set_Pr(like.Paragraph.Pr.Copy());
			if (x.style) p.SetStyle(styleOf(x.style)); if (x.list === "bullet" || x.list === "number") p.SetNumbering(x.num.GetLevel(0));
			put(p, x.text, like ? looks(like) : null); return p;
		};
		// **bold** and *italic* inside the text are understood.
		var put = function (p, text, pr) {
			clean(text).split(/(\*\*[^*]+\*\*|\*[^*\s][^*]*\*)/).forEach(function (t) { if (!t) return; var b = /^\*\*[^*]+\*\*$/.test(t), i = !b && /^\*[^*]+\*$/.test(t), r = p.AddText(b ? t.slice(2, -2) : i ? t.slice(1, -1) : t); if (pr && r.Run) r.Run.Set_Pr(pr.Copy()); if (b) r.SetBold(true); if (i) r.SetItalic(true); });
		};
		T.read = function (v) {
			var d = D(), n = d.GetElementsCount(), a = v.from === undefined ? 0 : whole(v.from, "from", 0, Math.max(0, n - 1)), b = v.to === undefined ? Math.min(n - 1, a + 199) : whole(v.to, "to", a, Math.max(a, n - 1)), out = [];
			for (var i = a; i <= b; i++) {
				var e = d.GetElement(i), t = e.GetClassType();
				if (t === "paragraph") { var s = e.GetStyle && e.GetStyle(), num = e.GetNumbering && e.GetNumbering(); out.push("[" + i + "] (" + (s ? s.GetName() : "Normal") + (num ? ", list" : "") + ") " + clean(e.GetText({ Numbering: false }))); }
				else if (t === "table") { out.push("[" + i + "] (Table)"); for (var r = 0; r < e.GetRowsCount(); r++) { var row = e.GetRow(r), c = []; for (var k = 0; k < row.GetCellsCount(); k++) c.push(clean(row.GetCell(k).GetContent().GetText ? row.GetCell(k).GetContent().GetText() : "").replace(/[\r\n\t]+/g, " ").trim()); out.push("    | " + c.join(" | ") + " |"); } }
				else out.push("[" + i + "] (" + t + ")");
			}
			return { text: out.join("\n"), total: n, from: a, to: b, cursor: Math.min(n - 1, doc().CurPos.ContentPos), selected: String(g.__qoSelectedText() || "").slice(0, 4000), styles: g.__qoStyles().slice(0, 40) };
		};
		T.insert_paragraphs = function (v) {
			var d = D(), n = d.GetElementsCount(), at = v.after === undefined ? n - 1 : whole(v.after, "after", -1, n - 1), l = list(v.paragraphs); if (!l.length) fail("Give at least one paragraph.");
			if (v.after === undefined && n > 1 && d.GetElement(n - 1).GetClassType() === "paragraph" && !clean(d.GetElement(n - 1).GetText())) at = n - 2;
			return edit(function () { var near = d.GetElement(Math.max(0, at)), nums = {}; l.forEach(function (x, i) { if (x && x.list) x.num = nums[x.list] || (nums[x.list] = d.CreateNumbering(x.list === "bullet" ? "bullet" : "numbered")); d.AddElement(at + 1 + i, make(x, near)); }); return { inserted: l.length, first: at + 1 }; });
		};
		T.replace_paragraphs = function (v) {
			var d = D(), n = d.GetElementsCount(), a = whole(v.from, "from", 0, n - 1), b = v.to === undefined ? a : whole(v.to, "to", a, n - 1), l = list(v.paragraphs);
			return edit(function () {
				var i, near = d.GetElement(a), nums = {}, made = l.map(function (x, k) { if (x && x.list) x.num = nums[x.list] || (nums[x.list] = d.CreateNumbering(x.list === "bullet" ? "bullet" : "numbered")); var old = a + k <= b ? d.GetElement(a + k) : near; return make(x, old); });
				made.forEach(function (p, k) { d.AddElement(b + 1 + k, p); }); for (i = b; i >= a; i--) { if (d.GetElementsCount() < 2) break; var e = d.GetElement(i); if (e.Delete) e.Delete(); else d.RemoveElement(i); }
				return { removed: b - a + 1, inserted: made.length };
			});
		};
		T.format_paragraphs = function (v) {
			var d = D(), n = d.GetElementsCount(), a = whole(v.from, "from", 0, n - 1), b = v.to === undefined ? a : whole(v.to, "to", a, n - 1), c = v.color === undefined ? null : hex(v.color, "color");
			return edit(function () {
				for (var i = a; i <= b; i++) { var p = d.GetElement(i); if (p.GetClassType() !== "paragraph") continue;
					if (v.style) p.SetStyle(styleOf(v.style)); if (v.align) p.SetJc({ left: "left", center: "center", right: "right", justify: "both" }[v.align] || fail("align must be left, center, right or justify."));
					if (v.bold !== undefined) p.SetBold(!!v.bold); if (v.italic !== undefined) p.SetItalic(!!v.italic); if (v.underline !== undefined) p.SetUnderline(!!v.underline); if (v.size !== undefined) p.SetFontSize(Math.round(Number(v.size) * 2)); if (v.font) p.SetFontFamily(String(v.font)); if (c) p.SetColor(c[0], c[1], c[2], false);
					if (v.line_spacing !== undefined) p.SetSpacingLine(Math.round(240 * Number(v.line_spacing)), "auto"); if (v.space_after !== undefined) p.SetSpacingAfter(Math.round(20 * Number(v.space_after))); if (v.space_before !== undefined) p.SetSpacingBefore(Math.round(20 * Number(v.space_before))); }
				return { formatted: b - a + 1 };
			});
		};
		T.insert_table = function (v) {
			var d = D(), n = d.GetElementsCount(), at = v.after === undefined ? n - 1 : whole(v.after, "after", -1, n - 1), rows = list(v.rows).map(list), w = rows.reduce(function (m, r) { return Math.max(m, r.length); }, 0); if (!w) fail("Give the rows of the table."); if (rows.length > 500 || w > 60) fail("That table is too large.");
			return edit(function () {
				var t = Api.CreateTable(rows.length, w), s = d.GetStyle("Table Grid"); if (s) t.SetStyle(s); t.SetWidth("percent", 100);
				rows.forEach(function (r, i) { r.forEach(function (x, k) { var p = t.GetRow(i).GetCell(k).GetContent().GetElement(0); put(p, x === null || x === undefined ? "" : String(x)); if (i === 0 && v.header !== false) p.SetBold(true); }); }); d.AddElement(at + 1, t); return { at: at + 1, rows: rows.length, columns: w };
			});
		};
	}
	if (!isCell) T.replace_text = function (v) {
		if (!v.find) fail("Say what to find."); var before = Number(g.__qoFind(String(v.find), true, !!v.match_case)) || 0; g.__qoEndFind(); if (!before) return { replaced: 0 };
		g.__qoReplaceAll(String(v.find), String(v.replace === undefined ? "" : v.replace), !!v.match_case); g.__qoTouch(); return { replaced: before };
	};

	if (isCell) {
		var sheetOf = function (v) { if (!v.sheet) return Api.GetActiveSheet(); var s = Api.GetSheet(String(v.sheet)); if (!s) fail("There is no sheet called \"" + v.sheet + "\". The sheets are: " + Api.GetSheets().map(function (x) { return x.GetName(); }).join(", ") + "."); return s; };
		var rangeOf = function (s, a, name) { if (!/^\$?[A-Za-z]{1,3}\$?\d{1,7}(:\$?[A-Za-z]{1,3}\$?\d{1,7})?$/.test(String(a))) fail(name + " must be cells such as B2 or A1:D10."); var r = s.GetRange(String(a)); if (!r) fail("Those cells could not be used."); return r; };
		var model = function (s) { return s.worksheet; };
		// The last row and column that hold something.
		var filled = function (m) { var r = 0, c = 0; m.getRange3(0, 0, Math.max(0, m.getRowsCount() - 1), Math.max(0, m.getColsCount() - 1))._foreachNoEmpty(function (x) { if (x && !x.isNullText()) { r = Math.max(r, x.nRow); c = Math.max(c, x.nCol); } }); return { r: r, c: c }; };
		T.read = function (v) {
			var s = sheetOf(v), m = model(s), used = filled(m), b = v.range ? rangeOf(s, v.range, "range").range.bbox : { r1: 0, c1: 0, r2: Math.min(used.r, 199), c2: Math.min(used.c, 25) }, lines = [], forms = [], name = function (c) { var t = ""; c++; while (c) { t = String.fromCharCode(65 + (c - 1) % 26) + t; c = Math.floor((c - 1) / 26); } return t; };
			var r2 = Math.min(b.r2, used.r), c2 = Math.min(b.c2, used.c); if ((r2 - b.r1 + 1) * (c2 - b.c1 + 1) > 8000) fail("That is more than 8,000 cells. Read a smaller range.");
			var head = []; for (var c = b.c1; c <= c2; c++) head.push(name(c)); lines.push("\t" + head.join("\t"));
			for (var r = b.r1; r <= r2; r++) { var row = []; for (c = b.c1; c <= c2; c++) { var x = m.getRange3(r, c, r, c), f = x.getFormula(); row.push(String(x.getValueWithFormat()).replace(/[\t\r\n]+/g, " ")); if (f && forms.length < 400) forms.push(name(c) + (r + 1) + " =" + f); } lines.push((r + 1) + "\t" + row.join("\t")); }
			return { sheet: s.GetName(), sheets: Api.GetSheets().map(function (x) { return x.GetName(); }), used: "A1:" + name(used.c) + (used.r + 1), selected: (function () { var q = api().wb.getWorksheet().model.getSelection().getLast(); return q.getName(); })(), text: lines.join("\n"), formulas: forms };
		};
		var guard = function (s) { if (model(s).getSheetProtection && model(s).getSheetProtection()) fail("The sheet \"" + s.GetName() + "\" is protected. The user can turn that off with Review > Protect Sheet."); };
		T.write_cells = function (v) {
			var s = sheetOf(v); guard(s); var rows = list(v.values).map(list), at = rangeOf(s, v.start, "start").range.bbox, n = 0; if (!rows.length) fail("Give the values, as rows of cells."); if (rows.reduce(function (a, r) { return a + r.length; }, 0) > 20000) fail("That is more than 20,000 cells. Write them in parts.");
			return edit(function () { rows.forEach(function (r, i) { r.forEach(function (x, k) { if (x === null) return; model(s).getRange3(at.r1 + i, at.c1 + k, at.r1 + i, at.c1 + k).setValue(typeof x === "boolean" ? (x ? "TRUE" : "FALSE") : String(x)); n++; }); }); return { written: n }; });
		};
		T.format_cells = function (v) {
			var s = sheetOf(v); guard(s); var r = rangeOf(s, v.range, "range"), c = v.color === undefined ? null : hex(v.color, "color"), f = v.fill === undefined ? null : hex(v.fill, "fill");
			return edit(function () {
				if (v.bold !== undefined) r.SetBold(!!v.bold); if (v.italic !== undefined) r.SetItalic(!!v.italic); if (v.size !== undefined) r.SetFontSize(Number(v.size)); if (v.font) r.SetFontName(String(v.font)); if (c) r.SetFontColor(Api.CreateColorFromRGB(c[0], c[1], c[2])); if (f) r.SetFillColor(Api.CreateColorFromRGB(f[0], f[1], f[2]));
				if (v.number_format) r.SetNumberFormat(String(v.number_format)); if (v.wrap !== undefined) r.SetWrap(!!v.wrap); if (v.align) { if (["left", "center", "right"].indexOf(v.align) < 0) fail("align must be left, center or right."); r.SetAlignHorizontal(v.align); } if (v.column_width !== undefined) r.SetColumnWidth(Number(v.column_width)); if (v.fit_columns) r.AutoFit(false, true);
				if (v.borders) ["Top", "Bottom", "Left", "Right", "InsideHorizontal", "InsideVertical"].forEach(function (x) { r.SetBorders(x, "Thin", Api.CreateColorFromRGB(128, 128, 128)); }); return { formatted: String(v.range) };
			});
		};
		// Works out a formula without changing anything.
		T.calculate = function (v) {
			var s = sheetOf(v), f = String(v.formula).trim().replace(/^=/, ""), p = new AscCommonExcel.parserFormula(f, null, model(s)), res = new AscCommonExcel.ParseResult([]), x, one = function (y) { return y && y.getValue ? String(y.getValue()) : String(y && y.value !== undefined && y.value !== null ? y.value : ""); };
			if (!p.parse(false, true, res)) fail("\"=" + f + "\" is not a formula that can be worked out."); x = p.calculate(); if (!x) fail("\"=" + f + "\" gives nothing.");
			if (x.getMatrix || x.type === AscCommonExcel.cElementType.array || x.type === AscCommonExcel.cElementType.cellsRange) { var m = x.getMatrix(); if (Array.isArray(m) && Array.isArray(m[0]) && Array.isArray(m[0][0])) m = m[0]; var t = m.slice(0, 200).map(function (r) { return r.map(one).join("\t"); }).join("\n"); return { formula: "=" + f, value: t.slice(0, 6000) }; }
			if (x.type === AscCommonExcel.cElementType.cell || x.type === AscCommonExcel.cElementType.cell3D) x = x.getValue(); return { formula: "=" + f, value: one(x), number: x.type === AscCommonExcel.cElementType.number };
		};
		T.add_sheet = function (v) { var n = String(v.name || "").trim(); if (!n || n.length > 31 || /[\\\/?*\[\]:]/.test(n)) fail("A sheet name has 1 to 31 characters and none of \\ / ? * [ ] :"); if (Api.GetSheet(n)) fail("There already is a sheet called \"" + n + "\"."); g.__qoCommand("addSheet", n); return { sheet: n }; };
		// The chart goes to the right of everything on the sheet, never over it.
		T.add_chart = function (v) {
			var s = sheetOf(v); guard(s); var types = { column: "bar", bar: "horizontalBar", line: "lineNormal", pie: "pie", area: "area", scatter: "scatter" }, r = rangeOf(s, v.range, "range"), b = r.range.bbox, used = filled(model(s)), at = Math.max(used.c, b.c2) + 2; if (!types[v.type]) fail("type must be column, bar, line, pie, area or scatter.");
			var q = "'" + s.GetName().replace(/'/g, "''") + "'!" + r.GetAddress(true, true, "xlA1", false), head = b.c2 === b.c1 + 1 ? model(s).getRange3(b.r1, b.c2, b.r1, b.c2).getValueWithFormat() : "";
			edit(function () { var c = s.AddChart(q, b.r2 - b.r1 < b.c2 - b.c1, types[v.type], 2, 130 * 36000, 76 * 36000, at, 0, b.r1, 0); if (!c) fail("Those cells do not make a chart."); if (v.title || head) c.SetTitle(String(v.title || head), 14); }); return { chart: v.type, beside_column: at };
		};
		T.replace_text = function (v) { if (!v.find) fail("Say what to find."); guard(Api.GetActiveSheet()); g.__qoCommand("replaceAll", { find: String(v.find), replace: String(v.replace === undefined ? "" : v.replace), matchCase: !!v.match_case }); return { replaced: g.__qoReplaced() }; };
	}

	if (isSlide) {
		var P = function () { return Api.GetPresentation(); }, words = function (o) { var c = o.GetDocContent && o.GetDocContent() || o.GetContent && o.GetContent(); if (!c || !c.GetElementsCount) return null; var t = []; for (var i = 0; i < c.GetElementsCount(); i++) { var e = c.GetElement(i); if (e && e.GetText) t.push(String(e.GetText({ Numbering: false })).replace(/[\r\n]+$/, "")); } return t.join("\n"); };
		var role = function (o) { var p = o.GetPlaceholder && o.GetPlaceholder(); return p ? String(p.GetType()) : ""; }, isTitle = function (o) { return /title/i.test(role(o)) && !/sub/i.test(role(o)); }, isBody = function (o) { return /body|obj|subTitle|^$|unknown/i.test(role(o)) && !!(o.GetPlaceholder && o.GetPlaceholder()); };
		var fill = function (o, lines, like) { var c = o.GetDocContent ? o.GetDocContent() : o.GetContent(); c.RemoveAllElements(); lines.forEach(function (t, i) { var p = i === 0 ? c.GetElement(0) : Api.CreateParagraph(); p.AddText(String(t)); if (like) like(p); if (i) c.Push(p); }); };
		var size = function () { return [P().GetWidth(), P().GetHeight()]; };
		// Where the layout has no place for the text, a plain box is made for it.
		var box = function (s, x, y, w, h, lines, pt, bold, dots) { var q = size(), o = Api.CreateShape("rect", Math.round(q[0] * w), Math.round(q[1] * h), Api.CreateNoFill(), Api.CreateStroke(0, Api.CreateNoFill())); o.SetPosition(Math.round(q[0] * x), Math.round(q[1] * y)); o.SetVerticalTextAlign(bold ? "bottom" : "top"); fill(o, lines, function (p) { p.SetJc("left"); var n = p.GetElementsCount(); for (var i = 0; i < n; i++) { var r = p.GetElement(i); if (r && r.SetFontSize) { r.SetFontSize(pt * 2); r.SetBold(!!bold); r.SetFill(Api.CreateSolidFill(Api.CreateRGBColor(38, 38, 38))); } } if (dots) p.SetBullet(Api.CreateBullet("•")); }); s.AddObject(o); return o; };
		var write = function (s, v) {
			var all = s.GetAllDrawings(), title = all.filter(isTitle)[0], body = all.filter(function (o) { return isBody(o) && !isTitle(o); })[0];
			if (v.title !== undefined) { if (title) fill(title, [v.title]); else box(s, 0.06, 0.06, 0.88, 0.16, [v.title], 36, true); }
			if (v.bullets !== undefined) { var l = list(v.bullets).map(String); if (body) fill(body, l); else box(s, 0.06, 0.26, 0.88, 0.64, l, 22, false, l.length > 1); }
		};
		T.read = function (v) {
			var p = P(), n = p.GetSlidesCount(), a = v.from === undefined ? 1 : whole(v.from, "from", 1, n), b = v.to === undefined ? Math.min(n, a + 49) : whole(v.to, "to", a, n), out = [];
			for (var i = a; i <= b; i++) { var s = p.GetSlideByIndex(i - 1); out.push("Slide " + i); s.GetAllDrawings().forEach(function (o, k) { var t = words(o); out.push("  [" + k + "] " + (isTitle(o) ? "title" : role(o) || o.GetClassType()) + (t ? ": " + t.replace(/\n/g, "\n      ") : "")); }); var m = g.__qoNotesOf(i - 1); if (m) out.push("  notes: " + m.replace(/\r\n?|\n/g, "\n      ")); }
			return { text: out.join("\n"), slides: n, current: doc().CurPage + 1 };
		};
		T.add_slide = function (v) {
			var p = P(), n = p.GetSlidesCount(), at = v.after === undefined ? n : whole(v.after, "after", 0, n); if (v.title === undefined && v.bullets === undefined) fail("Give the slide a title or bullets.");
			edit(function () {
				var m = p.GetMaster(0), best = null, L = m.GetLayoutsCount(), want = v.bullets === undefined ? /^title slide|section header|title only/i : /title and content|title, content|title & content/i; for (var i = 0; i < L; i++) if (want.test(m.GetLayout(i).GetName())) { best = m.GetLayout(i); break; }
				var s = Api.CreateSlide(); p.AddSlide(s, at); if (best) s.ApplyLayout(best); write(s, v);
				if (v.notes) { doc().Recalculate(); g.__qoGoto(at); g.__qoPutNotes(String(v.notes)); }
			});
			g.__qoGoto(at); return { slide: at + 1, slides: p.GetSlidesCount() };
		};
		T.edit_slide = function (v) {
			var p = P(), i = whole(v.slide, "slide", 1, p.GetSlidesCount()), s = p.GetSlideByIndex(i - 1), l = s.GetAllDrawings(), o = v.object === undefined ? null : l[whole(v.object, "object", 0, Math.max(0, l.length - 1))]; if (o && words(o) === null) fail("That object holds no text.");
			if (v.title === undefined && v.bullets === undefined && v.notes === undefined && v.text === undefined) fail("Say what to change: title, bullets, notes, or object and text."); if (v.text !== undefined && !o) fail("Give the number of the object the text is for.");
			edit(function () { if (o && v.text !== undefined) fill(o, String(v.text).split("\n")); if (v.title !== undefined || v.bullets !== undefined) write(s, v); if (v.notes !== undefined) { g.__qoGoto(i - 1); g.__qoPutNotes(String(v.notes)); } }); g.__qoGoto(i - 1); return { slide: i };
		};
		T.delete_slide = function (v) { var n = P().GetSlidesCount(), i = whole(v.slide, "slide", 1, n); if (n < 2) fail("A presentation keeps at least one slide."); g.__qoGoto(i - 1); g.__qoCommand("deleteSlide"); return { slides: P().GetSlidesCount() }; };
	}
	// Where the document is in its undo history, and a way back there, so everything one request did can be undone together.
	g.__qoAgentMark = function () { return AscCommon.History.Index; };
	g.__qoAgentBack = function (to) { var H = AscCommon.History, n = 0; while (H.Index > to && H.Can_Undo() && n++ < 500) g.__qoCommand("undo"); return n; };
	T.undo = function () { if (!AscCommon.History.Can_Undo()) fail("There is nothing to undo."); g.__qoCommand("undo"); return { undone: true }; };

	// Runs one tool and answers with JSON: { ok, result } or { ok: false, error }.
	g.__qoAgent = function (name, json) {
		if (!T[name]) return JSON.stringify({ ok: false, error: "\"" + name + "\" does not work in a " + kind + "." });
		try { return JSON.stringify({ ok: true, result: T[name](JSON.parse(json || "{}")) }); }
		catch (e) { if (!e || !e.agent) native.ConsoleLog("agent " + name + ": " + e + " " + (e && e.stack || "").split("\n").slice(0, 4).join(" < ")); return JSON.stringify({ ok: false, error: e && e.agent || "That could not be done in this document." }); }
	};
	g.__qoAgentTools = function () { return Object.keys(T); };
})(this);
