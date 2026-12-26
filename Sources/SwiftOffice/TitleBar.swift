import AppKit
import EngineHost
import SwiftUI

/// The title bar measured from Office: 40 points tall, 30-point buttons 28 points apart, thin 15-point icons.
struct TitleButton: View {
    let title: String, symbol: String
    var on = true
    let run: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: run) { Group { if symbol == "disk" { Disk().stroke(.primary, style: StrokeStyle(lineWidth: 1.1, lineJoin: .round)).frame(width: 14, height: 14) } else { Image(systemName: symbol).font(.system(size: 14.5, weight: .light)) } }.frame(width: 28, height: 30).background { RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(over && on ? 0.09 : 0)).padding(.vertical, 2) }.contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(!on).opacity(on ? 0.9 : 0.35).onHover { over = $0 && NSApp.isActive }.help(title).accessibilityLabel(title)
    }
}
/// A plain drawing of a floppy disk, the usual sign for Save.
private struct Disk: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        var d = Path(); d.addLines([p(0, 0), p(0.78, 0), p(1, 0.22), p(1, 1), p(0, 1)]); d.closeSubpath()
        d.addLines([p(0.2, 0), p(0.2, 0.36), p(0.74, 0.36), p(0.74, 0)]); d.addLines([p(0.2, 1), p(0.2, 0.58), p(0.8, 0.58), p(0.8, 1)]); return d
    }
}
/// AutoSave, Home, Save, Undo, Redo and Print, left of the title. The dots choose which ones show.
struct QuickBar: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    @AppStorage("quickHidden") private var hidden = ""
    static let names = ["AutoSave", "Home", "Save", "Undo", "Redo", "Print"]
    private func shows(_ n: String) -> Bool { !hidden.split(separator: ",").contains(Substring(n)) }
    var body: some View {
        HStack(spacing: 0) {
            if shows("AutoSave") {
                Text("AutoSave").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.trailing, 5)
                Toggle("AutoSave", isOn: Binding(get: { editor.autoSave }, set: { window.setAutoSave($0) })).labelsHidden().toggleStyle(.switch).controlSize(.mini).fixedSize().padding(.trailing, 6).help("Save changes to this file as you work")
            }
            if shows("Home") { TitleButton(title: "Home", symbol: "house") { (NSApp.delegate as? AppDelegate)?.showStart(nil) } }
            if shows("Save") { TitleButton(title: "Save", symbol: "disk") { window.saveFile(nil) } }
            if shows("Undo") { TitleButton(title: "Undo", symbol: "arrow.uturn.backward", on: editor.canUndo) { window.undo(nil) }.padding(.trailing, -5); UndoMenu(redo: false, editor: editor, window: window) }
            if shows("Redo") { TitleButton(title: "Redo", symbol: "arrow.uturn.forward", on: editor.canRedo) { window.redo(nil) }.padding(.trailing, -5); UndoMenu(redo: true, editor: editor, window: window) }
            if shows("Print") { TitleButton(title: "Print", symbol: "printer") { window.printFile(nil) } }
            Menu { ForEach(Self.names, id: \.self) { n in Toggle(n, isOn: Binding(get: { shows(n) }, set: { on in var l = Set(hidden.split(separator: ",").map(String.init)); if on { l.remove(n) } else { l.insert(n) }; hidden = l.sorted().joined(separator: ",") })) } } label: { Image(systemName: "ellipsis").font(.system(size: 14, weight: .regular)).frame(width: 28, height: 30).contentShape(Rectangle()) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Customize Quick Access Toolbar").accessibilityLabel("Customize Quick Access Toolbar")
        }.padding(.leading, 6).frame(height: 30).fixedSize()
    }
}
/// Comments, how you are working, Share and Search, at the right.
struct ActionBar: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    @State private var anchor = Anchor.Box()
    private func pill<C: View>(@ViewBuilder _ c: () -> C) -> some View { c().font(.system(size: 13, weight: .semibold)).padding(.horizontal, 11).frame(height: 28).background { Capsule().fill(.primary.opacity(0.075)).stroke(.primary.opacity(0.07), lineWidth: 0.5) }.contentShape(Capsule()) }
    private var arrow: some View { Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary) }
    var body: some View {
        HStack(spacing: 7) {
            TitleButton(title: "Comments", symbol: "bubble.left") { window.show(.comments) }
            do {
                let track = editor.context.track == true, view = editor.viewing
                Menu { Toggle("Editing", isOn: Binding(get: { !track && !view }, set: { _ in window.setViewing(false); if track { window.run("track", false) } })); if editor.kind == .document { Toggle("Reviewing (Track Changes)", isOn: Binding(get: { track && !view }, set: { _ in window.setViewing(false); window.run("track", true) })) }; Toggle("Viewing", isOn: Binding(get: { view }, set: { _ in window.setViewing(true) })) }
                    label: { pill { HStack(spacing: 6) { Image(systemName: view ? "eye" : track ? "pencil.and.list.clipboard" : "pencil").fontWeight(.regular); Text(view ? "Viewing" : track ? "Reviewing" : "Editing"); arrow } } }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
            Button { if let v = anchor.view { window.share(from: v) } } label: { pill { HStack(spacing: 6) { Image(systemName: "square.and.arrow.up").fontWeight(.regular); Text("Share"); arrow } } }.buttonStyle(.plain).background { Anchor(box: anchor) }.accessibilityLabel("Share")
            Button { window.showFind(nil) } label: { Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .regular)).frame(width: 28, height: 28).background { Circle().fill(.primary.opacity(0.075)).stroke(.primary.opacity(0.07), lineWidth: 0.5) } }.buttonStyle(.plain).help("Search").accessibilityLabel("Search")
        }.frame(height: 30).fixedSize()
    }
}
/// Where a system menu should point.
private struct Anchor: NSViewRepresentable {
    final class Box { weak var view: NSView? }
    let box: Box
    func makeNSView(context: Context) -> NSView { let v = NSView(); box.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) {}
}
