import AppKit
import EngineHost
import SwiftUI
import UniformTypeIdentifiers

// MARK: the undo list
/// Office's list of what can be undone, newest first. Choosing one undoes everything after it too.
struct UndoList: Decodable {
    struct Step { let name: String, at: Int }
    var undo: [Step] = [], redo: [Step] = []
    private enum Keys: CodingKey { case undo, redo }
    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Keys.self)
        func list(_ k: Keys) throws -> [Step] { var a = try c.nestedUnkeyedContainer(forKey: k), out: [Step] = []; while !a.isAtEnd { var p = try a.nestedUnkeyedContainer(); out.append(Step(name: Self.title(try p.decode(String.self)), at: try p.decode(Int.self))) }; return out }
        undo = try list(.undo); redo = try list(.redo)
    }
    private static let names = ["size": "Font Size", "color": "Font Color", "fill": "Fill Color", "align": "Alignment", "style": "Style", "table": "Insert Table", "shape": "Insert Shape", "chart": "Insert Chart", "picture": "Insert Picture", "shapeFill": "Shape Fill", "shapeLine": "Shape Outline",
        "track": "Track Changes", "edit": "Edit", "newParagraph": "Typing", "autoCorrect": "AutoCorrect", "smartArt": "Insert SmartArt", "macro": "Macro", "slicers": "Insert Slicer", "animate": "Animation", "fontProps": "Font", "paraProps": "Paragraph", "cellProps": "Format Cells", "pageProps": "Page Setup", "fillTo": "AutoFill", "move": "Move Object",
        "mergeField": "Insert Merge Field", "effect": "Animation Timing", "pasteEffects": "Animation Painter", "updateStyle": "Modify Style", "pivotField": "PivotTable Fields", "pivotGroup": "Group", "pivotUngroup": "Ungroup", "ink": "Ink"]
    static func title(_ n: String) -> String { names[n] ?? n.reduce(into: "") { s, c in if c.isUppercase { s += " " }; s += s.isEmpty ? String(c).uppercased() : String(c) } }
}
struct UndoMenu: View {
    let redo: Bool
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var body: some View {
        Menu {
            let all = Dialogs.read(UndoList.self, editor, "__qoHistory") ?? UndoList()
            ForEach(Array((redo ? all.redo : all.undo).prefix(25).enumerated()), id: \.offset) { _, s in Button(s.name) { window.run(redo ? "redoTo" : "undoTo", s.at) } }
        } label: { Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold)).frame(width: 11, height: 30).contentShape(Rectangle()) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().disabled(redo ? !editor.canRedo : !editor.canUndo).opacity((redo ? editor.canRedo : editor.canUndo) ? 0.8 : 0.3).help(redo ? "Actions to redo" : "Actions to undo").accessibilityLabel(redo ? "Redo List" : "Undo List")
    }
}

// MARK: lists chosen from in dialogs
extension Dialogs {
    static func slicers(_ w: EditorWindow) {
        w.finishEditing(); let l = w.editor.lists("__qoSlicerFields").compactMap { $0 as? String }
        guard !l.isEmpty else { w.editor.message = "Select a cell in a table or PivotTable first."; return }
        show("Insert Slicers", over: w.window) { SlicerDialog(fields: l, window: w, done: $0) }
    }
    static func pivotGroup(_ w: EditorWindow) {
        guard let g = read(PivotGroup.self, w.editor, "__qoPivotGroup") else { w.editor.message = "Select a date or a number in the PivotTable’s row or column labels, or select several labels to group."; return }
        if g.done { w.editor.command("recalculate"); return }
        show("Grouping", over: w.window) { GroupDialog(g: g, start: g.start ?? "", end: g.end ?? "", by: g.by ?? 1, kinds: Set(g.kinds ?? []), window: w, done: $0) }
    }
    static func manageStyles(_ w: EditorWindow) { show("Manage Styles", over: w.window) { StylesDialog(window: w, done: $0) } }
    static func macros(_ w: EditorWindow) { w.finishEditing(); show("Macros", over: w.window) { MacroDialog(window: w, done: $0) } }
    static func finishMerge(_ w: EditorWindow, print: Bool) { show(print ? "Merge to Printer" : "Merge to New Document", over: w.window) { MergeDialog(print: print, window: w, done: $0) } }
}
private struct SlicerDialog: View {
    let fields: [String]
    @State private var on: Set<String> = []
    let window: EditorWindow, done: () -> Void
    var body: some View {
        Frame(width: 300, ok: { if !on.isEmpty { window.run("slicers", fields.filter(on.contains)) }; done() }, cancel: done) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Choose the fields to filter with buttons:")
                ScrollView { VStack(alignment: .leading, spacing: 6) { ForEach(fields, id: \.self) { f in Toggle(f, isOn: Binding(get: { on.contains(f) }, set: { if $0 { on.insert(f) } else { on.remove(f) } })).toggleStyle(.checkbox) } }.padding(8).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 190).border(.secondary.opacity(0.3))
            }
        }
    }
}
struct PivotGroup: Decodable { var done: Bool, date: Bool?, start, end: String?, by: Double?, kinds: [Int]? }
private struct GroupDialog: View {
    let g: PivotGroup
    @State var start: String
    @State var end: String
    @State var by: Double
    @State var kinds: Set<Int>
    let window: EditorWindow, done: () -> Void
    private let names = [(1, "Seconds"), (2, "Minutes"), (3, "Hours"), (4, "Days"), (5, "Months"), (6, "Quarters"), (7, "Years")]
    private func apply() {
        if g.date == true { if !kinds.isEmpty { window.run("pivotGroup", ["kinds": kinds.sorted(), "days": Int(by)] as [String: Any]) } }
        else { var d: [String: Any] = ["by": max(by, 0.000001)]; if start != g.start, let n = Number.parse(start) { d["start"] = n }; if end != g.end, let n = Number.parse(end) { d["end"] = n }; window.run("pivotGroup", d) }
    }
    var body: some View {
        Frame(width: 300, ok: { apply(); done() }, cancel: done) {
            VStack(alignment: .leading, spacing: 10) {
                if g.date == true {
                    Text("Dates from \(start) to \(end)").foregroundStyle(.secondary); Text("By:")
                    VStack(alignment: .leading, spacing: 6) { ForEach(names, id: \.0) { n, t in Toggle(t, isOn: Binding(get: { kinds.contains(n) }, set: { if $0 { kinds.insert(n) } else { kinds.remove(n) } })).toggleStyle(.checkbox) } }.padding(8).frame(maxWidth: .infinity, alignment: .leading).border(.secondary.opacity(0.3))
                    if kinds == [4] { Line("Number of days:", 110) { Number(v: $by, range: 1...32767) } }
                } else { Line("Starting at:", 90) { TextField("", text: $start) }; Line("Ending at:", 90) { TextField("", text: $end) }; Line("By:", 90) { TextField("", value: $by, format: .number) } }
            }
        }
    }
}

// MARK: styles
struct StyleInfo: Decodable { var name, based: String, custom, used: Bool }
private struct StylesDialog: View {
    @State private var list: [StyleInfo] = []
    @State private var picked: String?
    @State private var everything = false
    let window: EditorWindow, done: () -> Void
    private func load() { list = Dialogs.read([StyleInfo].self, window.editor, "__qoStyleList") ?? [] }
    var body: some View {
        let one = list.first { $0.name == picked }
        Frame(width: 470, ok: done, cancel: done) {
            VStack(alignment: .leading, spacing: 8) {
                List(selection: $picked) { ForEach(list.filter { everything || $0.used || $0.custom }, id: \.name) { s in HStack { Text(s.name); Spacer(); Text(s.custom ? "Custom" : "Built-in").foregroundStyle(.secondary) }.tag(s.name) } }.frame(height: 230).border(.secondary.opacity(0.3))
                Toggle("Show styles that are not in use", isOn: $everything).toggleStyle(.checkbox)
                Text(one.map { $0.based.isEmpty ? "Based on no other style" : "Based on: " + $0.based } ?? "Select a style to change or delete it.").foregroundStyle(.secondary)
                HStack {
                    Button("Apply") { if let p = picked { window.run("style", p) } }; Button("Update to Match Selection") { if let p = picked { window.run("updateStyle", p); load() } }
                    Button("Delete") { if let p = picked { window.run("removeStyle", p); picked = nil; load() } }.disabled(one?.custom != true)
                }.disabled(one == nil)
            }.onAppear(perform: load)
        }
    }
}

// MARK: macros
struct Macro: Decodable, Identifiable, Equatable { var id, name, code: String }
/// A Visual Basic module that came with the file.
struct VbaModule: Decodable, Equatable { var name, code, wrong: String, subs: [String] }
private struct MacroDialog: View {
    @State private var list: [Macro] = []
    @State private var saved: [Macro] = []
    @State private var picked: String?
    @State private var result = ""
    @State private var asking = false
    @State private var basic: [VbaModule] = []
    let window: EditorWindow, done: () -> Void
    /// The module and Sub that are chosen, when it is Visual Basic.
    private var chosen: (VbaModule, String?)? { guard let p = picked, p.hasPrefix("vba/") else { return nil }; let c = p.split(separator: "/", omittingEmptySubsequences: false).map(String.init); return basic.first { $0.name == c[1] }.map { ($0, c.count > 2 ? c[2] : nil) } }
    private func start() -> String {
        switch window.editor.kind {
        case .document: "(function () {\n    var paragraph = Api.CreateParagraph();\n    paragraph.AddText(\"Hello\");\n    Api.GetDocument().Push(paragraph);\n})();"
        case .spreadsheet: "(function () {\n    var sheet = Api.GetActiveSheet();\n    sheet.GetRange(\"A1\").SetValue(\"Hello\");\n})();"
        case .presentation: "(function () {\n    var slide = Api.GetPresentation().GetCurrentSlide();\n    slide.SetBackground(Api.CreateSolidFill(Api.CreateRGBColor(230, 240, 255)));\n})();"
        }
    }
    private func save() { if list != saved { window.run("macros", list.map { ["id": $0.id, "name": $0.name, "code": $0.code] }); saved = list } }
    private func run() {
        if let (m, s) = chosen {
            guard let s else { return }; if !window.editor.trustsMacros { asking = true; return }
            let r = window.editor.visualBasic(m.name, s); result = r.wrong.isEmpty ? (r.out.isEmpty ? "Finished." : r.out) : "Stopped: " + r.wrong; return
        }
        guard let m = list.first(where: { $0.id == picked }) else { return }
        // Scripts that came with the file run only after the person has said so.
        if !window.editor.trustsMacros, saved.contains(m) { asking = true; return }
        save(); let e = window.editor.macro(m.code); result = e == nil ? "Finished." : "Stopped: " + e!
    }
    var body: some View {
        let at = list.firstIndex { $0.id == picked }
        Frame(width: 760, ok: { save(); done() }, cancel: done) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    List(selection: $picked) {
                        if !basic.isEmpty { ForEach(basic, id: \.name) { m in Section(m.name) { if m.subs.isEmpty { Text("Code").foregroundStyle(.secondary).tag("vba/" + m.name) }; ForEach(m.subs, id: \.self) { s in Text(s).tag("vba/" + m.name + "/" + s) } } } }
                        if basic.isEmpty { ForEach(list) { m in Text(m.name).tag(m.id) } } else if !list.isEmpty { Section("JavaScript") { ForEach(list) { m in Text(m.name).tag(m.id) } } }
                    }.border(.secondary.opacity(0.3))
                    HStack {
                        Button("New", systemImage: "plus") { var n = 1; while list.contains(where: { $0.name == "Macro \(n)" }) { n += 1 }; let m = Macro(id: UUID().uuidString, name: "Macro \(n)", code: start()); list.append(m); picked = m.id }
                        Button("Delete", systemImage: "minus") { list.removeAll { $0.id == picked }; picked = list.first?.id }.disabled(at == nil)
                    }
                }.frame(width: 190)
                VStack(alignment: .leading, spacing: 8) {
                    if let (m, s) = chosen {
                        HStack { Text(s ?? m.name).font(.headline); Spacer(); Button("Run", systemImage: "play.fill", action: run).disabled(s == nil) }
                        CodeBox(text: .constant(m.code), fixed: true, find: s).border(.secondary.opacity(0.3)); if !m.wrong.isEmpty { Text("This module cannot run here. " + m.wrong).font(.callout).foregroundStyle(.secondary) }
                    } else if let i = at, list.indices.contains(i) {
                        HStack { TextField("Name", text: $list[i].name); Button("Run", systemImage: "play.fill", action: run) }
                        CodeBox(text: $list[i].code).border(.secondary.opacity(0.3))
                    } else { ContentUnavailableView("No Macro Selected", systemImage: "curlybraces", description: Text("Macros are JavaScript for the ONLYOFFICE interface, saved in the file. Visual Basic macros that came with a file are listed here too.")) }
                    Text(result.isEmpty ? " " : result).font(.callout).foregroundStyle(result.hasPrefix("Stopped") ? .red : .secondary).lineLimit(4).textSelection(.enabled)
                }
            }.frame(height: 330)
        }
        .onAppear { list = Dialogs.read([Macro].self, window.editor, "__qoMacros") ?? []; saved = list; basic = Dialogs.read([VbaModule].self, window.editor, "__qoVba") ?? []; picked = basic.first.map { m in "vba/" + m.name + (m.subs.first.map { "/" + $0 } ?? "") } ?? list.first?.id }
        .alert("Run a macro that came with this file?", isPresented: $asking) { Button("Cancel", role: .cancel) {}; Button("Run") { window.editor.trustsMacros = true; run() } } message: { Text("It can change anything in this document. Run it only if you trust where the file came from.") }
    }
}
/// Plain text for code: no curly quotes, dashes or corrections.
private struct CodeBox: NSViewRepresentable {
    @Binding var text: String
    /// For reading only, and the Sub to show.
    var fixed = false
    var find: String?
    final class Coordinator: NSObject, NSTextViewDelegate { var box: CodeBox; init(_ b: CodeBox) { box = b }; func textDidChange(_ n: Notification) { if let v = n.object as? NSTextView { box.text = v.string } } }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let s = NSTextView.scrollableTextView(), v = s.documentView as! NSTextView; v.delegate = context.coordinator; v.isRichText = false; v.allowsUndo = true; v.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        v.isAutomaticQuoteSubstitutionEnabled = false; v.isAutomaticDashSubstitutionEnabled = false; v.isAutomaticTextReplacementEnabled = false; v.isAutomaticSpellingCorrectionEnabled = false; v.isContinuousSpellCheckingEnabled = false; v.textContainerInset = NSSize(width: 4, height: 6); v.setAccessibilityLabel("Macro Code"); return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) { context.coordinator.box = self; guard let v = s.documentView as? NSTextView else { return }; if v.string != text { v.string = text }; v.isEditable = !fixed
        if fixed, let find, let r = v.string.range(of: "(?im)^[ \\t]*(public |private |static )*(sub|function) +" + NSRegularExpression.escapedPattern(for: find) + "\\b", options: .regularExpression) { let n = NSRange(r, in: v.string); if v.selectedRange() != n { v.setSelectedRange(n); DispatchQueue.main.async { v.scrollRangeToVisible(n) } } }
    }
}

// MARK: mail merge
struct MergeState: Decodable, Equatable { var count = 0, shown = -1, fields: [String] = [], highlight = false }
enum MergeData {
    /// The people in a spreadsheet or text file: the first row names the fields. Slow for big files, so not for the main thread.
    static func read(_ url: URL) throws -> (fields: [String], rows: [[String]]) {
        var rows: [[String]]
        if let k = DocumentKind(pathExtension: url.pathExtension), k == .spreadsheet {
            let (host, folder) = try OfficeDocument.load(url, k); defer { try? FileManager.default.removeItem(at: folder) }
            rows = try JSONDecoder().decode([[String]].self, from: Data((try host.call("__qoRows").toString() ?? "[]").utf8))
        } else { let d = try Data(contentsOf: url); rows = split(String(data: d, encoding: .utf8) ?? String(data: d, encoding: .windowsCP1252) ?? "") }
        guard rows.count > 1 else { throw EngineError(description: "The file needs a row of column names with at least one row below it.") }
        var names: [String] = []
        for (i, n) in rows.removeFirst().enumerated() { let t = n.trimmingCharacters(in: .whitespacesAndNewlines), base = t.isEmpty ? "Column \(i + 1)" : t; var u = base, k = 2; while names.contains(u) { u = base + " \(k)"; k += 1 }; names.append(u) }
        return (names, rows.map { r in names.indices.map { r.indices.contains($0) ? r[$0] : "" } })
    }
    /// Text with commas, semicolons or tabs between values, and quotes around those that need them.
    static func split(_ s: String) -> [[String]] {
        let text = s.hasPrefix("\u{FEFF}") ? String(s.dropFirst()) : s, first = text.prefix { !$0.isNewline }
        let mark = [Character(","), ";", "\t"].max { a, b in first.filter { $0 == a }.count < first.filter { $0 == b }.count }!
        var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false, i = text.startIndex
        func end() { row.append(cell); cell = "" }
        func line() { end(); if row.contains(where: { !$0.isEmpty }) { rows.append(row) }; row = [] }
        while i < text.endIndex {
            let c = text[i], n = text.index(after: i)
            if quoted { if c == "\"" { if n < text.endIndex, text[n] == "\"" { cell.append(c); i = n } else { quoted = false } } else { cell.append(c) } }
            else if c == "\"", cell.isEmpty { quoted = true } else if c == mark { end() } else if c.isNewline { line() } else { cell.append(c) }
            i = text.index(after: i)
        }
        if !cell.isEmpty || !row.isEmpty { line() }; return rows
    }
}
private struct MergeDialog: View {
    let print: Bool
    @State private var which = 0
    @State private var from = 1.0
    @State private var to = 1.0
    let window: EditorWindow, done: () -> Void
    var body: some View {
        let n = window.editor.merge.count
        Frame(width: 330, ok: { let r = which == 0 ? (0, n - 1) : which == 1 ? (max(0, window.editor.merge.shown), max(0, window.editor.merge.shown)) : (Int(min(from, to)) - 1, Int(max(from, to)) - 1); done(); window.finishMerge(r.0, r.1, print: print) }, cancel: done) {
            VStack(alignment: .leading, spacing: 10) {
                Text(print ? "Print records:" : "Merge records:")
                Picker("", selection: $which) { Text("All (\(n))").tag(0); Text("Current record").tag(1); Text("From:").tag(2) }.pickerStyle(.radioGroup).labelsHidden()
                HStack { Number(v: $from, range: 1...Double(max(1, n)), width: 50); Text("To:"); Number(v: $to, range: 1...Double(max(1, n)), width: 50) }.padding(.leading, 20).disabled(which != 2)
            }.onAppear { to = Double(max(1, n)) }
        }
    }
}
extension EditorWindow {
    func smartArtLayout(_ k: String) { run("smartArtSet", ["type": k]) }
    func chooseRecipients() {
        guard let window else { return }
        #if DEBUG
        if let t = UserDefaults.standard.string(forKey: "testRecipients") { useRecipients(URL(fileURLWithPath: t)); return }
        #endif
        let p = NSOpenPanel(); p.message = "Choose a spreadsheet or text file whose first row holds the column names."; p.prompt = "Use"
        p.allowedContentTypes = ["xlsx", "xlsm", "csv", "tsv", "txt"].compactMap { UTType(filenameExtension: $0) }
        p.beginSheetModal(for: window) { [weak self] r in
            if r == .OK, let u = p.url { self?.useRecipients(u) }
        }
    }
    func useRecipients(_ u: URL) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = Result { try MergeData.read(u) }
            DispatchQueue.main.async {
                guard let self else { return }
                switch data {
                case .success(let d): self.run("mergeRecords", ["fields": d.fields, "rows": d.rows] as [String: Any]); self.editor.tab = "Mailings"
                case .failure(let e): self.editor.message = (e as? EngineError)?.description ?? "That file could not be read."
                }
            }
        }
    }
    /// A greeting made of whichever name columns the list has.
    func greeting() {
        let f = editor.merge.fields, find = { (l: [String]) in f.first { n in l.contains(n.lowercased().filter(\.isLetter)) } }
        let names = [find(["firstname", "first", "givenname", "vorname"]), find(["lastname", "last", "surname", "familyname", "nachname"])].compactMap { $0 }, use = names.isEmpty ? [find(["name", "fullname"]) ?? f.first].compactMap { $0 } : names
        editor.type("Dear "); for (i, n) in use.enumerated() { if i > 0 { editor.type(" ") }; run("mergeField", n) }; editor.type(","); focus()
    }
    func mergeStep(_ d: Int) { let m = editor.merge; run("mergePreview", d == .min ? 0 : d == .max ? m.count - 1 : min(m.count - 1, max(0, m.shown + d))) }
    func finishMerge(_ from: Int, _ to: Int, print: Bool) {
        let to = min(to, editor.merge.count - 1)
        guard from <= to, let v = try? editor.host.call("__qoMerged", from, to), let d = v.bytes, !d.isEmpty else { editor.message = "The letters could not be made."; return }
        editor.refresh()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Letters-\(UUID().uuidString).docx")
        do { try AppFiles.converter.save(d, from: editor.folder, to: url, keepFonts: true) } catch { editor.message = "The letters could not be made."; return }
        OfficeDocument.new(.document, from: url) { [weak self] doc, e in
            try? FileManager.default.removeItem(at: url)
            if e != nil { self?.editor.message = "The letters could not be opened." } else if print { doc?.printDocument(nil) }
        }
    }
    func master(_ mode: String) { run("viewMode", mode); editor.tab = mode == "handoutMaster" ? "Handout Master" : mode == "notesMaster" ? "Notes Master" : "View" }
    /// Office greys everything out while a file is only being viewed; here a tool that would change it says why nothing happened.
    func setViewing(_ on: Bool) { finishEditing(); if on, editor.context.track == true { run("track", false) }; editor.viewing = on; run("viewing", on) }
}

// MARK: outline of a presentation
struct SlideText: Decodable, Equatable { struct Line: Decodable, Equatable { var level: Int, text: String, box: Int, at: Int }; var title: String, titled: Bool, lines: [Line] }
/// The titles and text of all slides, to read and to type in. Return starts a new line, Tab moves it a level in, Delete on an empty line removes it.
struct SlideOutline: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    @FocusState private var at: Place?
    struct Place: Hashable { var slide: Int, line: Int } // line -1 is the title
    private func change(_ slide: Int, _ l: SlideText.Line?, _ v: [String: Any]) { var v = v; v["slide"] = slide; v["box"] = l?.box ?? -1; v["at"] = l?.at ?? 0; if editor.pageIndex != slide { editor.send("__qoGoto", slide) }; window.run("outlineEdit", v) }
    private func go(_ p: Place) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { at = p } }
    var body: some View {
        ScrollViewReader { reader in
            ScrollView { LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(Array(editor.slideTexts.enumerated()), id: \.offset) { i, s in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(i + 1)").monospacedDigit().foregroundStyle(i == editor.pageIndex ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(width: 20, alignment: .trailing).onTapGesture { editor.send("__qoGoto", i); window.focus() }
                        VStack(alignment: .leading, spacing: 3) {
                            if s.titled { OutlineField(text: s.title, hint: "Click to add title", locked: editor.viewing) { change(i, nil, ["text": $0]) } next: { if !s.lines.isEmpty { go(Place(slide: i, line: 0)) } }.fontWeight(.semibold).focused($at, equals: Place(slide: i, line: -1)) } else { Text("Untitled Slide").fontWeight(.semibold).foregroundStyle(.secondary) }
                            ForEach(Array(s.lines.enumerated()), id: \.offset) { n, l in
                                HStack(alignment: .firstTextBaseline, spacing: 5) {
                                    Text("•").foregroundStyle(l.text.isEmpty ? .tertiary : .primary)
                                    OutlineField(text: l.text, hint: "Click to add text", locked: editor.viewing) { change(i, l, ["text": $0]) } next: { change(i, l, ["add": true]); go(Place(slide: i, line: n + 1)) }
                                    remove: { if s.lines.filter({ $0.box == l.box }).count > 1 { change(i, l, ["remove": true]); go(Place(slide: i, line: n - 1)) } } level: { change(i, l, ["level": l.level + $0]) }.focused($at, equals: Place(slide: i, line: n))
                                }.padding(.leading, CGFloat(l.level) * 12)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(6).background { if i == editor.pageIndex { RoundedRectangle(cornerRadius: 6).fill(.tint.opacity(0.14)) } }.id(i).contentShape(Rectangle())
                }
            }.font(.system(size: 12)).padding(10) }.onChange(of: editor.pageIndex) { _, i in if at == nil { reader.scrollTo(i) } }.onChange(of: at) { _, p in if let p, p.slide != editor.pageIndex { editor.send("__qoGoto", p.slide) } }
        }
    }
}
/// One line of the outline. What was typed goes to the slide on Return and when the line is left.
private struct OutlineField: View {
    let text: String, hint: String, locked: Bool, save: (String) -> Void, next: () -> Void
    var remove: () -> Void = {}
    var level: (Int) -> Void = { _ in }
    @State private var now = ""
    @FocusState private var on: Bool
    init(text: String, hint: String, locked: Bool, save: @escaping (String) -> Void, next: @escaping () -> Void, remove: @escaping () -> Void = {}, level: @escaping (Int) -> Void = { _ in }) { self.text = text; self.hint = hint; self.locked = locked; self.save = save; self.next = next; self.remove = remove; self.level = level }
    private func keep() { if now != text { save(now) } }
    var body: some View {
        TextField(hint, text: $now, axis: .vertical).textFieldStyle(.plain).focused($on).disabled(locked).onAppear { now = text }.onChange(of: text) { _, t in now = t }.onChange(of: on) { _, o in if !o { keep() } }
            .onKeyPress(keys: [.return]) { _ in keep(); next(); return .handled }
            .onKeyPress(keys: [.tab]) { k in keep(); level(k.modifiers.contains(.shift) ? -1 : 1); return .handled }
            .onKeyPress(keys: [.delete]) { _ in if now.isEmpty { remove(); return .handled }; return .ignored }
    }
}
