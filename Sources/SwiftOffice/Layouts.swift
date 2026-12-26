import AppKit
import EngineHost
import PageRender
import SwiftUI

// MARK: Word's outline
struct OutlineRow: Decodable, Equatable, Identifiable { var at: Int, id: String, level: Int, text: String, table: Bool }
/// The document as headings with what is under them. Headings move with all of it.
struct OutlinePage: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    @State private var closed: Set<String> = []
    @State private var draft = ""
    @FocusState private var typing: String?
    /// What shows: down to the chosen level, and nothing under a closed heading.
    private var rows: [OutlineRow] {
        var out: [OutlineRow] = [], shut: Int?
        for r in editor.outlineRows { if let s = shut, r.level > s { continue }; shut = nil; if r.level > editor.outlineDepth { continue }; out.append(r); if closed.contains(r.id) { shut = r.level } }
        return out
    }
    private func parent(_ r: OutlineRow) -> Bool { r.level < 9 && editor.outlineRows.indices.contains(r.at + 1) && editor.outlineRows[r.at + 1].level > r.level }
    private func keep(_ r: OutlineRow) { let t = draft.trimmingCharacters(in: .whitespacesAndNewlines); if t != r.text, !t.isEmpty { window.editor.command("outlineText", ["id": r.id, "text": t]) } }
    var body: some View {
        ScrollView { LazyVStack(alignment: .leading, spacing: 1) { ForEach(rows) { r in
            let on = editor.outlinePick == r.id
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Button { if closed.contains(r.id) { closed.remove(r.id) } else if parent(r) { closed.insert(r.id) } } label: {
                    Image(systemName: r.level == 9 ? "circle.fill" : !parent(r) ? "minus.circle" : closed.contains(r.id) ? "plus.circle.fill" : "plus.circle").font(.system(size: r.level == 9 ? 5 : 11)).frame(width: 16) }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(closed.contains(r.id) ? "Expand" : "Collapse")
                if on, !r.table, r.level < 9 { TextField("", text: $draft).textFieldStyle(.plain).focused($typing, equals: r.id).onSubmit { keep(r) } }
                else { Text(r.text.isEmpty ? " " : r.text).lineLimit(r.level == 9 ? 2 : 1) }
                Spacer(minLength: 0)
            }
            .font(.system(size: r.level == 9 ? 12.5 : max(13, 19 - CGFloat(r.level) * 2), weight: r.level < 9 ? .semibold : .regular)).foregroundStyle(r.level == 9 ? .secondary : .primary)
            .padding(.leading, CGFloat(min(r.level, 9)) * (r.level == 9 ? 14 : 20) + 14).padding(.vertical, 3).background { if on { Rectangle().fill(.tint.opacity(0.16)) } }.contentShape(Rectangle())
            .onTapGesture(count: 2) { window.layout("print"); window.run("goToParagraph", r.id) }.simultaneousGesture(TapGesture().onEnded { editor.outlinePick = r.id; draft = r.text })
        } }.padding(.vertical, 14) }.background(Color(nsColor: .textBackgroundColor)).accessibilityLabel("Outline")
    }
}

// MARK: Excel's Page Layout view
/// The printed pages side by side. Cells are chosen by clicking and typed in the formula bar.
struct SheetPages: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    struct Page: Decodable, Equatable { var w, h: Double, box: [Double]? }
    @State private var pages: [Page] = []
    @State private var version = 0
    private func load() { version += 1; pages = Dialogs.read([Page].self, editor, "__qoSheetPages") ?? [] }
    var body: some View {
        let k = 72 / 25.4 * editor.zoom
        GeometryReader { g in ScrollView([.horizontal, .vertical]) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(CGFloat((pages.first?.w ?? 210) * k)), spacing: 18), count: max(1, min(2, pages.count))), spacing: 18) {
                ForEach(Array(pages.enumerated()), id: \.offset) { i, p in
                    SheetPage(editor: editor, index: i, version: version, scale: k, page: p)
                        .onTapGesture(count: 1, coordinateSpace: .local) { at in
                            let y = at.y / k; if y < 15 || y > p.h - 15 { Dialogs.headerFooter(window); return }
                            if let c = (try? editor.host.call("__qoPageCell", i, at.x / k, y).toArray()) as? [NSNumber], c.count == 2 { editor.send("__qoSelect", c[0].intValue, c[1].intValue, c[0].intValue, c[1].intValue, c[0].intValue, c[1].intValue) }
                        }
                }
            }.padding(24).frame(minWidth: g.size.width, minHeight: g.size.height, alignment: .top)
        }.defaultScrollAnchor(.top) }.onAppear(perform: load).onReceive(editor.$sheet) { _ in DispatchQueue.main.async(execute: load) }.onReceive(editor.$changeCount) { _ in DispatchQueue.main.async(execute: load) }.onReceive(editor.$active.map { "\($0.col),\($0.row)" }.removeDuplicates()) { _ in DispatchQueue.main.async { pages = Dialogs.read([Page].self, editor, "__qoSheetPages") ?? [] } }
    }
}
private struct SheetPage: View {
    @ObservedObject var editor: Editor
    let index: Int, version: Int, scale: Double, page: SheetPages.Page
    @State private var image: CGImage?
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white; if let image { Image(decorative: image, scale: 1).resizable() }
            VStack { Text("Click to add header").opacity(index == 0 ? 0.35 : 0); Spacer(); Text("Click to add footer").opacity(index == 0 ? 0.35 : 0) }.font(.system(size: 9)).foregroundStyle(.black).padding(4).frame(maxWidth: .infinity)
            if let b = page.box, b.count == 4 { Rectangle().strokeBorder(Color(nsColor: Style.selection(.spreadsheet)), lineWidth: 2).frame(width: b[2] * scale + 2, height: b[3] * scale + 2).offset(x: b[0] * scale - 1, y: b[1] * scale - 1) }
        }.frame(width: page.w * scale, height: page.h * scale).shadow(radius: 2).contentShape(Rectangle()).accessibilityLabel("Page \(index + 1)")
            .task(id: "\(version) \(scale)") {
                guard let list = try? editor.host.printPage(index) else { return }
                editor.resources.images = editor.host.images; editor.resources.fontBlobs = editor.host.fontBlobs; image = CGPageCanvas.snapshot(list, editor.resources, scale: scale * 2)
            }
    }
}

// MARK: dialogs
struct HeaderFooter: Codable { var header = ["", "", ""], footer = ["", "", ""] }
extension Dialogs {
    static func headerFooter(_ w: EditorWindow) { w.finishEditing(); show("Header and Footer", over: w.window) { HeaderFooterDialog(v: read(HeaderFooter.self, w.editor, "__qoHeaderFooter") ?? .init(), window: w, done: $0) } }
    static func protect(_ w: EditorWindow, on: Bool) { show(on ? "Protect Sheet" : "Unprotect Sheet", over: w.window) { ProtectDialog(on: on, window: w, done: $0) } }
    static func calculated(_ w: EditorWindow) {
        guard w.editor.context.pivot == true, let p = read(PivotNames.self, w.editor, "__qoPivot") else { w.editor.message = "Select a cell in the PivotTable first."; return }
        show("Insert Calculated Field", over: w.window) { CalculatedDialog(fields: p.fields, window: w, done: $0) }
    }
    struct PivotNames: Decodable { var fields: [String] }
}
private struct HeaderFooterDialog: View {
    @State var v: HeaderFooter
    let window: EditorWindow, done: () -> Void
    private func row(_ t: String, _ b: Binding<[String]>) -> some View {
        VStack(alignment: .leading, spacing: 6) { Heading(t); HStack { ForEach(0..<3, id: \.self) { i in VStack(alignment: .leading, spacing: 3) { Text(["Left", "Center", "Right"][i]).foregroundStyle(.secondary); TextField("", text: b[i], axis: .vertical).lineLimit(2...3)
            Menu("Insert") { ForEach([("Page Number", "&P"), ("Number of Pages", "&N"), ("Date", "&D"), ("Time", "&T"), ("File Name", "&F"), ("Sheet Name", "&A")], id: \.1) { n, c in Button(n) { b.wrappedValue[i] += c } } }.fixedSize() } } } }
    }
    var body: some View { Frame(width: 580, ok: { window.run("headerFooter", ["header": v.header, "footer": v.footer]); done() }, cancel: done) { VStack(alignment: .leading, spacing: 16) { row("Header", $v.header); row("Footer", $v.footer) } } }
}
private struct ProtectDialog: View {
    let on: Bool
    @State private var password = ""
    @State private var again = ""
    @State private var wrong = ""
    let window: EditorWindow, done: () -> Void
    private func ok() {
        if on, password != again { wrong = "The two passwords are not the same."; return }
        if on, password.isEmpty { window.run("protectSheet", true); done(); return }
        window.run("protectSheet", ["on": on, "password": password] as [String: Any])
        if window.editor.context.locked == on { done() } else { wrong = "That password is not correct. Passwords are case-sensitive." }
    }
    var body: some View {
        Frame(width: 350, ok: ok, cancel: done) {
            VStack(alignment: .leading, spacing: 10) {
                Line("Password:", 110) { SecureField(on ? "Optional" : "", text: $password) }; if on { Line("Verify:", 110) { SecureField("", text: $again) } }
                Text(!wrong.isEmpty ? wrong : on ? "A forgotten password cannot be recovered." : " ").font(.callout).foregroundStyle(wrong.isEmpty ? Color.secondary : .red).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
private struct CalculatedDialog: View {
    let fields: [String]
    @State private var name = "Field1"
    @State private var formula = "= "
    @State private var picked: String?
    let window: EditorWindow, done: () -> Void
    private func quoted(_ f: String) -> String { f.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" } && f.first?.isNumber != true ? f : "'" + f.replacingOccurrences(of: "'", with: "''") + "'" }
    private func ok() {
        let n = name.trimmingCharacters(in: .whitespaces), f = formula.trimmingCharacters(in: .whitespaces).drop { $0 == "=" }.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !f.isEmpty else { return }; guard !fields.contains(where: { $0.lowercased() == n.lowercased() }) else { window.editor.message = "A field with that name already exists."; return }
        done(); window.run("pivotCalculated", ["name": n, "formula": f])
    }
    var body: some View {
        Frame(width: 380, ok: ok, cancel: done) {
            VStack(alignment: .leading, spacing: 9) {
                Line("Name:", 70) { TextField("", text: $name) }; Line("Formula:", 70) { TextField("", text: $formula) }; Text("Fields:")
                List(selection: $picked) { ForEach(fields, id: \.self) { Text($0).tag($0) } }.frame(height: 150).border(.secondary.opacity(0.3)); Button("Insert Field") { if let p = picked { formula += quoted(p) } }.disabled(picked == nil)
            }
        }
    }
}

extension EditorWindow {
    /// "print", "web", "draft" or "outline".
    func layout(_ mode: String) {
        guard editor.kind == .document, mode != editor.layoutMode || mode == "web" else { return }
        editor.layoutMode = mode; editor.tab = mode == "outline" ? "Outlining" : editor.tab == "Outlining" ? "View" : editor.tab
        if mode == "outline" { editor.command("layout", ["mode": "print"]); editor.readRows() } else { (canvas as? PagesCanvas)?.reflow() }
        if mode != "outline" { focus() }
    }
    func outline(_ what: String, _ v: Int) {
        guard let id = editor.outlinePick, let r = editor.outlineRows.first(where: { $0.id == id }), !r.table else { return }
        if what == "move" { editor.command("outlineMove", ["id": id, "by": v] as [String: Any]) } else { let l = what == "by" ? (r.level == 9 ? (v < 0 ? 0 : 9) : r.level + v) : v; if l != r.level, (0...9).contains(l) { editor.command("outlineLevel", ["id": id, "level": l] as [String: Any]) } }
    }
}
