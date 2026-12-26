import AppKit
import EngineHost
import PageRender
import SwiftUI

/// The name of the open pane, with a button to close it.
struct PaneTitle: View {
    @ObservedObject var editor: Editor
    private var name: String {
        switch editor.panel { case .comments: "Comments"; case .styles: "Styles"; case .motion: "Animation Pane"; case .pivot: "PivotTable Fields"; case .assistant: "Assistant"; case .smartArt: "SmartArt Text"
        default: switch editor.context.object { case "picture": "Format Picture"; case "chart": "Format Chart Area"; case "shape": "Format Shape"; default: editor.kind == .presentation ? "Format Background" : "Format" } }
    }
    var body: some View {
        HStack { Text(name).font(.system(size: 13, weight: .semibold)); Spacer(); Button { editor.panel = nil } label: { Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical).font(.system(size: 14)) }.buttonStyle(.plain).accessibilityLabel("Close \(name)") }
            .padding(.horizontal, 16).frame(height: 38)
    }
}

/// A titled section that opens and closes, on a band across the pane.
private struct Fold<C: View>: View {
    let title: String
    @State var open = true
    @ViewBuilder let content: C
    init(_ t: String, open: Bool = true, @ViewBuilder _ c: () -> C) { title = t; _open = State(initialValue: open); content = c() }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { open.toggle() } label: { HStack(spacing: 6) { Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .bold)).frame(width: 10); Text(title); Spacer() }.padding(.horizontal, 10).frame(height: 24).background(Color.primary.opacity(open ? 0.16 : 0.08)).contentShape(Rectangle()) }.buttonStyle(.plain)
            if open { VStack(alignment: .leading, spacing: 9) { content }.padding(.horizontal, 16).padding(.vertical, 11) }
            Divider()
        }
    }
}
private struct Row<C: View>: View {
    let t: String, c: C
    init(_ t: String, @ViewBuilder _ c: () -> C) { self.t = t; self.c = c() }
    var body: some View { HStack { Text(t); Spacer(); c } }
}
/// A slider beside the same number, applied when the drag ends.
private struct Amount: View {
    let title: String, unit: String, range: ClosedRange<Double>, value: Double, set: (Double) -> Void
    @State private var live: Double?
    var body: some View {
        HStack(spacing: 6) {
            Text(title).fixedSize(); Slider(value: Binding(get: { live ?? value }, set: { live = $0.rounded() }), in: range) { on in if !on, let v = live { set(v); live = nil } }.controlSize(.mini)
            Number(v: Binding(get: { live ?? value }, set: { set($0) }), unit: unit, range: range, width: 42)
        }
    }
}

/// A fill as the engine describes it: solid, gradient, picture or pattern.
struct FillLook: Decodable, Equatable {
    struct Stop: Decodable, Equatable { var pos: Double, color: [Int], clear: Double }
    var stops: [Stop]?, angle: Double?, radial: String?, pattern: String?, fg, bg: [Int]?, tile: Bool?
    struct Shadow: Decodable, Equatable { var color: [Int], clear, blur, distance, angle, size: Double }
    struct Glow: Decodable, Equatable { var color: [Int], clear, size: Double }
    struct Mirror: Decodable, Equatable { var clear, size, blur, distance: Double }
    struct Bevel: Decodable, Equatable { var kind: String, w, h: Double }
    struct Three: Decodable, Equatable { var rx = 0.0, ry = 0.0, rz = 0.0, fov = 0.0, top, bottom: Bevel?, depth = 0.0, contour = 0.0, material = 14, depthColor: [Int]? }
    var shadow, inner: Shadow?, glow: Glow?, soft: Double?, reflection: Mirror?, three: Three?
}
struct ShapeProps: Decodable, Equatable {
    var kind: String, fill: Int, color: [Int]?, clear: Double, line: [Int]?, width: Double, dash: Int, shadow: Bool, w, h, x, y, rot: Double, more: FillLook
}
/// Office's fill choices, for shapes and slide backgrounds.
private struct FillEditor: View {
    let type: Int, color: [Int]?, clear: Double, look: FillLook, editor: Editor, none: Bool
    let set: (Any) -> Void, setClear: (Double) -> Void
    @State private var chosen = 0
    static let patterns: [(String, String)] = [("5%", "pct5"), ("10%", "pct10"), ("20%", "pct20"), ("25%", "pct25"), ("30%", "pct30"), ("40%", "pct40"), ("50%", "pct50"), ("60%", "pct60"), ("70%", "pct70"), ("75%", "pct75"), ("80%", "pct80"), ("90%", "pct90"), ("Light downward diagonal", "ltDnDiag"), ("Light upward diagonal", "ltUpDiag"), ("Dark downward diagonal", "dkDnDiag"), ("Dark upward diagonal", "dkUpDiag"), ("Wide downward diagonal", "wdDnDiag"), ("Wide upward diagonal", "wdUpDiag"), ("Light vertical", "ltVert"), ("Light horizontal", "ltHorz"), ("Narrow vertical", "narVert"), ("Narrow horizontal", "narHorz"), ("Dark vertical", "dkVert"), ("Dark horizontal", "dkHorz"), ("Dashed downward diagonal", "dashDnDiag"), ("Dashed upward diagonal", "dashUpDiag"), ("Dashed horizontal", "dashHorz"), ("Dashed vertical", "dashVert"), ("Small confetti", "smConfetti"), ("Large confetti", "lgConfetti"), ("Zigzag", "zigZag"), ("Wave", "wave"), ("Diagonal brick", "diagBrick"), ("Horizontal brick", "horzBrick"), ("Weave", "weave"), ("Plaid", "plaid"), ("Divot", "divot"), ("Dotted grid", "dotGrid"), ("Dotted diamond", "dotDmnd"), ("Shingle", "shingle"), ("Trellis", "trellis"), ("Sphere", "sphere"), ("Small grid", "smGrid"), ("Large grid", "lgGrid"), ("Small checker board", "smCheck"), ("Large checker board", "lgCheck"), ("Outlined diamond", "openDmnd"), ("Solid diamond", "solidDmnd")]
    /// Engine numbers: 1 picture, 3 solid, 4 gradient, 5 pattern.
    private var kind: Int { color == nil && type != 1 ? 2 : type }
    private var base: [Int] { color ?? [68, 114, 196, 24] }
    private var stops: [FillLook.Stop] { look.stops ?? [] }
    private func gradient(_ l: [FillLook.Stop]? = nil, angle: Double? = nil, radial: String?? = nil) {
        let l = l ?? stops, r = radial ?? look.radial; var d: [String: Any] = ["stops": l.map { ["pos": $0.pos, "color": $0.color, "clear": $0.clear] as [String: Any] }, "angle": angle ?? look.angle ?? 90]; if let r { d["radial"] = r }; set(d)
    }
    private func pattern(_ p: String? = nil, fg: [Int]? = nil, bg: [Int]? = nil) { set(["pattern": p ?? look.pattern ?? "pct5", "fg": fg ?? look.fg ?? base, "bg": bg ?? look.bg ?? [255, 255, 255]] as [String: Any]) }
    private func picture() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; guard p.runModal() == .OK, let u = p.url, let d = try? Data(contentsOf: u), let m = editor.media(d, ext: u.pathExtension) else { return }; set(["picture": m.name, "width": m.width, "height": m.height] as [String: Any])
    }
    private func pick(_ k: Int) {
        switch k { case 2: set(NSNull()); case 3: set(base); case 1: picture(); case 5: pattern()
        default: set(["stops": [["pos": 0, "color": base, "clear": 80], ["pos": 100, "color": base, "clear": 0]], "angle": 90] as [String: Any]) }
    }
    var body: some View {
        Picker("", selection: Binding(get: { kind }, set: pick)) { if none { Text("No fill").tag(2) }; Text("Solid fill").tag(3); Text("Gradient fill").tag(4); Text("Picture or texture fill").tag(1); Text("Pattern fill").tag(5) }.labelsHidden().pickerStyle(.radioGroup)
        switch kind {
        case 3: Divider(); Row("Color") { ColorWell(color: Binding(get: { color }, set: { set($0 ?? NSNull()) }), editor: editor, none: none ? "No Fill" : "Choose") }; Amount(title: "Transparency", unit: "%", range: 0...100, value: clear, set: setClear)
        case 4:
            Divider()
            Row("Type") { Picker("", selection: Binding(get: { look.radial ?? "" }, set: { gradient(radial: $0.isEmpty ? .some(nil) : $0) })) { Text("Linear").tag(""); Text("Radial").tag("circle"); Text("Rectangular").tag("rect") }.labelsHidden().frame(width: 130) }
            if look.radial == nil {
                Row("Direction") { HStack(spacing: 3) { ForEach([(0, "arrow.right"), (45, "arrow.down.right"), (90, "arrow.down"), (135, "arrow.down.left"), (180, "arrow.left"), (270, "arrow.up")], id: \.0) { a, s in Button { gradient(angle: Double(a)) } label: { Image(systemName: s).font(.system(size: 9)).frame(width: 12) }.accessibilityLabel("\(a) degrees") } } }
                Row("Angle") { Number(v: Binding(get: { look.angle ?? 0 }, set: { gradient(angle: $0) }), unit: "°", range: 0...359) }
            }
            Text("Gradient stops")
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(LinearGradient(stops: stops.map { .init(color: Color($0.color).opacity(1 - $0.clear / 100), location: $0.pos / 100) }, startPoint: .leading, endPoint: .trailing)).frame(height: 14).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.secondary.opacity(0.5)))
                    ForEach(stops.indices, id: \.self) { i in Circle().fill(Color(stops[i].color)).overlay(Circle().strokeBorder(i == chosen ? Color.accentColor : .white, lineWidth: 2)).frame(width: 13, height: 13).shadow(radius: 1).offset(x: stops[i].pos / 100 * (g.size.width - 13)).onTapGesture { chosen = i }
                        .gesture(DragGesture(minimumDistance: 2).onEnded { v in chosen = i; var l = stops; l[i].pos = min(max((v.location.x) / g.size.width * 100, 0), 100).rounded(); gradient(l) }).accessibilityLabel("Stop at \(Int(stops[i].pos)) percent") }
                }
            }.frame(height: 18)
            HStack { Button("Add Stop", systemImage: "plus") { var l = stops; let i = min(chosen, l.count - 1), n = l[min(i + 1, l.count - 1)]; l.append(.init(pos: ((l[i].pos + n.pos) / 2).rounded(), color: l[i].color, clear: l[i].clear)); gradient(l) }.disabled(stops.count > 9)
                Button("Remove Stop", systemImage: "minus") { var l = stops; l.remove(at: min(chosen, l.count - 1)); chosen = 0; gradient(l) }.disabled(stops.count < 3) }.labelStyle(.iconOnly)
            if stops.indices.contains(chosen) { let s = stops[chosen]
                Row("Color") { ColorWell(color: Binding(get: { s.color }, set: { var l = stops; l[chosen].color = $0 ?? s.color; gradient(l) }), editor: editor, none: nil) }
                Row("Position") { Number(v: Binding(get: { s.pos }, set: { var l = stops; l[chosen].pos = $0; gradient(l) }), unit: "%", range: 0...100) }
                Amount(title: "Transparency", unit: "%", range: 0...100, value: s.clear) { var l = stops; l[chosen].clear = $0; gradient(l) }
            }
        case 1: Divider(); Button("Picture…", action: picture)
        case 5:
            Divider(); LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 4), count: 8), spacing: 4) { ForEach(Self.patterns, id: \.1) { n, k in Button { pattern(k) } label: { PatternTile(name: k, editor: editor).frame(width: 24, height: 24).border(k == look.pattern ? Color.accentColor : .secondary.opacity(0.4), width: k == look.pattern ? 2 : 0.5) }.buttonStyle(.plain).help(n).accessibilityLabel(n) } }
            Row("Foreground") { ColorWell(color: Binding(get: { look.fg }, set: { pattern(fg: $0) }), editor: editor, none: nil) }; Row("Background") { ColorWell(color: Binding(get: { look.bg }, set: { pattern(bg: $0) }), editor: editor, none: nil) }
        default: EmptyView() }
    }
}
extension Color { init(_ c: [Int]) { self = c.count >= 3 ? Color(red: Double(c[0]) / 255, green: Double(c[1]) / 255, blue: Double(c[2]) / 255) : .clear } }
private struct PatternTile: View {
    let name: String, editor: Editor
    private static var kept: [String: CGImage] = [:]
    private var image: CGImage? {
        if let i = Self.kept[name] { return i }
        guard let t = try? editor.host.call("__qoPattern", name).toString(), let i = PageResources.patternImage(t) else { return nil }; Self.kept[name] = i; return i
    }
    var body: some View { if let i = image { Image(decorative: i, scale: 5.4).resizable(resizingMode: .tile) } else { Color.clear } }
}

/// Format Shape and Format Picture: pages behind small icons, as in Office.
struct ShapePane: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    @State private var page = 0
    @State private var p: ShapeProps?
    private func set(_ k: String, _ v: Any) { window.run("shapeProps", [k: v]); load() }
    private func load() { let n = Dialogs.read(ShapeProps.self, editor, "__qoShapeProps"); if n != p { p = n } }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) { ForEach(Array([("paintbrush", "Fill & Line"), ("pentagon", "Effects"), ("arrow.up.left.and.down.right.and.arrow.up.right.and.down.left", "Size & Properties")].enumerated()), id: \.offset) { i, x in
                Button { page = i } label: { Image(systemName: x.0).font(.system(size: 15)).frame(width: 42, height: 34).background { if page == i { UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).stroke(.secondary.opacity(0.5)) } }.contentShape(Rectangle()) }.buttonStyle(.plain).help(x.1).accessibilityLabel(x.1).accessibilityAddTraits(page == i ? .isSelected : [])
            }; Spacer() }.padding(.horizontal, 10)
            Divider()
            ScrollView { if let p { VStack(spacing: 0) { switch page { case 0: paint(p); case 1: effects(p); solid(p); default: size(p) } } } }
        }.font(.system(size: 12)).controlSize(.small).onAppear(perform: load).onReceive(editor.$slideVersions) { _ in DispatchQueue.main.async(execute: load) }.onReceive(editor.$context) { _ in DispatchQueue.main.async(execute: load) }
    }
    @ViewBuilder private func paint(_ p: ShapeProps) -> some View {
        Fold("Fill") { FillEditor(type: p.fill, color: p.color, clear: p.clear, look: p.more, editor: editor, none: true, set: { set("fill", $0) }, setClear: { set("clear", $0) }) }
        Fold("Line") {
            Picker("", selection: Binding(get: { p.line == nil ? 0 : 1 }, set: { set("line", $0 == 0 ? NSNull() : [47, 82, 143]) })) { Text("No line").tag(0); Text("Solid line").tag(1) }.labelsHidden().pickerStyle(.radioGroup)
            if p.line != nil {
                Divider(); Row("Color") { ColorWell(color: Binding(get: { p.line }, set: { set("line", $0 ?? NSNull()) }), editor: editor, none: "No Line") }
                Row("Width") { Number(v: Binding(get: { p.width }, set: { set("width", $0) }), unit: " pt", step: 0.25, range: 0...1584) }
                Row("Dash type") { Picker("", selection: Binding(get: { p.dash }, set: { set("dash", $0) })) { Text("Solid").tag(0); ForEach(Array(["Dash", "Dash Dot", "Dot", "Long Dash", "Long Dash Dot", "Long Dash Dot Dot", "Solid Line", "Square Dash", "Square Dash Dot", "Square Dash Dot Dot", "Square Dot"].enumerated()), id: \.offset) { i, n in if i != 6 { Text(n).tag(i < 6 ? i : i) } } }.labelsHidden().frame(width: 130) }
            }
        }
    }
    private func effect(_ k: String, _ v: Any) { window.run("shapeEffects", [k: v]); load() }
    private static let casts: [(String, Double?)] = [("Lower right", 45), ("Below", 90), ("Lower left", 135), ("Right", 0), ("Center", nil), ("Left", 180), ("Upper right", 315), ("Above", 270), ("Upper left", 225)]
    @ViewBuilder private func cast(_ k: String, _ s: FillLook.Shadow?) -> some View {
        let put = { (c: (inout FillLook.Shadow) -> Void) in var n = s ?? .init(color: [0, 0, 0], clear: 60, blur: 4, distance: 3, angle: 45, size: 100); c(&n); effect(k, ["color": n.color, "clear": n.clear, "blur": n.blur, "distance": n.distance, "angle": n.angle, "size": n.size] as [String: Any]) }
        Row("Presets") { Menu(s == nil ? "None" : "Choose") { Button("No Shadow") { effect(k, NSNull()) }; Divider(); ForEach(Self.casts, id: \.0) { n, a in Button(n) { put { $0.angle = a ?? 0; $0.distance = a == nil ? 0 : 3; if a == nil { $0.blur = 5 } } } } }.frame(width: 130) }
        if let s {
            Row("Color") { ColorWell(color: Binding(get: { s.color }, set: { c in put { $0.color = c ?? [0, 0, 0] } }), editor: editor, none: nil) }
            Amount(title: "Transparency", unit: "%", range: 0...100, value: s.clear) { v in put { $0.clear = v } }; if k == "shadow" { Amount(title: "Size", unit: "%", range: 1...200, value: s.size) { v in put { $0.size = v } } }
            Amount(title: "Blur", unit: " pt", range: 0...100, value: s.blur) { v in put { $0.blur = v } }; Amount(title: "Angle", unit: "°", range: 0...359, value: s.angle) { v in put { $0.angle = v } }; Amount(title: "Distance", unit: " pt", range: 0...200, value: s.distance) { v in put { $0.distance = v } }
        }
    }
    @ViewBuilder private func effects(_ p: ShapeProps) -> some View {
        Fold("Shadow") { cast("shadow", p.more.shadow) }
        Fold("Inner Shadow", open: p.more.inner != nil) { cast("inner", p.more.inner) }
        Fold("Reflection", open: p.more.reflection != nil) {
            let r = p.more.reflection, put = { (c: (inout FillLook.Mirror) -> Void) in var n = r ?? .init(clear: 50, size: 35, blur: 0.5, distance: 0); c(&n); effect("reflection", ["clear": n.clear, "size": n.size, "blur": n.blur, "distance": n.distance]) }
            Row("Presets") { Menu(r == nil ? "None" : "Choose") { Button("No Reflection") { effect("reflection", NSNull()) }; Divider(); ForEach([("Tight", 35.0), ("Half", 55), ("Full", 90)], id: \.0) { n, s in ForEach([0.0, 4, 8], id: \.self) { d in Button(d == 0 ? "\(n), touching" : "\(n), \(Int(d)) pt away") { put { $0.size = s; $0.distance = d } } } } }.frame(width: 130) }
            if let r { Amount(title: "Transparency", unit: "%", range: 0...100, value: r.clear) { v in put { $0.clear = v } }; Amount(title: "Size", unit: "%", range: 0...100, value: r.size) { v in put { $0.size = v } }; Amount(title: "Blur", unit: " pt", range: 0...100, value: r.blur) { v in put { $0.blur = v } }; Amount(title: "Distance", unit: " pt", range: 0...100, value: r.distance) { v in put { $0.distance = v } } }
        }
        Fold("Glow", open: p.more.glow != nil) {
            let g = p.more.glow, put = { (c: (inout FillLook.Glow) -> Void) in var n = g ?? .init(color: [68, 114, 196, 24], clear: 60, size: 8); c(&n); effect("glow", ["color": n.color, "clear": n.clear, "size": n.size] as [String: Any]) }
            Row("Presets") { Menu(g == nil ? "None" : "Choose") { Button("No Glow") { effect("glow", NSNull()) }; Divider(); ForEach([5.0, 8, 11, 18], id: \.self) { s in Button("\(Int(s)) pt") { put { $0.size = s } } } }.frame(width: 130) }
            if let g { Row("Color") { ColorWell(color: Binding(get: { g.color }, set: { c in put { $0.color = c ?? g.color } }), editor: editor, none: nil) }; Amount(title: "Size", unit: " pt", range: 0...150, value: g.size) { v in put { $0.size = v } }; Amount(title: "Transparency", unit: "%", range: 0...100, value: g.clear) { v in put { $0.clear = v } } }
        }
        Fold("Soft Edges", open: (p.more.soft ?? 0) > 0) { Row("Presets") { Menu("Choose") { Button("No Soft Edges") { effect("soft", 0) }; Divider(); ForEach([1.0, 2.5, 5, 10, 25, 50], id: \.self) { s in Button(s.formatted() + " pt") { effect("soft", s) } } }.frame(width: 130) }; Amount(title: "Size", unit: " pt", range: 0...100, value: p.more.soft ?? 0) { effect("soft", $0) } }
    }
    @ViewBuilder private func solid(_ p: ShapeProps) -> some View {
        let t = p.more.three ?? .init(), put = { (d: [String: Any]) in window.run("shape3D", d); load() }, bevel = { (b: FillLook.Bevel) in put(["top": ["kind": b.kind, "w": b.w, "h": b.h] as [String: Any]]) }
        Fold("3-D Format", open: t.top != nil || t.depth > 0) {
            Row("Top bevel") { Picker("", selection: Binding(get: { t.top?.kind ?? "" }, set: { k in if k.isEmpty { put(["top": NSNull()]) } else { bevel(.init(kind: k, w: t.top?.w ?? 6, h: t.top?.h ?? 6)) } })) { Text("None").tag(""); ForEach([("Round", "circle"), ("Relaxed Inset", "relaxedInset"), ("Cross", "cross"), ("Cool Slant", "coolSlant"), ("Angle", "angle"), ("Soft Round", "softRound"), ("Convex", "convex"), ("Slope", "slope"), ("Divot", "divot"), ("Riblet", "riblet"), ("Hard Edge", "hardEdge"), ("Art Deco", "artDeco")], id: \.1) { Text($0.0).tag($0.1) } }.labelsHidden().frame(width: 130) }
            if let b = t.top { Amount(title: "Width", unit: " pt", range: 0...100, value: b.w) { bevel(.init(kind: b.kind, w: $0, h: b.h)) }; Amount(title: "Height", unit: " pt", range: 0...100, value: b.h) { bevel(.init(kind: b.kind, w: b.w, h: $0)) } }
            Row("Depth color") { ColorWell(color: Binding(get: { t.depthColor }, set: { if let c = $0 { put(["depthColor": c]) } }), editor: editor, none: nil) }; Amount(title: "Depth", unit: " pt", range: 0...300, value: t.depth) { put(["depth": $0]) }
        }
        Fold("3-D Rotation", open: t.rx != 0 || t.ry != 0 || t.rz != 0) {
            Row("Presets") { Menu("Choose") { Button("No Rotation") { put(["rx": 0, "ry": 0, "rz": 0, "fov": 0]) }; Divider()
                ForEach([("Isometric Left", 45.0, 35.3, 0.0, 0.0), ("Isometric Right", 315, 35.3, 0, 0), ("Isometric Top", 314.7, 324.6, 60.2, 0), ("Perspective Left", 20, 0, 0, 45), ("Perspective Right", 340, 0, 0, 45), ("Perspective Above", 0, 20, 0, 45), ("Perspective Below", 0, 340, 0, 45), ("Relaxed", 0, 310, 0, 45)], id: \.0) { n, x, y, z, f in Button(n) { put(["rx": x, "ry": y, "rz": z, "fov": f]) } } }.frame(width: 130) }
            Amount(title: "X rotation", unit: "°", range: 0...359.9, value: t.rx) { put(["rx": $0]) }; Amount(title: "Y rotation", unit: "°", range: 0...359.9, value: t.ry) { put(["ry": $0]) }; Amount(title: "Z rotation", unit: "°", range: 0...359.9, value: t.rz) { put(["rz": $0]) }; Amount(title: "Perspective", unit: "°", range: 0...120, value: t.fov) { put(["fov": $0]) }
        }
    }
    @ViewBuilder private func size(_ p: ShapeProps) -> some View {
        let u = Prefs.unit, s = u.perInch == 1 ? "\"" : " cm"
        func field(_ t: String, _ k: String, _ v: Double, _ r: ClosedRange<Double> = 0...22) -> some View { Row(t) { Number(v: Binding(get: { v * u.perInch }, set: { set(k, $0 / u.perInch) }), unit: s, step: u.step, range: r.lowerBound * u.perInch...r.upperBound * u.perInch) } }
        return Group {
            Fold("Size") { field("Height", "h", p.h, 0.01...56); field("Width", "w", p.w, 0.01...56); Row("Rotation") { Number(v: Binding(get: { p.rot }, set: { set("rot", $0) }), unit: "°", range: -360...360) } }
            if editor.kind == .presentation { Fold("Position") { field("Horizontal position", "x", p.x, -56...56); field("Vertical position", "y", p.y, -56...56) } }
        }
    }
}

struct BackgroundPane: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    @State private var p: ShapeProps?
    private func load() { let n = Dialogs.read(ShapeProps.self, editor, "__qoBackground"); if n != p { p = n } }
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            ScrollView { if let p { Fold("Fill") { FillEditor(type: p.fill, color: p.color, clear: p.clear, look: p.more, editor: editor, none: false, set: { window.run("background", $0); load() }, setClear: { window.run("backgroundClear", $0); load() }) } } }
            Spacer(minLength: 0)
            HStack { Button("Apply to All") { window.run("backgroundAll") }; Button("Reset Background") { window.run("background"); load() } }.padding(14)
        }.font(.system(size: 12)).controlSize(.small).onAppear(perform: load).onReceive(editor.$slideVersions) { _ in DispatchQueue.main.async(execute: load) }.onReceive(editor.$pageIndex) { _ in DispatchQueue.main.async(execute: load) }
    }
}

/// Word's Styles pane: the style in use, then every style to choose from, each shown as it looks.
struct StylesPane: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var body: some View {
        let now = editor.format.style ?? ""
        VStack(alignment: .leading, spacing: 8) {
            Text("Current style:").foregroundStyle(.secondary)
            Text(now).lineLimit(1).padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading).background(Color.primary.opacity(0.08)).border(.secondary.opacity(0.4))
            HStack { Button("New Style…") { Dialogs.newStyle(window) }; Button("Manage…") { Dialogs.manageStyles(window) } }.controlSize(.small)
            Text("Apply a style:").foregroundStyle(.secondary).padding(.top, 4)
            ScrollView { LazyVStack(spacing: 0) {
                row("Clear Formatting", false) { window.run("clearFormat") }
                ForEach(editor.styles, id: \.self) { n in row(n, n == now) { window.run("style", n) }.contextMenu { Button("Update to Match Selection") { window.run("updateStyle", n) }; Button("Manage Styles…") { Dialogs.manageStyles(window) } } }
            } }.background(Color.primary.opacity(0.04)).border(.secondary.opacity(0.3))
        }.font(.system(size: 12)).padding(.horizontal, 16).padding(.bottom, 14)
    }
    private func row(_ n: String, _ on: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { HStack { Text(n).font(n == "Title" ? .system(size: 18) : n.hasPrefix("Heading") ? .system(size: 14, weight: .medium) : n.contains("Quote") || n.contains("Emphasis") ? .system(size: 12).italic() : .system(size: 12)).lineLimit(1); Spacer(); Text("¶").foregroundStyle(.secondary) }.padding(.horizontal, 8).frame(height: 28).background(on ? Color.accentColor.opacity(0.3) : .clear).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}

/// Every slide at once, to rearrange them.
struct SlideSorter: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 260), spacing: 26)], spacing: 22) {
                ForEach(0..<editor.pageCount, id: \.self) { i in
                    let on = i == editor.pageIndex
                    VStack(alignment: .leading, spacing: 5) {
                        Thumb(editor: editor, index: i, version: editor.slideVersions[i] ?? 0).padding(3).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2.5) }
                        Text("\(i + 1)").foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).padding(.leading, 4)
                    }.contentShape(Rectangle())
                        .gesture(TapGesture(count: 2).onEnded { editor.send("__qoGoto", i); editor.sorting = false }).simultaneousGesture(TapGesture().onEnded { editor.send("__qoGoto", i) })
                        .draggable("slide:\(i)").dropDestination(for: String.self) { items, _ in
                            guard let s = items.first, s.hasPrefix("slide:"), let from = Int(s.dropFirst(6)), from != i else { return false }
                            window.run("moveSlide", [from, i]); return true
                        }
                }
            }.padding(28)
        }
    }
}

struct PivotState: Decodable, Equatable {
    var name: String, fields: [String], rows, columns, filters: [Int], values: [Value]
    struct Value: Decodable, Equatable { var field: Int, name: String, by: Int; init(from d: Decoder) throws { var c = try d.unkeyedContainer(); field = try c.decode(Int.self); name = (try? c.decode(String.self)) ?? ""; by = (try? c.decode(Int.self)) ?? 9 } }
}
/// Excel's PivotTable Fields: tick a field to use it, or drag it to one of the four areas.
struct PivotPane: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    @State private var p: PivotState?
    private func load() { p = Dialogs.read(PivotState.self, editor, "__qoPivot") }
    private func put(_ f: Int, _ to: String, _ data: Int? = nil) { var d: [String: Any] = ["field": f, "to": to]; if let data { d["data"] = data }; window.run("pivotField", d); load() }
    private func used(_ i: Int, _ p: PivotState) -> Bool { p.rows.contains(i) || p.columns.contains(i) || p.filters.contains(i) || p.values.contains { $0.field == i } }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let p {
                Text("Field name").foregroundStyle(.secondary)
                ScrollView { VStack(alignment: .leading, spacing: 5) { ForEach(p.fields.indices, id: \.self) { i in
                    Toggle(p.fields[i], isOn: Binding(get: { used(i, p) }, set: { on in if on { put(i, numeric(i, p) ? "values" : "rows") } else if let v = p.values.firstIndex(where: { $0.field == i }) { put(i, "none", v) } else { put(i, "none") } })).toggleStyle(.checkbox).draggable("field:\(i)") } }.frame(maxWidth: .infinity, alignment: .leading).padding(8) }.frame(height: 150).background(Color.primary.opacity(0.04)).border(.secondary.opacity(0.3))
                Text("Drag fields between areas").foregroundStyle(.secondary)
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow { area("Filters", "filters", p.filters.map { (p.fields[$0], $0, nil) }); area("Columns", "columns", p.columns.map { (p.fields[$0], $0, nil) }) }
                    GridRow { area("Rows", "rows", p.rows.map { (p.fields[$0], $0, nil) }); area("Values", "values", p.values.enumerated().map { ($0.element.name, $0.element.field, $0.offset) }) }
                }
                Button("Refresh", systemImage: "arrow.clockwise") { window.run("refreshPivots"); load() }
            } else { Text("Select a cell in a PivotTable to see its fields.").foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }.font(.system(size: 12)).controlSize(.small).padding(.horizontal, 14).padding(.bottom, 14).onAppear(perform: load).onReceive(editor.$context) { _ in DispatchQueue.main.async(execute: load) }.onReceive(editor.$sheet) { _ in DispatchQueue.main.async(execute: load) }
    }
    /// Excel puts fields of numbers in Values. A name with a count or an amount is a fair guess until the data is read.
    private func numeric(_ i: Int, _ p: PivotState) -> Bool { let n = p.fields[i].lowercased(); return ["qty", "total", "price", "amount", "sales", "count", "cost", "share", "number", "sum", "score", "units", "revenue", "profit"].contains { n.contains($0) } }
    private func area(_ t: String, _ to: String, _ l: [(String, Int, Int?)]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).fontWeight(.medium)
            VStack(spacing: 2) { ForEach(Array(l.enumerated()), id: \.offset) { _, x in
                Menu { if let d = x.2 { ForEach([("Sum", 9), ("Count", 2), ("Average", 1), ("Max", 4), ("Min", 5), ("Product", 6)], id: \.1) { n, v in Button(n) { window.run("pivotTotal", ["data": d, "by": v]); load() } }; Divider() }
                    ForEach([("Move to Filters", "filters"), ("Move to Columns", "columns"), ("Move to Rows", "rows"), ("Move to Values", "values")].filter { $0.1 != to }, id: \.1) { n, v in Button(n) { put(x.1, v) } }; Button("Remove Field") { put(x.1, "none", x.2) }
                } label: { Text(x.0).lineLimit(1) }.menuStyle(.button).frame(maxWidth: .infinity) }; Spacer(minLength: 0) }.padding(4).frame(maxWidth: .infinity, minHeight: 86, alignment: .top).background(Color.primary.opacity(0.05)).border(.secondary.opacity(0.3))
                .dropDestination(for: String.self) { items, _ in guard let s = items.first, s.hasPrefix("field:"), let f = Int(s.dropFirst(6)) else { return false }; put(f, to); return true }
        }
    }
}
