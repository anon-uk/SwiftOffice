import AppKit
import EngineHost
import SwiftUI

/// Office's dialogs: a titled window with pages at the top, and Cancel and OK at the bottom right. Only what was changed is applied, as one undo step.
enum Dialogs {
    /// The dialog that is open. While it is, documents take no clicks, keys or commands.
    /// The system's own modal loop is not used: pop-up menus and lists made with SwiftUI do not work inside it.
    private(set) static var current: NSPanel?
    private static var guardian: Any?
    static func show<V: View>(_ title: String, over w: NSWindow?, @ViewBuilder _ content: (@escaping () -> Void) -> V) {
        guard current == nil else { current?.makeKeyAndOrderFront(nil); return }
        let p = NSPanel(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        let host = NSHostingController(rootView: AnyView(content { close(back: w) })); host.sizingOptions = [.preferredContentSize]
        p.contentViewController = host; p.title = title; p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false; p.setContentSize(host.view.fittingSize)
        #if DEBUG
        if let folder = snapshots { picture(p, folder.appendingPathComponent(title.replacingOccurrences(of: " ", with: "-") + suffix + ".png")); return }
        #endif
        if let f = w?.frame { p.setFrameOrigin(NSPoint(x: f.midX - p.frame.width / 2, y: f.maxY - 90 - p.frame.height)) } else { p.center() }
        current = p; w?.addChildWindow(p, ordered: .above); p.makeKeyAndOrderFront(nil)
        guardian = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]) { e in
            guard let p = current else { return e }
            if e.type == .keyDown {
                // Editing keys still work in the dialog's own boxes. Other shortcuts belong to the document behind it.
                if e.modifierFlags.contains(.command), !"cvxaz".contains(e.charactersIgnoringModifiers?.lowercased() ?? "?") { NSSound.beep(); return nil }
                return e
            }
            guard e.window?.windowController is EditorWindow else { return e }
            if e.type != .scrollWheel { NSSound.beep(); p.makeKeyAndOrderFront(nil) }; return nil
        }
    }
    private static func close(back w: NSWindow?) {
        guard let p = current else { return }
        current = nil; if let g = guardian { NSEvent.removeMonitor(g); guardian = nil }
        p.parent?.removeChildWindow(p); p.orderOut(nil); w?.makeKeyAndOrderFront(nil)
    }
    #if DEBUG
    /// `--snapshots folder files…` draws every dialog into a picture, to compare with Office's.
    static var snapshots: URL?, suffix = ""
    private static func picture(_ p: NSPanel, _ to: URL) {
        p.setFrameOrigin(NSPoint(x: -4000, y: 200)); p.orderFrontRegardless(); RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        guard let v = p.contentView?.superview, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: to); p.orderOut(nil)
    }
    /// The window itself with a tab open. Page contents are drawn by the GPU, so they stay empty here.
    private static func ribbon(_ w: EditorWindow, _ tabs: [String]) {
        guard let win = w.window else { return }; win.setFrameOrigin(NSPoint(x: -4000, y: 200)); win.orderFrontRegardless()
        for t in tabs {
            w.editor.tab = t; RunLoop.main.run(until: Date().addingTimeInterval(0.5)); guard let v = win.contentView?.superview, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: snapshots!.appendingPathComponent("window-\(w.editor.kind.rawValue)-\(t.replacingOccurrences(of: " ", with: "-")).png"))
        }
        win.orderOut(nil)
    }
    /// A whole mail merge: list, greeting, preview, and the letters in a new document.
    private static func mergeTest(_ w: EditorWindow) {
        guard let t = UserDefaults.standard.string(forKey: "testRecipients") ?? ProcessInfo.processInfo.environment["QO_LIST"] else { return }
        func wait(_ ok: () -> Bool) { let end = Date() + 20; while !ok(), Date() < end { RunLoop.main.run(until: Date() + 0.05) } }
        func text(_ x: EditorWindow) -> String { (x.agent("read", [:]).result?["text"] as? String ?? "").replacingOccurrences(of: "\n", with: " / ") }
        w.useRecipients(URL(fileURLWithPath: t)); wait { w.editor.merge.count > 0 }; print("merge", w.editor.merge.count, w.editor.merge.fields); w.editor.command("selectAll"); w.editor.deleteSelection(); w.greeting(); print(" letter:", text(w))
        w.mergeStep(.min); w.mergeStep(1); print(" second:", text(w)); run2(w); let had = NSDocumentController.shared.documents.count; w.finishMerge(0, 99999, print: false); wait { NSDocumentController.shared.documents.count > had || w.editor.message != nil }
        if let d = NSDocumentController.shared.documents.last, let x = d.windowControllers.first as? EditorWindow { print(" merged:", x.editor.pageCount, "pages:", text(x).prefix(400)); d.updateChangeCount(.changeCleared); d.close() } else { print(" MERGE FAILED", w.editor.message ?? "") }
    }
    private static func run2(_ w: EditorWindow) { finishMerge(w, print: false); mergeMail(w) }
    static func all(_ files: [String], _ out: URL) throws {
        snapshots = out; try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true); NSApp.appearance = NSAppearance(named: .darkAqua)
        for f in files {
            let d = OfficeDocument(); try d.read(from: URL(fileURLWithPath: f), ofType: ""); d.makeWindowControllers(); guard let w = d.windowControllers.first as? EditorWindow else { continue }
            let run = { (n: String, go: () -> Void) in suffix = n; go() }
            switch d.kind {
            case .document: ribbon(w, ["Mailings", "View"]); run("", { manageStyles(w) }); w.run("macros", [["id": "a", "name": "Add a line", "code": "(function () {\n    var p = Api.CreateParagraph();\n    p.AddText(\"Hello\");\n})();"]]); run("", { macros(w) }); mergeTest(w); run("", { labels(w) }); run("", { envelope(w) }); w.run("mergePreview", -1); run("", { icons(w) }); run("", { encrypt(w) }); w.layout("outline"); ribbon(w, ["Outlining"]); w.layout("print"); w.run("smartArt", "BasicProcess"); w.editor.panel = .smartArt; ribbon(w, ["SmartArt Design"]); w.editor.panel = nil; run("", { font(w) }); run("", { paragraph(w) }); run("-2", { paragraph(w, page: 1) }); run("", { tabs(w) }); run("", { borders(w) }); run("-page", { borders(w, page: 1) }); run("-shading", { borders(w, page: 2) }); run("", { document(w) }); run("-paper", { document(w, page: 1) }); run("-layout", { document(w, page: 2) }); run("", { columns(w) }); run("", { newStyle(w) }); run("", { lists(w) }); run("-word", { goTo(w) }); run("-word", { pasteSpecial(w) })
            case .spreadsheet: run("", { protect(w, on: true) }); run("", { headerFooter(w) }); w.run("sheetView", 2); ribbon(w, ["View"]); w.run("sheetView", 0); ribbon(w, ["Insert"]); (w.canvas as? GridCanvas)?.select((1, 1), (1, 1)); w.newPivot(); w.run("pivotField", ["field": 5, "to": "rows"] as [String: Any]); ribbon(w, ["PivotTable Analyze"]); run("", { calculated(w) }); w.run("sheet", w.editor.sheets.count - 1); run("", { slicers(w) }); w.run("sheet", w.editor.sheets.firstIndex { $0.name == "Orders" } ?? 0); (w.canvas as? GridCanvas)?.select((1, 1), (5, 8)); for i in 0..<6 { run("-\(i)", { cells(w, page: i) }) }; run("", { sort(w) }); run("", { pasteSpecial(w) }); run("", { validation(w) }); run("", { goalSeek(w) }); run("", { names(w) }); run("-excel", { goTo(w) })
            case .presentation: ribbon(w, ["Record", "Transitions", "Insert"]); w.run("shape3D", ["rx": 45]); w.editor.outlining = true; ribbon(w, ["View", "Animations"]); w.master("notesMaster"); ribbon(w, ["Notes Master"]); w.setViewing(true); w.masterView(false); ribbon(w, ["Home"]) }
            d.close()
        }
    }
    #endif
    static func read<T: Decodable>(_ type: T.Type, _ e: Editor, _ function: String) -> T? {
        guard let s = try? e.host.call(function).toString() else { return nil }
        return try? JSONDecoder().decode(type, from: Data(s.utf8))
    }
    static func font(_ w: EditorWindow) {
        guard let p = read(FontProps.self, w.editor, "__qoFontProps") else { return }
        show("Font", over: w.window) { FontDialog(now: p, p: p, window: w, done: $0) }
    }
    static func paragraph(_ w: EditorWindow, page: Int = 0) {
        guard w.editor.kind != .spreadsheet, let p = read(ParaProps.self, w.editor, "__qoParaProps") else { return }
        show("Paragraph", over: w.window) { ParagraphDialog(now: p, p: p, page: page, window: w, done: $0) }
    }
    static func tabs(_ w: EditorWindow) {
        guard let p = read(ParaProps.self, w.editor, "__qoParaProps") else { return }
        show("Tabs", over: w.window) { TabsDialog(list: p.tabs, window: w, done: $0) }
    }
    static func cells(_ w: EditorWindow, page: Int = 0) {
        w.finishEditing()
        guard let c = read(CellProps.self, w.editor, "__qoCellProps"), let f = read(FontProps.self, w.editor, "__qoFontProps") else { return }
        show("Format Cells", over: w.window) { CellsDialog(was: c, c: c, wasFont: f, font: f, page: page, window: w, done: $0) }
    }
}

struct FontProps: Codable, Equatable {
    var font: String, size: Double
    var bold = false, italic = false, underline = false, strike = false, superscript = false, `subscript` = false
    var dstrike, caps, smallCaps, hidden: Bool?, spacing, position: Double?, color: [Int]?
    /// Word only: underline style and color, scale in percent, kerning from a size on, emphasis mark, old effects, OpenType.
    var u: Int?, uc: [Int]?, scale, kern: Double?, em: String?, outline, shadow, emboss, imprint: Bool?, lig, numForm, numSpacing: Int?
    /// The settings that differ from `o`, by the engine's names.
    func changes(from o: FontProps) -> [String: Any] {
        var d: [String: Any] = [:]
        if font != o.font { d["font"] = font }; if size != o.size { d["size"] = size }
        for (k, a, b) in [("bold", bold, o.bold), ("italic", italic, o.italic), ("underline", underline, o.underline), ("strike", strike, o.strike), ("dstrike", dstrike ?? false, o.dstrike ?? false), ("caps", caps ?? false, o.caps ?? false), ("smallCaps", smallCaps ?? false, o.smallCaps ?? false), ("hidden", hidden ?? false, o.hidden ?? false)] where a != b { d[k] = a }
        if superscript != o.superscript || self.subscript != o.subscript { d["superscript"] = superscript; d["subscript"] = self.subscript }
        if u != o.u, let u { d["u"] = u; d["underline"] = nil }; if uc != o.uc { d["uc"] = uc ?? NSNull() }; if scale != o.scale { d["scale"] = scale ?? 100 }; if kern != o.kern { d["kern"] = kern ?? 0 }; if em != o.em { d["em"] = em ?? "none" }
        for (k, a, b) in [("outline", outline, o.outline), ("shadow", shadow, o.shadow), ("emboss", emboss, o.emboss), ("imprint", imprint, o.imprint)] where a != b { d[k] = a ?? false }
        for (k, a, b) in [("lig", lig, o.lig), ("numForm", numForm, o.numForm), ("numSpacing", numSpacing, o.numSpacing)] where a != b { d[k] = a ?? 0 }
        if spacing != o.spacing { d["spacing"] = spacing ?? 0 }; if position != o.position { d["position"] = position ?? 0 }
        return d
    }
}
struct ParaProps: Codable, Equatable {
    var align: Int?, outline = -1, left = 0.0, right = 0.0, special = 0, by = 0.0, before = 0.0, after = 0.0, rule = 1, line = 1.0
    var contextual = false, widow = false, keepNext = false, keepLines = false, pageBreak = false, suppress = false, tabs: [[Double]] = []
}
struct CellProps: Codable, Equatable {
    var pattern: Int?
    var format = "General", align: Int?, valign: Int?, wrap = false, shrink = false, indent = 0, angle = 0, locked = true, hidden = false, merged = false
    var sides: [String: Int] = [:], text = "", number: Double?, fill: [Int]?
}

// MARK: parts every dialog uses
/// Page names on the top edge of a framed area, as in Office's dialogs.
struct Pages<C: View>: View {
    let names: [String]
    @Binding var page: Int
    let height: CGFloat
    @ViewBuilder let content: C
    var body: some View {
        // One frame around the whole page, however many parts it has.
        VStack(alignment: .leading, spacing: 12) { content }.padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).frame(height: height - 12)
            .overlay { RoundedRectangle(cornerRadius: 6).stroke(.primary.opacity(0.13)) }.background { RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.02)) }.padding(.top, 12)
            .overlay(alignment: .top) { Picker("", selection: $page) { ForEach(names.indices, id: \.self) { Text(names[$0]).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize().background(Color(nsColor: .windowBackgroundColor), in: Capsule()) }
    }
}
struct Frame<Content: View>: View {
    var extra: [(String, () -> Void)] = []
    var width: CGFloat = 570
    let ok: () -> Void, cancel: () -> Void
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 14) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 10) {
                ForEach(Array(extra.enumerated()), id: \.offset) { _, x in Button(x.0, action: x.1) }
                Spacer()
                Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
                Button("OK", action: ok).keyboardShortcut(.defaultAction)
            }.controlSize(.regular)
        }.padding(18).frame(width: width).fixedSize()
    }
}
struct Heading: View { let t: String; init(_ t: String) { self.t = t }; var body: some View { Text(t).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading) } }
/// A label to the left of its control, lined up with its neighbours.
struct Line<C: View>: View {
    let t: String, w: CGFloat, c: C
    init(_ t: String, _ w: CGFloat = 104, @ViewBuilder _ c: () -> C) { self.t = t; self.w = w; self.c = c() }
    var body: some View { HStack(spacing: 8) { Text(t).lineLimit(1).frame(width: w, alignment: .trailing); c } }
}
/// A number with its unit and up and down arrows.
struct Number: View {
    @Binding var v: Double
    var unit = "", step = 1.0, range = 0.0...1584.0, width: CGFloat = 62
    var body: some View {
        HStack(spacing: 3) {
            TextField("", text: Binding(get: { v.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) + unit }, set: { if let n = Self.parse($0) { v = min(range.upperBound, max(range.lowerBound, n)) } })).frame(width: width)
            Stepper("", value: $v, in: range, step: step).labelsHidden()
        }
    }
    static func parse(_ s: String) -> Double? { Double(s.filter { $0.isNumber || $0 == "." || $0 == "-" || $0 == "," }.replacingOccurrences(of: ",", with: ".")) }
}
extension Optional where Wrapped == Bool { fileprivate var on: Bool { get { self ?? false } set { self = newValue } } }

// MARK: Font
private struct FontPage: View {
    @Binding var p: FontProps
    @Binding var color: [Int]?
    let editor: Editor
    private var face: Binding<Int> { Binding(get: { (p.bold ? 1 : 0) + (p.italic ? 2 : 0) }, set: { p.bold = $0 & 1 == 1; p.italic = $0 & 2 == 2 }) }
    private var word: Bool { editor.kind == .document }
    private var cell: Bool { editor.kind == .spreadsheet }
    private static let lines = [(11, "(none)"), (17, "Words only"), (12, "Single"), (10, "Double"), (13, "Thick"), (8, "Dotted"), (9, "Thick dotted"), (0, "Dashed"), (3, "Thick dashed"), (4, "Long dashed"), (5, "Thick long dashed"), (6, "Dot dash"), (2, "Thick dot dash"), (7, "Dot dot dash"), (1, "Thick dot dot dash"), (14, "Wavy"), (16, "Thick wavy"), (15, "Double wavy")]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) { Text("Font:"); ComboBox(value: p.font, choices: Fonts.families, label: "Font") { p.font = $0 }.frame(width: 222, height: 24) }
                VStack(alignment: .leading, spacing: 4) { Text("Font style:"); Picker("", selection: face) { Text("Regular").tag(0); Text("Italic").tag(2); Text("Bold").tag(1); Text("Bold Italic").tag(3) }.labelsHidden().frame(width: 130, alignment: .leading) }
                VStack(alignment: .leading, spacing: 4) { Text("Size:"); ComboBox(value: p.size.formatted(), choices: ["8", "9", "10", "11", "12", "14", "16", "18", "20", "24", "28", "32", "36", "48", "72"], label: "Size") { if let n = Double($0), n >= 1, n <= 1638 { p.size = n } }.frame(width: 70, height: 24) }
            }
            Heading("Color & Underline")
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) { Text("Font color:"); ColorWell(color: Binding(get: { color ?? p.color }, set: { color = $0 }), editor: editor, none: nil) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Underline style:")
                    if word { Picker("", selection: Binding(get: { p.u ?? 11 }, set: { p.u = $0; p.underline = $0 != 11 })) { ForEach(Self.lines, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().frame(width: 150, alignment: .leading) }
                    else { Picker("", selection: $p.underline) { Text("(none)").tag(false); Text("Single").tag(true) }.labelsHidden().frame(width: 150, alignment: .leading) }
                }
                if word { VStack(alignment: .leading, spacing: 4) { Text("Underline color:"); ColorWell(color: $p.uc, editor: editor, none: "Automatic") }.disabled((p.u ?? 11) == 11) }
            }.padding(.leading, 12)
            Divider()
            Heading("Effects")
            HStack(alignment: .top, spacing: word ? 36 : 70) {
                VStack(alignment: .leading, spacing: 5) {
                    Toggle("Strikethrough", isOn: Binding(get: { p.strike }, set: { p.strike = $0; if $0, p.dstrike != nil { p.dstrike = false } }))
                    if !cell { Toggle("Double strikethrough", isOn: Binding(get: { p.dstrike.on }, set: { p.dstrike = $0; if $0 { p.strike = false } })) }
                    Toggle("Superscript", isOn: Binding(get: { p.superscript }, set: { p.superscript = $0; if $0 { p.subscript = false } }))
                    Toggle("Subscript", isOn: Binding(get: { p.subscript }, set: { p.subscript = $0; if $0 { p.superscript = false } }))
                }
                if !cell {
                    VStack(alignment: .leading, spacing: 5) {
                        Toggle("Small caps", isOn: Binding(get: { p.smallCaps.on }, set: { p.smallCaps = $0; if $0 { p.caps = false } }))
                        Toggle("All caps", isOn: Binding(get: { p.caps.on }, set: { p.caps = $0; if $0 { p.smallCaps = false } }))
                        if word { Toggle("Hidden", isOn: $p.hidden.on) }
                    }
                }
                if word {
                    VStack(alignment: .leading, spacing: 5) { Toggle("Shadow", isOn: $p.shadow.on); Toggle("Outline", isOn: $p.outline.on); Toggle("Emboss", isOn: Binding(get: { p.emboss.on }, set: { p.emboss = $0; if $0 { p.imprint = false } })); Toggle("Engrave", isOn: Binding(get: { p.imprint.on }, set: { p.imprint = $0; if $0 { p.emboss = false } })) }
                }
            }.padding(.leading, 12)
        }
    }
}
extension Binding where Value == Bool? { fileprivate var on: Binding<Bool> { Binding<Bool>(get: { wrappedValue ?? false }, set: { wrappedValue = $0 }) } }

/// The chosen font between two rules, on white, as Office previews it.
private struct FontPreview: View {
    let p: FontProps, color: [Int]?
    var body: some View {
        HStack(spacing: 14) {
            Rectangle().fill(.black).frame(height: 1)
            Text(text).lineLimit(1).fixedSize().foregroundStyle(tint)
            Rectangle().fill(.black).frame(height: 1)
        }.frame(width: 410, height: 78).background(.white).clipped().overlay { Rectangle().stroke(.secondary.opacity(0.5)) }.frame(maxWidth: .infinity)
    }
    private var tint: Color { color.map { Color(red: Double($0[0]) / 255, green: Double($0[1]) / 255, blue: Double($0[2]) / 255) } ?? .black }
    private var text: AttributedString {
        var a = AttributedString(p.caps == true || p.smallCaps == true ? p.font.uppercased() : p.font)
        var f = Font.custom(p.font, size: min(40, p.size * (p.smallCaps == true || p.superscript || p.subscript ? 0.7 : 1))); if p.bold { f = f.bold() }; if p.italic { f = f.italic() }
        a.font = f; if p.underline { a.underlineStyle = .single }; if p.strike || p.dstrike == true { a.strikethroughStyle = p.strike ? .single : .double }
        a.kern = p.spacing ?? 0; a.baselineOffset = (p.position ?? 0) + (p.superscript ? 5 : p.subscript ? -3 : 0); return a
    }
}
private struct FontDialog: View {
    let now: FontProps
    @State var p: FontProps
    @State private var color: [Int]?
    @State private var page = 0
    let window: EditorWindow, done: () -> Void
    /// Spacing and position are a choice with an amount, which is what the file stores as one signed number.
    private func signed(_ t: String, _ names: (String, String), _ v: Binding<Double?>) -> some View {
        let x = v.wrappedValue ?? 0
        return HStack { Line(t) { Picker("", selection: Binding(get: { x > 0 ? 1 : x < 0 ? -1 : 0 }, set: { v.wrappedValue = Double($0) * max(1, abs(x)) })) { Text("Normal").tag(0); Text(names.0).tag(1); Text(names.1).tag(-1) }.labelsHidden().frame(width: 140, alignment: .leading) }
            Text("By:").fixedSize(); Number(v: Binding(get: { abs(x) }, set: { v.wrappedValue = x < 0 ? -$0 : $0 }), unit: x == 0 ? "" : " pt", step: 0.5) }
    }
    var body: some View {
        Frame(extra: window.editor.kind == .document ? [("Default…", { apply(); window.run("defaultFont", [p.font, p.size]); done() })] : [], ok: { apply(); done() }, cancel: done) {
            Pages(names: ["Font", "Advanced"], page: $page, height: 500) {
                if page == 0 { VStack(alignment: .leading, spacing: 12) { FontPage(p: $p, color: $color, editor: window.editor); Spacer(minLength: 4); Divider(); Heading("Preview"); FontPreview(p: p, color: color ?? p.color) } }
                else { VStack(alignment: .leading, spacing: 12) {
                    Heading("Character Spacing")
                    if window.editor.kind == .document { Line("Scale:") { Number(v: Binding(get: { p.scale ?? 100 }, set: { p.scale = $0 }), unit: "%", step: 10, range: 1...600) } }
                    signed("Spacing:", ("Expanded", "Condensed"), $p.spacing); signed("Position:", ("Raised", "Lowered"), $p.position)
                    if window.editor.kind == .document {
                        HStack { Toggle("Kerning for fonts:", isOn: Binding(get: { (p.kern ?? 0) > 0 }, set: { p.kern = $0 ? 8 : 0 })); Number(v: Binding(get: { p.kern ?? 0 }, set: { p.kern = $0 }), unit: " pt").disabled((p.kern ?? 0) == 0); Text("and above") }
                        Line("Emphasis mark:") { Picker("", selection: Binding(get: { p.em ?? "none" }, set: { p.em = $0 })) { Text("(none)").tag("none"); Text("Dot").tag("dot"); Text("Comma").tag("comma"); Text("Circle").tag("circle"); Text("Dot below").tag("underDot") }.labelsHidden().frame(width: 140, alignment: .leading) }
                        Heading("Advanced Typography")
                        Line("Ligatures:") { Picker("", selection: Binding(get: { p.lig ?? 0 }, set: { p.lig = $0 })) { Text("None").tag(0); Text("Standard Only").tag(1); Text("Standard and Contextual").tag(3); Text("Historical and Discretionary").tag(12); Text("All").tag(15) }.labelsHidden().frame(width: 200, alignment: .leading) }
                        Line("Number spacing:") { Picker("", selection: Binding(get: { p.numSpacing ?? 0 }, set: { p.numSpacing = $0 })) { Text("Default").tag(0); Text("Proportional").tag(1); Text("Tabular").tag(2) }.labelsHidden().frame(width: 140, alignment: .leading) }
                        Line("Number forms:") { Picker("", selection: Binding(get: { p.numForm ?? 0 }, set: { p.numForm = $0 })) { Text("Default").tag(0); Text("Lining").tag(1); Text("Old-style").tag(2) }.labelsHidden().frame(width: 140, alignment: .leading) }
                    }
                    Spacer(minLength: 4); Divider(); Heading("Preview"); FontPreview(p: p, color: color ?? p.color)
                } }
            }
        }
    }
    private func apply() { var d = p.changes(from: now); if let color { d["color"] = color }; if !d.isEmpty { window.run("fontProps", d) } }
}

// MARK: Paragraph
private struct ParagraphDialog: View {
    let now: ParaProps
    @State var p: ParaProps
    @State var page: Int
    let window: EditorWindow, done: () -> Void
    private func length(_ v: Binding<Double>, _ range: ClosedRange<Double> = -22...22) -> Number {
        let u = Prefs.unit; return Number(v: Binding(get: { v.wrappedValue * u.perInch }, set: { v.wrappedValue = $0 / u.perInch }), unit: u.perInch == 1 ? "\"" : " cm", step: u.step, range: range.lowerBound * u.perInch...range.upperBound * u.perInch)
    }
    /// The seven choices Word offers, which the file stores as a rule and an amount.
    private var spacing: Binding<Int> {
        Binding(get: { p.rule == 0 ? 3 : p.rule == 2 ? 4 : p.line == 1 ? 0 : p.line == 1.5 ? 1 : p.line == 2 ? 2 : 5 },
                set: { switch $0 { case 0: (p.rule, p.line) = (1, 1); case 1: (p.rule, p.line) = (1, 1.5); case 2: (p.rule, p.line) = (1, 2); case 3: (p.rule, p.line) = (0, 12); case 4: (p.rule, p.line) = (2, 12); default: (p.rule, p.line) = (1, 3) } })
    }
    var body: some View {
        let word = window.editor.kind == .document
        Frame(extra: word ? [("Tabs…", { apply(); done(); DispatchQueue.main.async { Dialogs.tabs(window) } })] : [], width: 590, ok: { apply(); done() }, cancel: done) {
            Pages(names: word ? ["Indents and Spacing", "Line and Page Breaks"] : ["Indents and Spacing"], page: $page, height: word ? 530 : 470) {
                if page == 0 { VStack(alignment: .leading, spacing: 11) {
                    Heading("General")
                    Line("Alignment:") { Picker("", selection: Binding(get: { p.align ?? 1 }, set: { p.align = $0 })) { Text("Left").tag(1); Text("Centered").tag(2); Text("Right").tag(0); Text("Justified").tag(3) }.labelsHidden().frame(width: 120, alignment: .leading) }
                    if word { Line("Outline Level:") { Picker("", selection: $p.outline) { Text("Body Text").tag(-1); ForEach(0..<9) { Text("Level \($0 + 1)").tag($0) } }.labelsHidden().frame(width: 120, alignment: .leading) } }
                    Divider(); Heading("Indentation")
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 6) { Line("Left:", 90) { length($p.left) }; Line("Right:", 90) { length($p.right) } }
                        Line("Special:", 56) { Picker("", selection: Binding(get: { p.special }, set: { p.special = $0; if $0 == 0 { p.by = 0 } else if p.by == 0 { p.by = 0.5 } })) { Text("(none)").tag(0); Text("First line").tag(1); Text("Hanging").tag(2) }.labelsHidden().frame(width: 104) }
                        Text("By:").fixedSize(); length(Binding(get: { p.by }, set: { p.by = $0; if p.special == 0, $0 > 0 { p.special = 1 } }), 0...22)
                    }
                    Divider(); Heading("Spacing")
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 6) { Line("Before:", 90) { Number(v: $p.before, unit: " pt", step: 6) }; Line("After:", 90) { Number(v: $p.after, unit: " pt", step: 6) } }
                        Line("Line spacing:", 84) { Picker("", selection: spacing) { Text("Single").tag(0); Text("1.5 lines").tag(1); Text("Double").tag(2); Text("At least").tag(3); Text("Exactly").tag(4); Text("Multiple").tag(5) }.labelsHidden().frame(width: 100) }
                        Text("At:").fixedSize(); Number(v: $p.line, unit: p.rule == 1 ? "" : " pt", step: p.rule == 1 ? 0.5 : 1, range: 0.06...1584, width: 52).disabled(spacing.wrappedValue < 3)
                    }
                    if word { Toggle("Don't add space between paragraphs of the same style", isOn: $p.contextual).padding(.leading, 30) }
                    ParagraphPreview(p: p)
                } } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Heading("Pagination")
                        Group { Toggle("Widow/Orphan control", isOn: $p.widow); Toggle("Keep with next", isOn: $p.keepNext); Toggle("Keep lines together", isOn: $p.keepLines); Toggle("Page break before", isOn: $p.pageBreak) }.padding(.leading, 12)
                        Divider(); Heading("Formatting Exceptions"); Toggle("Suppress line numbers", isOn: $p.suppress).padding(.leading, 12)
                        Spacer(); ParagraphPreview(p: p)
                    }
                }
            }
        }
    }
    private func apply() {
        var d: [String: Any] = [:]
        if p.align != now.align { d["align"] = p.align ?? 1 }; if p.outline != now.outline { d["outline"] = p.outline }
        if (p.left, p.right) != (now.left, now.right) || (p.special, p.by) != (now.special, now.by) { d["left"] = p.left; d["right"] = p.right; d["special"] = p.special; d["by"] = p.by }
        if p.before != now.before { d["before"] = p.before }; if p.after != now.after { d["after"] = p.after }; if (p.rule, p.line) != (now.rule, now.line) { d["rule"] = p.rule; d["line"] = p.line }
        for (k, a, b) in [("contextual", p.contextual, now.contextual), ("widow", p.widow, now.widow), ("keepNext", p.keepNext, now.keepNext), ("keepLines", p.keepLines, now.keepLines), ("pageBreak", p.pageBreak, now.pageBreak), ("suppress", p.suppress, now.suppress)] where a != b { d[k] = a }
        if !d.isEmpty { window.run("paraProps", d) }
    }
}
/// Grey lines before and after, and the paragraph itself in black, drawn with the chosen indents and spacing.
private struct ParagraphPreview: View {
    let p: ParaProps
    var body: some View {
        Canvas { g, s in
            let inch = 26.0, x0 = 24.0, w = s.width - 48; var y = 10.0
            func line(_ a: Double, _ b: Double, _ c: Color) { g.fill(Path(CGRect(x: x0 + a, y: y, width: max(6, b - a), height: 3)), with: .color(c)) }
            for _ in 0..<2 { line(0, w, .gray.opacity(0.45)); y += 6 }
            y += p.before * 0.35; let step = p.rule == 1 ? 6 * max(0.6, min(4, p.line)) : max(4, min(24, p.line * 0.45))
            for i in 0..<4 {
                let l = p.left * inch + (p.special == 1 && i == 0 || p.special == 2 && i > 0 ? p.by * inch : 0), r = w - p.right * inch, full = r - l, len = i == 3 ? full * 0.55 : i % 2 == 0 || p.align == 3 ? full : full * 0.93
                let shift = p.align == 2 ? (full - len) / 2 : p.align == 0 ? full - len : 0
                line(l + shift, l + shift + len, .black); y += step
            }
            y += p.after * 0.35; for _ in 0..<4 { line(0, w, .gray.opacity(0.45)); y += 6 }
        }.frame(width: 490, height: 84).background(.white).clipped().overlay { Rectangle().stroke(.secondary.opacity(0.5)) }.frame(maxWidth: .infinity)
    }
}
private struct TabsDialog: View {
    @State var list: [[Double]]
    @State private var place = ""
    @State private var picked: Int?
    @State private var kind = 8.0
    @State private var leader = 4.0
    let window: EditorWindow, done: () -> Void
    private var u: Prefs.Unit { Prefs.unit }
    private func set() { guard let n = Number.parse(place), n > 0 else { return }; let v = n / u.perInch; list.removeAll { abs($0[0] - v) < 0.005 }; list.append([v, kind, leader]); list.sort { $0[0] < $1[0] }; place = "" }
    var body: some View {
        Frame(extra: [("Clear All", { list = [] })], width: 440, ok: { set(); window.run("paraProps", ["tabs": list]); done() }, cancel: done) {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tab stops:"); TextField("", text: $place).onSubmit(set)
                    List(selection: $picked) { ForEach(list.indices, id: \.self) { i in Text((list[i][0] * u.perInch).formatted(.number.precision(.fractionLength(0...2))) + (u.perInch == 1 ? "\"" : " cm")).tag(i) } }.frame(height: 130).border(.secondary.opacity(0.3))
                    HStack { Button("Set", action: set).disabled(place.isEmpty); Button("Clear") { if let i = picked, list.indices.contains(i) { list.remove(at: i); picked = nil } }.disabled(picked == nil) }
                }.frame(width: 170)
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Alignment", selection: $kind) { Text("Left").tag(8.0); Text("Center").tag(1.0); Text("Right").tag(7.0); Text("Decimal").tag(3.0); Text("Bar").tag(0.0) }.pickerStyle(.radioGroup)
                    Picker("Leader", selection: $leader) { Text("None").tag(4.0); Text("……").tag(0.0); Text("- - -").tag(2.0); Text("____").tag(5.0) }.pickerStyle(.radioGroup)
                }
            }
        }
    }
}

// MARK: Format Cells
private struct CellsDialog: View {
    let was: CellProps
    @State var c: CellProps
    let wasFont: FontProps
    @State var font: FontProps
    @State var page: Int
    @State private var color: [Int]?
    @State private var sides: [String: [Any]?] = [:]
    @State private var style = 7
    @State private var ink = [0, 0, 0]
    @State private var fill: [Int]?
    @State private var filled = false
    @State private var pattern: Int?
    @State private var patternInk = [0, 0, 0]
    @State private var category = ""
    @State private var places = 2
    @State private var commas = false
    @State private var negative = 0
    let window: EditorWindow, done: () -> Void

    static let categories = ["General", "Number", "Currency", "Accounting", "Date", "Time", "Percentage", "Fraction", "Scientific", "Text", "Special", "Custom"]
    private static let lists: [String: [String]] = [
        "Date": ["m/d/yy", "m/d/yyyy", "[$-409]dddd, mmmm d, yyyy", "yyyy-mm-dd", "m/d", "d-mmm", "d-mmm-yy", "mmm-yy", "mmmm-yy", "[$-409]mmmm d, yyyy", "m/d/yy h:mm"],
        "Time": ["h:mm AM/PM", "h:mm", "h:mm:ss AM/PM", "h:mm:ss", "[h]:mm:ss", "mm:ss.0"],
        "Fraction": ["# ?/?", "# ??/??", "# ???/???", "# ?/2", "# ?/4", "# ?/8", "# ??/16", "# ?/10", "# ??/100"],
        "Special": ["00000", "00000-0000", "[<=9999999]###-####;(###) ###-####", "000-00-0000"],
        "Custom": ["General", "0", "0.00", "#,##0", "#,##0.00", "#,##0_);(#,##0)", "#,##0_);[Red](#,##0)", "$#,##0_);($#,##0)", "$#,##0.00_);[Red]($#,##0.00)", "0%", "0.00%", "0.00E+00", "##0.0E+0", "# ?/?", "m/d/yy", "d-mmm-yy", "d-mmm", "mmm-yy", "h:mm AM/PM", "h:mm:ss", "m/d/yy h:mm", "[h]:mm:ss", "@"]]
    private static let help = ["General": "General format cells have no specific number format.", "Number": "Number is used for general display of numbers. Currency and Accounting offer specialized formatting for monetary value.",
        "Currency": "Currency formats are used for general monetary values. Use Accounting formats to align decimal points in a column.", "Accounting": "Accounting formats line up the currency symbols and decimal points in a column.",
        "Percentage": "Percentage formats multiply the cell value by 100 and display the result with a percent symbol.", "Text": "Text format cells are treated as text even when a number is in the cell. The cell is displayed exactly as entered.", "Custom": "Type the number format code, using one of the existing codes as a starting point."]
    private static func category(_ f: String) -> String {
        if f == "General" { return f }; if f == "@" { return "Text" }; for k in ["Special", "Fraction", "Date", "Time"] where lists[k]!.contains(f) { return k }
        if f.contains("_(* ") || f.contains("_($* ") { return "Accounting" }; if f.range(of: #"^0(\.0+)?%$"#, options: .regularExpression) != nil { return "Percentage" }; if f.range(of: #"^0(\.0+)?E\+00$"#, options: .regularExpression) != nil { return "Scientific" }
        if f.range(of: #"^\$#,##0(\.0+)?(;.*)?$"#, options: .regularExpression) != nil { return "Currency" }; if f.range(of: #"^(#,##)?0(\.0+)?(;.*)?$"#, options: .regularExpression) != nil { return "Number" }; return "Custom"
    }
    private func code(_ k: String) -> String {
        let d = places > 0 ? "." + String(repeating: "0", count: places) : ""
        switch k {
        case "General": return "General"; case "Text": return "@"; case "Percentage": return "0\(d)%"; case "Scientific": return "0\(d)E+00"
        case "Accounting": let q = String(repeating: "?", count: places); return "_($* #,##0\(d)_);_($* (#,##0\(d));_($* \"-\"\(q)_);_(@_)"
        case "Number", "Currency": let b = k == "Currency" ? "$#,##0\(d)" : (commas ? "#,##0" : "0") + d; return [b, "\(b);[Red]\(b)", "\(b)_);(\(b))", "\(b)_);[Red](\(b))"][negative]
        default: return c.format
        }
    }
    private func sample(_ f: String) -> String { guard let n = c.number else { return c.text }; return (try? window.editor.host.call("__qoSample", f, n).toString()) ?? "" }

    var body: some View {
        Frame(width: 600, ok: { apply(); done() }, cancel: done) {
            Pages(names: ["Number", "Alignment", "Font", "Border", "Fill", "Protection"], page: $page, height: 460) {
                switch page {
                case 0: number; case 1: alignment; case 3: border; case 4: fills; case 5: protection
                default: VStack(spacing: 12) { FontPage(p: $font, color: $color, editor: window.editor); Spacer(minLength: 0); Heading("Preview"); FontPreview(p: font, color: color ?? font.color) }
                }
            }
        }.onAppear {
            category = Self.category(c.format); let f = c.format.split(separator: ";").first.map(String.init) ?? ""; if category != "General", category != "Text" { places = f.firstIndex(of: ".").map { f[f.index(after: $0)...].prefix { $0 == "0" }.count } ?? 0 }
            commas = f.contains("#,##0"); negative = c.format.contains("[Red](") || c.format.contains("[Red]($") ? 3 : c.format.contains("[Red]") ? 1 : c.format.contains("(") ? 2 : 0
        }
    }
    private var number: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Category:")
                List(selection: Binding(get: { category }, set: { if let k = $0 as String?, k != category { category = k; if !["General", "Text"].contains(k), places == 0 { places = 2 }; c.format = Self.lists[k].map { k == "Custom" ? c.format : $0[0] } ?? code(k) } })) { ForEach(Self.categories, id: \.self) { Text($0).tag($0) } }.frame(width: 140).border(.secondary.opacity(0.3))
            }
            VStack(alignment: .leading, spacing: 10) {
                GroupBox("Sample") { Text(sample(c.format)).lineLimit(1).frame(maxWidth: .infinity, minHeight: 20, alignment: .leading).padding(.horizontal, 4) }
                if ["Number", "Currency", "Accounting", "Percentage", "Scientific"].contains(category) {
                    HStack { Text("Decimal places:"); Number(v: Binding(get: { Double(places) }, set: { places = Int($0); c.format = code(category) }), range: 0...30, width: 44) }
                }
                if category == "Number" { Toggle("Use 1000 Separator (,)", isOn: Binding(get: { commas }, set: { commas = $0; c.format = code(category) })) }
                if category == "Number" || category == "Currency" {
                    Text("Negative numbers:")
                    List(selection: Binding(get: { negative }, set: { if let n = $0 as Int? { negative = n; c.format = code(category) } })) {
                        let m = (category == "Currency" ? "$" : "") + (commas || category == "Currency" ? "1,234" : "1234") + (places > 0 ? "." + String("1000000000000000000000000000000".prefix(places)) : "")
                        Text("-" + m).tag(0); Text(m).foregroundStyle(.red).tag(1); Text("(\(m))").tag(2); Text("(\(m))").foregroundStyle(.red).tag(3)
                    }.frame(height: 100).border(.secondary.opacity(0.3))
                }
                if let l = Self.lists[category] {
                    Text("Type:"); if category == "Custom" { TextField("", text: $c.format) }
                    List(selection: Binding(get: { c.format }, set: { if let f = $0 as String? { c.format = f } })) {
                        ForEach(l, id: \.self) { f in Text(category == "Custom" ? f : category == "Special" ? ["Zip Code", "Zip Code + 4", "Phone Number", "Social Security Number"][l.firstIndex(of: f)!] : (try? window.editor.host.call("__qoSample", f, category == "Fraction" ? 0.3125 : 40982.5632).toString()) ?? f).tag(f) }
                    }.border(.secondary.opacity(0.3))
                }
                Spacer(minLength: 0); if let h = Self.help[category] { Text(h).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private var alignment: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Heading("Text alignment")
                Line("Horizontal:", 80) { Picker("", selection: Binding(get: { c.align ?? -1 }, set: { c.align = $0 < 0 ? nil : $0 })) { Text("General").tag(-1); Text("Left (Indent)").tag(1); Text("Center").tag(2); Text("Right (Indent)").tag(0); Text("Justify").tag(3) }.labelsHidden().frame(width: 140, alignment: .leading) }
                Line("Vertical:", 80) { Picker("", selection: Binding(get: { c.valign ?? 0 }, set: { c.valign = $0 })) { Text("Top").tag(4); Text("Center").tag(1); Text("Bottom").tag(0) }.labelsHidden().frame(width: 140, alignment: .leading) }
                Line("Indent:", 80) { Number(v: Binding(get: { Double(c.indent) }, set: { c.indent = Int($0) }), range: 0...250, width: 44) }
                Heading("Text control").padding(.top, 8)
                Group { Toggle("Wrap text", isOn: Binding(get: { c.wrap }, set: { c.wrap = $0; if $0 { c.shrink = false } })); Toggle("Shrink to fit", isOn: $c.shrink).disabled(c.wrap); Toggle("Merge cells", isOn: $c.merged) }.padding(.leading, 12); Spacer()
            }
            VStack(alignment: .leading, spacing: 10) {
                Heading("Orientation")
                Dial(angle: $c.angle).frame(width: 120, height: 150); HStack { Number(v: Binding(get: { Double(c.angle) }, set: { c.angle = Int($0) }), range: -90...90, width: 44); Text("Degrees") }.disabled(c.angle == 255); Toggle("Vertical text", isOn: Binding(get: { c.angle == 255 }, set: { c.angle = $0 ? 255 : 0 })); Spacer()
            }.frame(width: 170)
        }
    }
    // Styles in the order Excel lists them: hair to double. The numbers are the engine's.
    private static let lines: [(Int, CGFloat, [CGFloat])] = [(2, 0.5, [1, 1]), (5, 1, [2, 2]), (3, 1, [8, 2, 2, 2, 2, 2]), (4, 1, [8, 2, 2, 2]), (6, 1, [4, 2]), (7, 1, []), (8, 2, [8, 2, 2, 2, 2, 2]), (10, 2, [8, 2, 2, 2]), (11, 2, [6, 3]), (12, 2, []), (13, 3, []), (1, 1, [])]
    private func has(_ s: String) -> Bool { if let v = sides[s] { return v != nil }; return was.sides[s] != nil && !["InnerV", "InnerH"].contains(s) }
    private func put(_ list: [String], _ on: Bool) { for s in list { sides[s] = .some(on ? [style, ink] : nil) } }
    private var many: Bool { (window.editor.state?.ranges ?? []).contains { $0.count == 4 && ($0[0] != $0[2] || $0[1] != $0[3]) } }
    private var border: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Heading("Line"); Text("Style:")
                VStack(spacing: 2) { ForEach(Self.lines, id: \.0) { n, w, d in
                    Button { style = n } label: { StrokeLine(double: n == 1).stroke(.primary, style: StrokeStyle(lineWidth: w, dash: d))  .frame(height: 11).padding(.horizontal, 8).background(style == n ? Color.accentColor.opacity(0.3) : .clear).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Line style \(n)")
                } }.frame(width: 140).padding(4).border(.secondary.opacity(0.3))
                Text("Color:"); ColorWell(color: Binding(get: { ink }, set: { ink = $0 ?? [0, 0, 0] }), editor: window.editor, none: nil)
            }
            VStack(alignment: .leading, spacing: 10) {
                Heading("Presets")
                HStack(spacing: 16) {
                    preset("None", "square.dashed") { put(["Top", "Bottom", "Left", "Right", "InnerV", "InnerH", "DiagD", "DiagU"], false) }; preset("Outline", "square") { put(["Top", "Bottom", "Left", "Right"], true) }
                    preset("Inside", "plus") { put(["InnerV", "InnerH"], true) }.disabled(!many)
                }
                Heading("Border")
                HStack(alignment: .center, spacing: 8) {
                    VStack(spacing: 14) { edge("Top"); if many { edge("InnerH") }; edge("Bottom") }
                    VStack(spacing: 8) {
                        ZStack {
                            Color.white
                            VStack(spacing: many ? 34 : 0) { ForEach(0..<(many ? 2 : 1), id: \.self) { _ in HStack(spacing: many ? 40 : 0) { ForEach(0..<(many ? 2 : 1), id: \.self) { _ in Text("Text").foregroundStyle(.black) } } } }
                            GeometryReader { g in let w = g.size.width, h = g.size.height, a = 12.0
                                Path { p in
                                    if has("Top") { p.move(to: .init(x: a, y: a)); p.addLine(to: .init(x: w - a, y: a)) }; if has("Bottom") { p.move(to: .init(x: a, y: h - a)); p.addLine(to: .init(x: w - a, y: h - a)) }
                                    if has("Left") { p.move(to: .init(x: a, y: a)); p.addLine(to: .init(x: a, y: h - a)) }; if has("Right") { p.move(to: .init(x: w - a, y: a)); p.addLine(to: .init(x: w - a, y: h - a)) }
                                    if has("DiagD") { p.move(to: .init(x: a, y: a)); p.addLine(to: .init(x: w - a, y: h - a)) }; if has("DiagU") { p.move(to: .init(x: a, y: h - a)); p.addLine(to: .init(x: w - a, y: a)) }
                                    if many, has("InnerV") { p.move(to: .init(x: w / 2, y: a)); p.addLine(to: .init(x: w / 2, y: h - a)) }; if many, has("InnerH") { p.move(to: .init(x: a, y: h / 2)); p.addLine(to: .init(x: w - a, y: h / 2)) }
                                }.stroke(Color(red: Double(ink[0]) / 255, green: Double(ink[1]) / 255, blue: Double(ink[2]) / 255), lineWidth: Self.lines.first { $0.0 == style }?.1 ?? 1)
                            }
                        }.frame(width: 210, height: 130).border(.secondary.opacity(0.4))
                        HStack(spacing: 14) { edge("DiagU"); edge("Left"); if many { edge("InnerV") }; edge("Right"); edge("DiagD") }
                    }
                }
                Text("The selected border style can be applied by clicking the presets or the buttons around the preview.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0)
            }
        }
    }
    private func preset(_ t: String, _ s: String, _ run: @escaping () -> Void) -> some View { VStack(spacing: 4) { Button(action: run) { Image(systemName: s).font(.system(size: 20)).frame(width: 34, height: 30) }.accessibilityLabel(t); Text(t).font(.callout) } }
    private func edge(_ s: String) -> some View {
        let i = ["Top": ("square.topthird.inset.filled", "Top Border"), "Bottom": ("square.bottomthird.inset.filled", "Bottom Border"), "Left": ("square.leadingthird.inset.filled", "Left Border"), "Right": ("square.trailingthird.inset.filled", "Right Border"), "InnerH": ("square.split.1x2", "Inside Horizontal Border"), "InnerV": ("square.split.2x1", "Inside Vertical Border"), "DiagU": ("line.diagonal", "Diagonal Up Border"), "DiagD": ("square.split.diagonal", "Diagonal Down Border")][s]!
        return Toggle(isOn: Binding(get: { has(s) }, set: { put([s], $0) })) { Image(systemName: i.0) }.toggleStyle(.button).help(i.1).accessibilityLabel(i.1)
    }
    // Excel's order; the numbers are the engine's.
    private static let patterns: [(String, Int)] = [("75% Gray", 1), ("50% Gray", 16), ("25% Gray", 10), ("12.5% Gray", 8), ("6.25% Gray", 7), ("Horizontal Stripe", 3), ("Vertical Stripe", 6), ("Reverse Diagonal Stripe", 0), ("Diagonal Stripe", 5), ("Diagonal Crosshatch", 2), ("Thick Diagonal Crosshatch", 4), ("Thin Horizontal Stripe", 12), ("Thin Vertical Stripe", 15), ("Thin Reverse Diagonal Stripe", 9), ("Thin Diagonal Stripe", 14), ("Thin Horizontal Crosshatch", 11), ("Thin Diagonal Crosshatch", 13)]
    private var fills: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading("Background color:")
            Button { fill = nil; filled = true } label: { Text("No Color").frame(width: 230) }
            Palette(editor: window.editor) { fill = $0; filled = true }
            HStack(spacing: 14) {
                Text("Pattern style:").fixedSize(); Picker("", selection: Binding(get: { pattern ?? was.pattern ?? -1 }, set: { pattern = $0 })) { Text("Solid").tag(-1); ForEach(Self.patterns, id: \.1) { Text($0.0).tag($0.1) } }.labelsHidden().frame(width: 180)
                Text("Pattern color:").fixedSize(); ColorWell(color: Binding(get: { patternInk }, set: { patternInk = $0 ?? [0, 0, 0]; if pattern == nil { pattern = was.pattern } }), editor: window.editor, none: nil)
            }.padding(.top, 6)
            Heading("Sample").padding(.top, 4)
            Rectangle().fill((filled ? fill : was.fill).map { Color(red: Double($0[0]) / 255, green: Double($0[1]) / 255, blue: Double($0[2]) / 255) } ?? .white).frame(height: 44).border(.secondary.opacity(0.4)); Spacer(minLength: 0)
        }
    }
    private var protection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Locked", isOn: $c.locked); Toggle("Hidden", isOn: $c.hidden)
            Text("Locking cells or hiding formulas has no effect until you protect the worksheet.").foregroundStyle(.secondary).padding(.top, 8).fixedSize(horizontal: false, vertical: true); Spacer()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func apply() {
        var d: [String: Any] = [:]
        if c.format != was.format { d["format"] = c.format }; if c.align != was.align { d["align"] = c.align ?? NSNull() }; if c.valign != was.valign { d["valign"] = c.valign ?? 0 }
        for (k, a, b) in [("wrap", c.wrap, was.wrap), ("shrink", c.shrink, was.shrink), ("merged", c.merged, was.merged), ("locked", c.locked, was.locked), ("hidden", c.hidden, was.hidden)] where a != b { d[k] = a }
        if c.indent != was.indent { d["indent"] = c.indent }; if c.angle != was.angle { d["angle"] = c.angle }; if let p = pattern, p >= 0 { d["pattern"] = [p, patternInk, (filled ? fill : was.fill) ?? NSNull()] as [Any] } else if filled || pattern == -1 && was.pattern != nil { d["fill"] = (filled ? fill : was.fill) ?? NSNull() }
        if !sides.isEmpty { d["sides"] = sides.mapValues { $0 ?? NSNull() as Any } }
        var f = font.changes(from: wasFont); if let color { f["color"] = color }; if !f.isEmpty { d["text"] = f }
        if !d.isEmpty { window.run("cellProps", d) }
    }
}
private struct StrokeLine: Shape { var double = false; func path(in r: CGRect) -> Path { var p = Path(); for y in double ? [r.midY - 1.5, r.midY + 1.5] : [r.midY] { p.move(to: .init(x: r.minX, y: y)); p.addLine(to: .init(x: r.maxX, y: y)) }; return p } }
/// Excel's half clock face for turning text.
private struct Dial: View {
    @Binding var angle: Int
    var body: some View {
        GeometryReader { g in let r = min(g.size.width - 16, g.size.height / 2 - 8), c = CGPoint(x: 10, y: g.size.height / 2)
            ZStack {
                Rectangle().fill(.white).border(.secondary.opacity(0.4))
                ForEach(Array(stride(from: -90, through: 90, by: 15)), id: \.self) { d in let t = Double(d) * .pi / 180; Circle().fill(d == angle ? Color.red : .black).frame(width: d % 45 == 0 ? 5 : 3).position(x: c.x + r * cos(t), y: c.y - r * sin(t)) }
                Text("Text ——").foregroundStyle(.black).fixedSize().frame(width: r, alignment: .leading).rotationEffect(.degrees(-Double(angle)), anchor: .leading).position(x: c.x + r / 2, y: c.y)
            }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { v in let a = atan2(c.y - v.location.y, max(0.01, v.location.x - c.x)) * 180 / .pi; angle = Int((a / 15).rounded()) * 15 })
        }.accessibilityLabel("Orientation")
    }
}

// MARK: colors
/// Office's color grid: the document's theme colors with five shades each, then the ten standard colors.
struct Palette: View {
    let editor: Editor, pick: ([Int]) -> Void
    /// Ten columns of a color and its five shades. Each color carries its place, so it stays linked to the theme.
    @State private var theme: [[[Int]]] = []
    private static let standard = [[192, 0, 0], [255, 0, 0], [255, 192, 0], [255, 255, 0], [146, 208, 80], [0, 176, 80], [0, 176, 240], [0, 112, 192], [0, 32, 96], [112, 48, 160]]
    private static let names = ["Dark Red", "Red", "Orange", "Yellow", "Light Green", "Green", "Light Blue", "Blue", "Dark Blue", "Purple"]
    private static let themes = ["Background 1", "Text 1", "Background 2", "Text 2", "Accent 1", "Accent 2", "Accent 3", "Accent 4", "Accent 5", "Accent 6"]
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Theme Colors").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            HStack(spacing: 5) { ForEach(Array(theme.enumerated()), id: \.offset) { i, c in VStack(spacing: 0) { ForEach(Array(c.enumerated()), id: \.offset) { j, s in swatch(s, Self.themes[min(i, 9)] + (j == 0 ? "" : ", shade \(j)")).padding(.bottom, j == 0 ? 5 : 0) } } } }
            Text("Standard Colors").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 3)
            HStack(spacing: 5) { ForEach(Array(Self.standard.enumerated()), id: \.offset) { i, c in swatch(c, Self.names[i]) } }
        }.onAppear { theme = Dialogs.read([[[Int]]].self, editor, "__qoTheme") ?? [] }
    }
    private func swatch(_ c: [Int], _ name: String) -> some View {
        Button { pick(c) } label: { Rectangle().fill(Color(red: Double(c[0]) / 255, green: Double(c[1]) / 255, blue: Double(c[2]) / 255)).border(.primary.opacity(0.18), width: 0.5).frame(width: 18, height: 18) }.buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}
/// The menu behind every color button: automatic or none, the grid, and any other color.
struct ColorMenu: View {
    let editor: Editor, none: String?, pick: ([Int]?) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let none { Button { pick(nil) } label: { Label(none, systemImage: "square.slash").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain) }
            Palette(editor: editor) { pick($0) }
            Divider()
            Button { Picking.shared.start(pick) } label: { Label("More Colors…", systemImage: "paintpalette").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
        }.font(.system(size: 12)).padding(12)
    }
}
/// The system's color window, for More Colors.
final class Picking: NSObject {
    static let shared = Picking()
    private var pick: (([Int]?) -> Void)?
    func start(_ p: @escaping ([Int]?) -> Void) {
        let c = NSColorPanel.shared; c.setTarget(nil); c.showsAlpha = false; c.isContinuous = false; pick = p; c.setTarget(self); c.setAction(#selector(changed(_:))); c.orderFront(nil)
    }
    @objc private func changed(_ s: NSColorPanel) { if let c = s.color.usingColorSpace(.sRGB) { pick?([c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }) } }
}
struct ColorWell: View {
    @Binding var color: [Int]?
    let editor: Editor, none: String?
    @State private var open = false
    var body: some View {
        Button { open.toggle() } label: {
            HStack { if let c = color { Rectangle().fill(Color(red: Double(c[0]) / 255, green: Double(c[1]) / 255, blue: Double(c[2]) / 255)).frame(height: 11) } else { Text(none ?? "No Change").frame(maxWidth: .infinity, alignment: .leading) }; Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)) }.frame(width: 118)
        }.popover(isPresented: $open, arrowEdge: .bottom) { ColorMenu(editor: editor, none: none) { color = $0; open = false } }.accessibilityLabel("Color")
    }
}
