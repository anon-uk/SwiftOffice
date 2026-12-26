import AppKit
import EngineHost
import JavaScriptCore
import PageRender

/// What the engine reports after each action. Produced by `__qoState` in edit.js.
struct Comment: Decodable, Identifiable, Equatable {
    struct Reply: Decodable, Equatable { var text, author: String }
    var id, text, author: String, time: Double, solved: Bool, `where`: String, replies: [Reply]
}

enum Panel: String { case format = "Format", comments = "Comments", styles = "Styles", motion = "Animation Pane", pivot = "PivotTable Fields", assistant = "Assistant", smartArt = "Text Pane" }

struct EngineState: Decodable {
    struct Format: Decodable, Equatable {
        var bold, italic, underline, strike, wrap, superscript, `subscript`: Bool?
        var size, lineSpacing, before, after, left, right: Double?, font: String?, align, valign, lang: Int?, style: String?, format: String?
        var language: String? { lang.flatMap { Locale.identifier(fromWindowsLocaleCode: $0) }.flatMap { Locale.current.localizedString(forIdentifier: $0) } }
    }
    /// What is selected, for choosing which tools to show.
    struct Context: Decodable, Equatable {
        var placing, table, header, track, marks, portrait, hidden, gridLines, headings, filter, frozen, style, painter, hyphens, formulas, printGrid, printHeadings, text, master, pivot, locked, breaks, effects, paged, changes, contents, smartArt, mediaLoop, mediaHide, mediaMute: Bool?
        var object, ink, view, media, mediaStart: String?, objects, transition: Int?
    }
    struct Caret: Decodable, Equatable { var page: Int, x, y, h: Double, m: [Double]? }
    struct Sheet: Decodable, Equatable { var name: String, hidden: Bool, locked: Bool }
    var undo, redo, changed, all: Bool
    var dirty: [Int], fmt: Format
    var rects, tracks, pages: [[Double]]?
    var caret: Caret?, page, pageCount: Int?
    var edits: String, context: Context?
    var sum, average, count: String?
    var sheets: [Sheet]?, sheet: Int?, active: [Int]?, ranges: [[Int]]?, edit: String?
}

/// Row and column positions of the active sheet, in sheet pixels at 100%.
struct GridLayout {
    var cols: [Double] = [0], rows: [Float] = [0], colWidth = 64.0, rowHeight = 20.0
    var frozenCols = 0, frozenRows = 0, gridLines = true
    static let maxCols = 16384, maxRows = 1_048_576

    func x(_ c: Int) -> Double { c < cols.count ? cols[c] : cols.last! + Double(c - cols.count + 1) * colWidth }
    func y(_ r: Int) -> Double { r < rows.count ? Double(rows[r]) : Double(rows.last!) + Double(r - rows.count + 1) * rowHeight }
    func col(at x: Double) -> Int { Self.find(x, cols.count, { cols[$0] }, colWidth, Self.maxCols) }
    func row(at y: Double) -> Int { Self.find(y, rows.count, { Double(rows[$0]) }, rowHeight, Self.maxRows) }

    private static func find(_ v: Double, _ n: Int, _ at: (Int) -> Double, _ step: Double, _ limit: Int) -> Int {
        if v >= at(n - 1) { return min(limit - 1, n - 1 + Int((v - at(n - 1)) / max(step, 1))) }
        var lo = 0, hi = n - 1
        while hi - lo > 1 { let m = (lo + hi) / 2; if at(m) <= v { lo = m } else { hi = m } }
        return lo
    }
}

/// One open document: the engine, its state, and the actions the interface can take.
final class Editor: ObservableObject {
    let host: EngineHost, folder: URL
    var kind: DocumentKind { host.kind }
    let resources = PageResources()

    @Published private(set) var format = EngineState.Format()
    @Published private(set) var context = EngineState.Context()
    @Published private(set) var comments: [Comment] = []
    @Published private(set) var motion = MotionState()
    struct Section: Decodable, Equatable { var name: String, at, count: Int }
    struct Master: Decodable, Equatable { var name: String, master: Bool }
    @Published private(set) var sections: [Section] = []
    @Published private(set) var masters: [Master] = []
    @Published private(set) var words = 0
    /// Ready, Enter or Edit, as Excel shows it, and the text being typed in a cell.
    @Published var mode = "Ready"
    @Published var draft: String?
    private var counting: DispatchWorkItem?, sectionMarks = 0
    @Published private(set) var outline: [Heading] = []
    /// The open inspector panel, if any.
    @Published var panel: Panel? { didSet { if panel == .comments { readComments() } } }
    @Published var notesOpen = Prefs.store.bool(forKey: "notes")
    /// The chosen toolbar tab.
    @Published var tab = "Home"
    /// Every slide at once, in place of the slide being edited.
    @Published var sorting = false
    /// Only the document, without the ribbon, as Word's Focus does.
    @Published var focused = false
    /// Clicking the open tab folds the ribbon away, as in Office; any tab brings it back.
    @Published var ribbonOpen = true
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var pageIndex = 0
    @Published private(set) var pageCount = 0
    @Published private(set) var sheets: [EngineState.Sheet] = []
    @Published private(set) var sheet = 0
    @Published private(set) var cellText = ""
    @Published private(set) var summary = ""
    @Published private(set) var active = (col: 0, row: 0)
    /// Counts changes to each slide, so its thumbnail is redrawn only when needed.
    @Published private(set) var slideVersions: [Int: Int] = [:]
    @Published var zoom = Prefs.zoom
    /// Saves to the file a moment after each change.
    @Published var autoSave = false
    var onIdle: () -> Void = {}
    /// The pen in use on the Draw tab.
    var pen = ""
    /// What another app's assistant just did here.
    @Published var notice: AgentChange?
    private var saving: DispatchWorkItem?
    @Published var message: String?
    @Published private(set) var styles: [String]
    /// Only looking: nothing can be changed until it is turned off.
    @Published var viewing = false
    var trustsMacros = false
    @Published var recording = false
    @Published private(set) var merge = MergeState()
    /// Print, web, draft or outline, in a document.
    @Published var layoutMode = "print"
    @Published private(set) var outlineRows: [OutlineRow] = []
    @Published var outlinePick: String?
    @Published var outlineDepth = 9
    /// Goes up with every change, for views that draw the document themselves.
    @Published private(set) var changeCount = 0
    func readRows() { set(\.outlineRows, Dialogs.read([OutlineRow].self, self, "__qoOutlineRows") ?? []) }
    /// Printing and PDF use real pages, whatever the layout on screen.
    func onPages<T>(_ run: () throws -> T) rethrows -> T { guard kind == .document, layoutMode == "web" || layoutMode == "draft" else { return try run() }; _ = try? host.call("__qoOnPages", true); defer { _ = try? host.call("__qoOnPages", false); refresh() }; return try run() }
    /// Slides as text, in place of their pictures.
    @Published var outlining = false { didSet { if outlining { readSlides() } } }
    @Published private(set) var slideTexts: [SlideText] = []
    private(set) var printed: [[Int]] = []

    private(set) var pages: [CGSize] = []
    private(set) var state: EngineState!
    private(set) var grid = GridLayout()

    /// Pages to redraw (nil means all), then the new state is in place.
    var onUpdate: (Set<Int>?) -> Void = { _ in }
    var onChange: () -> Void = {}
    /// Slides, or headings, beside the document.
    @Published var sidebarOpen = false { didSet { outlineOpen = sidebarOpen && kind == .document } }
    /// The page in the middle of the view, for the status bar.
    @Published var viewPage = 0
    var outlineOpen = false { didSet { if outlineOpen { readOutline() } } }
    struct Heading: Identifiable, Equatable { var level: Int, text: String, id: String }
    /// The part of a sheet on screen, in sheet pixels.
    var viewport: () -> CGRect? = { nil }
    var visiblePages: () -> ClosedRange<Int> = { 0...3 }
    private var lastEdits: String?, spellingWatch: NSObjectProtocol?
    deinit { if let w = spellingWatch { NotificationCenter.default.removeObserver(w) } }

    init(host: EngineHost, folder: URL) {
        self.host = host; self.folder = folder
        resources.mediaDirectory = folder
        styles = (try? host.call("__qoStyles").toArray() as? [String]) ?? []
        host.checkWords = { Writing.shared.check($0, $1) }
        _ = try? host.call("__qoAuthor", Prefs.author); _ = try? host.call("__qoSpelling", Writing.shared.underlines)
        if kind == .document, Prefs.store.bool(forKey: "marks") { _ = try? host.call("__qoCommand", "marks", true) }
        if kind == .document, Prefs.store.bool(forKey: "trackNew") { _ = try? host.call("__qoCommand", "track", true) }
        spellingWatch = NotificationCenter.default.addObserver(forName: Writing.changed, object: nil, queue: .main) { [weak self] _ in self?.send("__qoSpelling", Writing.shared.underlines) }
        host.onTimer = { [weak self] in self?.refresh() }
        sidebarOpen = kind == .presentation
        refresh()
    }

    /// Runs an engine function, then brings the interface up to date.
    @discardableResult
    func send(_ function: String, _ args: Any...) -> JSResult? {
        var out: JSResult?
        do {
            let list = args
            out = JSResult(value: try host.callList(function, list))
        } catch {
            NSLog("SwiftOffice: %@", String(describing: error))
            message = "That action did not complete."
        }
        refresh()
        return out
    }
    func command(_ name: String, _ value: Any = NSNull()) {
        if let v = viewport() { _ = try? host.call("__qoView", v.minX, v.minY, v.width, v.height) }
        send("__qoCommand", name, value)
        if viewing, (try? host.call("__qoRefused").toBool()) == true { message = "This file is open for viewing only. To change it, choose Editing at the top right of the window." }
        if ["newStyle", "removeStyle", "updateStyle", "undo", "redo", "undoTo", "redoTo"].contains(name), let l = try? host.call("__qoStyles").toArray() as? [String] { set(\.styles, l) }
    }

    func refresh() {
        let seen = visiblePages()
        guard let json = try? host.call("__qoState", seen.lowerBound, seen.upperBound).toString(),
              let s = try? JSONDecoder().decode(EngineState.self, from: Data(json.utf8)) else { return }
        state = s
        if let p = s.pages { pages = p.map { CGSize(width: $0[0], height: $0[1]) } }
        set(\.context, s.context ?? .init()); set(\.format, s.fmt); set(\.canUndo, s.undo); set(\.canRedo, s.redo)
        set(\.pageIndex, s.page ?? 0); set(\.pageCount, s.pageCount ?? 0)
        if kind == .spreadsheet {
            let moved = sheet != s.sheet ?? 0
            set(\.sheets, s.sheets ?? []); set(\.sheet, s.sheet ?? 0); set(\.cellText, s.edit ?? "")
            set(\.summary, s.count == nil ? "" : [s.average.map { "Average: " + $0 }, s.count.map { "Count: " + $0 }, s.sum.map { "Sum: " + $0 }].compactMap { $0 }.joined(separator: "    "))
            if let a = s.active, a[0] != active.col || a[1] != active.row { active = (a[0], a[1]) }
            if s.all || moved || grid.cols.count == 1 { readLayout() }
        }
        resources.images = host.images; resources.fontBlobs = host.fontBlobs
        if kind == .presentation, let j = try? host.call("__qoEffects").toString(), let m = try? JSONDecoder().decode(MotionState.self, from: Data(j.utf8)) { set(\.motion, m) }
        if kind == .presentation {
            set(\.sections, Dialogs.read([Section].self, self, "__qoSections") ?? []); set(\.masters, s.context?.master == true ? Dialogs.read([Master].self, self, "__qoMaster") ?? [] : [])
            let marks = Int((try? host.call("__qoSectionMarks").toInt32()) ?? 0); if marks != sectionMarks { sectionMarks = marks; onChange() }
        }
        if kind == .presentation, s.all || !s.dirty.isEmpty {
            var v = slideVersions
            for i in s.all ? Array(0..<pageCount) : s.dirty { v[i, default: 0] += 1 }
            slideVersions = v
        }
        if kind == .document, let m = Dialogs.read(MergeState.self, self, "__qoMerge") { set(\.merge, m) }
        if outlining, lastEdits != s.edits { readSlides() }
        if kind == .spreadsheet { printed = context.breaks == true && s.all ? Dialogs.read([[Int]].self, self, "__qoPages") ?? [] : context.breaks == true ? printed : [] }
        onUpdate(s.all ? nil : Set(s.dirty))
        if let last = lastEdits, last != s.edits { onChange(); if autoSave { saving?.cancel(); let w = DispatchWorkItem { [weak self] in if self?.autoSave == true { self?.onIdle() } }; saving = w; DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w) } }
        if lastEdits != s.edits {
            changeCount += 1; if layoutMode == "outline" { readRows() }
            countSoon()
            if panel == .comments { readComments() }
            if outlineOpen { readOutline() }
        }
        lastEdits = s.edits
    }
    /// Counts words a moment after typing stops.
    private func countSoon() {
        guard kind == .document else { return }
        counting?.cancel()
        let w = DispatchWorkItem { [weak self] in guard let self, let v = try? self.host.call("__qoCount") else { return }; self.set(\.words, Int(v.objectForKeyedSubscript("words").toInt32())) }
        counting = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
    }
    func readComments() {
        guard let j = try? host.call("__qoComments").toString(), let list = try? JSONDecoder().decode([Comment].self, from: Data(j.utf8)) else { return }
        set(\.comments, list)
    }
    private func readSlides() { set(\.slideTexts, Dialogs.read([SlideText].self, self, "__qoSlideOutline") ?? []) }
    private func readOutline() {
        set(\.outline, lists("__qoOutline").compactMap { v in
            guard let a = v as? [Any], a.count == 3, let l = a[0] as? Int, let t = a[1] as? String, let id = a[2] as? String else { return nil }
            return Heading(level: l, text: t, id: id)
        })
    }
    /// Reads a list from the engine without changing anything.
    func lists(_ function: String) -> [Any] { (try? host.call(function).toArray()) ?? [] }

    private func set<T: Equatable>(_ path: ReferenceWritableKeyPath<Editor, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    private func readLayout() {
        guard let v = try? host.call("__qoLayout") else { return }
        var g = GridLayout()
        g.cols = (v.objectForKeyedSubscript("cols").toArray() as? [NSNumber])?.map(\.doubleValue) ?? [0]
        if let d = v.objectForKeyedSubscript("rows").bytes { g.rows = d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }
        g.colWidth = v.objectForKeyedSubscript("colWidth").toDouble(); g.rowHeight = v.objectForKeyedSubscript("rowHeight").toDouble()
        g.frozenCols = Int(v.objectForKeyedSubscript("frozenCols").toInt32()); g.frozenRows = Int(v.objectForKeyedSubscript("frozenRows").toInt32())
        g.gridLines = v.objectForKeyedSubscript("gridLines").toBool()
        grid = g
    }

    func thumbnail(_ i: Int, width: CGFloat) -> CGImage? {
        guard pages.indices.contains(i), let list = try? host.printPage(i) else { return nil }
        resources.images = host.images; resources.fontBlobs = host.fontBlobs
        return CGPageCanvas.snapshot(list, resources, scale: width / pages[i].width)
    }

    /// Changes cells directly, or says why it cannot, in Excel's words.
    func cells(_ function: String, _ args: Any...) {
        var out: String?
        do { out = try host.callList(function, args).toString() } catch { NSLog("SwiftOffice: %@", String(describing: error)); message = "That action did not complete." }
        refresh(); if out == "viewing" { message = "This file is open for viewing only. To change it, choose Editing at the top right of the window." }; if out == "locked" { message = "The cell you’re trying to change is on a protected sheet. To make a change, unprotect the sheet with Review > Protect Sheet." }
    }

    // MARK: typing
    private var recent = ""
    func type(_ text: String) {
        send("__qoText", text); recent = String((recent + text).suffix(4))
        guard let c = text.last, !c.isLetter || recent.contains("-") else { return }
        correct("")
    }
    /// Corrects the word before the caret. `ending` is a key about to be pressed that ends the word.
    func correct(_ ending: String) {
        guard Writing.shared.corrects, let v = try? host.call("__qoBefore"), !v.isNull, let before = v.toString(), let f = Writing.shared.fix(before + ending) else { return }
        send("__qoCorrect", String(f.old.dropLast(ending.count)), String(f.new.dropLast(ending.count)))
    }

    // MARK: actions shared by menus and the ribbon
    func toggle(_ name: String) {
        let on: Bool? = switch name { case "bold": format.bold; case "italic": format.italic; case "underline": format.underline
            case "strike": format.strike; default: format.wrap }
        command(name, !(on ?? false))
    }

    static let internalType = NSPasteboard.PasteboardType("org.swiftoffice.clipboard")
    func copy() {
        guard let v = send("__qoCopy")?.value else { return }
        let text = v.objectForKeyedSubscript("text").toString() ?? "", html = v.objectForKeyedSubscript("html").toString() ?? ""
        let own = v.objectForKeyedSubscript("internal").toString() ?? ""
        guard !text.isEmpty || !html.isEmpty || !own.isEmpty else { return }
        let b = NSPasteboard.general; b.clearContents()
        b.setString(kind == .spreadsheet ? selectedText : text, forType: .string)
        if !html.isEmpty { b.setString(html, forType: .html) }
        if !own.isEmpty { b.setString(kind.rawValue + "\n" + own, forType: Self.internalType) }
    }
    var selectedText: String { (try? host.call("__qoSelectedText").toString()) ?? "" }

    func deleteSelection() {
        if kind == .spreadsheet { command("clear") } else { send("__qoKey", 46, 0) }
    }
    func paste(plain: Bool = false) {
        let b = NSPasteboard.general
        if !plain, let s = b.string(forType: Self.internalType), let cut = s.firstIndex(of: "\n"), s[..<cut] == kind.rawValue[...] {
            send("__qoPaste", String(s[s.index(after: cut)...]), ""); return
        }
        if let s = b.string(forType: .string), !s.isEmpty {
            if kind == .spreadsheet { cells("__qoPasteCells", s) } else { send("__qoPaste", "", s) }
        } else if let image = NSImage(pasteboard: b), let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) {
            insertImage(png, ext: "png")
        }
    }

    func insertImage(_ data: Data, ext: String) { if let m = media(data, ext: ext) { send("__qoAddImage", m.name, m.width, m.height) } }
    /// Puts a picture into the document's folder.
    func media(_ data: Data, ext: String) -> (name: String, width: Int, height: Int)? {
        guard let rep = NSBitmapImageRep(data: data) else { message = "That picture could not be read."; return nil }
        let media = folder.appendingPathComponent("media")
        let name = "image-\(UUID().uuidString.prefix(8)).\(ext)"
        do {
            try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
            try data.write(to: media.appendingPathComponent(name))
        } catch { message = "The picture could not be added."; return nil }
        return (name, rep.pixelsWide, rep.pixelsHigh)
    }
}

struct JSResult { let value: JSValue }
