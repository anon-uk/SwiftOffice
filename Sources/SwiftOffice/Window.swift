import AppKit
import Combine
import EngineHost
import PageRender
import SwiftUI
import UniformTypeIdentifiers

/// Colors that tell the three kinds of file apart in the start window.
enum Style {
    static func accent(_ k: DocumentKind) -> NSColor { switch k { case .document: .systemBlue; case .spreadsheet: .systemGreen; case .presentation: .systemOrange } }
    static func selection(_ k: DocumentKind) -> NSColor { Prefs.store.bool(forKey: "appColors") ? accent(k) : .controlAccentColor }
}

final class EditorWindow: NSWindowController, NSMenuItemValidation, NSToolbarItemValidation, NSWindowDelegate, NSToolbarDelegate {
    let editor: Editor, canvas: CanvasView
    private let titles: TitleModel
    private let find = FindModel(), split = NSSplitViewController()
    private var show: SlideShow?, sidebar: NSSplitViewItem?, inspector: NSSplitViewItem?, name: NSKeyValueObservation?, edits: NSKeyValueObservation?, watch: Set<AnyCancellable> = []

    init(editor: Editor) {
        self.editor = editor; titles = TitleModel(editor.kind)
        canvas = editor.kind == .spreadsheet ? GridCanvas(editor: editor) : PagesCanvas(editor: editor)
        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 800)
        let size = NSSize(width: min(1280, screen.width - 60), height: min(860, screen.height - 50))
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init(window: w)
        w.minSize = NSSize(width: 760, height: 460); w.tabbingMode = .automatic; w.tabbingIdentifier = editor.kind.rawValue
        w.isReleasedWhenClosed = false; w.delegate = self; w.toolbarStyle = Chrome.office ? .unifiedCompact : .unified

        if Chrome.office {
            let main = NSHostingController(rootView: OfficeView(editor: editor, find: find, canvas: canvas, window: self)); main.sizingOptions = []
            w.contentViewController = main; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true; w.backgroundColor = Chrome.back; w.titlebarSeparatorStyle = .none
        } else {
        if editor.kind != .spreadsheet {
            let v = editor.kind == .presentation ? NSHostingController(rootView: AnyView(SlideList(editor: editor, window: self))) : NSHostingController(rootView: AnyView(HeadingList(editor: editor, window: self)))
            v.sizingOptions = []
            let i = NSSplitViewItem(sidebarWithViewController: v); i.minimumThickness = 180; i.maximumThickness = 320; i.canCollapse = true; i.isCollapsed = editor.kind == .document
            split.addSplitViewItem(i); sidebar = i
        }
        let main = NSHostingController(rootView: EditorView(editor: editor, find: find, canvas: canvas, window: self)); main.sizingOptions = []
        let middle = NSSplitViewItem(viewController: main); middle.minimumThickness = 420; if #available(macOS 26, *), editor.kind != .spreadsheet { middle.automaticallyAdjustsSafeAreaInsets = true }; split.addSplitViewItem(middle)
        let side = NSHostingController(rootView: Inspector(editor: editor, window: self)); side.sizingOptions = []
        let i = NSSplitViewItem(inspectorWithViewController: side); i.minimumThickness = 270; i.maximumThickness = 340; i.isCollapsed = true; split.addSplitViewItem(i); inspector = i
        w.contentViewController = split
        }
        w.setContentSize(size)
        let bar = NSToolbar(identifier: (Chrome.office ? "Office." : "Glass.") + editor.kind.rawValue); bar.delegate = self; bar.displayMode = .iconOnly; bar.allowsUserCustomization = !Chrome.office; bar.autosavesConfiguration = !Chrome.office
        if Chrome.office { bar.centeredItemIdentifiers = [.name] }
        w.toolbar = bar
        name = w.observe(\.title, options: [.initial]) { [titles] w, _ in titles.name = Chrome.office ? (w.title as NSString).deletingPathExtension : w.title; titles.saved = (w.windowController?.document as? NSDocument)?.fileURL != nil }
        edits = w.observe(\.isDocumentEdited, options: [.initial]) { [titles] w, _ in titles.edited = w.isDocumentEdited; titles.saved = (w.windowController?.document as? NSDocument)?.fileURL != nil }

        editor.$context.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateTabs() }.store(in: &watch)
        editor.$panel.receive(on: RunLoop.main).sink { [weak self] p in guard let i = self?.inspector, i.isCollapsed != (p == nil) else { return }; i.animator().isCollapsed = p == nil }.store(in: &watch)
        editor.onIdle = { [weak self] in if let d = self?.document as? NSDocument, d.fileURL != nil, d.isDocumentEdited, self?.editor.draft == nil { d.save(nil) } }
        w.center(); shouldCascadeWindows = true
        w.initialFirstResponder = canvas.input
        DispatchQueue.main.async { [canvas] in w.makeFirstResponder(canvas.input) }
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: toolbar
    /// Leaves a tab that no longer applies, such as Table once the caret is outside the table.
    private func updateTabs() { let now = Tools.tabs(editor).map(\.title); if !now.contains(editor.tab) { editor.tab = now[0] } }

    func toolbarDefaultItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] {
        if Chrome.office { return [.home, .flexibleSpace, .name, .flexibleSpace, .shareButton] }
        return (sidebar == nil ? [] : [.toggleSidebar, .sidebarTrackingSeparator]) + [.quick, .flexibleSpace] + (editor.kind == .presentation ? [.play] : []) + [.comment, .find, .share, .inspectorTrackingSeparator, .flexibleSpace, .inspect]
    }
    func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(t) + (Chrome.office ? [.play, .inspect] : []) + [.print, .space] }
    func toolbar(_ t: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool) -> NSToolbarItem? {
        func button(_ title: String, _ symbol: String, _ action: Selector) -> NSToolbarItem {
            let i = NSToolbarItem(itemIdentifier: id); i.label = title; i.paletteLabel = title; i.toolTip = title; i.isBordered = !Chrome.office
            i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title); i.action = action; i.target = self; return i
        }
        switch id {
        case .quick:
            // Left of the title, where Office keeps its quick access buttons.
            let g = NSToolbarItemGroup(itemIdentifier: id); g.label = "Quick Access"; g.isNavigational = true
            let v = NSToolbarItem(itemIdentifier: .init("save")), u = NSToolbarItem(itemIdentifier: .init("undo")), r = NSToolbarItem(itemIdentifier: .init("redo")), o = NSToolbarItem(itemIdentifier: .init("printer"))
            for (i, n, s, a) in [(v, "Save", "square.and.arrow.down", #selector(saveFile(_:))), (o, "Print", "printer", #selector(printFile(_:))), (u, "Undo", "arrow.uturn.backward", #selector(undo(_:))), (r, "Redo", "arrow.uturn.forward", #selector(redo(_:)))] { i.label = n; i.toolTip = n; i.image = NSImage(systemSymbolName: s, accessibilityDescription: n); i.action = a; i.target = self; i.isBordered = !Chrome.office }
            g.subitems = [v, u, r, o]; return g
        case .find: return button("Find", "magnifyingglass", #selector(showFind(_:)))
        case .play: return button("Play Slide Show", "play.fill", #selector(startShowHere(_:)))
        case .home: let i = NSToolbarItem(itemIdentifier: id); i.view = NSHostingView(rootView: QuickBar(editor: editor, window: self)); i.label = "Quick Access"; i.isNavigational = true; if #available(macOS 26, *) { i.isBordered = false }; return i
        case .more: let i = button("Customize Toolbar", "ellipsis", #selector(NSWindow.runToolbarCustomizationPalette(_:))); i.target = window; i.isNavigational = true; return i
        case .name: let i = NSToolbarItem(itemIdentifier: id); i.view = NSHostingView(rootView: TitleLabel(model: titles, window: self)); i.label = "Title"; if #available(macOS 26, *) { i.isBordered = false }; return i
        case .comment:
            if !Chrome.office { return button("Comments", "text.bubble", #selector(toggleComments(_:))) }
            return button("Comments", "text.bubble", #selector(toggleComments(_:)))
        case .shareButton: let i = NSToolbarItem(itemIdentifier: id); i.view = NSHostingView(rootView: ActionBar(editor: editor, window: self)); i.label = "Actions"; if #available(macOS 26, *) { i.isBordered = false }; return i
        case .print: return button("Print", "printer", #selector(printFile(_:)))
        case .inspect: return button("Inspector", "sidebar.trailing", #selector(toggleInspector(_:)))
        case .share:
            let i = NSToolbarItem(itemIdentifier: id), b = NSButton(image: NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Share")!, target: self, action: #selector(shareFile(_:))); b.bezelStyle = .toolbar
            i.view = b; i.label = "Share"; i.paletteLabel = "Share"; i.toolTip = "Share"
            return i
        default: return nil
        }
    }
    private var picker: NSSharingServicePicker?
    func share(from v: NSView) { guard let u = fileToShare() else { return }; picker = NSSharingServicePicker(items: [u]); picker?.show(relativeTo: v.bounds, of: v, preferredEdge: .minY) }
    @objc func shareFile(_ s: Any?) { if let v = s as? NSView { share(from: v) } }
    /// AutoSave needs a file to save into, so a new document asks for one first.
    func setAutoSave(_ on: Bool) { editor.autoSave = on; guard on, let d = document as? NSDocument else { return }; if d.fileURL == nil { editor.autoSave = false; d.saveAs(nil) } else if d.isDocumentEdited { d.save(nil) } }
    func validateToolbarItem(_ i: NSToolbarItem) -> Bool { switch i.action { case #selector(undo(_:)): editor.canUndo; case #selector(redo(_:)): editor.canRedo; default: true } }

    @objc func toggleSidebar(_ s: Any?) { if Chrome.office { editor.sidebarOpen.toggle(); return }; sidebar?.animator().isCollapsed.toggle(); editor.outlineOpen = editor.kind == .document && sidebar?.isCollapsed == false }
    @objc func toggleInspector(_ s: Any?) { editor.panel = editor.panel == nil ? .format : nil }
    @objc func toggleComments(_ s: Any?) { show(.comments) }
    @objc func formatPane(_ s: Any?) { editor.panel = .format }
    @objc func fontDialog(_ s: Any?) { if editor.kind == .spreadsheet { Dialogs.cells(self, page: 2) } else { Dialogs.font(self) } }
    @objc func paragraphDialog(_ s: Any?) { Dialogs.paragraph(self) }
    @objc func bordersDialog(_ s: Any?) { Dialogs.borders(self) }
    @objc func documentDialog(_ s: Any?) { Dialogs.document(self) }
    @objc func columnsDialog(_ s: Any?) { Dialogs.columns(self) }
    @objc func listsDialog(_ s: Any?) { Dialogs.lists(self) }
    @objc func newStyleDialog(_ s: Any?) { Dialogs.newStyle(self) }
    @objc func pasteSpecialDialog(_ s: Any?) { finishEditing(); Dialogs.pasteSpecial(self) }
    @objc func goToDialog(_ s: Any?) { Dialogs.goTo(self) }
    @objc func masterCommand(_ s: Any?) { masterView(editor.context.master != true) }
    func masterView(_ on: Bool) { run("masterView", on); editor.tab = on ? "Slide Master" : "View"; editor.sidebarOpen = true }
    @objc func toggleRuler(_ s: Any?) { Prefs.store.set(!Prefs.store.bool(forKey: "ruler"), forKey: "ruler"); (canvas as? PagesCanvas)?.showRuler(); editor.refresh() }
    func crosshair() { window?.invalidateCursorRects(for: canvas.input) }
    /// A PivotTable on a sheet of its own, with its field list open.
    func newPivot() { finishEditing(); run("pivotTable", freeSheetName("Sheet")); editor.panel = .pivot }
    @objc func presenterView(_ s: Any?) { present(from: editor.pageIndex, presenter: true) }
    @objc func tabsDialog(_ s: Any?) { Dialogs.tabs(self) }
    @objc func stylesPane(_ s: Any?) { show(.styles) }
    private(set) lazy var assistant = Assistant(self)
    @objc func assistantPane(_ s: Any?) { show(.assistant) }
    @objc func normalView(_ s: Any?) { editor.sorting = false }
    @objc func encryptDialog(_ s: Any?) { Dialogs.encrypt(self) }
    @objc func macrosDialog(_ s: Any?) { Dialogs.macros(self) }
    @objc func manageStylesDialog(_ s: Any?) { Dialogs.manageStyles(self) }
    @objc func sorterView(_ s: Any?) { editor.sorting = true }
    @objc func focusView(_ s: Any?) { editor.focused.toggle() }
    @objc func toggleRibbon(_ s: Any?) { editor.ribbonOpen.toggle() }
    @objc func orderCommand(_ s: NSMenuItem) { run("shapeOrder", s.tag) }
    @objc func sortCommand(_ s: NSMenuItem) { run("sort", s.tag == 1) }
    @objc func cellsDialog(_ s: Any?) { Dialogs.cells(self) }
    func show(_ p: Panel) { editor.panel = editor.panel == p ? nil : p }
    @objc func saveFile(_ s: Any?) { (document as? NSDocument)?.save(s) }
    var file: URL? { (document as? NSDocument)?.fileURL }
    /// Renames the open file, moves it, or both. Never replaces another file, and unsaved changes stay open as they are.
    func moveFile(from old: URL, name: String, to folder: URL) {
        guard let d = document as? NSDocument, d.fileURL == old, let to = Self.target(old, name, folder) else { return }
        let same = to.path.lowercased() == old.path.lowercased()
        if !same, FileManager.default.fileExists(atPath: to.path) { warn("“\(to.lastPathComponent)” already exists in that folder.", "Choose a different name. Neither file was changed."); return }
        d.move(to: to) { [weak self] e in if let e { self?.warn("The file could not be moved.", e.localizedDescription) } }
    }
    /// Shown once any popover has finished closing, which would otherwise take the message with it.
    private func warn(_ title: String, _ text: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in guard let w = self?.window else { return }; let a = NSAlert(); a.messageText = title; a.informativeText = text; a.beginSheetModal(for: w) }
    }
    /// Where a file goes for a typed name, or nil when nothing changes. The kind of file never changes.
    static func target(_ old: URL, _ name: String, _ folder: URL) -> URL? {
        let ext = old.pathExtension; var n = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        if n.lowercased().hasSuffix("." + ext.lowercased()) { n = String(n.dropLast(ext.count + 1)) }
        while n.hasPrefix(".") { n.removeFirst() }
        if n.isEmpty { n = old.deletingPathExtension().lastPathComponent }
        let to = folder.appendingPathComponent(n).appendingPathExtension(ext); return to.path == old.path ? nil : to
    }
    func cancelCell() { (canvas as? GridCanvas)?.cancel(); focus() }
    @objc func printFile(_ s: Any?) { document?.printDocument(s) }
    /// What the Share button sends: the file itself, or a copy of the document as it is now when that is not saved yet.
    /// It has to exist before the menu opens. For a file that is only promised, macOS offers nothing to share it with.
    func fileToShare() -> URL? {
        guard let doc = document as? OfficeDocument else { return nil }; finishEditing()
        if let u = doc.fileURL, !doc.isDocumentEdited, FileManager.default.fileExists(atPath: u.path) { return u }
        let name = ((doc.displayName ?? editor.kind.title) as NSString).deletingPathExtension.replacingOccurrences(of: "/", with: "-")
        let type = doc.hasMacros ? editor.kind.macroType : editor.kind.typeName
        // In a folder of its own, so a copy still being sent is never written over. All of them go when the document is closed.
        let folder = editor.folder.appendingPathComponent("share").appendingPathComponent(UUID().uuidString), url = folder.appendingPathComponent((name.isEmpty ? editor.kind.title : name) + "." + (doc.fileNameExtension(forType: type, saveOperation: .saveToOperation) ?? editor.kind.fileExtension))
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try doc.write(to: url, ofType: type); return url }
        catch { editor.message = "This document could not be prepared for sharing."; return nil }
    }

    /// Asks for one line of text in a sheet.
    func ask(_ title: String, _ label: String, _ value: String, _ done: @escaping (String) -> Void) {
        guard let window else { return }
        let a = NSAlert(); a.messageText = title; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        let f = NSTextField(string: value); f.placeholderString = label; f.frame = NSRect(x: 0, y: 0, width: 260, height: 24); f.setAccessibilityLabel(label)
        a.accessoryView = f; a.window.initialFirstResponder = f
        a.beginSheetModal(for: window) { r in if r == .alertFirstButtonReturn, !f.stringValue.isEmpty { done(f.stringValue) } }
    }
    func protectSheet() {
        if editor.context.locked != true { Dialogs.protect(self, on: true) } else if (try? editor.host.call("__qoLocked").toBool()) == true { Dialogs.protect(self, on: false) } else { run("protectSheet", false) }
    }
    /// A small chart in one cell for each row of the selection.
    func sparkline(_ type: Int) {
        finishEditing(); guard let r = editor.state.ranges?.last, r.count >= 4, r[2] > r[0] || r[3] > r[1] else { editor.message = "Select the numbers for the sparklines first."; return }
        func cell(_ c: Int, _ r: Int) -> String { var c = c + 1, s = ""; while c > 0 { s = String(UnicodeScalar(UInt8(65 + (c - 1) % 26))) + s; c = (c - 1) / 26 }; return s + "\(r + 1)" }
        let down = r[2] == r[0], at = down ? cell(r[0], r[3] + 1) : cell(r[2] + 1, r[1]) + (r[3] > r[1] ? ":" + cell(r[2] + 1, r[3]) : "")
        ask("Where should the sparklines go?", "Cells", at) { [weak self] to in guard let self else { return }; let n = self.editor.state.edits; self.run("sparkline", ["type": type, "data": cell(r[0], r[1]) + ":" + cell(r[2], r[3]), "at": to.uppercased()] as [String: Any]); if self.editor.state.edits == n { self.warn("Those cells cannot hold these sparklines.", "Choose one cell for each row or column of numbers.") } }
    }
    @objc func insertLink(_ s: Any?) {
        ask("Add Link", "Web address", "https://") { [self] u in
            let url = u.contains("://") || u.hasPrefix("mailto:") ? u : u.contains("@") ? "mailto:" + u : "https://" + u
            run("link", ["url": url, "text": editor.selectedText.isEmpty ? url : NSNull()] as [String: Any])
        }
    }
    @objc func insertComment(_ s: Any?) { ask("Add Comment", "Comment", "") { [self] t in run("comment", ["text": t, "author": Prefs.author]); editor.panel = .comments } }
    @objc func wordCount(_ s: Any?) {
        guard let window, editor.kind == .document, let v = try? editor.host.call("__qoCount") else { return }
        func n(_ k: String) -> String { Int(v.objectForKeyedSubscript(k).toInt32()).formatted() }
        let a = NSAlert(); a.messageText = "\(n("words")) words"; a.informativeText = "Characters: \(n("all"))\nCharacters without spaces: \(n("characters"))\nParagraphs: \(n("paragraphs"))\nPages: \(editor.pageCount)"
        a.beginSheetModal(for: window)
    }
    func typeInCell(_ s: String) { (canvas as? GridCanvas)?.beginEdit(s) }
    func insertFunction(_ name: String) { (canvas as? GridCanvas)?.insertFunction(name) }
    func freeSheetName(_ base: String) -> String { var n = base == "Sheet" ? editor.sheets.count + 1 : 2; while editor.sheets.contains(where: { $0.name == base + "\(n)" }) { n += 1 }; return base + "\(n)" }
    /// Selects a cell or range written as B4 or B4:D9.
    func goToCell(_ s: String) {
        let p = s.uppercased().split(separator: ":").compactMap { t -> (c: Int, r: Int)? in
            let l = t.prefix { $0.isLetter }, d = t.dropFirst(l.count); guard !l.isEmpty, l.count < 4, let r = Int(d), r > 0, r <= GridLayout.maxRows else { return nil }
            let c = l.unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1; return c < GridLayout.maxCols ? (c, r - 1) : nil
        }
        if let a = p.first { (canvas as? GridCanvas)?.select(a, p.last!); (canvas as? GridCanvas)?.reveal(a.c, a.r) }
        focus()
    }
    @objc func zoomToFit(_ s: Any?) { if let p = canvas as? PagesCanvas { p.zoomToFit() } else { canvas.setZoom(1) } }
    @objc func showSpellingPanel(_ s: Any?) { Writing.shared.underlines.toggle() }
    @objc func replaceWord(_ s: NSMenuItem) { run("replaceWord", s.title) }
    @objc func learnWord(_ s: NSMenuItem) { if let w = s.representedObject as? String { Writing.shared.learn(w) } }
    @objc func ignoreWord(_ s: NSMenuItem) { if let w = s.representedObject as? String { Writing.shared.ignore(w) } }

    func finishEditing() { (canvas as? GridCanvas)?.commit() }
    func focus() { window?.makeFirstResponder(canvas.input) }
    /// Runs a ribbon or menu command, then gives the keyboard back to the document.
    func run(_ name: String, _ value: Any = NSNull()) { finishEditing(); (canvas as? PagesCanvas)?.follow(); editor.command(name, value); focus() }
    func toggle(_ name: String) { finishEditing(); editor.toggle(name); focus() }

    // MARK: menu actions
    @objc func undo(_ s: Any?) { Writing.shared.undone(); run("undo") }
    @objc func redo(_ s: Any?) { run("redo") }
    @objc func copy(_ s: Any?) { finishEditing(); editor.copy() }
    @objc func cut(_ s: Any?) { finishEditing(); editor.copy(); editor.deleteSelection() }
    @objc func paste(_ s: Any?) { finishEditing(); editor.paste() }
    @objc func pasteAsPlainText(_ s: Any?) { finishEditing(); editor.paste(plain: true) }
    @objc func delete(_ s: Any?) { editor.deleteSelection() }
    override func selectAll(_ s: Any?) {
        if let g = canvas as? GridCanvas { g.select((0, 0), (GridLayout.maxCols - 1, GridLayout.maxRows - 1), reveal: false) } else { editor.command("selectAll") }
    }
    @objc func formatCommand(_ s: NSMenuItem) { if let n = s.representedObject as? String { toggle(n) } }
    @objc func alignCommand(_ s: NSMenuItem) { run("align", s.tag) }
    @objc func plainCommand(_ s: NSMenuItem) { if let n = s.representedObject as? String { run(n) } }
    @objc func biggerText(_ s: Any?) { resizeText(1) }
    @objc func smallerText(_ s: Any?) { resizeText(-1) }
    private func resizeText(_ d: Int) {
        let steps: [Double] = [8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 36, 40, 48, 60, 72, 96], now = editor.format.size ?? 11
        if let n = d > 0 ? steps.first(where: { $0 > now }) : steps.last(where: { $0 < now }) { run("size", n) }
    }
    @objc func zoomIn(_ s: Any?) { canvas.stepZoom(true) }
    @objc func zoomOut(_ s: Any?) { canvas.stepZoom(false) }
    @objc func actualSize(_ s: Any?) { canvas.setZoom(1) }
    @objc func showFind(_ s: Any?) { find.open = true }
    @objc func findNext(_ s: Any?) { search(true) }
    @objc func findPrevious(_ s: Any?) { search(false) }
    @objc func startShow(_ s: Any?) { present(from: 0) }
    @objc func readingView(_ s: Any?) { present(from: editor.pageIndex, reading: true) }
    @objc func startShowHere(_ s: Any?) { present(from: editor.pageIndex) }

    func search(_ forward: Bool) {
        guard !find.text.isEmpty else { find.open = true; return }
        let n = editor.send("__qoFind", find.text, forward, find.matchCase)?.value.toInt32() ?? 0
        find.result = n == 0 ? "Not found" : editor.kind == .spreadsheet ? "" : "\(n) found"
        if let g = canvas as? GridCanvas { g.reveal(editor.active.col, editor.active.row) } else { (canvas as? PagesCanvas)?.revealSelection() }
    }
    var findIsOpen: Bool { find.open }
    func closeFind() { find.open = false; find.result = ""; editor.send("__qoEndFind"); focus() }

    @objc func insertPicture(_ s: Any?) {
        guard let window else { return }
        let p = NSOpenPanel(); p.allowedContentTypes = [.png, .jpeg, .gif, .tiff, .bmp]
        p.beginSheetModal(for: window) { [self] r in
            guard r == .OK, let u = p.url, let d = try? Data(contentsOf: u) else { return }
            editor.insertImage(d, ext: u.pathExtension.lowercased())
            if editor.kind == .document, Prefs.store.integer(forKey: "pictureWrap") > 0 { editor.command("wrapText", Prefs.store.integer(forKey: "pictureWrap")) }
            focus()
        }
    }
    @objc func exportPDF(_ s: Any?) {
        guard let window, let doc = document as? OfficeDocument else { return }
        finishEditing()
        let p = NSSavePanel(); p.allowedContentTypes = [.pdf]
        p.nameFieldStringValue = ((doc.displayName ?? "Document") as NSString).deletingPathExtension + ".pdf"
        p.beginSheetModal(for: window) { [self] r in
            guard r == .OK, let u = p.url else { return }
            do { try doc.writePDF(to: u) } catch { editor.message = String(describing: error) }
        }
    }

    func validateMenuItem(_ m: NSMenuItem) -> Bool {
        if Dialogs.current != nil { return false }
        let f = editor.format
        switch m.action {
        case #selector(undo(_:)): return editor.canUndo
        case #selector(redo(_:)): return editor.canRedo
        case #selector(startShow(_:)), #selector(startShowHere(_:)): return editor.kind == .presentation
        case #selector(formatCommand(_:)):
            let on = switch m.representedObject as? String { case "bold": f.bold; case "italic": f.italic; case "underline": f.underline; default: f.strike }
            m.state = on == true ? .on : .off; return true
        case #selector(wordCount(_:)): return editor.kind == .document
        case #selector(fontDialog(_:)): return editor.context.text != false
        case #selector(paragraphDialog(_:)): return editor.context.text != false
        case #selector(normalView(_:)): m.state = editor.sorting ? .off : .on; return true
        case #selector(sorterView(_:)): m.state = editor.sorting ? .on : .off; return true
        case #selector(focusView(_:)): m.state = editor.focused ? .on : .off; return true
        case #selector(toggleRibbon(_:)): m.state = editor.ribbonOpen ? .on : .off; return true
        case #selector(alignCommand(_:)): m.state = f.align == m.tag ? .on : .off; return true
        default: return true
        }
    }

    // MARK: slide show
    /// Plays the effects right on the slide, as PowerPoint's Preview does.
    func preview(transition: Bool = false) { (canvas as? PagesCanvas)?.preview(transition: transition) }
    func present(from i: Int, reading: Bool = false, presenter: Bool = false, take: Take? = nil, ended: @escaping () -> Void = {}) {
        if editor.context.view ?? "normal" != "normal" { masterView(false) }
        guard editor.pageCount > 0, let screen = window?.screen else { return }
        (canvas as? PagesCanvas)?.endPreview(); show?.end()
        show = SlideShow(editor: editor, start: i, screen: screen, reading: reading, presenter: presenter, title: titles.name, take: take) { [weak self] in self?.show = nil; self?.window?.makeKeyAndOrderFront(nil); ended() }
    }
}

extension NSToolbarItem.Identifier {
    static let quick = Self("quick"), find = Self("find"), play = Self("play"), comment = Self("comment"), print = Self("print"), share = Self("share"), shareButton = Self("shareButton"), home = Self("home"), more = Self("more"), name = Self("name"), inspect = Self("inspect")
}

/// Shows slides full screen, with PowerPoint's keys.
final class SlideShow {
    private final class ShowWindow: NSWindow { override var canBecomeKey: Bool { true } }
    private final class ShowView: NSView {
        weak var show: SlideShow?
        private var digits = ""
        override var acceptsFirstResponder: Bool { true }
        override func mouseDown(with e: NSEvent) { if show?.pressed(e) != true { show?.clicked() } }
        override func rightMouseDown(with e: NSEvent) { show?.move(-1) }
        override func keyDown(with e: NSEvent) {
            let c = e.charactersIgnoringModifiers?.lowercased() ?? ""
            if c.count == 1, c.first!.isNumber { digits += c; return }
            defer { digits = "" }
            if e.keyCode == 36 || e.keyCode == 76, let n = Int(digits) { show?.go(n - 1); return }
            switch e.keyCode { case 53: show?.end(); case 123, 126, 116, 51: show?.move(-1); case 124, 125, 121, 49, 36, 76: show?.move(1); case 115: show?.go(0); case 119: show?.go(.max)
            default: switch c { case "n": show?.move(1); case "p": show?.move(-1); case "b", ".": show?.blank(.black); case "w", ",": show?.blank(.white); case "-": show?.end(); default: break } }
        }
    }
    private let editor: Editor, window: ShowWindow, stage: Stage, cover = CALayer(), done: () -> Void
    private let over = NSTextField(labelWithString: "End of slide show, click to exit.")
    private var awake: NSObjectProtocol?, closing: NSObjectProtocol?, ended = false, board: NSWindow?
    private let model = PresenterModel(), take: Take?
    private func tell() { take?.shows(stage.index); guard board != nil else { return }; let i = stage.index; model.index = i; model.notes = (try? editor.host.call("__qoNotesOf", i).toString()) ?? ""; model.next = i + 1 < editor.pages.count ? editor.thumbnail(i + 1, width: 640) : nil; model.now = editor.thumbnail(i, width: 1200); model.over = !over.isHidden }

    /// `reading` plays the show in an ordinary window, which is PowerPoint's Reading View.
    init(editor: Editor, start: Int, screen: NSScreen, reading: Bool = false, presenter: Bool = false, title: String = "", take: Take? = nil, done: @escaping () -> Void) {
        self.editor = editor; self.done = done; self.take = take
        let area = reading ? NSRect(x: screen.visibleFrame.midX - 480, y: screen.visibleFrame.midY - 270, width: 960, height: 540) : screen.frame
        window = ShowWindow(contentRect: area, styleMask: reading ? [.titled, .closable, .miniaturizable, .resizable] : .borderless, backing: .buffered, defer: false)
        if reading { window.title = title + " — Reading View" } else { window.level = .screenSaver }
        window.backgroundColor = .black; window.isReleasedWhenClosed = false
        let v = ShowView(frame: NSRect(origin: .zero, size: area.size)); v.wantsLayer = true
        stage = Stage(editor: editor, frame: v.bounds); stage.autoresizingMask = [.width, .height]; v.show = self; v.addSubview(stage)
        over.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in self?.end() }
        over.textColor = .white; over.font = .systemFont(ofSize: 15); over.sizeToFit(); over.setFrameOrigin(NSPoint(x: (v.bounds.width - over.frame.width) / 2, y: v.bounds.height - 60)); over.isHidden = true; v.addSubview(over)
        window.contentView = v
        if presenter { // The audience's screen shows the slides. With one screen, the presenter's window holds them.
            let other = NSScreen.screens.first { $0 != screen }, one = other == nil
            if let o = other { window.setFrame(o.frame, display: true) } else { stage.removeFromSuperview() }
            let r = screen.visibleFrame.insetBy(dx: screen.visibleFrame.width * 0.08, dy: screen.visibleFrame.height * 0.08), w = NSWindow(contentRect: r, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = title + " — Presenter View"; w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = NSHostingView(rootView: PresenterView(model: model, count: editor.pages.count, stage: one ? stage : nil, move: { [weak self] in self?.move($0) }, end: { [weak self] in self?.end() }, blank: { [weak self] in self?.blank(.black) }))
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in self?.end() }
            board = w; if !one { window.orderFrontRegardless() }; w.makeKeyAndOrderFront(nil)
        } else { window.makeKeyAndOrderFront(nil); window.makeFirstResponder(v) }
        stage.onIdle = { [weak self] in self?.move(1) }
        stage.show(start, animated: false); tell()
        NSCursor.setHiddenUntilMouseMoves(true)
        awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated], reason: "Slide show")
    }
    /// A click on an object that starts effects of its own.
    fileprivate func pressed(_ e: NSEvent) -> Bool { cover.superlayer == nil && over.isHidden && stage.click(stage.convert(e.locationInWindow, from: nil)) }
    private func hidden(_ i: Int) -> Bool { (try? editor.host.call("__qoShowHidden", i).toBool()) ?? false }
    /// Some slides move on only by themselves.
    func clicked() { if !over.isHidden { end() } else if cover.superlayer != nil { cover.removeFromSuperlayer() } else if stage.transition.click || !stage.finished { move(1) } }
    func move(_ d: Int) {
        defer { if !ended { tell() } }
        if cover.superlayer != nil { cover.removeFromSuperlayer(); return }
        if !over.isHidden { if d > 0 { end() } else { finale(false) }; return }
        if d > 0, stage.next() { return }
        var n = stage.index + d; while editor.pages.indices.contains(n), hidden(n) { n += d }
        if n >= editor.pages.count { finale(true) } else if n >= 0 { stage.show(n, animated: d > 0, finished: d < 0) }
    }
    func go(_ i: Int) { cover.removeFromSuperlayer(); finale(false); stage.show(min(max(0, i), editor.pages.count - 1), animated: false) }
    func blank(_ c: NSColor) {
        if cover.superlayer != nil { cover.removeFromSuperlayer(); return }
        cover.frame = stage.bounds; cover.backgroundColor = c.cgColor; cover.zPosition = 10; stage.layer?.addSublayer(cover)
    }
    private func finale(_ on: Bool) { over.isHidden = !on; stage.isHidden = on }
    func end() {
        guard !ended else { return }; ended = true; if let c = closing { NotificationCenter.default.removeObserver(c) }
        if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
        stage.stop(); window.orderOut(nil); let b = board; board = nil; b?.close(); done()
    }
}
