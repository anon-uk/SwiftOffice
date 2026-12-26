import EngineHost
import PageRender
import SwiftUI

final class FindModel: ObservableObject {
    @Published var whole = false
    @Published var workbook = false
    @Published var open = false
    @Published var text = ""
    @Published var replacement = ""
    @Published var matchCase = false
    @Published var result = ""
}
/// Only actual installed/bundled font families, not document-rendering aliases.
enum Fonts { static let families = FontCatalog.shared.names }

struct CanvasHost: NSViewRepresentable {
    let canvas: CanvasView, insets: NSEdgeInsets
    func makeNSView(context: Context) -> CanvasView { canvas }
    func updateNSView(_ v: CanvasView, context: Context) { v.insets = insets }
}

extension View {
    /// A floating bar of Liquid Glass, or the nearest thing on older systems.
    @ViewBuilder func glassBar(_ radius: CGFloat = 20) -> some View {
        if #available(macOS 26, *) { glassEffect(.regular, in: .rect(cornerRadius: radius)) }
        else { background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius)).overlay { RoundedRectangle(cornerRadius: radius).stroke(.primary.opacity(0.1)) } }
    }
    /// Lets neighbouring glass shapes blend, and draws them together.
    @ViewBuilder func glassGroup() -> some View { if #available(macOS 26, *) { GlassEffectContainer(spacing: 8) { self } } else { self } }
}

/// The middle of the window. The document fills it; the tools float above it.
struct EditorView: View {
    @ObservedObject var editor: Editor
    @ObservedObject var find: FindModel
    let canvas: CanvasView
    unowned let window: EditorWindow

    @AppStorage("statusBar") private var showStatus = true
    @AppStorage("groupTitles") private var titles = false
    @AppStorage("appColors") private var appColors = true
    private var above: CGFloat { Ribbon.height + 8 + (editor.kind == .spreadsheet ? 42 : 0) + (find.open ? 46 : 0) }
    private var below: CGFloat { (showStatus ? 46 : 8) + (editor.kind == .presentation && editor.notesOpen ? 108 : 0) }

    var body: some View {
        GeometryReader { g in
            let safe = g.safeAreaInsets
            ZStack {
                CanvasHost(canvas: canvas, insets: NSEdgeInsets(top: safe.top + above, left: safe.leading, bottom: safe.bottom + below, right: safe.trailing)).ignoresSafeArea()
                VStack(spacing: 6) {
                    Ribbon(editor: editor, window: window).glassBar(22)
                    if editor.kind == .spreadsheet { FormulaBar(editor: editor, window: window).glassBar(18) }
                    if find.open { FindBar(find: find, editor: editor, window: window).glassBar() }
                    Spacer(minLength: 0)
                    if editor.kind == .presentation, editor.notesOpen { Notes(editor: editor).glassBar(16) }
                    if showStatus { StatusBar(editor: editor, canvas: canvas, window: window) }
                }.padding(.horizontal, 10).padding(.top, 2).padding(.bottom, 8).glassGroup()
            }
        }
        .tint(appColors ? Color(nsColor: Style.accent(editor.kind)) : nil)
        .alert(appName, isPresented: Binding(get: { editor.message != nil }, set: { if !$0 { editor.message = nil } })) { Button("OK") {} } message: { Text(editor.message ?? "") }
    }
}

// MARK: tools
private struct ShortKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var short: Bool { get { self[ShortKey.self] } set { self[ShortKey.self] = newValue } } }
/// Buttons that sit on a glass bar: plain until pointed at, so the glass is not covered by more glass.
struct BarButton: ButtonStyle {
    var on = false, tinted = true, bare = false
    func makeBody(configuration c: Configuration) -> some View { Face(c: c, on: on, tinted: tinted && !Chrome.office, bare: bare) }
    private struct Face: View {
        let c: ButtonStyleConfiguration, on: Bool, tinted: Bool, bare: Bool
        @State private var over = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.short) private var short
        var body: some View {
            c.label.padding(.horizontal, bare ? 0 : short ? 4 : 5).frame(minWidth: bare ? nil : 26, minHeight: bare ? nil : short ? 21 : 27)
                .foregroundStyle(on && tinted ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary)).fontWeight(on && !tinted && !Chrome.office ? .semibold : nil).opacity(enabled ? 1 : 0.35)
                .background { RoundedRectangle(cornerRadius: Chrome.office ? 5 : 10).fill(on ? (tinted ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.primary.opacity(0.16))) : AnyShapeStyle(.primary.opacity(c.isPressed ? 0.16 : over && enabled ? 0.08 : 0))) }
                .contentShape(Rectangle()).onHover { over = $0 && NSApp.isActive }.animation(Motion.on ? .easeOut(duration: 0.12) : nil, value: over).animation(Motion.on ? .easeOut(duration: 0.12) : nil, value: on)
        }
    }
}
struct BarToggle: ToggleStyle {
    var tinted = true
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: { c.label }.buttonStyle(BarButton(on: c.isOn, tinted: tinted)).accessibilityAddTraits(c.isOn ? .isSelected : [])
    }
}

/// The tools of the chosen tab, in groups: large buttons for the main actions, two rows for the rest.
struct Ribbon: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var office = false
    @ObservedObject private var writing = Writing.shared
    static var height: CGFloat { Prefs.store.bool(forKey: "groupTitles") ? 121 : 108 }

    @Namespace private var line
    /// How much of a tool's name to show.
    private enum Look { case icon, named, big, tight, bigTight }

    @AppStorage("groupTitles") private var titles = false
    @AppStorage("hiddenTabs") private var hidden = ""   // redraws when tabs are shown or hidden in Settings

    var body: some View {
        let tabs = Tools.tabs(editor), tab = tabs.first { $0.title == editor.tab } ?? tabs[0]
        let groups = tab.tools.split(whereSeparator: { if case .gap = $0 { true } else { false } }).map(Array.init)
        VStack(spacing: 0) {
            HStack(spacing: 2) { ForEach(tabs, id: \.title) { t in tabButton(t.title, on: t.title == tab.title, extra: ["Table", "Shape", "Picture", "Chart"].contains(t.title)) }; Spacer(minLength: 0) }
                .padding(.horizontal, office ? 8 : 12).frame(height: office ? 29 : 34)
            if !office { Divider().padding(.horizontal, 14) }
            // Like Office's, the ribbon gives up names, then space, before anything goes out of sight.
            if editor.ribbonOpen || !office { ViewThatFits(in: .horizontal) {
                row(groups, tab, tight: false); row(groups, tab, tight: false, fold: true); row(groups, tab, tight: true, fold: true)
                ScrollView(.horizontal, showsIndicators: false) { row(groups, tab, tight: true, fold: true) }
            }.frame(maxWidth: .infinity, alignment: .leading).id(tab.title).transition(.asymmetric(insertion: .opacity, removal: .identity))
                .background { if office { RoundedRectangle(cornerRadius: 12).fill(Chrome.color(Chrome.ribbon)) } }.padding(.horizontal, office ? 8 : 0).padding(.bottom, office ? 6 : 0).transition(.move(edge: .top).combined(with: .opacity)) }
        }
        .frame(height: office ? nil : Self.height)
        .buttonStyle(BarButton()).toggleStyle(BarToggle()).menuStyle(.button).menuIndicator(.hidden).clipShape(.rect(cornerRadius: office ? 0 : 22))
    }

    private func row(_ groups: [[Tool]], _ tab: Tab, tight: Bool, fold: Bool = false) -> some View {
        HStack(spacing: tight ? 0 : 2) {
            ForEach(Array(groups.enumerated()), id: \.offset) { i, g in
                if i > 0 { Divider().frame(height: 50).padding(.horizontal, tight ? 3 : 5) }
                VStack(spacing: 1) {
                    Group {
                        if fold, let f = tab.folds[tab.groups.indices.contains(i) ? tab.groups[i] : ""] { Folded(title: tab.groups[i], icon: bigIcon(f), text: bigText(tab.groups[i])) { AnyView(HStack(spacing: 2) { ForEach(Array(g.enumerated()), id: \.offset) { _, t in view(t, .icon) } }.buttonStyle(BarButton()).toggleStyle(BarToggle()).menuStyle(.button).menuIndicator(.hidden)) } }
                        else { HStack(spacing: tight ? 0 : 2) { ForEach(Array(g.enumerated()), id: \.offset) { _, t in view(t, tight ? .tight : .icon) } } }
                    }.frame(maxHeight: .infinity).disabled(tab.groups.indices.contains(i) && (editor.context.text == false && ["Font", "Paragraph"].contains(tab.groups[i])))
                    if titles { Text(tab.groups.indices.contains(i) ? tab.groups[i] : " ").font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1).padding(.bottom, 3) }
                }
            }
        }.padding(.horizontal, 10).frame(height: titles ? 86 : 73).fixedSize(horizontal: true, vertical: false)
    }
    private func tabButton(_ title: String, on: Bool, extra: Bool) -> some View {
        Button { withAnimation(Motion.on ? .snappy(duration: 0.22) : nil) { if office, on, editor.ribbonOpen { editor.ribbonOpen = false } else { editor.tab = title; editor.ribbonOpen = true } } } label: {
            Text(office && extra ? title + (["Table", "Chart"].contains(title) ? " Design" : " Format") : title).font(.system(size: office ? 13 : 12.5, weight: on ? .semibold : .regular)).foregroundStyle(extra && !office ? AnyShapeStyle(.tint) : on || !office ? AnyShapeStyle(.primary) : AnyShapeStyle(.primary.opacity(0.75))).padding(.horizontal, 11).frame(height: office ? 28 : 33)
                .overlay(alignment: .bottom) { if on { Capsule().fill(office ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint)).matchedGeometryEffect(id: "line", in: line).frame(height: 2.5).padding(.horizontal, 10).padding(.bottom, office ? 0 : 1) } }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func view(_ t: Tool, _ look: Look) -> AnyView {
        switch t {
        case .gap: return AnyView(Divider().frame(height: 50).padding(.horizontal, 5))
        case .big(let i): return view(i, look == .tight ? .bigTight : .big)
        case .timing(let t): return AnyView(TimingTools(editor: editor, window: window, transition: t))
        case .gallery(let title, let list, let count, let wide):
            // The one in use always shows, as in Office.
            let n = look == .tight ? max(3, count - 3) : count, used = list.firstIndex { if case .item(let i) = $0 { i.on?(editor) == true } else { false } }, first = Array(list.prefix(n)), shown = used.map { $0 >= n ? Array(list.prefix(n - 1)) + [list[$0]] : first } ?? first
            return AnyView(HStack(spacing: 1) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, t in if case .item(let i) = t {
                    let on = i.on?(editor) == true, tint: Color = title.hasPrefix("Entrance") ? .green : title.hasPrefix("Emphasis") ? .yellow : .blue
                    Button { i.run(window) } label: { VStack(spacing: 4) { Image(systemName: i.symbol).font(.system(size: 18, weight: .light)).foregroundStyle(tint).frame(height: 24); Text(i.title).font(.system(size: 9.5)).lineLimit(1) }.frame(width: wide ? 62 : 66, height: 50).background { RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(on ? 0.13 : 0)).stroke(.primary.opacity(on ? 0.4 : 0), lineWidth: 1) }.contentShape(Rectangle()) }
                        .buttonStyle(.plain).disabled(i.enabled.map { !$0(editor) } ?? false).opacity(i.enabled.map { $0(editor) } ?? true ? 1 : 0.4).help(i.title).accessibilityLabel(i.title).accessibilityAddTraits(on ? .isSelected : [])
                } }
                Menu { MenuItems(title: title, list: list, editor: editor, window: window) } label: { Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).frame(width: 14, height: 48).contentShape(Rectangle()) }.buttonStyle(.plain).fixedSize().help("More \(title)").accessibilityLabel("More \(title)")
            }.padding(3).background { RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(0.05)) })
        case .bar: return AnyView(Divider().frame(height: 16).padding(.horizontal, look == .tight ? 2 : 4))
        case .caption(let t): return AnyView(Text(t).font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 6).frame(height: 18))
        case .check(let i):
            return AnyView(Toggle(isOn: Binding(get: { i.on?(editor) ?? false }, set: { _ in i.run(window) })) { Text(i.title).font(.system(size: 12)) }.toggleStyle(.checkbox).controlSize(.small).padding(.horizontal, 6).frame(height: 21).disabled(i.enabled.map { !$0(editor) } ?? false))
        case .split(let main, let list):
            let more = Menu { MenuItems(title: "", list: list, editor: editor, window: window) } label: { Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary).frame(width: 11, height: look == .big || look == .bigTight ? 28 : 22).contentShape(Rectangle()) }
                .buttonStyle(.plain).fixedSize().accessibilityLabel("More")
            if case .item(let i) = main, look == .big || look == .bigTight {
                return AnyView(VStack(spacing: 4) {
                    HStack(spacing: 0) { Button { i.run(window) } label: { bigIcon(i.symbol).padding(.horizontal, 5).frame(height: 30) }.buttonStyle(BarButton(bare: true)); more }
                    Button { i.run(window) } label: { bigText(i.title) }.buttonStyle(.plain)
                }.padding(.trailing, 6).frame(minWidth: look == .big ? 46 : 40).help(i.title))
            }
            return AnyView(HStack(spacing: 0) { view(main, look); more })
        case .rows(let rows):
            // Rows of single tools have room for their names.
            return AnyView(VStack(alignment: .leading, spacing: rows.count > 2 ? 0 : 2) { ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                HStack(spacing: 1) { ForEach(Array(r.enumerated()), id: \.offset) { _, x in view(x, look == .tight && !rows.allSatisfy { $0.count == 1 } ? .tight : rows.allSatisfy { $0.count == 1 } || r.count <= 3 && rows.allSatisfy { $0.count == r.count } && isMenu(x) || isColor(x) == false && r.count == 1 ? .named : .icon) } }.environment(\.short, rows.count > 2)
            } })
        case .item(let i):
            return AnyView(Group {
                if let on = i.on { Toggle(isOn: Binding(get: { on(editor) }, set: { _ in i.run(window) })) { label(i.title, i.symbol, look) } }
                else { Button { i.run(window) } label: { label(i.title, i.symbol, look) } }
            }.disabled(i.enabled.map { !$0(editor) } ?? false).help(i.title))
        case .menu(let title, let symbol, let list): return AnyView(Menu { MenuItems(title: title, list: list, editor: editor, window: window) } label: { label(title.replacingOccurrences(of: "Transition Options", with: "Effect Options"), symbol, look, menu: true) }.fixedSize().help(title))
        case .color(let title, let symbol, let command, let none): return AnyView(ColorTool(title: title, none: none, command: command, editor: editor, label: { AnyView(label(title, symbol, look)) }) { window.run(command, $0 ?? NSNull()) })
        case .font: return AnyView(ComboBox(value: editor.format.font ?? "", choices: Fonts.families, label: "Font") { window.run("font", $0) }.frame(width: look == .tight ? 124 : 150))
        case .size: return AnyView(ComboBox(value: editor.format.size.map { $0.formatted() } ?? "", choices: ["8", "9", "10", "11", "12", "14", "16", "18", "20", "24", "28", "32", "36", "48", "60", "72", "96"], label: "Font Size") { v in
            if let n = Double(v.replacingOccurrences(of: ",", with: ".")), n >= 1, n <= 1638 { window.run("size", (n * 2).rounded() / 2) } }.frame(width: look == .tight ? 54 : 60))
        case .style, .styleGallery: return AnyView(StyleGallery(editor: editor, window: window))
        case .numberFormat: return AnyView(Picker("Number Format", selection: Binding(get: { NumberFormats.all.first { $0.1 == editor.format.format }?.0 ?? "Custom" }, set: { n in if let f = NumberFormats.all.first(where: { $0.0 == n }) { window.run("format", f.1) } })) {
            ForEach(NumberFormats.all, id: \.0) { Text($0.0).tag($0.0) }; if !NumberFormats.all.contains(where: { $0.1 == editor.format.format }) { Text("Custom").tag("Custom") } }
            .labelsHidden().pickerStyle(.menu).menuIndicator(.visible).buttonStyle(.bordered).frame(width: look == .tight ? 118 : 150).help("Number Format"))
        case .tableSize: return AnyView(TableTool(label: { AnyView(label("Table", "tablecells", look, menu: true)) }) { window.run("table", [$0, $1]) })
        case .measure(let title, let symbol, let command, let read, let inches):
            // Indents follow the unit in Settings; spacing is always in points, as in Office.
            let long = command.hasPrefix("indent"), k = long ? Prefs.unit.perInch : 1, step = long ? Prefs.unit.step : inches
            let get: (Editor) -> Double? = { read($0).map { $0 * k } }, run: (Double) -> Void = { window.run(command, max(long ? -22 : 0, $0 / k)) }
            return AnyView(HStack(spacing: 5) {
                Label(title, systemImage: symbol).font(.callout).frame(width: 74, alignment: .leading)
                TextField(title, value: Binding(get: { get(editor) ?? 0 }, set: { run($0) }), format: .number.precision(.fractionLength(0...2))).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 46)
                Stepper(title, value: Binding(get: { get(editor) ?? 0 }, set: { run($0) }), in: -1584...1584, step: step).labelsHidden()
            }.controlSize(.small).frame(height: 28).padding(.horizontal, 4))
        }
    }
    private func isColor(_ t: Tool) -> Bool { if case .color = t { true } else if case .numberFormat = t { true } else { false } }
    private func isMenu(_ t: Tool) -> Bool { if case .menu = t { true } else { false } }
    /// Office gives its larger buttons color, so they can be told apart at a glance.
    private func tone(_ symbol: String) -> AnyShapeStyle {
        guard Prefs.store.bool(forKey: "colorIcons") else { return AnyShapeStyle(.primary) }
        let red = ["xmark.circle", "trash", "eraser"], green = ["photo", "checkmark.circle", "tablecells", "checkmark.rectangle", "sum", "plus.rectangle"], orange = ["square.on.circle", "chart.pie", "pencil.line", "tag", "highlighter", "doc.on.clipboard", "square.3.layers.3d"], purple = ["a.square", "paintpalette", "function", "x.squareroot", "character.magnify"]
        return AnyShapeStyle(red.contains(symbol) ? Color.red : green.contains { symbol.hasPrefix($0) } ? .green : orange.contains(symbol) ? .orange : purple.contains(symbol) ? .purple : .blue)
    }
    /// A symbol may name its color, as the pens do: "pencil.tip#C00000".
    @ViewBuilder private func bigIcon(_ symbol: String) -> some View {
        if let i = symbol.firstIndex(of: "#"), let n = Int(symbol[symbol.index(after: i)...], radix: 16) {
            Image(systemName: String(symbol[..<i])).font(.system(size: 21, weight: .regular)).foregroundStyle(Color(red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)).frame(height: 26)
        } else {
        Image(systemName: symbol).symbolRenderingMode(office ? .palette : .hierarchical).font(.system(size: office ? 21 : 20, weight: office ? .light : .regular)).foregroundStyle(office ? AnyShapeStyle(.primary.opacity(0.9)) : tone(symbol), tone(symbol), tone(symbol)).frame(height: 26)
        }
    }
    private func bigText(_ title: String) -> some View { Text(title).font(.system(size: 11)).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true).frame(maxWidth: 74).fixedSize(horizontal: true, vertical: true) }
    /// Small icons. Letters with marks are drawn, because Apple's symbols for them do not look like Office's.
    @ViewBuilder private func small(_ symbol: String) -> some View {
        let blue = Color.blue
        switch symbol {
        case "textformat.size.larger": HStack(alignment: .top, spacing: 0) { Text("A").font(.system(size: 16)); Image(systemName: "chevron.up").font(.system(size: 6, weight: .bold)).foregroundStyle(blue).padding(.top, 2) }
        case "textformat.size.smaller": HStack(alignment: .top, spacing: 0) { Text("A").font(.system(size: 13)); Image(systemName: "chevron.down").font(.system(size: 6, weight: .bold)).foregroundStyle(blue).padding(.top, 1) }
        case "bold": Text("B").font(.system(size: 14, weight: .bold))
        case "italic": Text("I").font(.system(size: 14, design: .serif)).italic()
        case "underline": Text("U").font(.system(size: 14)).underline()
        case "strikethrough": Text("ab").font(.system(size: 12.5)).strikethrough()
        case "textformat.subscript": HStack(alignment: .bottom, spacing: 0) { Text("x").font(.system(size: 14)); Text("2").font(.system(size: 8, weight: .semibold)).foregroundStyle(blue) }
        case "textformat.superscript": HStack(alignment: .top, spacing: 0) { Text("x").font(.system(size: 14)); Text("2").font(.system(size: 8, weight: .semibold)).foregroundStyle(blue) }
        case "textformat": Text("Aa").font(.system(size: 13.5))
        case "character": Text("A").font(.system(size: 13.5)).padding(.bottom, 3)
        case "comma": Text(",").font(.system(size: 18, weight: .bold)).padding(.bottom, 6)
        case "increase.quotelevel": VStack(spacing: -2) { Text("←.0").foregroundStyle(blue); Text(".00") }.font(.system(size: 8, weight: .medium))
        case "decrease.quotelevel": VStack(spacing: -2) { Text(".00"); Text("→.0").foregroundStyle(blue) }.font(.system(size: 8, weight: .medium))
        case "arrow.up.arrow.down": HStack(spacing: 0) { VStack(spacing: -3) { Text("A").foregroundStyle(blue); Text("Z") }.font(.system(size: 9, weight: .semibold)); Image(systemName: "arrow.down").font(.system(size: 11)) }
        case "list.bullet", "list.number", "list.bullet.indent", "arrow.up.and.down.text.horizontal", "decrease.indent", "increase.indent": Image(systemName: symbol).symbolRenderingMode(.palette).foregroundStyle(blue, .primary).font(.system(size: 14))
        default: Image(systemName: symbol).font(.system(size: 13.5))
        }
    }
    @ViewBuilder private func label(_ title: String, _ symbol: String, _ look: Look, menu: Bool = false) -> some View {
        let arrow = Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
        switch look {
        case .big, .bigTight:
            VStack(spacing: 4) {
                HStack(spacing: 3) { bigIcon(symbol); if menu { arrow } }
                bigText(title)
            }.frame(minWidth: look == .big ? 40 : 34).padding(.vertical, 2)
        case .named: HStack(spacing: 5) { if office { small(symbol).frame(width: 18); Text(title).font(.system(size: 12)).lineLimit(1).fixedSize() } else { Label(title, systemImage: symbol).labelStyle(.titleAndIcon).font(.callout) }; if menu { arrow } }
        case .icon, .tight: HStack(spacing: 3) { if office { small(symbol).frame(minWidth: 16).accessibilityLabel(title) } else { Label(title, systemImage: symbol).labelStyle(.iconOnly).frame(minWidth: 16) }; if menu { arrow } }
        }
    }
}

/// A whole group behind one large button, when the window is too narrow for it.
private struct Folded<I: View, T: View>: View {
    let title: String, icon: I, text: T, content: () -> AnyView
    @State private var open = false
    var body: some View {
        Button { open.toggle() } label: { VStack(spacing: 4) { HStack(spacing: 3) { icon; Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary) }; text }.frame(minWidth: 40).padding(.vertical, 2) }
            .popover(isPresented: $open, arrowEdge: .bottom) { content().padding(10) }.accessibilityLabel(title)
    }
}

/// The document's styles, shown as they look, with the rest in a menu.
private struct StyleGallery: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var body: some View {
        let now = editor.format.style ?? "", first = Array(editor.styles.prefix(4)), shown = first.contains(now) || now.isEmpty ? first : [now] + first.prefix(3)
        HStack(spacing: 4) {
            ForEach(shown, id: \.self) { n in
                Button { window.run("style", n) } label: {
                    VStack(spacing: 2) { Text("AaBbCc").font(face(n)).foregroundStyle(n.hasPrefix("Heading") ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary)).frame(height: 26); Text(n).font(.system(size: 10)).lineLimit(1) }
                        .frame(width: 66, height: 50).background { RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(n == now ? 0.14 : 0.05)).stroke(n == now ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 1.5) }
                }.buttonStyle(.plain).accessibilityLabel("Style \(n)").accessibilityAddTraits(n == now ? .isSelected : [])
            }
            Menu { ForEach(editor.styles, id: \.self) { n in Toggle(n, isOn: Binding(get: { n == now }, set: { _ in window.run("style", n) })) } } label: { Image(systemName: "chevron.down").frame(width: 14, height: 40) }.fixedSize().help("All Styles")
        }
    }
    private func face(_ n: String) -> Font {
        if n == "Title" { return .system(size: 18) }; if n.hasPrefix("Heading") { return .system(size: n.hasSuffix("1") ? 17 : n.hasSuffix("2") ? 15 : 13, weight: .medium) }
        return n.contains("Quote") || n.contains("Emphasis") ? .system(size: 12).italic() : .system(size: 12)
    }
}
enum NumberFormats {
    static let all = [("General", "General"), ("Number", "#,##0.00"), ("Currency", "$#,##0.00"), ("Accounting", "_($* #,##0.00_);_($* (#,##0.00);_($* \"-\"??_);_(@_)"), ("Percent", "0.00%"), ("Short Date", "m/d/yyyy"), ("Long Date", "[$-F800]dddd, mmmm dd, yyyy"),
                      ("Time", "h:mm AM/PM"), ("Fraction", "# ?/?"), ("Scientific", "0.00E+00"), ("Text", "@")]
}

private struct MenuItems: View {
    let title: String, list: [Tool]
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var body: some View {
        ForEach(Array(Tools.fill(title, list, editor).enumerated()), id: \.offset) { _, t in
            switch t {
            case .item(let i):
                Group {
                    if let on = i.on { Toggle(isOn: Binding(get: { on(editor) }, set: { _ in i.run(window) })) { Label(i.title, systemImage: i.symbol) } }
                    else { Button { i.run(window) } label: { Label(i.title, systemImage: i.symbol) } }
                }.disabled(i.enabled.map { !$0(editor) } ?? false)
            case .menu(let n, let s, let l): AnyView(Menu { MenuItems(title: n, list: l, editor: editor, window: window) } label: { Label(n, systemImage: s) })
            case .gap: Divider()
            default: EmptyView()
            }
        }
    }
}

/// Remembers the last color used by each color button, so one click applies it again.
private final class LastColors: ObservableObject {
    static let shared = LastColors()
    @Published var of: [String: [Int]] = ["color": [255, 0, 0], "highlight": [255, 255, 0], "fill": [255, 255, 0], "paragraphFill": [217, 226, 243], "shapeFill": [0, 112, 192], "shapeLine": [0, 32, 96], "tableFill": [217, 226, 243], "background": [217, 226, 243], "pageColor": [255, 250, 230]]
}
private struct ColorTool: View {
    let title: String, none: Bool, command: String, editor: Editor, label: () -> AnyView, pick: ([Int]?) -> Void
    @ObservedObject private var last = LastColors.shared
    @State private var open = false
    private func choose(_ c: [Int]?) { if let c { last.of[command] = c }; pick(c); open = false }
    private var now: [Int] { last.of[command] ?? [0, 112, 192] }
    var body: some View {
        HStack(spacing: 0) {
            Button { pick(now) } label: {
                label().overlay(alignment: .bottom) { RoundedRectangle(cornerRadius: 1).fill(Color(red: Double(now[0]) / 255, green: Double(now[1]) / 255, blue: Double(now[2]) / 255)).stroke(.primary.opacity(0.2), lineWidth: 0.5).frame(width: 16, height: 3.5).offset(y: 4) }
            }.help(title)
            Button { open.toggle() } label: { Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary).frame(width: 10, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(title + " choices")
        }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            ColorMenu(editor: editor, none: none ? (command == "highlight" || command == "shapeLine" || command == "background" || command == "pageColor" ? "None" : "No Fill") : "Automatic") { choose($0 ?? (none ? nil : [0, 0, 0])) }
        }
    }
}

/// Point at a grid to choose the size of a new table.
private struct TableTool: View {
    let label: () -> AnyView, make: (Int, Int) -> Void
    @State private var open = false
    @State private var size = (c: 3, r: 3)
    var body: some View {
        Button { open.toggle() } label: { label() }.help("Insert Table").popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(spacing: 8) {
                Canvas { g, _ in
                    for r in 0..<8 { for c in 0..<10 {
                        let on = c < size.c && r < size.r, p = Path(roundedRect: CGRect(x: c * 20 + 1, y: r * 20 + 1, width: 17, height: 17), cornerRadius: 3)
                        g.fill(p, with: .color(on ? .accentColor.opacity(0.35) : .primary.opacity(0.06))); g.stroke(p, with: .color(on ? .accentColor : .primary.opacity(0.25)))
                    } }
                }.frame(width: 200, height: 160)
                    .onContinuousHover { if case .active(let p) = $0 { size = (min(10, max(1, Int(p.x / 20) + 1)), min(8, max(1, Int(p.y / 20) + 1))) } }
                    .onTapGesture { p in open = false; make(min(10, max(1, Int(p.x / 20) + 1)), min(8, max(1, Int(p.y / 20) + 1))) }
                Text("\(size.c) × \(size.r)").monospacedDigit().foregroundStyle(.secondary)
            }.padding(12)
        }
    }
}

/// The system's combo box: pick from the list, or type.
struct ComboBox: NSViewRepresentable {
    let value: String, choices: [String], label: String, pick: (String) -> Void
    final class Coordinator: NSObject, NSComboBoxDelegate, NSComboBoxDataSource {
        var parent: ComboBox; init(_ p: ComboBox) { parent = p }
        func numberOfItems(in b: NSComboBox) -> Int { parent.choices.count }
        func comboBox(_ b: NSComboBox, objectValueForItemAt i: Int) -> Any? { parent.choices.indices.contains(i) ? parent.choices[i] : nil }
        func comboBox(_ b: NSComboBox, indexOfItemWithStringValue s: String) -> Int { parent.choices.firstIndex(of: s) ?? NSNotFound }
        func comboBox(_ b: NSComboBox, completedString s: String) -> String? { parent.choices.first { $0.lowercased().hasPrefix(s.lowercased()) } }
        func comboBoxSelectionDidChange(_ n: Notification) {
            guard let b = n.object as? NSComboBox, parent.choices.indices.contains(b.indexOfSelectedItem) else { return }
            let v = parent.choices[b.indexOfSelectedItem]; if v != parent.value { DispatchQueue.main.async { self.parent.pick(v) } }
        }
        @objc func entered(_ b: NSComboBox) { if !b.stringValue.isEmpty, b.stringValue != parent.value { parent.pick(b.stringValue) } }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSComboBox {
        let b = NSComboBox(); b.usesDataSource = true; b.dataSource = context.coordinator; b.delegate = context.coordinator; b.completes = true; b.numberOfVisibleItems = 18
        b.target = context.coordinator; b.action = #selector(Coordinator.entered(_:)); b.toolTip = label; b.setAccessibilityLabel(label); b.cell?.sendsActionOnEndEditing = false; return b
    }
    func updateNSView(_ b: NSComboBox, context: Context) {
        context.coordinator.parent = self
        if b.currentEditor() == nil || b.stringValue.isEmpty, b.stringValue != value { b.stringValue = value }
        // The document keeps its original font name; the tooltip explains a missing face.
        if label == "Font", let substitute = FontCatalog.shared.substitutions[value] {
            b.toolTip = "\(value) is not installed; rendered using \(substitute)."
        } else { b.toolTip = label }
    }
}

// MARK: bars
struct FormulaBar: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var office = false
    @State private var text = ""
    @State private var place = ""
    @FocusState private var focused: Bool
    private var name: String { columnName(editor.active.col) + "\(editor.active.row + 1)" }
    var body: some View {
        HStack(spacing: 8) {
            TextField("Cell", text: $place).textFieldStyle(.roundedBorder).multilineTextAlignment(.center).frame(width: 84).onSubmit { window.goToCell(place); place = name }.help("Go to a cell or range")
            HStack(spacing: 0) {
                Button("Cancel", systemImage: "xmark") { text = editor.cellText; window.cancelCell() }.foregroundStyle(busy ? .red : .secondary)
                Button("Enter", systemImage: "checkmark") { enter() }.foregroundStyle(busy ? .green : .secondary)
            }.labelStyle(.iconOnly).buttonStyle(BarButton()).disabled(!busy)
            Menu { MenuItems(title: "Insert Function", list: [], editor: editor, window: window) } label: { Image(systemName: "function") }.menuStyle(.button).buttonStyle(BarButton()).menuIndicator(.hidden).fixedSize().help("Insert Function")
            TextField("Cell contents", text: $text).textFieldStyle(.plain).font(.system(size: 13)).focused($focused)
                .onSubmit { enter() }
                .onExitCommand { text = editor.cellText; window.focus() }
        }
        .padding(.horizontal, 10).frame(height: office ? 28 : 36).background { if office { Chrome.color(Chrome.ribbon) } }
        .onAppear { text = editor.cellText; place = name }
        .onChange(of: editor.cellText) { _, t in text = t }
        .onChange(of: editor.draft) { _, d in if !focused { text = d ?? editor.cellText } }
        .onChange(of: name) { _, n in place = n }
        .onChange(of: focused) { _, on in if !on { text = editor.cellText }; if editor.draft == nil { editor.mode = on ? "Edit" : "Ready" } }
    }
    private var busy: Bool { focused || editor.draft != nil }
    private func enter() {
        if editor.draft != nil { window.finishEditing(); window.focus(); return }
        if text != editor.cellText { editor.cells("__qoSetCell", editor.active.col, editor.active.row, text) }; window.focus()
    }
}

struct FindBar: View {
    @ObservedObject var find: FindModel
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 8) {
            TextField("Find", text: $find.text, prompt: Text("Find")).textFieldStyle(.roundedBorder).frame(width: 220).focused($focused).onSubmit { window.search(true); focused = true }
            ControlGroup {
                Button("Previous", systemImage: "chevron.left") { window.search(false) }; Button("Next", systemImage: "chevron.right") { window.search(true) }
            }.labelStyle(.iconOnly).fixedSize()
            Toggle("Match Case", isOn: $find.matchCase).toggleStyle(.checkbox)
            if editor.kind == .spreadsheet { Toggle("Entire Cells", isOn: $find.whole).toggleStyle(.checkbox); Picker("Within", selection: $find.workbook) { Text("Sheet").tag(false); Text("Workbook").tag(true) }.labelsHidden().fixedSize() }
            TextField("Replace", text: $find.replacement, prompt: Text("Replace with")).textFieldStyle(.roundedBorder).frame(width: 180)
            Button("Replace All") {
                guard !find.text.isEmpty else { return }
                if editor.kind == .spreadsheet { window.run("replaceAll", ["find": find.text, "replace": find.replacement, "matchCase": find.matchCase, "whole": find.whole, "workbook": find.workbook] as [String: Any]); let n = Int((try? editor.host.call("__qoReplaced").toInt32()) ?? 0); find.result = n == 0 ? "Nothing to replace" : "\(n) replaced" }
                else { editor.send("__qoReplaceAll", find.text, find.replacement, find.matchCase) }
            }
            Text(find.result).foregroundStyle(.secondary)
            Spacer()
            Button("Done") { window.closeFind() }.keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 14).frame(height: 40).onAppear { focused = true }
    }
}

private struct StatusBar: View {
    @ObservedObject var editor: Editor
    let canvas: CanvasView
    unowned let window: EditorWindow
    var body: some View {
        HStack(spacing: 8) {
            if editor.kind == .spreadsheet { SheetTabs(editor: editor, window: window).padding(.horizontal, 6).frame(height: 32).glassBar(16) } else {
                Text(editor.kind == .document ? "Page \(min(editor.pageIndex + 1, max(1, editor.pageCount))) of \(editor.pageCount)" : "Slide \(editor.pageIndex + 1) of \(editor.pageCount)").monospacedDigit().padding(.horizontal, 14).frame(height: 32).glassBar(16)
            }
            if editor.kind == .document { Button("\(editor.words.formatted()) words") { window.wordCount(nil) }.buttonStyle(BarButton()).padding(.horizontal, 4).frame(height: 32).glassBar(16).help("Word Count") }
            if editor.kind == .spreadsheet { Text(editor.mode).padding(.horizontal, 12).frame(height: 32).glassBar(16) }
            Spacer(minLength: 8)
            if !editor.summary.isEmpty { Text(editor.summary).lineLimit(1).textSelection(.enabled).padding(.horizontal, 14).frame(height: 32).glassBar(16) }
            if editor.kind == .presentation {
                HStack(spacing: 2) {
                    Toggle(isOn: $editor.notesOpen) { Label("Notes", systemImage: "note.text") }
                    Toggle(isOn: Binding(get: { editor.panel == .comments }, set: { _ in window.show(.comments) })) { Label("Comments", systemImage: "text.bubble") }
                }.labelStyle(.titleAndIcon).toggleStyle(BarToggle(tinted: false)).padding(.horizontal, 4).frame(height: 32).glassBar(16)
            }
            HStack(spacing: 2) {
                Button("Zoom Out", systemImage: "minus") { canvas.stepZoom(false) }.labelStyle(.iconOnly).help("Zoom Out (⌘−)")
                ZoomSlider(zoom: editor.zoom) { canvas.setZoom($0) }.frame(width: 120)
                Button("Zoom In", systemImage: "plus") { canvas.stepZoom(true) }.labelStyle(.iconOnly).help("Zoom In (⌘+)")
                Menu("\(Int((editor.zoom * 100).rounded()))%") {
                    ForEach([50, 75, 100, 125, 150, 200, 300], id: \.self) { z in Button("\(z)%") { canvas.setZoom(Double(z) / 100) } }; Divider(); Button("Fit") { window.zoomToFit(nil) }
                }.menuStyle(.button).buttonStyle(BarButton()).menuIndicator(.hidden).monospacedDigit().fixedSize()
            }.buttonStyle(BarButton()).padding(.horizontal, 6).frame(height: 32).glassBar(16)
        }
        .controlSize(.small).font(.callout)
    }
}

/// The system's slider. It reports while it is dragged, and moves by itself only when the zoom changes elsewhere.
struct ZoomSlider: NSViewRepresentable {
    let zoom: Double, change: (Double) -> Void
    final class Coordinator: NSObject {
        var change: (Double) -> Void = { _ in }
        @objc func moved(_ s: NSSlider) { change(abs(s.doubleValue) < 0.06 ? 1 : pow(2, s.doubleValue)) }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSSlider {
        let s = NSSlider(value: log2(zoom), minValue: -2.5, maxValue: 2.3, target: context.coordinator, action: #selector(Coordinator.moved(_:)))
        s.isContinuous = true; s.controlSize = .small; s.setAccessibilityLabel("Zoom"); s.toolTip = "Zoom"; return s
    }
    func updateNSView(_ s: NSSlider, context: Context) { context.coordinator.change = change; if abs(s.doubleValue - log2(zoom)) > 0.061 || zoom != 1 && s.doubleValue != log2(zoom) { s.doubleValue = log2(zoom) } }
}

private struct SheetTabs: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    private var shown: Int { editor.sheets.filter { !$0.hidden }.count }
    var body: some View {
        HStack(spacing: 2) {
            ViewThatFits(in: .horizontal) { list; ScrollView(.horizontal, showsIndicators: false) { list } }.frame(maxWidth: 620, alignment: .leading).fixedSize(horizontal: editor.sheets.count < 6, vertical: false)
            Button("Add Sheet", systemImage: "plus") { window.run("addSheet", window.freeSheetName("Sheet")) }.labelStyle(.iconOnly).help("Add Sheet")
        }.buttonStyle(BarButton()).toggleStyle(BarToggle(tinted: false))
    }
    private var list: some View {
                HStack(spacing: 2) {
                    ForEach(Array(editor.sheets.enumerated()), id: \.offset) { i, s in
                        if !s.hidden {
                            Toggle(s.name, isOn: Binding(get: { i == editor.sheet }, set: { _ in window.run("sheet", i) })).contextMenu {
                                SheetMenu(editor: editor, window: window, index: i)
                            }
                        }
                    }
                }
    }
}

/// What can be done with a sheet, from its tab.
struct SheetMenu: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    let index: Int
    var body: some View {
        if editor.sheets.indices.contains(index) {
            let i = index, sheet = editor.sheets[index], shown = editor.sheets.filter { !$0.hidden }.count
                                Button("Rename…") { window.run("sheet", i); window.ask("Rename Sheet", "Name", sheet.name) { window.run("renameSheet", $0) } }
                                Button("Duplicate") { window.run("sheet", i); window.run("duplicateSheet", window.freeSheetName(sheet.name + " ")) }
                                Button("Move Left") { window.run("moveSheet", [i, i - 1]) }.disabled(i == 0); Button("Move Right") { window.run("moveSheet", [i, i + 1]) }.disabled(i + 1 >= editor.sheets.count)
                                Divider()
                                Button("Hide") { window.run("sheet", i); window.run("hideSheet") }.disabled(shown < 2)
                                if editor.sheets.contains(where: \.hidden) { Menu("Unhide") { ForEach(Array(editor.sheets.enumerated()).filter { $0.element.hidden }, id: \.offset) { j, h in Button(h.name) { window.run("showSheet", j) } } } }
                                Divider(); Button("Delete", role: .destructive) { window.run("sheet", i); window.run("deleteSheet") }.disabled(shown < 2)
        }
    }
}

struct Notes: View {
    @ObservedObject var editor: Editor
    var office = false
    @State private var text = ""
    @State private var page = -1
    @FocusState private var focused: Bool
    var body: some View {
        TextEditor(text: $text).focused($focused).font(.body).scrollContentBackground(.hidden).padding(8).frame(height: 96)
            .overlay(alignment: .topLeading) { if text.isEmpty, !focused { Text(office ? "Click to add notes" : "Speaker notes").foregroundStyle(.secondary).padding(.init(top: 8, leading: 13, bottom: 0, trailing: 0)).allowsHitTesting(false) } }
            .onAppear(perform: load).onChange(of: editor.pageIndex) { save(); load() }.onChange(of: focused) { _, on in if !on { save() } }.onDisappear(perform: save)
    }
    private func load() { page = editor.pageIndex; text = (try? editor.host.call("__qoNotes").toString()) ?? "" }
    private func save() {
        guard page >= 0, text != ((try? editor.host.call("__qoNotes").toString()) ?? "") else { return }
        let now = editor.pageIndex; if now != page { return }
        editor.command("notes", text)
    }
}

// MARK: sidebars
struct SlideList: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var body: some View {
        ScrollViewReader { reader in
            List(selection: Binding(get: { editor.pageIndex }, set: { if let i = $0, i != editor.pageIndex { editor.send("__qoGoto", i); window.focus() } })) {
                ForEach(0..<editor.pageCount, id: \.self) { i in
                    HStack(alignment: .top, spacing: 6) {
                        Text("\(i + 1)").font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 18, alignment: .trailing)
                        Thumb(editor: editor, index: i, version: editor.slideVersions[i] ?? 0)
                    }.padding(.vertical, 3).tag(i).contextMenu {
                        Button("New Slide") { editor.send("__qoGoto", i); window.run("addSlide") }; Button("Duplicate Slide") { editor.send("__qoGoto", i); window.run("duplicateSlide") }
                        Button("Move Up") { window.run("moveSlide", [i, i - 1]) }.disabled(i == 0); Button("Move Down") { window.run("moveSlide", [i, i + 1]) }.disabled(i + 1 >= editor.pageCount)
                        Divider(); Button("Delete Slide") { editor.send("__qoGoto", i); window.run("deleteSlide") }.disabled(editor.pageCount < 2)
                    }
                }.onMove { from, to in if let f = from.first { let t = to > f ? to - 1 : to; if t != f { window.run("moveSlide", [f, t]) } } }
            }.listStyle(.sidebar).onChange(of: editor.pageIndex) { _, i in reader.scrollTo(i) }
        }
    }
}
struct Thumb: View {
        let editor: Editor, index: Int, version: Int
        @State private var image: CGImage?
        var body: some View {
            let p = editor.pages.indices.contains(index) ? editor.pages[index] : CGSize(width: 16, height: 9)
            ZStack { Color.white; if let image { Image(decorative: image, scale: 1).resizable() } }
                .aspectRatio(p.width / p.height, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 5)).overlay { RoundedRectangle(cornerRadius: 5).stroke(.primary.opacity(0.12)) }
                .task(id: version) { image = editor.thumbnail(index, width: 320) }.accessibilityLabel("Slide \(index + 1)")
        }
}

struct HeadingList: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var body: some View {
        List { ForEach(editor.outline) { h in Button { window.run("goToParagraph", h.id) } label: { Text(h.text).lineLimit(1).fontWeight(h.level == 0 ? .medium : .regular).padding(.leading, CGFloat(h.level) * 12).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
            .contextMenu { Button("Promote") { window.run("headingLevel", ["id": h.id, "by": -1] as [String: Any]) }.disabled(h.level == 0); Button("Demote") { window.run("headingLevel", ["id": h.id, "by": 1] as [String: Any]) } } } }
            .listStyle(.sidebar).overlay { if editor.outline.isEmpty { ContentUnavailableView("No Headings", systemImage: "list.bullet.indent", description: Text("Paragraphs with a heading style are listed here.")) } }
    }
}

// MARK: inspector
struct Inspector: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var body: some View {
        VStack(spacing: 0) {
            if Chrome.office { PaneTitle(editor: editor) } else { Picker("Panel", selection: Binding(get: { editor.panel ?? .format }, set: { editor.panel = $0 })) { Text("Format").tag(Panel.format); Text("Comments").tag(Panel.comments) }
                .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 14).padding(.vertical, 8) }
            if editor.panel == .comments { comments } else if editor.panel == .assistant { AssistantPane(editor: editor, window: window) } else if editor.panel == .smartArt { SmartArtPane(editor: editor, window: window) } else if editor.panel == .styles { StylesPane(editor: editor, window: window) } else if editor.panel == .motion { AnimationPane(editor: editor, window: window) } else if editor.panel == .pivot { PivotPane(editor: editor, window: window) } else if Chrome.office, editor.context.object != nil, editor.context.object != "table" { ShapePane(editor: editor, window: window) } else if Chrome.office, editor.kind == .presentation { BackgroundPane(editor: editor, window: window) } else { format }
        }.frame(minWidth: 250)
    }

    private var format: some View {
        Form {
            if let o = editor.context.object, o != "table" {
                Section(o.capitalized) {
                    LabeledContent("Fill") { well("shapeFill") }; LabeledContent("Border") { well("shapeLine") }
                    Picker("Border width", selection: Binding(get: { 0.0 }, set: { if $0 > 0 { window.run("shapeLineWidth", $0) } })) { Text("Choose").tag(0.0); ForEach([0.5, 1, 1.5, 2.25, 3, 4.5, 6], id: \.self) { Text($0.formatted() + " pt").tag($0) } }
                    Button("Bring to Front") { window.run("shapeOrder", 0) }; Button("Send to Back") { window.run("shapeOrder", 2) }
                }
            }
            Section("Text") {
                if !editor.styles.isEmpty { Picker("Style", selection: Binding(get: { editor.format.style ?? "" }, set: { window.run("style", $0) })) { if let s = editor.format.style, !editor.styles.contains(s) { Text(s).tag(s) }; ForEach(editor.styles, id: \.self) { Text($0).tag($0) } } }
                Picker("Font", selection: Binding(get: { editor.format.font ?? "" }, set: { window.run("font", $0) })) { if let f = editor.format.font, !Fonts.families.contains(f) { Text(f).tag(f) }; ForEach(Fonts.families, id: \.self) { Text($0).tag($0) } }
                Stepper(value: Binding(get: { editor.format.size ?? 11 }, set: { window.run("size", $0) }), in: 1...400, step: 1) { LabeledContent("Size", value: (editor.format.size ?? 11).formatted() + " pt") }
                LabeledContent("Color") { well("color") }
                Toggle("Bold", isOn: flag("bold", editor.format.bold)); Toggle("Italic", isOn: flag("italic", editor.format.italic)); Toggle("Underline", isOn: flag("underline", editor.format.underline))
            }
            Section(editor.kind == .spreadsheet ? "Cells" : "Paragraph") {
                Picker("Alignment", selection: Binding(get: { editor.format.align ?? 1 }, set: { window.run("align", $0) })) {
                    Image(systemName: "text.alignleft").tag(1); Image(systemName: "text.aligncenter").tag(2); Image(systemName: "text.alignright").tag(0); if editor.kind != .spreadsheet { Image(systemName: "text.justify").tag(3) } }.pickerStyle(.segmented)
                if editor.kind == .spreadsheet {
                    LabeledContent("Fill") { well("fill") }; Toggle("Wrap text", isOn: flag("wrap", editor.format.wrap))
                } else {
                    Picker("Line spacing", selection: Binding(get: { editor.format.lineSpacing.map { ($0 * 100).rounded() / 100 } ?? 0 }, set: { if $0 > 0 { window.run("lineSpacing", $0) } })) {
                        let v = editor.format.lineSpacing.map { ($0 * 100).rounded() / 100 } ?? 0; if ![1, 1.15, 1.5, 2, 3].contains(v) { Text(v == 0 ? "Exact" : v.formatted()).tag(v) }; ForEach([1, 1.15, 1.5, 2, 3], id: \.self) { Text($0.formatted()).tag($0) } }
                }
            }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
    }
    private func flag(_ name: String, _ v: Bool?) -> Binding<Bool> { Binding(get: { v == true }, set: { window.run(name, $0) }) }
    private func well(_ command: String) -> some View { ColorTool(title: "Choose Color", none: command != "color", command: command, editor: editor, label: { AnyView(Label("Choose Color", systemImage: "paintpalette").labelStyle(.iconOnly)) }) { window.run(command, $0 ?? NSNull()) } }

    private var comments: some View {
        List {
            ForEach(editor.comments) { c in
                VStack(alignment: .leading, spacing: 5) {
                    HStack { Text(c.author.isEmpty ? "Unknown" : c.author).fontWeight(.semibold); Spacer(); if c.time > 0 { Text(Date(timeIntervalSince1970: c.time / 1000), format: .dateTime.month().day()).foregroundStyle(.secondary) } }
                    if !c.where.isEmpty { Text(c.where).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                    Text(c.text).textSelection(.enabled)
                    ForEach(Array(c.replies.enumerated()), id: \.offset) { _, r in Text("**\(r.author)** \(r.text)").padding(.leading, 10) }
                    HStack { Button("Show") { window.run("showComment", c.id) }; Button("Delete") { window.run("removeComment", c.id) } }.buttonStyle(.borderless).font(.callout)
                }.padding(.vertical, 5)
            }
        }.scrollContentBackground(.hidden).overlay { if editor.comments.isEmpty { ContentUnavailableView { Label("No Comments", systemImage: "text.bubble") } actions: { Button("Add Comment") { window.insertComment(nil) } } } }
            .safeAreaInset(edge: .bottom) { if !editor.comments.isEmpty { Button("Add Comment", systemImage: "plus.bubble") { window.insertComment(nil) }.padding(10) } }
    }
}
