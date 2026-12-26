import AppKit
import CoreText
import EngineHost
import SwiftUI
import UniformTypeIdentifiers

/// The product name, kept in one place.
let appName = "SwiftOffice"

/// Opens files from the folder chosen in Settings.
final class OfficeController: NSDocumentController {
    override func beginOpenPanel(_ p: NSOpenPanel, forTypes t: [String]?, completionHandler h: @escaping (Int) -> Void) {
        if let f = Prefs.folder("openFolder") { p.directoryURL = f }
        super.beginOpenPanel(p, forTypes: t, completionHandler: h)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var start: NSWindow?, about: NSWindow?
    private lazy var settings = SettingsController()
    @objc func showSettings(_ s: Any?) { settings.showWindow(s); settings.window?.makeKeyAndOrderFront(s) }

    func applicationWillFinishLaunching(_ n: Notification) {
        _ = OfficeController()   // the first one made becomes the shared one
        let fonts = (try? FileManager.default.contentsOfDirectory(at: AppFiles.fonts, includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "ttf" } ?? []
        CTFontManagerRegisterFontURLs(fonts as CFArray, .process, true, nil)
        NSApp.mainMenu = EditorActions.mainMenu()
        Prefs.register(); Writing.shared.warmUp()
        DispatchQueue.global(qos: .userInitiated).async {
            _ = FontCatalog.shared
            // Lets the interface show Office's fonts too, for this app only.
            if FontCatalog.useOffice, let dir = FontCatalog.office {
                let urls = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { ["ttf", "ttc", "otf"].contains(($0 as NSString).pathExtension.lowercased()) }.map { URL(fileURLWithPath: dir + "/" + $0) }
                CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
            }
        }   // ready before the first document opens
    }
    /// In the background for a while: every open document gives back what it does not need.
    func applicationDidResignActive(_ n: Notification) { NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(rest), object: nil); perform(#selector(rest), with: nil, afterDelay: 20) }
    @objc private func rest() { guard !NSApp.isActive else { return }; for case let d as OfficeDocument in NSDocumentController.shared.documents { d.editor?.host.trim() } }
    func applicationDidFinishLaunching(_ n: Notification) {
        Agents.shared.update()
        // Not a default launch when a file was double-clicked; its own window opens instead.
        if n.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? true, NSDocumentController.shared.documents.isEmpty {
            switch Prefs.store.string(forKey: "launch") { case "none": break; case let k?: if let k = DocumentKind(rawValue: k) { create(k) } else { showStart(nil) }; default: showStart(nil) }
        }
    }
    func applicationWillTerminate(_ n: Notification) { Agents.shared.stop() }
    func applicationShouldOpenUntitledFile(_ a: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { if !v { showStart(nil) }; return true }
    func applicationSupportsSecureRestorableState(_ a: NSApplication) -> Bool { true }

    @objc func showStart(_ s: Any?) {
        if start == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 400), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = appName; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false; w.isMovableByWindowBackground = true
            start = w
        }
        start!.contentView = NSHostingView(rootView: StartView(new: { [weak self] in self?.create($0) }, close: { [weak self] in self?.start?.close() }))
        start!.center(); start!.makeKeyAndOrderFront(nil)
    }
    private var creating = false
    private func create(_ k: DocumentKind) {
        guard !creating else { return }
        creating = true
        OfficeDocument.new(k) { e in self.creating = false; if let e { NSAlert(error: e).runModal() } else { self.start?.close() } }
    }
    @objc func newDocumentFile(_ s: Any?) { create(.document) }
    @objc func newSpreadsheet(_ s: Any?) { create(.spreadsheet) }
    @objc func newPresentation(_ s: Any?) { create(.presentation) }

    @objc func showLicenses(_ s: Any?) { NSWorkspace.shared.open(Bundle.main.resourceURL!.appendingPathComponent("Licenses")) }
    @objc func showAbout(_ s: Any?) {
        if about == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "About " + appName; w.isReleasedWhenClosed = false; w.contentView = NSHostingView(rootView: AboutView()); about = w
            w.setContentSize(w.contentView!.fittingSize); w.center()
        }
        about!.makeKeyAndOrderFront(nil)
    }
}

private struct StartView: View {
    let new: (DocumentKind) -> Void, close: () -> Void
    @State private var busy: DocumentKind?
    private let recent = NSDocumentController.shared.recentDocumentURLs.prefix(7)
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text(appName).font(.system(size: 24, weight: .semibold)).padding(.bottom, 8)
                ForEach(DocumentKind.allCases, id: \.self) { k in
                    Button { busy = k; new(k) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: k.symbol).font(.system(size: 18)).foregroundStyle(.white).frame(width: 38, height: 38)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color(nsColor: Style.accent(k))))
                            Text("New \(k.title)").font(.system(size: 13, weight: .medium))
                            Spacer()
                            if busy == k { ProgressView().controlSize(.small) }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(busy != nil)
                }
                Spacer()
                Button("Open File…") { close(); NSDocumentController.shared.openDocument(nil) }
            }.padding(28).frame(width: 270)
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text("Recent").font(.headline).padding(.bottom, 6)
                if recent.isEmpty { Text("Files you open appear here.").foregroundStyle(.secondary) }
                ForEach(Array(recent), id: \.self) { u in
                    Button { close(); NSDocumentController.shared.openDocument(withContentsOf: u, display: true) { _, _, e in if let e { NSAlert(error: e).runModal() } } } label: {
                        HStack { Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 22, height: 22); Text(u.lastPathComponent).lineLimit(1); Spacer() }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
            }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(width: 620, height: 400)
    }
}

/// Names ONLYOFFICE as the original developer, as its licence requires.
private struct AboutView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
            Text(appName).font(.title2.bold())
            Text("Version " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")).foregroundStyle(.secondary)
            Text("Based on ONLYOFFICE. Its original developer is Ascensio System SIA. This is a modified version, and Ascensio System SIA does not make or support it.\n\nSwiftOffice is free software under the GNU Affero General Public License, version 3, and comes with no warranty. It is not connected with Microsoft.")
                .multilineTextAlignment(.center).font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Licenses") { NSWorkspace.shared.open(Bundle.main.resourceURL!.appendingPathComponent("Licenses")) }
                Link("ONLYOFFICE Source", destination: URL(string: "https://github.com/ONLYOFFICE")!)
            }
        }.padding(24).frame(width: 400)
    }
}

enum EditorActions {
    private static func item(_ t: String, _ a: Selector?, _ k: String = "", _ m: NSEvent.ModifierFlags = .command, _ o: Any? = nil, tag: Int = 0) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = m; i.representedObject = o; i.tag = tag; return i
    }
    private static func menu(_ t: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let m = NSMenu(title: t); items.forEach(m.addItem); let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""); i.submenu = m; return i
    }
    private static var line: NSMenuItem { .separator() }
    /// Shown only while a document of one of these kinds is in front.
    private static func only(_ kinds: [DocumentKind], _ i: NSMenuItem) -> NSMenuItem { ToolMenus.shared.items.append((i, kinds)); return i }
    /// A submenu filled from the same tools as the ribbon when it opens.
    private static func tools(_ t: String) -> NSMenuItem { let i = menu(t, []); i.submenu!.delegate = ToolMenus.shared; return i }
    private typealias W = EditorWindow

    static func mainMenu() -> NSMenu {
        let bar = NSMenu()
        let services = menu("Services", []); NSApp.servicesMenu = services.submenu
        bar.addItem(menu(appName, [item("About " + appName, #selector(AppDelegate.showAbout(_:))), line, item("Settings…", #selector(AppDelegate.showSettings(_:)), ","), line, services, line,
            item("Hide " + appName, #selector(NSApplication.hide(_:)), "h"), item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))), line, item("Quit " + appName, #selector(NSApplication.terminate(_:)), "q")]))
        let recent = menu("Open Recent", [item("Clear Menu", #selector(NSDocumentController.clearRecentDocuments(_:)))])
        bar.addItem(menu("File", [item("New Document", #selector(AppDelegate.newDocumentFile(_:)), "n"),
            item("New Spreadsheet", #selector(AppDelegate.newSpreadsheet(_:)), "n", [.command, .option]), item("New Presentation", #selector(AppDelegate.newPresentation(_:)), "n", [.command, .shift]),
            item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"), recent, item("Start Window", #selector(AppDelegate.showStart(_:))), line,
            item("Close", #selector(NSWindow.performClose(_:)), "w"), item("Save", #selector(NSDocument.save(_:)), "s"), item("Save As…", #selector(NSDocument.saveAs(_:)), "s", [.command, .shift]),
            item("Export as PDF…", #selector(W.exportPDF(_:))), item("Encrypt with Password…", #selector(W.encryptDialog(_:))), line, item("Print…", #selector(NSDocument.printDocument(_:)), "p")]))
        bar.addItem(menu("Edit", [item("Undo", #selector(W.undo(_:)), "z"), item("Redo", #selector(W.redo(_:)), "z", [.command, .shift]), line,
            item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"), item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Paste Special…", #selector(W.pasteSpecialDialog(_:)), "v", [.command, .control]), item("Paste and Match Formatting", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]), only([.spreadsheet], tools("Fill")), tools("Clear"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"), only([.presentation], item("Duplicate", #selector(W.plainCommand(_:)), "", [], "duplicateSlide")), only([.presentation], item("Delete Slide", #selector(W.plainCommand(_:)), "", [], "deleteSlide")), line,
            menu("Find", [item("Find…", #selector(W.showFind(_:)), "f"), item("Find Next", #selector(W.findNext(_:)), "g"), item("Find Previous", #selector(W.findPrevious(_:)), "g", [.command, .shift]), item("Replace…", #selector(W.showFind(_:)), "h", [.command, .shift]), item("Go To…", #selector(W.goToDialog(_:)))])]))
        bar.addItem(menu("View", [only([.presentation], item("Normal", #selector(W.normalView(_:)), "1")), only([.presentation], item("Slide Sorter", #selector(W.sorterView(_:)), "2")), only([.presentation], item("Reading View", #selector(W.readingView(_:)))), only([.presentation], item("Presenter View", #selector(W.presenterView(_:)), "\r", .option)), only([.presentation], item("Slide Master", #selector(W.masterCommand(_:)))), only([.document], item("Ruler", #selector(W.toggleRuler(_:)))), only([.document], item("Focus", #selector(W.focusView(_:)), "f", [.command, .control, .shift])),
            item("Ribbon", #selector(W.toggleRibbon(_:)), "r", [.command, .option]), item("Assistant", #selector(W.assistantPane(_:))), line, item("Zoom In", #selector(W.zoomIn(_:)), "+"), item("Zoom Out", #selector(W.zoomOut(_:)), "-"), item("Actual Size", #selector(W.actualSize(_:)), "0"), item("Zoom to Fit", #selector(W.zoomToFit(_:)), "9"), line, item("Show or Hide Sidebar", #selector(W.toggleSidebar(_:)), "s", [.command, .control]), item("Show or Hide Inspector", #selector(W.toggleInspector(_:)), "i", [.command, .option]), item("Customize Toolbar…", #selector(NSWindow.runToolbarCustomizationPalette(_:))), line,
            only([.presentation], item("Play Slide Show", #selector(W.startShow(_:)), "\r", [.command, .shift])), only([.presentation], item("Play from This Slide", #selector(W.startShowHere(_:)), "\r")), line,
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])]))
        let more = menu("Styles and Layout", []); more.submenu!.delegate = ToolMenus.shared
        let cells: [DocumentKind] = [.spreadsheet], text: [DocumentKind] = [.document, .presentation]
        bar.addItem(menu("Format", [only(text, item("Font…", #selector(W.fontDialog(_:)))), only(text, item("Paragraph…", #selector(W.paragraphDialog(_:)))), only([.document], item("Document…", #selector(W.documentDialog(_:)))), only(text, item("Bullets and Numbering…", #selector(W.listsDialog(_:)))), only([.document], item("Borders and Shading…", #selector(W.bordersDialog(_:)))), only([.document], item("Columns…", #selector(W.columnsDialog(_:)))), only([.document], item("Tabs…", #selector(W.tabsDialog(_:)))), only([.document], tools("Drop Cap")), only(text, tools("Change Case")), only([.presentation], tools("Alignment")),
            only([.document], item("Style…", #selector(W.stylesPane(_:)))), only([.document], item("New Style…", #selector(W.newStyleDialog(_:)))), only([.document], item("Manage Styles…", #selector(W.manageStylesDialog(_:)))), only([.presentation], item("Format Object or Background…", #selector(W.formatPane(_:)))),
            only(cells, item("Cells…", #selector(W.cellsDialog(_:)))), only(cells, tools("Row")), only(cells, tools("Column")), only(cells, tools("Sheet")), only(cells, tools("Conditional Formatting")), only(cells, tools("Cell Style")), line] + formatItems() + [line, item("Bigger", #selector(W.biggerText(_:)), ">", [.command, .shift]), item("Smaller", #selector(W.smallerText(_:)), "<", [.command, .shift]), line,
            item("Align Left", #selector(W.alignCommand(_:)), "l", tag: 1), item("Center", #selector(W.alignCommand(_:)), "e", tag: 2),
            item("Align Right", #selector(W.alignCommand(_:)), "r", tag: 0), item("Justify", #selector(W.alignCommand(_:)), "j", tag: 3), line, more]))
        // These follow the document in front, so they always hold exactly what its tabs hold.
        for (t, kinds) in ToolMenus.kinds { let i = menu(t, []); i.submenu!.delegate = ToolMenus.shared; ToolMenus.shared.items.append((i, kinds)); if t == "Insert" { bar.insertItem(i, at: bar.numberOfItems - 1) } else { bar.addItem(i) } }
        ToolMenus.shared.follow()
        let window = menu("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Zoom", #selector(NSWindow.performZoom(_:))), line, item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))])
        NSApp.windowsMenu = window.submenu; bar.addItem(window)
        let help = menu("Help", [item("SwiftOffice Licenses", #selector(AppDelegate.showLicenses(_:)))]); NSApp.helpMenu = help.submenu; bar.addItem(help)
        return bar
    }
    private static func formatItems() -> [NSMenuItem] {
        [item("Bold", #selector(W.formatCommand(_:)), "b", .command, "bold"), item("Italic", #selector(W.formatCommand(_:)), "i", .command, "italic"),
         item("Underline", #selector(W.formatCommand(_:)), "u", .command, "underline"), item("Strikethrough", #selector(W.formatCommand(_:)), "x", [.command, .shift], "strike")]
    }
    static func contextMenu(for e: Editor) -> NSMenu {
        let m = NSMenu()
        if e.kind != .spreadsheet, let w = try? e.host.call("__qoWord").toString()?.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)), let list = Writing.shared.suggestions(w) {
            if list.isEmpty { m.addItem(item("No Suggestions", nil)) }
            for g in list { m.addItem(item(g, #selector(W.replaceWord(_:)))) }
            m.addItem(line); m.addItem(item("Learn Spelling", #selector(W.learnWord(_:)), "", [], w)); m.addItem(item("Ignore Spelling", #selector(W.ignoreWord(_:)), "", [], w)); m.addItem(line)
        }
        [item("Cut", #selector(W.cut(_:))), item("Copy", #selector(W.copy(_:))), item("Paste", #selector(W.paste(_:))), item("Paste and Match Formatting", #selector(W.pasteAsPlainText(_:)))].forEach(m.addItem)
        m.addItem(line)
        func add(_ l: [(String, String)]) { for (t, c) in l { m.addItem(item(t, #selector(W.plainCommand(_:)), "", [], c)) } }
        if let o = e.context.object, o != "table" {
            m.addItem(item("Bring to Front", #selector(W.orderCommand(_:)), tag: 0)); m.addItem(item("Send to Back", #selector(W.orderCommand(_:)), tag: 2))
            if e.context.objects ?? 0 > 1 { add([("Group", "group")]) }; add([("Ungroup", "ungroup")]); m.addItem(line)
            m.addItem(item("Hyperlink…", #selector(W.insertLink(_:)))); m.addItem(item("New Comment", #selector(W.insertComment(_:)))); m.addItem(line)
            m.addItem(item(o == "picture" ? "Format Picture…" : o == "chart" ? "Format Chart Area…" : "Format Shape…", #selector(W.formatPane(_:)))); return m
        }
        if e.kind == .spreadsheet {
            add([("Insert Rows", "insertRows"), ("Insert Columns", "insertColumns"), ("Delete Rows", "deleteRows"), ("Delete Columns", "deleteColumns"), ("Clear Contents", "clear")]); m.addItem(line)
            m.addItem(item("Sort A to Z", #selector(W.sortCommand(_:)), tag: 1)); m.addItem(item("Sort Z to A", #selector(W.sortCommand(_:)))); add([("Filter", "filter")]); m.addItem(line)
            m.addItem(item("New Comment", #selector(W.insertComment(_:)))); m.addItem(line)
            m.addItem(item("Format Cells…", #selector(W.cellsDialog(_:)))); m.addItem(item("Hyperlink…", #selector(W.insertLink(_:)))); return m
        }
        if e.context.table == true {
            add([("Insert Row Above", "rowAbove"), ("Insert Row Below", "rowBelow"), ("Insert Column Left", "columnLeft"), ("Insert Column Right", "columnRight")]); m.addItem(line)
            add([("Delete Row", "removeRow"), ("Delete Column", "removeColumn"), ("Delete Table", "removeTable"), ("Merge Cells", "mergeCells")]); m.addItem(line)
        }
        m.addItem(item("Font…", #selector(W.fontDialog(_:)))); m.addItem(item("Paragraph…", #selector(W.paragraphDialog(_:)))); m.addItem(line)
        m.addItem(item("Hyperlink…", #selector(W.insertLink(_:)))); m.addItem(item("New Comment", #selector(W.insertComment(_:))))
        if e.kind == .presentation { m.addItem(line); m.addItem(item("Format Background…", #selector(W.formatPane(_:)))) }
        return m
    }
}

/// Fills the Insert and Tools menus from the front document's tools.
final class ToolMenus: NSObject, NSMenuDelegate {
    static let shared = ToolMenus()
    static let kinds: [(String, [DocumentKind])] = [("Insert", DocumentKind.allCases), ("Arrange", [.presentation]), ("Tools", DocumentKind.allCases), ("Table", [.document]), ("Data", [.spreadsheet]), ("Slide Show", [.presentation])]
    var items: [(NSMenuItem, [DocumentKind])] = []
    private var actions: [() -> Void] = [], watch: NSObjectProtocol?
    private var front: EditorWindow? { (NSApp.mainWindow?.windowController ?? NSApp.orderedWindows.first { $0.windowController is EditorWindow }?.windowController) as? EditorWindow }
    /// Shows the menus that belong to the kind of document in front, as Word, Excel and PowerPoint each have their own.
    func follow() {
        let set = { [weak self] in guard let self else { return }; let k = self.front?.editor.kind; for (i, kinds) in self.items { i.isHidden = k.map { !kinds.contains($0) } ?? (kinds.count < 3) } }
        watch = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { _ in set(); DispatchQueue.main.async(execute: set) }; set()   // once more after the window has its document
    }
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        guard let w = front else { m.addItem(withTitle: "Open a document first", action: nil, keyEquivalent: ""); return }
        if actions.count > 4000 { actions.removeAll() }
        let tabs = Tools.tabs(w.editor)
        func tools(_ t: String) -> [Tool] { tabs.first { $0.title == t }.map { Tools.flat($0.tools) } ?? [] }
        func sub(_ t: String) { let l = tools(t); if !l.isEmpty { let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""), s = NSMenu(title: t); add(l, to: s, w); i.submenu = s; m.addItem(i) } }
        switch m.title {
        case "Tools": add([.item(Item(title: "Macros…", symbol: "curlybraces", run: { Dialogs.macros($0) }))], to: m, w); add(tools("Review"), to: m, w); if m.numberOfItems > 0 { m.addItem(.separator()) }; sub("References"); sub("Formulas")
        case "Table": let l = tools("Table"); add(l.isEmpty ? [.tableSize] : l, to: m, w)
        case "Arrange": let l = tools("Shape") + tools("Picture") + tools("Chart"); if l.isEmpty { m.addItem(withTitle: "Select an object first", action: nil, keyEquivalent: "") } else { add(l, to: m, w) }
        case "Slide Show": add(tools("Slide Show"), to: m, w); m.addItem(.separator()); sub("Transitions")
        case "Styles and Layout": for t in ["Home", "Design", "Layout", "Page Layout", "Table"] { sub(t) }
        case "Borders", "Columns", "Drop Cap", "Change Case", "Alignment", "Conditional Formatting", "Cell Style", "Row", "Column", "Sheet", "Clear", "Fill": add(Tools.submenu(m.title, w.editor), to: m, w)
        default: add(tools(m.title), to: m, w)
        }
        if m.items.last?.isSeparatorItem == true { m.removeItem(at: m.numberOfItems - 1) }
    }
    private func add(_ tools: [Tool], to m: NSMenu, _ w: EditorWindow) {
        for t in tools {
            switch t {
            case .gap: if let l = m.items.last, !l.isSeparatorItem { m.addItem(.separator()) }
            case .item(let x):
                let i = NSMenuItem(title: x.title, action: #selector(run(_:)), keyEquivalent: ""); i.target = self; i.tag = actions.count; i.image = NSImage(systemSymbolName: String(x.symbol.prefix { $0 != "#" }), accessibilityDescription: nil)
                actions.append { [weak w] in if let w { x.run(w) } }; if x.on?(w.editor) == true { i.state = .on }; i.isEnabled = x.enabled?(w.editor) ?? true; m.autoenablesItems = false; m.addItem(i)
            case .menu(let title, let symbol, let list):
                let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""), s = NSMenu(title: title); i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil); add(Tools.fill(title, list, w.editor), to: s, w); i.submenu = s; m.addItem(i)
            case .tableSize: add([.menu("Table", "tablecells", (2...6).map { c in .menu("\(c) Columns", "tablecells", (1...8).map { r in .item(Item(title: "\(r) Rows", symbol: "tablecells", run: { $0.run("table", [c, r]) })) }) })], to: m, w)
            default: break   // fonts, sizes and colors have their own controls
            }
        }
        if m.items.last?.isSeparatorItem == true { m.removeItem(at: m.items.count - 1) }
    }
    @objc private func run(_ s: NSMenuItem) { actions[s.tag]() }
}
