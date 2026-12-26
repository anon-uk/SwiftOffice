import AppKit
import EngineHost
import SwiftUI

// MARK: labels and envelopes
/// Sheets of labels by their well-known numbers. Sizes in inches.
struct LabelSheet: Identifiable, Hashable {
    let name: String, columns, rows: Int, width, height, left, top, gap: Double; var a4 = false; var id: String { name }
    static let all = [LabelSheet(name: "5160 Address, 30 per page", columns: 3, rows: 10, width: 2.625, height: 1, left: 0.1875, top: 0.5, gap: 0.125), LabelSheet(name: "5161 Address, 20 per page", columns: 2, rows: 10, width: 4, height: 1, left: 0.1563, top: 0.5, gap: 0.1875), LabelSheet(name: "5162 Address, 14 per page", columns: 2, rows: 7, width: 4, height: 1.3333, left: 0.1563, top: 0.8333, gap: 0.1875),
        LabelSheet(name: "5163 Shipping, 10 per page", columns: 2, rows: 5, width: 4, height: 2, left: 0.1563, top: 0.5, gap: 0.1875), LabelSheet(name: "5164 Shipping, 6 per page", columns: 2, rows: 3, width: 4, height: 3.3333, left: 0.1563, top: 0.5, gap: 0.1875), LabelSheet(name: "5167 Return Address, 80 per page", columns: 4, rows: 20, width: 1.75, height: 0.5, left: 0.2813, top: 0.5, gap: 0.3125),
        LabelSheet(name: "L7160 Address, 21 per page (A4)", columns: 3, rows: 7, width: 2.5, height: 1.5, left: 0.2835, top: 0.5945, gap: 0.0984, a4: true), LabelSheet(name: "L7163 Address, 14 per page (A4)", columns: 2, rows: 7, width: 3.9016, height: 1.5, left: 0.185, top: 0.5945, gap: 0.0984, a4: true), LabelSheet(name: "L7159 Address, 24 per page (A4)", columns: 3, rows: 8, width: 2.5, height: 1.3346, left: 0.2559, top: 0.5157, gap: 0.0984, a4: true)]
    /// A script for the engine that makes the table, one text for each label.
    func script(_ texts: [String]) -> String {
        let page = columns * rows, count = max(1, (texts.count + page - 1) / page) * page, total = count / columns, gaps = gap > 0.01, cells = gaps ? columns * 2 - 1 : columns, tw = { (v: Double) in Int((v * 1440).rounded()) }
        let list = String(decoding: (try? JSONSerialization.data(withJSONObject: texts)) ?? Data("[]".utf8), as: UTF8.self)
        return """
        (function () {
            var d = Api.GetDocument(), s = d.GetFinalSection(), T = \(list), t = Api.CreateTable(\(total), \(cells));
            s.SetPageSize(\(a4 ? "11906, 16838" : "12240, 15840")); s.SetPageMargins(\(tw(left)), \(tw(top)), 0, 0); s.SetHeaderDistance(0); s.SetFooterDistance(0); t.SetTableLayout("fixed"); t.SetWidth("twips", \(tw(Double(columns) * width + Double(columns - 1) * (gaps ? gap : 0))));
            for (var r = 0; r < \(total); r++) { var row = t.GetRow(r); row.Row.Set_Height(\(height * 25.4), Asc.linerule_Exact);
                for (var c = 0; c < \(cells); c++) { var cell = row.GetCell(c), label = \(gaps ? "c % 2 === 0" : "true"); cell.SetWidth("twips", label ? \(tw(width)) : \(tw(max(gap, 0.01)))); if (!label) continue; cell.SetVerticalAlign("center"); cell.SetCellMarginLeft(115); cell.SetCellMarginRight(60);
                    var text = T[r * \(columns) + \(gaps ? "c / 2" : "c")]; if (!text) continue; text.split("\\n").forEach(function (l, i) { var p = i ? Api.CreateParagraph() : cell.GetContent().GetElement(0); p.AddText(l); p.SetSpacingAfter(0); p.SetSpacingLine(240, "auto"); if (i) cell.GetContent().Push(p); }); } }
            d.RemoveAllElements(); d.Push(t); var last = Api.CreateParagraph(); last.SetSpacingLine(20, "exact"); last.SetSpacingAfter(0); d.Push(last); while (d.GetElement(0).GetClassType() !== "table") d.RemoveElement(0);
        })();
        """
    }
}
extension MergeState { }
extension EditorWindow {
    private func find(_ l: [String]) -> String? { editor.merge.fields.first { n in l.contains(n.lowercased().filter(\.isLetter)) } }
    /// The lines of an address, from whichever columns the list has.
    var addressLines: [[String]] {
        let name = [find(["title"]), find(["firstname", "first", "givenname"]), find(["lastname", "last", "surname", "familyname"])].compactMap { $0 }
        return [name.isEmpty ? [find(["name", "fullname"])].compactMap { $0 } : name, [find(["company", "organization", "organisation"])].compactMap { $0 }, [find(["address", "street", "addressline", "streetaddress"])].compactMap { $0 }, [find(["city", "town"]), find(["state", "province", "region", "county"]), find(["zip", "zipcode", "postcode", "postalcode"])].compactMap { $0 }, [find(["country"])].compactMap { $0 }].filter { !$0.isEmpty }
    }
    func addressBlock() {
        let l = addressLines; guard !l.isEmpty else { editor.message = "This list has no columns that look like an address. Use Insert Merge Field instead."; return }
        for (i, line) in l.enumerated() { if i > 0 { editor.send("__qoKey", 13, 0) }; for (j, f) in line.enumerated() { if j > 0 { editor.type(" ") }; run("mergeField", f) } }; focus()
    }
    /// Opens a new document and runs a script in it, as for labels and envelopes.
    func make(_ script: String, _ failed: String) {
        OfficeDocument.new(.document, from: nil) { [weak self] d, _ in guard let w = d?.windowControllers.first as? EditorWindow, w.editor.macro(script) == nil else { self?.editor.message = failed; return } }
    }
}
extension Dialogs {
    static func labels(_ w: EditorWindow) { show("Labels", over: w.window) { LabelDialog(text: w.editor.merge.count > 0 ? w.addressLines.map { $0.map { "«\($0)»" }.joined(separator: " ") }.joined(separator: "\n") : "", window: w, done: $0) } }
    static func envelope(_ w: EditorWindow) { show("Envelopes", over: w.window) { EnvelopeDialog(to: w.editor.selectedText.trimmingCharacters(in: .whitespacesAndNewlines), window: w, done: $0) } }
    static func recordMacro(_ w: EditorWindow) { if w.editor.recording { w.editor.record(nil) } else { w.ask("Record Macro", "Macro name", "Macro \(Int.random(in: 100...999))") { w.editor.record($0) } } }
}
private struct LabelDialog: View {
    @State var text: String
    @State private var sheet = LabelSheet.all[0]
    @State private var each = 0
    let window: EditorWindow, done: () -> Void
    private func ok() {
        let rows = window.editor.merge.count > 0 && each == 0 ? (try? JSONSerialization.jsonObject(with: Data(((try? window.editor.host.call("__qoMergeRows").toString()) ?? "[]").utf8))) as? [[String: String]] ?? [] : []
        let texts = rows.isEmpty ? Array(repeating: text, count: each == 2 ? 1 : sheet.columns * sheet.rows) : rows.map { r in r.reduce(text) { $0.replacingOccurrences(of: "«\($1.key)»", with: $1.value) }.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n") }
        done(); window.make(sheet.script(texts), "The labels could not be made.")
    }
    var body: some View {
        let list = window.editor.merge.count > 0
        Frame(width: 430, ok: ok, cancel: done) { VStack(alignment: .leading, spacing: 10) {
            Line("Label sheet:", 90) { Picker("", selection: $sheet) { ForEach(LabelSheet.all) { Text($0.name).tag($0) } }.labelsHidden() }; Text("Text on the label:")
            TextEditor(text: $text).font(.system(size: 13)).frame(height: 110).border(.secondary.opacity(0.3))
            if list { Menu("Insert Field") { ForEach(window.editor.merge.fields, id: \.self) { n in Button(n) { text += "«\(n)»" } } }.fixedSize() }
            Picker("", selection: $each) { if list { Text("One for each of the \(window.editor.merge.count) recipients").tag(0) }; Text("A full page of the same label").tag(1); Text("One label").tag(2) }.pickerStyle(.radioGroup).labelsHidden().onAppear { if !list { each = 1 } }
        } }
    }
}
private struct EnvelopeDialog: View {
    @State var to: String
    @AppStorage("returnAddress") private var from = ""
    @State private var size = 0
    private let sizes: [(String, Double, Double)] = [("Size 10 (4 1/8 x 9 1/2 in)", 9.5, 4.125), ("Size 6 3/4 (3 5/8 x 6 1/2 in)", 6.5, 3.625), ("Monarch (3 7/8 x 7 1/2 in)", 7.5, 3.875), ("DL (110 x 220 mm)", 8.661, 4.331), ("C5 (162 x 229 mm)", 9.016, 6.378), ("C6 (114 x 162 mm)", 6.378, 4.488)]
    let window: EditorWindow, done: () -> Void
    private func ok() {
        let s = sizes[size], json = { (t: String) in String(decoding: (try? JSONSerialization.data(withJSONObject: t.split(separator: "\n", omittingEmptySubsequences: false).map(String.init))) ?? Data("[]".utf8), as: UTF8.self) }
        done(); window.make("""
        (function () { var d = Api.GetDocument(), s = d.GetFinalSection(); s.SetPageSize(\(Int(s.1 * 1440)), \(Int(s.2 * 1440)), false); s.SetPageMargins(400, 360, 400, 360); s.SetHeaderDistance(0); s.SetFooterDistance(0); d.RemoveAllElements();
            var put = function (l, left, gap) { l.forEach(function (x, i) { var p = Api.CreateParagraph(); p.AddText(x); p.SetSpacingAfter(0); p.SetSpacingLine(240, "auto"); if (left) p.SetIndLeft(left); if (!i && gap) p.SetSpacingBefore(gap); d.Push(p); }); }; var a = \(json(from)); put(a, 0, 0); put(\(json(to)), \(Int(s.1 * 1440 * 0.42)), Math.max(240, \(Int(s.2 * 1440 * 0.42)) - a.length * 290)); if (d.GetElementsCount() > a.length + 1 && !d.GetElement(0).GetText().trim() && a[0]) d.RemoveElement(0); })();
        """, "The envelope could not be made.")
    }
    var body: some View { Frame(width: 430, ok: ok, cancel: done) { VStack(alignment: .leading, spacing: 8) {
        Text("Delivery address:"); TextEditor(text: $to).frame(height: 90).border(.secondary.opacity(0.3)); Text("Return address:"); TextEditor(text: $from).frame(height: 70).border(.secondary.opacity(0.3))
        Line("Envelope:", 90) { Picker("", selection: $size) { ForEach(sizes.indices, id: \.self) { Text(sizes[$0].0).tag($0) } }.labelsHidden() }
    }.font(.system(size: 13)) } }
}

// MARK: macros: running with a limit, and recording
extension Editor {
    /// Runs a script and gives what went wrong, or nil. One that does not end is stopped.
    func macro(_ code: String) -> String? { macroTest(code, 20) }
    func macroTest(_ code: String, _ limit: Double) -> String? {
        var out = "It could not run."; let stopped = host.limited(limit) { out = (try? self.host.call("__qoRunMacro", code).toString()) ?? out }
        if stopped { _ = try? host.call("__qoMacroStopped"); out = "It ran for \(Int(limit)) seconds without finishing, so it was stopped and what it did was undone." }
        refresh(); return out.isEmpty ? nil : out
    }
    struct VbaResult: Decodable { var out = "", wrong = "" }
    /// Runs one Sub from the file's Visual Basic. Gives what it printed and what went wrong.
    func visualBasic(_ module: String, _ name: String, limit: Double = 20) -> VbaResult {
        host.ask = { text, buttons, title in
            let a = NSAlert(), sets: [[(String, Int)]] = [[("OK", 1)], [("OK", 1), ("Cancel", 2)], [("Abort", 3), ("Retry", 4), ("Ignore", 5)], [("Yes", 6), ("No", 7), ("Cancel", 2)], [("Yes", 6), ("No", 7)], [("Retry", 4), ("Cancel", 2)]], l = sets[min(5, buttons & 7)]
            a.messageText = title.isEmpty ? "Macro" : String(title.prefix(200)); a.informativeText = String(text.prefix(2000)); a.alertStyle = buttons & 0x70 == 16 ? .critical : .informational; l.forEach { a.addButton(withTitle: $0.0) }; return l[min(l.count - 1, max(0, a.runModal().rawValue - 1000))].1
        }
        host.answer = { text, title, start in
            let a = NSAlert(), f = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24)); a.messageText = title.isEmpty ? "Macro" : String(title.prefix(200)); a.informativeText = String(text.prefix(2000)); f.stringValue = start; a.accessoryView = f; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel"); a.window.initialFirstResponder = f; return a.runModal() == .alertFirstButtonReturn ? f.stringValue : ""
        }
        defer { host.ask = nil; host.answer = nil }
        var r = VbaResult(wrong: "It could not run."); let stopped = host.limited(limit) { if let j = try? self.host.call("__qoRunVba", module, name).toString(), let v = try? JSONDecoder().decode(VbaResult.self, from: Data(j.utf8)) { r = v } }
        if stopped { _ = try? host.call("__qoMacroStopped"); r.wrong = "It ran for \(Int(limit)) seconds without finishing, so it was stopped and what it did was undone." }
        refresh(); return r
    }
    func record(_ name: String?) { command("macroRecord", name ?? NSNull()); recording = name != nil; if name == nil { notice = nil } }
}

// MARK: SmartArt
struct SmartArtInfo: Decodable, Equatable { struct Item: Decodable, Equatable { var level: Int, text: String }; var type: String, can: Bool, items: [Item] }
/// The text pane: one line for each shape, indented for the shapes under it.
struct SmartArtPane: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    @State private var info: SmartArtInfo?
    @State private var lines: [SmartArtInfo.Item] = []
    @FocusState private var at: Int?
    private func load() { let n = Dialogs.read(SmartArtInfo.self, editor, "__qoSmartArt"); if n != info { info = n; lines = n?.items ?? [] } }
    private func save() { guard info != nil, lines != info?.items else { return }; let keep = at; editor.command("smartArtSet", ["items": lines.map { ["level": $0.level, "text": $0.text] as [String: Any] }]); info = nil; load(); at = keep }
    private func change(_ run: () -> Void) { run(); save() }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let i = info, i.can {
                Text("Type your text here").foregroundStyle(.secondary)
                ScrollView { VStack(spacing: 5) { ForEach(lines.indices, id: \.self) { n in
                    HStack(spacing: 6) { Text("•"); TextField("[Text]", text: Binding(get: { lines.indices.contains(n) ? lines[n].text : "" }, set: { if lines.indices.contains(n) { lines[n].text = $0 } })).textFieldStyle(.roundedBorder).focused($at, equals: n).onSubmit { change { lines.insert(.init(level: lines[n].level, text: ""), at: n + 1) }; at = n + 1 } }.padding(.leading, CGFloat(lines.indices.contains(n) ? lines[n].level : 0) * 16)
                } }.padding(2) }.onChange(of: at) { _, _ in save() }
                HStack {
                    let n = at ?? lines.count - 1, ok = lines.indices.contains(n)
                    Button("Add Shape", systemImage: "plus") { change { lines.insert(.init(level: ok ? lines[n].level : 0, text: ""), at: ok ? n + 1 : 0) } }; Button("Remove", systemImage: "minus") { change { if lines.count > 1 { lines.remove(at: n) } } }.disabled(!ok || lines.count < 2)
                    Button("Promote", systemImage: "arrow.left") { change { lines[n].level -= 1 } }.disabled(!ok || lines[max(0, n)].level == 0); Button("Demote", systemImage: "arrow.right") { change { lines[n].level += 1 } }.disabled(!ok || n == 0 || lines[n].level > lines[n - 1].level)
                    Button("Move Up", systemImage: "arrow.up") { change { lines.swapAt(n, n - 1) } }.disabled(!ok || n == 0); Button("Move Down", systemImage: "arrow.down") { change { lines.swapAt(n, n + 1) } }.disabled(!ok || n + 1 >= lines.count)
                }.labelStyle(.iconOnly)
            } else { Text(info == nil ? "Select a SmartArt graphic to edit its text." : "This layout cannot be worked out again here. Its shapes can still be edited on the page.").foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }.font(.system(size: 12)).controlSize(.small).padding(.horizontal, 14).padding(.bottom, 14).onAppear(perform: load).onReceive(editor.$context) { _ in DispatchQueue.main.async { if at == nil { load() } } }.onDisappear(perform: save)
    }
}

// MARK: which tools can be used now
enum Usable {
    private static let looking: Set<String> = ["selectAll", "marks", "goToPage", "goToParagraph", "nextChange", "previousChange", "zoom", "freeze", "freezeRow", "freezeColumn", "sheet", "gridLines", "headings", "sheetView", "showFormulas", "undoTo", "redoTo", "viewMode"]
    /// Needs cells, so not while a chart or picture is selected.
    private static let cells: Set<String> = ["merge", "unmerge", "mergeCenter", "wrap", "format", "sort", "filter", "insertRows", "insertColumns", "deleteRows", "deleteColumns", "removeDuplicates", "textToColumns", "group", "ungroup", "cellIndent", "autoFit", "freeze", "freezeRow", "freezeColumn", "pageBreak", "printArea", "printTitles", "fillDown", "fillRight", "tableStyle", "cellStyle", "clear", "angle"]
    /// Changes a protected sheet.
    private static let sealed: Set<String> = cells.subtracting(["freeze", "freezeRow", "freezeColumn", "printArea", "printTitles", "pageBreak"]).union(["bold", "italic", "underline", "strike", "font", "size", "align", "valign", "fill", "color", "borders", "chart", "shape", "smartArt", "wordArt", "equation", "comment", "link", "sparkline", "pivotTable", "highlightRule", "validation"])
    private static let text: Set<String> = ["bold", "italic", "underline", "strike", "superscript", "subscript", "align", "bullets", "numbering", "multilevel", "indent", "outdent", "lineSpacing", "spaceBefore", "spaceAfter", "textCase", "clearFormat", "highlight", "valign", "dropCap"]
    static func command(_ n: String, _ e: Editor) -> Bool {
        if e.viewing { return looking.contains(n) }
        if e.kind == .spreadsheet { if e.context.locked == true, sealed.contains(n) { return false }; if e.context.object != nil, e.context.object != "table", cells.contains(n) { return false } }
        if e.kind == .presentation, text.contains(n) { return e.context.text != false }
        if e.kind == .document, ["accept", "reject", "acceptAll", "rejectAll", "nextChange", "previousChange"].contains(n) { return e.context.changes != false }
        if n == "updateContents" { return e.context.contents != false }
        return true
    }
}

// MARK: VoiceOver
struct Reading: Decodable, Equatable { var text = "", at = 0, chosen = "", page = 0 }
extension InputView {
    private var editor: Editor? { canvas?.editor }
    private var reading: Reading { editor.flatMap { Dialogs.read(Reading.self, $0, "__qoReading") } ?? Reading() }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { editor?.kind == .spreadsheet ? .cell : .textArea }
    override func accessibilityLabel() -> String? { guard let e = editor else { return nil }; return switch e.kind { case .document: "Document, page \(e.pageIndex + 1) of \(e.pageCount)"; case .presentation: "Slide \(e.pageIndex + 1) of \(e.pageCount)"; case .spreadsheet: "\(columnName(e.active.col))\(e.active.row + 1)" + (e.sheets.indices.contains(e.sheet) ? ", \(e.sheets[e.sheet].name)" : "") } }
    override func accessibilityValue() -> Any? { editor?.kind == .spreadsheet ? editor?.cellText : reading.text }
    override func accessibilityNumberOfCharacters() -> Int { (reading.text as NSString).length }
    override func accessibilitySelectedText() -> String? { reading.chosen }
    override func accessibilitySelectedTextRange() -> NSRange { let r = reading; return NSRange(location: r.at, length: (r.chosen as NSString).length) }
    override func accessibilityInsertionPointLineNumber() -> Int { 0 }
    override func accessibilityLine(for index: Int) -> Int { 0 }
    override func accessibilityRange(forLine line: Int) -> NSRange { NSRange(location: 0, length: accessibilityNumberOfCharacters()) }
    override func accessibilityString(for range: NSRange) -> String? { let t = reading.text as NSString; return range.location >= 0 && NSMaxRange(range) <= t.length ? t.substring(with: range) : nil }
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? { accessibilityString(for: range).map { NSAttributedString(string: $0) } }
    override func accessibilityFrame(for range: NSRange) -> NSRect { guard let w = window, let c = canvas else { return .zero }; return w.convertToScreen(convert(c.caretRect(), to: nil)) }
    /// Called after every change. Says the new cell, or that the text or caret moved.
    func speak(_ typed: Bool) {
        guard NSWorkspace.shared.isVoiceOverEnabled, let e = editor else { return }
        if e.kind == .spreadsheet { NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: (accessibilityLabel() ?? "") + ", " + (e.cellText.isEmpty ? "empty" : e.cellText), .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
        else { if typed { NSAccessibility.post(element: self, notification: .valueChanged) }; NSAccessibility.post(element: self, notification: .selectedTextChanged) }
    }
}
