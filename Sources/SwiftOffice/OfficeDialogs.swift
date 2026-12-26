import AppKit
import EngineHost
import SwiftUI

struct BorderLine: Codable, Equatable { var style = 1, size = 0.5, space = 1.0, color = [0, 0, 0]
    var value: [String: Any] { ["style": style, "size": size, "space": space, "color": color] } }
struct PageProps: Decodable, Equatable {
    var w, h, top, bottom, left, right, header, footer, gutter: Double, mirror: Bool, start: Int, first, oddEven: Bool, columns: Int, between: Double, line: Bool, widths: [Double], border: [String: BorderLine?]
}
struct Validation: Decodable, Equatable { var type = 0, op = 0, a = "", b = "", blank = true, dropDown = true, inputTitle = "", input = "", errorTitle = "", error = "", style = 0 }
struct SortProps: Decodable { var headers: Bool, columns: [String], fixed: Bool }

extension Dialogs {
    static func borders(_ w: EditorWindow, page: Int = 0) {
        guard let p = read([String: BorderLine].self, w.editor, "__qoParaBorders"), let s = read(PageProps.self, w.editor, "__qoPageProps") else { return }
        show("Borders and Shading", over: w.window) { BordersDialog(text: p, sheet: s.border.compactMapValues { $0 }, page: page, window: w, done: $0) }
    }
    static func document(_ w: EditorWindow, page: Int = 0) { guard let p = read(PageProps.self, w.editor, "__qoPageProps") else { return }; show("Document", over: w.window) { DocumentDialog(now: p, p: p, page: page, window: w, done: $0) } }
    static func columns(_ w: EditorWindow) { guard let p = read(PageProps.self, w.editor, "__qoPageProps") else { return }; show("Columns", over: w.window) { ColumnsDialog(p: p, count: p.columns, between: p.between, line: p.line, window: w, done: $0) } }
    static func newStyle(_ w: EditorWindow) { show("New Style", over: w.window) { NewStyleDialog(based: w.editor.format.style ?? "Normal", window: w, done: $0) } }
    static func lists(_ w: EditorWindow) { show("Bullets and Numbering", over: w.window) { ListsDialog(window: w, done: $0) } }
    static func sort(_ w: EditorWindow) { w.finishEditing(); guard let p = read(SortProps.self, w.editor, "__qoSortProps"), !p.columns.isEmpty else { w.editor.message = "Select the cells to sort first."; return }; show("Sort", over: w.window) { SortDialog(p: p, headers: p.headers, window: w, done: $0) } }
    static func pasteSpecial(_ w: EditorWindow) { show("Paste Special", over: w.window) { PasteSpecialDialog(window: w, done: $0) } }
    static func validation(_ w: EditorWindow) { w.finishEditing(); var v = read(Validation.self, w.editor, "__qoValidation") ?? .init(); if v.type == 4, v.a.hasPrefix("=\""), v.a.hasSuffix("\"") { v.a = String(v.a.dropFirst(2).dropLast()) }; show("Data Validation", over: w.window) { ValidationDialog(v: v, window: w, done: $0) } }
    static func goalSeek(_ w: EditorWindow) { w.finishEditing(); show("Goal Seek", over: w.window) { GoalSeekDialog(cell: columnName(w.editor.active.col) + "\(w.editor.active.row + 1)", window: w, done: $0) } }
    static func names(_ w: EditorWindow) { w.finishEditing(); show("Define Name", over: w.window) { NamesDialog(window: w, done: $0) } }
    static func goTo(_ w: EditorWindow) { show("Go To", over: w.window) { GoToDialog(window: w, done: $0) } }
}

// MARK: Borders and Shading
private struct BordersDialog: View {
    @State var text: [String: BorderLine]
    @State var sheet: [String: BorderLine]
    @State var page: Int
    @State private var pen = BorderLine()
    @State private var shade: [Int]?
    @State private var shaded = false
    @State private var changed: Set<Int> = []
    @State private var whole = true
    let window: EditorWindow, done: () -> Void
    // Word's order; the numbers are the engine's.
    static let styles: [(String, Int, [CGFloat])] = [("Single", 1, []), ("Dotted", 4, [1, 2]), ("Dashed", 5, [5, 2]), ("Dash Dot", 6, [6, 2, 1, 2]), ("Dash Dot Dot", 7, [6, 2, 1, 2, 1, 2]), ("Double", 3, [])]
    private var sides: Binding<[String: BorderLine]> { page == 1 ? $sheet : $text }
    private func set(_ all: [String]) { changed.insert(page); var p = pen; p.space = page == 1 ? 24 : 1; sides.wrappedValue = Dictionary(uniqueKeysWithValues: all.map { ($0, p) }) }
    private func flip(_ s: String) { changed.insert(page); var p = pen; p.space = page == 1 ? 24 : 1; if sides.wrappedValue[s] == nil { sides.wrappedValue[s] = p } else { sides.wrappedValue[s] = nil } }
    private let every = ["Top", "Bottom", "Left", "Right"]
    var body: some View {
        Frame(width: 760, ok: { apply(); done() }, cancel: done) {
            Pages(names: ["Borders", "Page Border", "Shading"], page: $page, height: 380) { if page == 2 { shading } else { lines } }
        }
    }
    private var lines: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Setting:"); ForEach([("None", "square.dashed", [String]()), ("Box", "square", every)], id: \.0) { n, s, l in setting(n, s, on: Set(sides.wrappedValue.keys) == Set(l)) { set(l) } }
                setting("Custom", "square.lefthalf.filled", on: !sides.wrappedValue.isEmpty && sides.wrappedValue.count < 4) {}
            }.frame(width: 150, alignment: .leading)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Style:")
                VStack(spacing: 0) { ForEach(Self.styles, id: \.1) { n, v, d in Button { pen.style = v } label: { LineSample(double: v == 3).stroke(.black, style: StrokeStyle(lineWidth: 1.2, dash: d)).frame(height: 20).padding(.horizontal, 14).background(pen.style == v ? Color.accentColor.opacity(0.25) : .white).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(n) } }.frame(width: 160).border(.secondary.opacity(0.4))
                Text("Color:"); ColorWell(color: Binding(get: { pen.color }, set: { pen.color = $0 ?? [0, 0, 0] }), editor: window.editor, none: nil)
                Text("Width:"); Picker("", selection: $pen.size) { ForEach([0.25, 0.5, 0.75, 1, 1.5, 2.25, 3, 4.5, 6], id: \.self) { Text($0.formatted() + " pt").tag($0) } }.labelsHidden().frame(width: 160)
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("Preview"); Text("Click on diagram below or use buttons to apply borders").fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    VStack(spacing: 34) { side("Top"); side("Bottom") }
                    VStack(spacing: 8) { BorderPreview(sides: sides.wrappedValue, flip: flip).frame(width: 130, height: page == 1 ? 130 : 110); HStack(spacing: 40) { side("Left"); side("Right") } }
                }
                if page == 1 { Line("Apply to:", 60) { Picker("", selection: $whole) { Text("Whole document").tag(true); Text("This section").tag(false) }.labelsHidden() } }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func setting(_ n: String, _ s: String, on: Bool, _ run: @escaping () -> Void) -> some View { Button(action: run) { HStack { Image(systemName: s).font(.system(size: 26, weight: .light)).frame(width: 44, height: 40).background(on ? Color.accentColor.opacity(0.35) : .primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5)); Text(n) }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []) }
    private func side(_ s: String) -> some View { Toggle(isOn: Binding(get: { sides.wrappedValue[s] != nil }, set: { _ in flip(s) })) { Image(systemName: ["Top": "square.topthird.inset.filled", "Bottom": "square.bottomthird.inset.filled", "Left": "square.leadingthird.inset.filled", "Right": "square.trailingthird.inset.filled"][s]!) }.toggleStyle(.button).help(s + " Border").accessibilityLabel(s + " Border") }
    private var shading: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 10) { Text("Fill"); Button { shade = nil; shaded = true } label: { Text("No Color").frame(width: 220) }; Palette(editor: window.editor) { shade = $0; shaded = true } }
            VStack(alignment: .leading, spacing: 10) { Text("Preview"); BorderPreview(sides: text, flip: { _ in }).background((shade.map { Color(red: Double($0[0]) / 255, green: Double($0[1]) / 255, blue: Double($0[2]) / 255) }) ?? .white).frame(width: 150, height: 120) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func apply() {
        func value(_ s: [String: BorderLine]) -> [String: Any] { Dictionary(uniqueKeysWithValues: every.map { k in (k, s[k].map { $0.value as Any } ?? NSNull()) }) }
        if changed.contains(0) { window.run("paraBorders", ["sides": value(text)]) }; if changed.contains(1) { window.run("pageBorders", ["sides": value(sheet), "all": whole]) }
        if shaded { window.run("paragraphFill", shade ?? NSNull()) }
    }
}
private struct LineSample: Shape { var double = false; func path(in r: CGRect) -> Path { var p = Path(); for y in double ? [r.midY - 1.5, r.midY + 1.5] : [r.midY] { p.move(to: .init(x: r.minX, y: y)); p.addLine(to: .init(x: r.maxX, y: y)) }; return p } }
/// Lines of text with the chosen borders around them. Clicking near an edge switches that border.
private struct BorderPreview: View {
    let sides: [String: BorderLine], flip: (String) -> Void
    var body: some View {
        GeometryReader { g in
            Canvas { c, s in
                var y = 26.0; while y < s.height - 24 { c.fill(Path(CGRect(x: 26, y: y, width: y > s.height - 32 ? s.width * 0.4 : s.width - 52, height: 3)), with: .color(.gray.opacity(0.6))); y += 7 }
                let a = 14.0, b = CGPoint(x: s.width - 14, y: s.height - 14)
                for (n, l) in sides { let c0 = Color(red: Double(l.color[0]) / 255, green: Double(l.color[1]) / 255, blue: Double(l.color[2]) / 255), d = BordersDialog.styles.first { $0.1 == l.style }?.2 ?? []
                    var p = Path(); switch n { case "Top": p.move(to: .init(x: a, y: a)); p.addLine(to: .init(x: b.x, y: a)); case "Bottom": p.move(to: .init(x: a, y: b.y)); p.addLine(to: .init(x: b.x, y: b.y)); case "Left": p.move(to: .init(x: a, y: a)); p.addLine(to: .init(x: a, y: b.y)); default: p.move(to: .init(x: b.x, y: a)); p.addLine(to: .init(x: b.x, y: b.y)) }
                    c.stroke(p, with: .color(c0), style: StrokeStyle(lineWidth: max(0.8, l.size), dash: d)) }
            }.contentShape(Rectangle()).onTapGesture { q in let d = [("Top", q.y), ("Bottom", g.size.height - q.y), ("Left", q.x), ("Right", g.size.width - q.x)]; flip(d.min { $0.1 < $1.1 }!.0) }
        }.background(.white).border(.secondary.opacity(0.4)).accessibilityLabel("Border preview")
    }
}

// MARK: Document and Columns
private struct DocumentDialog: View {
    let now: PageProps
    @State var p: PageProps
    @State var page: Int
    @State private var all = true
    let window: EditorWindow, done: () -> Void
    private var u: Prefs.Unit { Prefs.unit }
    private func length(_ v: Binding<Double>) -> Number { Number(v: Binding(get: { v.wrappedValue * u.perInch }, set: { v.wrappedValue = $0 / u.perInch }), unit: u.perInch == 1 ? "\"" : " cm", step: u.step, range: 0...22 * u.perInch) }
    static let papers: [(String, Double, Double)] = [("US Letter", 8.5, 11), ("US Legal", 8.5, 14), ("Tabloid", 11, 17), ("A3", 11.69, 16.54), ("A4", 8.27, 11.69), ("A5", 5.83, 8.27), ("B5", 6.93, 9.84), ("Envelope #10", 4.13, 9.5)]
    private var paper: Binding<Int> { Binding(get: { Self.papers.firstIndex { abs($0.1 - min(p.w, p.h)) < 0.03 && abs($0.2 - max(p.w, p.h)) < 0.03 } ?? -1 }, set: { i in guard i >= 0 else { return }; let q = Self.papers[i], wide = p.w > p.h; (p.w, p.h) = wide ? (q.2, q.1) : (q.1, q.2) }) }
    var body: some View {
        Frame(width: 520, ok: { apply(); done() }, cancel: done) {
            Pages(names: ["Margins", "Paper", "Layout"], page: $page, height: 380) {
                switch page {
                case 0:
                    HStack(alignment: .top, spacing: 26) {
                        VStack(alignment: .leading, spacing: 8) {
                            Line("Top:", 74) { length($p.top) }; Line("Bottom:", 74) { length($p.bottom) }; Line(p.mirror ? "Inside:" : "Left:", 74) { length($p.left) }; Line(p.mirror ? "Outside:" : "Right:", 74) { length($p.right) }; Line("Gutter:", 74) { length($p.gutter) }
                            Heading("From edge").padding(.top, 8); Line("Header:", 74) { length($p.header) }; Line("Footer:", 74) { length($p.footer) }; Toggle("Mirror margins", isOn: $p.mirror).padding(.top, 6)
                        }.frame(width: 230)
                        VStack(alignment: .leading) { Text("Preview"); PagePreview(p: p).frame(width: 150, height: 190) }
                    }
                case 1:
                    VStack(alignment: .leading, spacing: 12) {
                        Line("Paper size:") { Picker("", selection: paper) { Text("Custom").tag(-1); ForEach(Self.papers.indices, id: \.self) { Text(Self.papers[$0].0).tag($0) } }.labelsHidden().frame(width: 160) }
                        Line("Width:") { length($p.w) }; Line("Height:") { length($p.h) }
                        Line("Orientation:") { Picker("", selection: Binding(get: { p.w > p.h }, set: { if $0 != (p.w > p.h) { (p.w, p.h) = (p.h, p.w) } })) { Image(systemName: "rectangle.portrait").tag(false); Image(systemName: "rectangle").tag(true) }.pickerStyle(.segmented).labelsHidden().fixedSize() }
                        PagePreview(p: p).frame(width: 150, height: 150).frame(maxWidth: .infinity)
                    }
                default:
                    VStack(alignment: .leading, spacing: 12) {
                        Line("Section start:") { Picker("", selection: $p.start) { Text("New page").tag(0); Text("Continuous").tag(3); Text("Even page").tag(2); Text("Odd page").tag(1) }.labelsHidden().frame(width: 150) }
                        Heading("Headers and footers"); Toggle("Different odd and even", isOn: $p.oddEven).padding(.leading, 12); Toggle("Different first page", isOn: $p.first).padding(.leading, 12)
                    }
                }
                Spacer(minLength: 0); Divider(); Line("Apply to:", 74) { Picker("", selection: $all) { Text("Whole document").tag(true); Text("This section").tag(false) }.labelsHidden().frame(width: 160) }
            }
        }
    }
    private func apply() {
        var d: [String: Any] = [:]; if (p.w, p.h) != (now.w, now.h) { d["w"] = p.w; d["h"] = p.h }
        for (k, a, b) in [("top", p.top, now.top), ("bottom", p.bottom, now.bottom), ("left", p.left, now.left), ("right", p.right, now.right), ("header", p.header, now.header), ("footer", p.footer, now.footer), ("gutter", p.gutter, now.gutter)] where a != b { d[k] = a }
        if p.mirror != now.mirror { d["mirror"] = p.mirror }; if p.start != now.start { d["start"] = p.start }; if p.first != now.first { d["first"] = p.first }; if p.oddEven != now.oddEven { d["oddEven"] = p.oddEven }
        if !d.isEmpty { d["all"] = all; window.run("pageProps", d) }
    }
}
private struct PagePreview: View {
    let p: PageProps; var columns = 1, between = 0.5, line = false
    var body: some View {
        Canvas { c, s in
            let k = min(s.width / p.w, s.height / p.h), r = CGRect(x: (s.width - p.w * k) / 2, y: (s.height - p.h * k) / 2, width: p.w * k, height: p.h * k); c.fill(Path(r), with: .color(.white)); c.stroke(Path(r), with: .color(.gray), lineWidth: 0.6)
            let t = CGRect(x: r.minX + p.left * k, y: r.minY + p.top * k, width: max(4, (p.w - p.left - p.right) * k), height: max(4, (p.h - p.top - p.bottom) * k)), n = Double(max(1, columns)), g = between * k, w = max(3, (t.width - g * (n - 1)) / n)
            for i in 0..<max(1, columns) { let x = t.minX + Double(i) * (w + g); var y = t.minY; while y < t.maxY - 2 { c.fill(Path(CGRect(x: x, y: y, width: w, height: 2)), with: .color(.gray.opacity(0.65))); y += 5 }; if line, i > 0 { c.fill(Path(CGRect(x: x - g / 2, y: t.minY, width: 0.7, height: t.height)), with: .color(.black)) } }
        }
    }
}
private struct ColumnsDialog: View {
    let p: PageProps
    @State var count: Int
    @State var between: Double
    @State var line: Bool
    @State private var shape = 0   // 0 equal, 1 narrow left, 2 narrow right
    let window: EditorWindow, done: () -> Void
    private var room: Double { p.w - p.left - p.right }
    var body: some View {
        let u = Prefs.unit
        Frame(width: 470, ok: { var d: [String: Any] = ["count": count, "between": between, "line": line]; if shape > 0 { let a = (room - between) / 3; d["widths"] = shape == 1 ? [a, 2 * a] : [2 * a, a] }; window.run("columnProps", d); done() }, cancel: done) {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Heading("Presets"); HStack(spacing: 10) { ForEach([("One", 1, 0), ("Two", 2, 0), ("Three", 3, 0), ("Left", 2, 1), ("Right", 2, 2)], id: \.0) { n, c, s in
                        Button { count = c; shape = s; if between == 0 { between = 0.5 } } label: { VStack { HStack(spacing: 2) { ForEach(0..<c, id: \.self) { i in Rectangle().fill(.secondary).frame(width: s == 0 ? 22 / Double(c) : (i == 0) == (s == 1) ? 7 : 14, height: 28) } }.frame(width: 38, height: 38).background(count == c && shape == s ? Color.accentColor.opacity(0.35) : .primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5)); Text(n).font(.callout) } }.buttonStyle(.plain) } }
                    Line("Number of columns:", 130) { Number(v: Binding(get: { Double(count) }, set: { count = Int($0); shape = 0 }), range: 1...12, width: 44) }
                    Line("Spacing:", 130) { Number(v: Binding(get: { between * u.perInch }, set: { between = $0 / u.perInch }), unit: u.perInch == 1 ? "\"" : " cm", step: u.step, range: 0...10 * u.perInch) }.disabled(count < 2)
                    Toggle("Line between", isOn: $line).disabled(count < 2)
                }
                VStack(alignment: .leading) { Text("Preview"); PagePreview(p: p, columns: count, between: between, line: line).frame(width: 110, height: 142) }
            }
        }
    }
}

// MARK: New Style, Bullets and Numbering
private struct NewStyleDialog: View {
    @State var based: String
    @State private var name = "Style1"
    @State private var next = ""
    let window: EditorWindow, done: () -> Void
    var body: some View {
        Frame(width: 480, ok: { let n = name.trimmingCharacters(in: .whitespaces); if !n.isEmpty { window.run("newStyle", ["name": n, "basedOn": based, "next": next.isEmpty ? n : next]) }; done() }, cancel: done) {
            VStack(alignment: .leading, spacing: 12) {
                Heading("Properties"); Line("Name:", 200) { TextField("", text: $name) }
                Line("Style based on:", 200) { Picker("", selection: $based) { if !window.editor.styles.contains(based) { Text(based).tag(based) }; ForEach(window.editor.styles, id: \.self) { Text($0).tag($0) } }.labelsHidden() }
                Line("Style for following paragraph:", 200) { Picker("", selection: $next) { Text("Same style").tag(""); ForEach(window.editor.styles, id: \.self) { Text($0).tag($0) } }.labelsHidden() }
                Text("The new style takes the font, spacing and indents of the paragraph you are in.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
private struct ListsDialog: View {
    @State private var page = 0
    @State private var chosen = -1
    let window: EditorWindow, done: () -> Void
    private let bullets = ["None", "•", "○", "■", "❖", "➢", "✓"], numbers = ["None", "1. 2. 3.", "1) 2) 3)", "I. II. III.", "A. B. C.", "a) b) c)", "a. b. c.", "i. ii. iii."]
    var body: some View {
        Frame(width: 470, ok: { if chosen >= 0 { window.run(page == 0 ? "bullets" : "numbering", chosen == 0 ? -1 : chosen) }; done() }, cancel: done) {
            Pages(names: ["Bulleted", "Numbered"], page: $page, height: 300) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(92)), count: 4), spacing: 10) {
                    ForEach(Array((page == 0 ? bullets : numbers).enumerated()), id: \.offset) { i, t in
                        Button { chosen = i } label: { Group { if i == 0 { Text("None") } else { VStack(alignment: .leading, spacing: 5) { ForEach(0..<3, id: \.self) { n in HStack(spacing: 5) { Text(page == 0 ? t : String(t.split(separator: " ")[n])).font(.system(size: page == 0 && i == 1 ? 20 : 11)).frame(width: 20, height: 14, alignment: .leading); Rectangle().fill(.gray).frame(width: 40, height: 2) } } } } }.foregroundStyle(.black).frame(width: 90, height: 76).background(.white).overlay { Rectangle().stroke(chosen == i ? Color.accentColor : .gray.opacity(0.4), lineWidth: chosen == i ? 3 : 1) } }.buttonStyle(.plain).accessibilityLabel(t)
                    }
                }
                if page == 1, window.editor.kind == .document { HStack { Button("Restart at 1") { window.run("restartList"); done() }; Button("Continue Previous List") { window.run("continueList"); done() } }.padding(.top, 10) }
            }.onChange(of: page) { chosen = -1 }
        }
    }
}

// MARK: Sort, Paste Special, Data Validation, Goal Seek, Define Name, Go To
private struct SortDialog: View {
    struct Level: Identifiable { let id = UUID(); var column = 0, descending = false }
    let p: SortProps
    @State var headers: Bool
    @State private var levels = [Level()]
    @State private var picked: UUID?
    @State private var cases = false
    let window: EditorWindow, done: () -> Void
    private func title(_ i: Int) -> String { let letter = columnName(((window.editor.state?.ranges?.last)?.first ?? 0) + i); return headers && !p.columns[i].isEmpty ? p.columns[i] : "Column " + letter }
    var body: some View {
        Frame(width: 560, ok: { window.run("sortBy", ["headers": headers, "caseSensitive": cases, "levels": levels.map { ["column": $0.column, "descending": $0.descending] as [String: Any] }] as [String: Any]); done() }, cancel: done) {
            VStack(alignment: .leading, spacing: 10) {
                HStack { Text("Add levels to sort by:"); Spacer(); Toggle("My list has headers", isOn: $headers).disabled(p.fixed) }
                List(selection: $picked) { ForEach($levels) { $l in HStack {
                    Text(l.id == levels.first?.id ? "Sort by" : "Then by").frame(width: 60, alignment: .leading); Picker("", selection: $l.column) { ForEach(p.columns.indices, id: \.self) { Text(title($0)).tag($0) } }.labelsHidden().frame(width: 180)
                    Text("Values").foregroundStyle(.secondary).frame(width: 60); Picker("", selection: $l.descending) { Text("A to Z").tag(false); Text("Z to A").tag(true) }.labelsHidden().frame(width: 110) }.tag(l.id) }.onMove { levels.move(fromOffsets: $0, toOffset: $1) } }.frame(height: 150).border(.secondary.opacity(0.3))
                HStack { Button { levels.append(Level(column: min(levels.count, p.columns.count - 1))) } label: { Image(systemName: "plus") }.accessibilityLabel("Add Level"); Button { levels.removeAll { $0.id == picked ?? levels.last?.id }; if levels.isEmpty { levels = [Level()] } } label: { Image(systemName: "minus") }.accessibilityLabel("Remove Level").disabled(levels.count < 2); Spacer(); Toggle("Case sensitive", isOn: $cases) }
            }
        }
    }
}
private struct PasteSpecialDialog: View {
    @State private var what = 0
    @State private var op = 0
    @State private var skip = false
    @State private var turn = false
    let window: EditorWindow, done: () -> Void
    var body: some View {
        Frame(width: 430, ok: {
            let b = NSPasteboard.general, cells = window.editor.kind == .spreadsheet
            if cells, let s = b.string(forType: Editor.internalType), let cut = s.firstIndex(of: "\n"), s[..<cut] == window.editor.kind.rawValue[...] { window.run("pasteSpecial", ["data": String(s[s.index(after: cut)...]), "what": what, "operation": op, "skipBlanks": skip, "transpose": turn] as [String: Any]) } else { what == 7 ? window.pasteAsPlainText(nil) : window.paste(nil) }
            done()
        }, cancel: done) {
            if window.editor.kind == .spreadsheet {
                VStack(alignment: .leading, spacing: 12) {
                    Heading("Paste"); HStack(alignment: .top, spacing: 30) {
                        Picker("", selection: $what) { Text("All").tag(0); Text("Formulas").tag(1); Text("Values").tag(7); Text("Formats").tag(10); Text("Comments and Notes").tag(26) }.pickerStyle(.radioGroup).labelsHidden()
                        Picker("", selection: $what) { Text("All except borders").tag(4); Text("Column widths").tag(27); Text("Formulas and number formats").tag(2); Text("Values and number formats").tag(8); Text("Paste Link").tag(12) }.pickerStyle(.radioGroup).labelsHidden()
                    }
                    Divider(); Heading("Operation"); Picker("", selection: $op) { Text("None").tag(0); Text("Add").tag(1); Text("Subtract").tag(2); Text("Multiply").tag(3); Text("Divide").tag(4) }.pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden()
                    Divider(); HStack(spacing: 30) { Toggle("Skip Blanks", isOn: $skip); Toggle("Transpose", isOn: $turn) }
                }
            } else { Picker("As:", selection: $what) { Text("Formatted Text").tag(0); Text("Unformatted Text").tag(7) }.pickerStyle(.radioGroup) }
        }
    }
}
private struct ValidationDialog: View {
    @State var v: Validation
    @State private var page = 0
    let window: EditorWindow, done: () -> Void
    // Numbers are the engine's for Any, Custom, Date, Decimal, List, Text length, Time and Whole.
    private static let types = [("Any value", 0), ("Whole number", 7), ("Decimal", 3), ("List", 4), ("Date", 2), ("Time", 6), ("Text length", 5), ("Custom", 1)]
    private static let ops = [("between", 0), ("not between", 1), ("equal to", 2), ("not equal to", 3), ("less than", 4), ("less than or equal to", 5), ("greater than", 6), ("greater than or equal to", 7)]
    private var ranged: Bool { ![0, 1, 4].contains(v.type) }
    var body: some View {
        Frame(extra: [("Clear All", { v = .init() })], width: 440, ok: { window.run("validation", ["type": v.type, "op": v.op, "a": v.a, "b": v.op < 2 ? v.b : "", "blank": v.blank, "dropDown": v.dropDown, "inputTitle": v.inputTitle, "input": v.input, "errorTitle": v.errorTitle, "error": v.error, "style": v.style] as [String: Any]); done() }, cancel: done) {
            Pages(names: ["Settings", "Input Message", "Error Alert"], page: $page, height: 300) {
                VStack(alignment: .leading, spacing: 10) {
                    if page == 0 {
                        Heading("Validation criteria"); HStack { Line("Allow:", 60) { Picker("", selection: $v.type) { ForEach(Self.types, id: \.1) { Text($0.0).tag($0.1) } }.labelsHidden().frame(width: 150) }; Toggle("Ignore blank", isOn: $v.blank).disabled(v.type == 0) }
                        if ranged { Line("Data:", 60) { Picker("", selection: $v.op) { ForEach(Self.ops, id: \.1) { Text($0.0).tag($0.1) } }.labelsHidden().frame(width: 190) }; Text(v.op < 2 ? "Minimum:" : "Value:"); TextField("", text: $v.a); if v.op < 2 { Text("Maximum:"); TextField("", text: $v.b) } }
                        if v.type == 4 { Text("Source:"); TextField("", text: $v.a, prompt: Text("Yes, No, Maybe   or   =A1:A10")); Toggle("In-cell dropdown", isOn: $v.dropDown) }
                        if v.type == 1 { Text("Formula:"); TextField("", text: $v.a, prompt: Text("=A1>0")) }
                    } else if page == 1 { Text("When cell is selected, show this input message:"); Text("Title:"); TextField("", text: $v.inputTitle); Text("Input message:"); TextField("", text: $v.input, axis: .vertical).lineLimit(4, reservesSpace: true) }
                    else { Text("When user enters invalid data, show this error alert:"); Line("Style:", 60) { Picker("", selection: $v.style) { Text("Stop").tag(0); Text("Warning").tag(1); Text("Information").tag(2) }.labelsHidden().frame(width: 130) }; Text("Title:"); TextField("", text: $v.errorTitle); Text("Error message:"); TextField("", text: $v.error, axis: .vertical).lineLimit(4, reservesSpace: true) }
                }
            }
        }
    }
}
private struct GoalSeekDialog: View {
    struct Result: Decodable { var error: String?, found: Bool?, value: String?, result: Double? }
    @State var cell: String
    @State private var goal = ""
    @State private var changing = ""
    @State private var r: Result?
    let window: EditorWindow, done: () -> Void
    var body: some View {
        Frame(width: 380, ok: {
            if let r, r.error == nil { _ = try? window.editor.host.call("__qoGoalSeekEnd", true); window.editor.refresh(); done(); return }
            guard let g = Number.parse(goal), !changing.isEmpty else { r = Result(error: "Type a value and the cell to change."); return }
            r = (try? window.editor.host.call("__qoGoalSeek", cell, g, changing).toString()).flatMap { try? JSONDecoder().decode(Result.self, from: Data($0.utf8)) } ?? Result(error: "Those cells could not be used.")
        }, cancel: { if let r, r.error == nil { _ = try? window.editor.host.call("__qoGoalSeekEnd", false); window.editor.refresh() }; done() }) {
            VStack(alignment: .leading, spacing: 10) {
                Line("Set cell:", 130) { TextField("", text: $cell) }; Line("To value:", 130) { TextField("", text: $goal) }; Line("By changing cell:", 130) { TextField("", text: $changing) }
                if let r { Divider(); if let e = r.error { Text(e).foregroundStyle(.red) } else { Group { Text(r.found == true ? "Goal Seeking with Cell \(cell) found a solution." : "Goal Seeking with Cell \(cell) may not have found a solution.").fontWeight(.medium); Text("\(changing) = \(r.value ?? "")\nCurrent value: \((r.result ?? 0).formatted())"); Text("OK keeps the new value. Cancel puts the old one back.").foregroundStyle(.secondary) }.fixedSize(horizontal: false, vertical: true) } }
            }.disabled(r != nil && r?.error == nil)
        }
    }
}
private struct NamesDialog: View {
    @State private var name = ""
    @State private var list: [(String, String)] = []
    @State private var picked: String?
    let window: EditorWindow, done: () -> Void
    private func load() { let s = (try? window.editor.host.call("__qoNames").toString()) ?? "[]", a = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [[Any]] ?? []; list = a.compactMap { r in (r.first as? String).map { ($0, r[1] as? String ?? "") } } }
    private func add() { let n = name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "_"); if !n.isEmpty { window.run("defineName", n); load(); name = "" } }
    var body: some View {
        Frame(width: 470, ok: { add(); done() }, cancel: done) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Enter a name for the selected cells:"); HStack { TextField("", text: $name).onSubmit(add); Button("Add", action: add).disabled(name.isEmpty) }
                Text("Names in workbook:").padding(.top, 6)
                List(selection: $picked) { ForEach(list, id: \.0) { n, r in HStack { Text(n); Spacer(); Text(r).foregroundStyle(.secondary) }.tag(n) } }.frame(height: 150).border(.secondary.opacity(0.3))
                HStack { Button("Go To") { if let p = picked, let r = list.first(where: { $0.0 == p })?.1 { window.goToCell(String(r.split(separator: "!").last ?? "").replacingOccurrences(of: "$", with: "")); done() } }; Button("Delete") { if let p = picked { window.run("removeName", p); load() } } }.disabled(picked == nil)
            }.onAppear(perform: load)
        }
    }
}
private struct GoToDialog: View {
    @State private var place = ""
    let window: EditorWindow, done: () -> Void
    var body: some View {
        let cells = window.editor.kind == .spreadsheet
        Frame(width: 330, ok: { let t = place.trimmingCharacters(in: .whitespaces); if cells { window.goToCell(t) } else if let n = Int(t), n > 0 { window.run("goToPage", min(n, max(1, window.editor.pageCount))) }; done() }, cancel: done) {
            VStack(alignment: .leading, spacing: 8) { Text(cells ? "Reference:" : window.editor.kind == .document ? "Enter page number:" : "Enter slide number:"); TextField("", text: $place, prompt: Text(cells ? "B4 or B4:D9" : "1 to \(window.editor.pageCount)")) }
        }
    }
}
