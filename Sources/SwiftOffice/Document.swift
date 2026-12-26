import AppKit
import EngineHost
import JavaScriptCore
import PageRender
import SwiftUI
import UniformTypeIdentifiers

enum AppFiles {
    private static let resources = Bundle.main.resourceURL!
    static let sdk = resources.appendingPathComponent("sdkjs")
    static let scripts = resources.appendingPathComponent("Engine")
    static let fonts = resources.appendingPathComponent("Fonts")
    static let templates = resources.appendingPathComponent("Templates")
    static let converter = Converter(tool: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/swiftoffice-convert"))
    static func template(_ k: DocumentKind) -> URL { templates.appendingPathComponent("blank." + k.fileExtension) }
}

extension DocumentKind {
    var fileExtension: String { switch self { case .document: "docx"; case .spreadsheet: "xlsx"; case .presentation: "pptx" } }
    var title: String { switch self { case .document: "Document"; case .spreadsheet: "Spreadsheet"; case .presentation: "Presentation" } }
    var symbol: String { switch self { case .document: "doc.text"; case .spreadsheet: "tablecells"; case .presentation: "rectangle.on.rectangle.angled" } }
    var typeName: String { UTType(filenameExtension: fileExtension)?.identifier ?? "public.data" }
    var macroType: String { UTType(filenameExtension: String(fileExtension.dropLast()) + "m")?.identifier ?? typeName }
}

@objc(OfficeDocument)
final class OfficeDocument: NSDocument {
    /// Needed to open the file, and used again when it is saved.
    var password: String?
    private var loaded: (host: EngineHost, folder: URL)?
    private(set) var editor: Editor?
    private(set) var kind = DocumentKind.document

    /// The name other apps' assistants know it by, while it is open.
    let agentID: String
    private static var made = 0
    override init() { Self.made += 1; agentID = "doc-\(Self.made)"; super.init(); hasUndoManager = false }
    override class var autosavesInPlace: Bool { false }
    override var keepBackupFile: Bool { Prefs.store.bool(forKey: "backup") }
    override func prepareSavePanel(_ p: NSSavePanel) -> Bool { if fileURL == nil, let f = Prefs.folder("saveFolder") { p.directoryURL = f }; return true }
    override class func canConcurrentlyReadDocuments(ofType typeName: String) -> Bool { true }
    /// A file with Visual Basic macros has a format of its own: docm, xlsm or pptm.
    var hasMacros: Bool { (try? editor?.host.call("__qoHasVba").toBool()) ?? false }
    override func writableTypes(for operation: NSDocument.SaveOperationType) -> [String] { hasMacros ? [kind.macroType, kind.typeName] : [kind.typeName] }
    override func fileNameExtension(forType typeName: String, saveOperation: NSDocument.SaveOperationType) -> String? { typeName == kind.macroType ? String(kind.fileExtension.dropLast()) + "m" : kind.fileExtension }
    override func save(to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType, completionHandler done: @escaping (Error?) -> Void) {
        // Saving without the macros is a choice, not an accident.
        guard hasMacros, typeName != kind.macroType, operation != .autosaveElsewhereOperation, let w = windowForSheet else { super.save(to: url, ofType: typeName, for: operation, completionHandler: done); return }
        let a = NSAlert(); a.messageText = "The macros cannot be kept in this format."; a.informativeText = "To keep the Visual Basic macros, save as a macro-enabled file (.\(String(kind.fileExtension.dropLast()))m)."; a.addButton(withTitle: "Go Back"); a.addButton(withTitle: "Save Without Macros")
        a.beginSheetModal(for: w) { r in if r == .alertSecondButtonReturn { super.save(to: url, ofType: typeName, for: operation, completionHandler: done) } else { done(CocoaError(.userCancelled)) } }
    }

    override func read(from url: URL, ofType typeName: String) throws {
        guard let k = DocumentKind(pathExtension: url.pathExtension) ?? DocumentKind.allCases.first(where: { $0.typeName == typeName }) else {
            throw EngineError(description: "SwiftOffice cannot open this kind of file.")
        }
        kind = k
        let (plain, word) = try Passwords.open(url); defer { if plain != url { try? FileManager.default.removeItem(at: plain) } }
        password = word; loaded = try Self.load(plain, k)
    }

    /// Unpacks a file and lays it out. Runs on its own thread, because the engine needs a deep stack.
    static func load(_ url: URL, _ kind: DocumentKind) throws -> (EngineHost, URL) {
        // Made on the main thread, whose run loop keeps freeing memory for as long as the document is open.
        let machine = Thread.isMainThread ? JSVirtualMachine()! : DispatchQueue.main.sync { JSVirtualMachine()! }
        var result: Result<(EngineHost, URL), Error>!
        let done = DispatchSemaphore(value: 0)
        let t = Thread {
            result = Result {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftOffice-\(UUID().uuidString)")
                do {
                    let data = try AppFiles.converter.open(url, into: folder)
                    let host = try EngineHost(kind: kind, sdk: AppFiles.sdk, machine: machine, folder: folder)
                    host.log = { NSLog("SwiftOffice engine: %@", String($0.prefix(2000))) }
                    _ = try host.open(data)
                    return (host, folder)
                } catch { try? FileManager.default.removeItem(at: folder); throw error }
            }
            done.signal()
        }
        t.stackSize = 64 << 20; t.qualityOfService = .userInitiated; t.start(); done.wait()
        return try result.get()
    }

    /// Starts an untitled document from the blank template.
    static func new(_ kind: DocumentKind, done: @escaping (Error?) -> Void) { new(kind, from: nil) { done($1) } }
    /// Or from a copy of a file, such as merged letters.
    static func new(_ kind: DocumentKind, from file: URL?, done: @escaping (OfficeDocument?, Error?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { try load(file ?? AppFiles.template(kind), kind) }
            DispatchQueue.main.async {
                do {
                    let d = OfficeDocument(); d.kind = kind; d.loaded = try r.get(); d.fileType = kind.typeName
                    NSDocumentController.shared.addDocument(d); d.makeWindowControllers()
                    let f = Prefs.store.string(forKey: "defaultFont") ?? "", size = Prefs.store.double(forKey: "defaultSize")
                    if file == nil, kind == .document, !f.isEmpty || size != 11 { d.editor?.command("defaultFont", [f, size]); d.updateChangeCount(.changeCleared) }
                    if file != nil { d.updateChangeCount(.changeDone) }; d.showWindows(); done(d, nil)
                } catch { done(nil, error) }
            }
        }
    }

    override func makeWindowControllers() {
        guard let l = loaded else { return }
        loaded = nil
        if kind == .presentation { let names = SlideSounds.read(l.folder); if !names.isEmpty { _ = try? l.host.call("__qoLoadSounds", names) } }
        let e = Editor(host: l.host, folder: l.folder)
        e.onChange = { [weak self] in self?.updateChangeCount(.changeDone) }
        editor = e
        addWindowController(EditorWindow(editor: e))
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak e] in e?.host.trim() }
    }

    override func write(to url: URL, ofType typeName: String) throws {
        guard let e = editor else { throw EngineError(description: "The document is not open.") }
        (windowControllers.first as? EditorWindow)?.finishEditing()
        if kind == .presentation, let l = try? e.host.call("__qoSounds").toArray() as? [String] { SlideSounds.write(l, e.folder) }
        try AppFiles.converter.save(try e.host.save(), from: e.folder, to: url, keepFonts: Prefs.store.bool(forKey: "keepFonts"), password: password)
    }

    override func close() {
        super.close()
        if let e = editor { Graphics.gpu?.purge(e.resources); e.host.onTimer = {}; e.onUpdate = { _ in }; try? FileManager.default.removeItem(at: e.folder) }
        editor = nil
        if NSDocumentController.shared.documents.isEmpty { Graphics.gpu?.purge() }
    }

    // MARK: printing
    override func printOperation(withSettings settings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        guard let e = editor else { throw EngineError(description: "The document is not open.") }
        let view = try e.onPages { try PrintView(e) }, info = printInfo.copy() as! NSPrintInfo
        info.dictionary().addEntries(from: settings)
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        info.horizontalPagination = .clip; info.verticalPagination = .clip
        info.orientation = view.landscape ? .landscape : .portrait
        info.paperSize = view.paper
        let op = NSPrintOperation(view: view, printInfo: info); op.jobTitle = displayName
        return op
    }

    func writePDF(to url: URL) throws {
        guard let e = editor, let c = CGContext(url as CFURL, mediaBox: nil, [kCGPDFContextCreator: "SwiftOffice"] as CFDictionary) else {
            throw EngineError(description: "The PDF could not be created.")
        }
        try e.onPages { for i in 0..<(try e.host.printCount()) {
            let list = try e.host.printPage(i), k = 72 / 25.4
            e.resources.images = e.host.images; e.resources.fontBlobs = e.host.fontBlobs
            var box = CGRect(x: 0, y: 0, width: list.width * k, height: list.height * k)
            c.beginPDFPage([kCGPDFContextMediaBox: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary)
            c.translateBy(x: 0, y: box.height); c.scaleBy(x: k, y: -k)
            list.draw(on: CGPageCanvas(c, e.resources), e.resources); c.endPDFPage()
        } }
        c.closePDF()
    }
}

/// Lays the document's pages one above another, one per sheet of paper.
private final class PrintView: NSView {
    private let editor: Editor, count: Int
    let paper: NSSize
    var landscape: Bool { paper.width > paper.height }
    init(_ e: Editor) throws {
        editor = e; count = max(1, try e.host.printCount())
        let first = try e.host.printPage(0), k = 72 / 25.4
        paper = NSSize(width: first.width * k, height: first.height * k)
        super.init(frame: NSRect(x: 0, y: 0, width: paper.width, height: paper.height * CGFloat(count)))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func knowsPageRange(_ range: NSRangePointer) -> Bool { range.pointee = NSRange(location: 1, length: count); return true }
    override func rectForPage(_ page: Int) -> NSRect { NSRect(x: 0, y: CGFloat(page - 1) * paper.height, width: paper.width, height: paper.height) }
    override func draw(_ dirty: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        editor.onPages { for i in 0..<count where rectForPage(i + 1).intersects(dirty) {
            guard let list = try? editor.host.printPage(i) else { continue }
            let k = min(paper.width / list.width, paper.height / list.height)
            c.saveGState(); c.translateBy(x: 0, y: CGFloat(i) * paper.height); c.scaleBy(x: k, y: k)
            c.clip(to: CGRect(x: 0, y: 0, width: list.width, height: list.height))
            list.draw(on: CGPageCanvas(c, editor.resources), editor.resources); c.restoreGState()
        } }
    }
}
