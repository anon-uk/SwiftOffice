import AppKit
import EngineHost
import SwiftUI

/// The window laid out as in Microsoft Office: tabs, ribbon, document with panes beside it, status bar. Everything is solid and nothing floats.
enum Chrome {
    private static func pair(_ light: Double, _ dark: Double) -> NSColor { NSColor(name: nil) { a in NSColor(white: a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light, alpha: 1) } }
    static let back = pair(0.925, 0.105), ribbon = pair(0.985, 0.162), status = pair(0.90, 0.225), page = pair(0.90, 0.105)
    static var office: Bool { Prefs.store.string(forKey: "look") != "glass" }
    static func color(_ c: NSColor) -> Color { Color(nsColor: c) }
}

struct OfficeView: View {
    @ObservedObject var editor: Editor
    @ObservedObject var find: FindModel
    let canvas: CanvasView
    unowned let window: EditorWindow
    @AppStorage("statusBar") private var showStatus = true
    @AppStorage("groupTitles") private var titles = false
    @AppStorage("appColors") private var appColors = true

    private var moves: Animation? { Motion.on ? .snappy(duration: 0.24) : nil }
    var body: some View {
        VStack(spacing: 0) {
            if !editor.focused { Ribbon(editor: editor, window: window, office: true) }
            if editor.kind == .spreadsheet { FormulaBar(editor: editor, window: window, office: true).padding(.top, 4) }
            if find.open { FindBar(find: find, editor: editor, window: window).background(Chrome.color(Chrome.ribbon)) }
            HStack(spacing: 0) {
                if editor.sidebarOpen, !editor.sorting, !editor.focused {
                    Group { if editor.kind == .presentation, editor.outlining, editor.context.view ?? "normal" == "normal" { SlideOutline(editor: editor, window: window) } else if editor.kind == .presentation { SlidePane(editor: editor, window: window) } else { HeadingList(editor: editor, window: window).scrollContentBackground(.hidden) } }
                        .frame(width: editor.outlining ? 300 : 208).background(Chrome.color(Chrome.back)).transition(.move(edge: .leading))
                    Divider()
                }
                VStack(spacing: 0) {
                    let other = editor.sorting || editor.layoutMode == "outline" || editor.context.paged == true
                    if editor.sorting { SlideSorter(editor: editor, window: window) } else if editor.layoutMode == "outline" { OutlinePage(editor: editor, window: window) } else if editor.context.paged == true { SheetPages(editor: editor, window: window) }
                    CanvasHost(canvas: canvas, insets: NSEdgeInsets()).frame(maxHeight: other ? 0 : .infinity).clipped().padding(.top, editor.kind == .spreadsheet ? 4 : 0)
                    if editor.kind == .presentation, editor.notesOpen, !editor.sorting, editor.context.view ?? "normal" == "normal" { Divider(); Notes(editor: editor, office: true) }
                }
                if editor.panel != nil { Divider(); Inspector(editor: editor, window: window).frame(width: 300).background(Chrome.color(Chrome.back)).transition(.move(edge: .trailing)) }
            }.clipped()
            if editor.kind == .spreadsheet { SheetRow(editor: editor, window: window) }
            if showStatus { OfficeStatus(editor: editor, canvas: canvas, window: window) }
        }
        .background(Chrome.color(Chrome.back))
        .tint(appColors ? Color(nsColor: Style.accent(editor.kind)) : nil)
        .overlay(alignment: .bottom) { AgentNotice(editor: editor, window: window).animation(moves, value: editor.notice) }
        // Panes and the ribbon glide, as in Office, wherever the change came from.
        .animation(moves, value: editor.panel).animation(moves, value: editor.sidebarOpen).animation(moves, value: editor.notesOpen).animation(moves, value: editor.ribbonOpen).animation(moves, value: editor.focused).animation(moves, value: editor.sorting).animation(moves, value: find.open)
        .alert(appName, isPresented: Binding(get: { editor.message != nil }, set: { if !$0 { editor.message = nil } })) { Button("OK") {} } message: { Text(editor.message ?? "") }
    }
}

/// Slides down the side, with the current one outlined.
private struct SlidePane: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    @State private var closed: Set<Int> = []
    private func hidden(_ i: Int) -> Bool { editor.masters.isEmpty && editor.sections.indices.contains { closed.contains($0) && (editor.sections[$0].at..<editor.sections[$0].at + editor.sections[$0].count).contains(i) } }
    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(0..<editor.pageCount, id: \.self) { i in
                        let on = i == editor.pageIndex, layout = editor.masters.indices.contains(i) && !editor.masters[i].master
                        if editor.masters.isEmpty, let n = editor.sections.firstIndex(where: { $0.at == i }) {
                            let x = editor.sections[n]
                            Button { if closed.contains(n) { closed.remove(n) } else { closed.insert(n) } } label: { HStack(spacing: 5) { Image(systemName: closed.contains(n) ? "chevron.right" : "chevron.down").font(.system(size: 8, weight: .bold)); Text(x.name).lineLimit(1); Text("\(x.count)").foregroundStyle(.secondary); Spacer() }.font(.system(size: 11.5, weight: .medium)).contentShape(Rectangle()) }.buttonStyle(.plain).padding(.leading, 12)
                                .contextMenu { Button("Rename Section…") { window.ask("Section Name", "Name", x.name) { window.run("renameSection", ["at": x.at, "name": $0] as [String: Any]) } }; Button("Remove Section") { window.run("removeSection", x.at) }; Button("Remove All Sections") { window.run("removeSections") } }
                        }
                        if !hidden(i) { HStack(alignment: .top, spacing: 7) {
                            Text("\(i + 1)").font(.system(size: 12, weight: on ? .semibold : .regular)).foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(width: 20, alignment: .trailing)
                            Thumb(editor: editor, index: i, version: editor.slideVersions[i] ?? 0).padding(2.5).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2.5) }
                        }.padding(.leading, layout ? 26 : 0).help(editor.masters.indices.contains(i) ? editor.masters[i].name : "")
                        .id(i).contentShape(Rectangle()).onTapGesture { editor.send("__qoGoto", i); window.focus() }
                        .draggable("slide:\(i)").dropDestination(for: String.self) { items, _ in
                            guard let s = items.first, s.hasPrefix("slide:"), let from = Int(s.dropFirst(6)), from != i else { return false }
                            window.run("moveSlide", [from, i]); return true
                        }
                        .contextMenu {
                            Button("New Slide") { editor.send("__qoGoto", i); window.run("addSlide") }; Button("Duplicate Slide") { editor.send("__qoGoto", i); window.run("duplicateSlide") }
                            Button("Delete Slide") { editor.send("__qoGoto", i); window.run("deleteSlide") }.disabled(editor.pageCount < 2)
                            if editor.masters.isEmpty { Divider(); Button("Add Section…") { window.ask("Section Name", "Name", "Untitled Section") { window.run("addSection", ["at": i, "name": $0] as [String: Any]) } } }
                        } }
                    }
                }.padding(.vertical, 12).padding(.trailing, 14).animation(Motion.on ? .easeOut(duration: 0.2) : nil, value: editor.pageCount).animation(Motion.on ? .easeOut(duration: 0.12) : nil, value: editor.pageIndex)
            }.onChange(of: editor.pageIndex) { _, i in reader.scrollTo(i) }
        }
    }
}

/// Sheet tabs in a row of their own, as in Excel.
private struct SheetRow: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    private func step(_ d: Int) { var i = editor.sheet + d; while editor.sheets.indices.contains(i), editor.sheets[i].hidden { i += d }; if editor.sheets.indices.contains(i) { window.run("sheet", i) } }
    var body: some View {
        HStack(spacing: 0) {
            Button("Previous Sheet", systemImage: "arrowtriangle.left.fill") { step(-1) }.disabled(editor.sheet == 0); Button("Next Sheet", systemImage: "arrowtriangle.right.fill") { step(1) }.disabled(editor.sheet + 1 >= editor.sheets.count)
            Divider().padding(.leading, 6)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(editor.sheets.enumerated()), id: \.offset) { i, s in
                        if !s.hidden {
                            let on = i == editor.sheet
                            Button { window.run("sheet", i) } label: { HStack(spacing: 4) { if s.locked { Image(systemName: "lock.fill").font(.system(size: 9)).accessibilityLabel("Protected") }; Text(s.name) }.font(.system(size: 12, weight: on ? .semibold : .regular)).foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary)).padding(.horizontal, 20).frame(height: 27)
                                .background(on ? Chrome.color(Chrome.status) : .clear).overlay(alignment: .bottom) { if on { Rectangle().fill(.tint).frame(height: 2) } }
                                .contentShape(Rectangle()) }.contextMenu { SheetMenu(editor: editor, window: window, index: i) }.accessibilityAddTraits(on ? .isSelected : [])
                            Divider()
                        }
                    }
                    Button("Add Sheet", systemImage: "plus") { window.run("addSheet", window.freeSheetName("Sheet")) }.font(.system(size: 13, weight: .medium)).frame(width: 34)
                }
            }
        }
        .buttonStyle(.plain).labelStyle(.iconOnly).font(.system(size: 8)).padding(.leading, 12).frame(height: 27).background(Chrome.color(Chrome.ribbon)).overlay(alignment: .top) { Divider() }
    }
}

private struct OfficeStatus: View {
    @ObservedObject var editor: Editor
    let canvas: CanvasView
    unowned let window: EditorWindow
    @ObservedObject private var writing = Writing.shared
    var body: some View {
        HStack(spacing: 2) {
            switch editor.kind {
            case .document:
                item("Page \(min(editor.viewPage + 1, max(1, editor.pageCount))) of \(editor.pageCount)") { editor.sidebarOpen.toggle() }
                item("\(editor.words.formatted()) words") { window.wordCount(nil) }.help("Word Count")
                Button { writing.underlines.toggle() } label: { Image(systemName: writing.underlines ? "text.book.closed.fill" : "text.book.closed") }.help("Spelling")
                if let l = editor.format.language { item(l) {} }
            case .spreadsheet: item(editor.mode) {}
            case .presentation:
                item(editor.context.view == "handoutMaster" ? "Handout Master" : editor.context.view == "notesMaster" ? "Notes Master" : editor.masters.isEmpty ? "Slide \(editor.pageIndex + 1) of \(editor.pageCount)" : "Slide Master") { editor.sidebarOpen.toggle() }
                if let l = editor.format.language { item(l) {} }
            }
            Spacer(minLength: 10)
            Text(editor.summary).lineLimit(1).textSelection(.enabled).padding(.trailing, 8)
            if editor.kind == .presentation {
                Toggle(isOn: $editor.notesOpen) { Label("Notes", systemImage: "note.text") }
                Toggle(isOn: Binding(get: { editor.panel == .comments }, set: { _ in window.show(.comments) })) { Label("Comments", systemImage: "text.bubble") }
                Divider().frame(height: 14).padding(.horizontal, 4)
                view("Normal", "rectangle.leadinghalf.inset.filled", !editor.sorting) { editor.sorting = false }; view("Slide Sorter", "square.grid.2x2.fill", editor.sorting) { editor.sorting = true }
                view("Reading View", "book", false) { window.readingView(nil) }
                view("Slide Show", "play.display", false) { window.startShowHere(nil) }
            } else if editor.kind == .spreadsheet {
                view("Normal", "tablecells", editor.context.breaks != true && editor.context.paged != true) { window.run("sheetView", 0) }; view("Page Layout", "doc.text", editor.context.paged == true) { window.run("sheetView", 2) }; view("Page Break Preview", "rectangle.split.2x2", editor.context.breaks == true) { window.run("sheetView", 1) }
                Divider().frame(height: 14).padding(.horizontal, 4)
            } else if editor.kind == .document {
                Toggle(isOn: $editor.focused) { Label("Focus", systemImage: "viewfinder") }.help("Focus: show only the document")
                Divider().frame(height: 14).padding(.horizontal, 4)
                view("Print Layout", "doc.plaintext", editor.layoutMode == "print") { window.layout("print") }; view("Web Layout", "globe", editor.layoutMode == "web") { window.layout("web") }; view("Outline", "list.bullet.indent", editor.layoutMode == "outline") { window.layout("outline") }; view("Draft", "text.alignleft", editor.layoutMode == "draft") { window.layout("draft") }
                Divider().frame(height: 14).padding(.horizontal, 4)
            }
            Button("Zoom Out", systemImage: "minus") { canvas.stepZoom(false) }.labelStyle(.iconOnly).help("Zoom Out (⌘−)")
            ZoomSlider(zoom: editor.zoom) { canvas.setZoom($0) }.frame(width: 100)
            Button("Zoom In", systemImage: "plus") { canvas.stepZoom(true) }.labelStyle(.iconOnly).help("Zoom In (⌘+)")
            Menu("\(Int((editor.zoom * 100).rounded()))%") {
                ForEach([50, 75, 100, 125, 150, 200, 300], id: \.self) { z in Button("\(z)%") { canvas.setZoom(Double(z) / 100) } }; Divider(); Button("Fit") { window.zoomToFit(nil) }
            }.menuStyle(.button).menuIndicator(.hidden).monospacedDigit().frame(width: 52)
            if editor.kind == .presentation { Button("Fit Slide to Window", systemImage: "arrow.up.left.and.arrow.down.right.square") { window.zoomToFit(nil) }.labelStyle(.iconOnly).help("Fit Slide to Current Window") }
        }
        .buttonStyle(StatusButton()).toggleStyle(StatusToggle()).font(.system(size: 11.5)).padding(.horizontal, 12).frame(height: 27).background(Chrome.color(Chrome.status))
    }
    private func view(_ t: String, _ s: String, _ on: Bool, _ run: @escaping () -> Void) -> some View { Button(action: run) { Image(systemName: s) }.buttonStyle(StatusButton(on: on)).help(t).accessibilityLabel(t).accessibilityAddTraits(on ? .isSelected : []) }
    private func item(_ t: String, _ run: @escaping () -> Void) -> some View { Button(action: run) { Text(t).monospacedDigit() } }
}
private struct StatusButton: ButtonStyle {
    var on = false
    func makeBody(configuration c: Configuration) -> some View { Face(c: c, on: on) }
    private struct Face: View {
        let c: ButtonStyleConfiguration, on: Bool
        @State private var over = false
        var body: some View { c.label.padding(.horizontal, 7).frame(height: 27).background(Color.primary.opacity(on || c.isPressed ? 0.16 : over ? 0.08 : 0)).contentShape(Rectangle()).onHover { over = $0 } }
    }
}
private struct StatusToggle: ToggleStyle { func makeBody(configuration c: Configuration) -> some View { Button { c.isOn.toggle() } label: { c.label }.buttonStyle(StatusButton(on: c.isOn)) } }

/// The document's name in the middle of the title bar.
struct TitleLabel: View {
    @ObservedObject var model: TitleModel
    unowned let window: EditorWindow
    @State private var open = false
    var body: some View {
        // As in Office: the name opens its file's name and folder. A document never saved asks where to go first.
        Button { if window.file == nil { window.saveFile(nil) } else { open.toggle() } } label: {
            HStack(spacing: 5) {
                Image(systemName: model.symbol).foregroundStyle(Color(nsColor: model.color)).font(.system(size: 12)); Text(model.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(model.edited ? "— Edited" : model.saved ? "— Saved to my Mac" : "").font(.system(size: 13)).foregroundStyle(.secondary); Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
            }.frame(maxWidth: 380).fixedSize().padding(.horizontal, 6).frame(height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Document name, \(model.name)").popover(isPresented: $open, arrowEdge: .bottom) { if let f = window.file { FilePopover(url: f, window: window) { open = false } } }
    }
}
/// The file's name and folder. Closing the popover applies them, and Escape leaves them alone.
private struct FilePopover: View {
    let url: URL
    unowned let window: EditorWindow
    let close: () -> Void
    @State private var name: String
    @State private var folder: URL
    @State private var cancelled = false
    @FocusState private var focused: Bool
    init(url: URL, window: EditorWindow, close: @escaping () -> Void) { self.url = url; self.window = window; self.close = close; _name = State(initialValue: url.deletingPathExtension().lastPathComponent); _folder = State(initialValue: url.deletingLastPathComponent()) }
    private var places: [URL] {
        let m = FileManager.default, here = url.deletingLastPathComponent(); var seen = Set([here.path])
        let recent = NSDocumentController.shared.recentDocumentURLs.map { $0.deletingLastPathComponent() }.filter { $0.path != here.path }.prefix(5)
        return (Array(recent) + [FileManager.SearchPathDirectory.desktopDirectory, .documentDirectory, .downloadsDirectory].compactMap { m.urls(for: $0, in: .userDomainMask).first }).filter { seen.insert($0.path).inserted }
    }
    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow { Text("Name:"); TextField("Name", text: $name).labelsHidden().textFieldStyle(.roundedBorder).focused($focused).onSubmit(close) }
            GridRow {
                Text("Place:")
                Menu {
                    let here = url.deletingLastPathComponent()
                    place(here); if folder.path != here.path, !places.contains(where: { $0.path == folder.path }) { place(folder) }
                    Section("Recent Places") { ForEach(places, id: \.path) { place($0) } }
                    Divider(); Button("Other…") { choose() }
                } label: { HStack(spacing: 6) { Image(systemName: "folder.fill").foregroundStyle(.blue); Text(FileManager.default.displayName(atPath: folder.path)).lineLimit(1); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)) }.padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 24).background(.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle()) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("Place")
            }
        }.font(.system(size: 13)).padding(14).frame(width: 320)
            .onAppear { focused = true; DispatchQueue.main.async { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) } }
            .onExitCommand { cancelled = true; close() }
            .onDisappear { if !cancelled { window.moveFile(from: url, name: name, to: folder) } }
    }
    private func place(_ u: URL) -> some View { Toggle(isOn: Binding(get: { u.path == folder.path }, set: { _ in folder = u })) { Label(FileManager.default.displayName(atPath: u.path), systemImage: "folder") } }
    private func choose() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.prompt = "Move"; p.directoryURL = folder
        let old = url, n = name; cancelled = true; close()
        if let w = window.window { p.beginSheetModal(for: w) { r in if r == .OK, let u = p.url { window.moveFile(from: old, name: n, to: u) } } }
    }
}
final class TitleModel: ObservableObject {
    @Published var name = ""
    @Published var edited = false
    @Published var saved = false
    let symbol: String, color: NSColor
    init(_ k: DocumentKind) { symbol = k == .document ? "doc.text.fill" : k == .spreadsheet ? "tablecells.fill" : "rectangle.on.rectangle.angled.fill"; color = Style.accent(k) }
}
