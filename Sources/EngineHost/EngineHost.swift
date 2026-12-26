import CommonCrypto
import Foundation
import JavaScriptCore

public enum DocumentKind: String, CaseIterable, Sendable {
    case document, spreadsheet, presentation

    public init?(pathExtension: String) {
        switch pathExtension.lowercased() {
        case "docx", "docm", "dotx": self = .document
        case "xlsx", "xlsm", "xltx": self = .spreadsheet
        case "pptx", "pptm", "potx", "ppsx": self = .presentation
        default: return nil
        }
    }
    var bundle: String {
        switch self { case .document: "word"; case .spreadsheet: "cell"; case .presentation: "slide" }
    }
}

public struct EngineError: Error, CustomStringConvertible {
    public let description: String
    public init(description: String) { self.description = description }
}

/// Runs one ONLYOFFICE editor in a bare JavaScriptCore context, with no web page.
/// Use from a single thread.
public final class EngineHost {
    public let kind: DocumentKind
    public let context: JSContext
    /// Raw bytes for images and symbol fonts that display lists refer to by name.
    public private(set) var images: [String: Data] = [:]
    public private(set) var fontBlobs: [String: Data] = [:]
    public var log: (String) -> Void = { _ in }

    /// Folder holding host.js and edit.js. Set by the app; otherwise the package's own copy is used.
    nonisolated(unsafe) public static var scripts: URL?
    private static func script(_ name: String) -> URL {
        scripts?.appendingPathComponent(name) ?? Bundle.module.url(forResource: name, withExtension: nil)!
    }

    private let sdk: URL
    private var zips: [Int: ZipArchive] = [:]
    private var nextZip = 1
    private var firstError: String?, running = ""
    /// Timers asked for before the document is open. They start afterwards, so a document can be
    /// opened on a background thread and then handed to the main thread.
    private var heldTimers: [(Int, Double)]! = []

    private let fonts: FontCatalog
    /// JavaScriptCore frees memory from timers on the run loop of the thread that made `machine`,
    /// so make it on a thread that stays alive.
    public init(kind: DocumentKind, sdk: URL, machine: JSVirtualMachine = JSVirtualMachine(), folder: URL? = nil) throws {
        let embedded = folder.map(EmbeddedFonts.load)
        fonts = embedded.map { $0.fonts.isEmpty ? .shared : FontCatalog(.shared, $0, in: folder!) } ?? .shared
        self.kind = kind
        self.sdk = sdk
        guard let ctx = JSContext(virtualMachine: machine) else { throw EngineError(description: "Could not create a JavaScript context") }
        context = ctx
        ctx.exceptionHandler = { [weak self] _, e in
            let text = "\(e?.toString() ?? "unknown error")\n\(e?.objectForKeyedSubscript("stack")?.toString() ?? "")"
            if self?.firstError == nil { self?.firstError = text }
            self?.log("[exception] \(self?.running ?? ""): " + text)
        }
        installNatives()
        ctx.evaluateScript("var window = this, self = this;")
        try load("common/Native/native.js")
        try load("common/Native/jquery_native.js")
        try run(String(contentsOf: Self.script("host.js"), encoding: .utf8), "host.js")
        try run(String(contentsOf: Self.script("edit.js"), encoding: .utf8), "edit.js")
        try run(String(contentsOf: Self.script("commands.js"), encoding: .utf8), "commands.js")
        try run(String(contentsOf: Self.script("show.js"), encoding: .utf8), "show.js")
        try run(String(contentsOf: Self.script("office.js"), encoding: .utf8), "office.js")
        try run(String(contentsOf: Self.script("more.js"), encoding: .utf8), "more.js")
        try run(String(contentsOf: Self.script("motion.js"), encoding: .utf8), "motion.js")
        try run(String(contentsOf: Self.script("media.js"), encoding: .utf8), "media.js")
        try run(String(contentsOf: Self.script("vba.js"), encoding: .utf8), "vba.js")
        try run(String(contentsOf: Self.script("vbaobjects.js"), encoding: .utf8), "vbaobjects.js")
        try run(String(contentsOf: Self.script("art.js"), encoding: .utf8), "art.js")
        try run(String(contentsOf: Self.script("agent.js"), encoding: .utf8), "agent.js")
        try load("common/xregexp-all-min.js")
        try load("\(kind.bundle)/sdk-all-min.js")
        ctx.setObject(fonts.files, forKeyedSubscript: "__fonts_files" as NSString)
        ctx.setObject(fonts.infos, forKeyedSubscript: "__fonts_infos" as NSString)
        ctx.setObject(fonts.selection, forKeyedSubscript: "g_fonts_selection_bin" as NSString)
        ctx.evaluateScript("window.__all_fonts_js_version__ = 2;")
        try load("\(kind.bundle)/sdk-all.js")
        try load("common/libfont/engine/fonts.js")
        try load("common/Charts/ChartStyles.js")
        try load("common/Drawings/Format/path-boolean-min.js")
        try call("__qoBoot")
    }

    /// Opens an Office file and lays it out. Returns the number of pages or slides.
    public func open(_ data: Data) throws -> Int {
        let pages = Int(try call("__qoOpen", context.uint8Array(data)).toInt32())
        try call("__qoStartEditing")
        JSGarbageCollect(context.jsGlobalContextRef)   // opening leaves a lot behind
        for t in heldTimers { schedule(t.0, t.1) }
        heldTimers = nil
        return pages
    }

    private func schedule(_ id: Int, _ ms: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + ms / 1000) { [weak self] in
            guard let self else { return }
            _ = self.context.objectForKeyedSubscript("__qoFireTimer").call(withArguments: [id])
            self.onTimer()
        }
    }
    /// A macro's message box and input box. Set only while a macro runs.
    public var ask: ((String, Int, String) -> Int)?
    public var answer: ((String, String, String) -> String)?
    /// Called after the engine did work on its own, such as laying out later pages.
    public var onTimer: () -> Void = {}

    /// Says which words are spelled correctly, given each word's language code (LCID).
    public var checkWords: ([String], [Int]) -> [Bool] = { w, _ in w.map { _ in true } }

    public func page(_ index: Int) throws -> DisplayList { try list(call("__qoPage", index)) }

    /// Draws a block of cells of the active sheet, with cell (c1, r1) at the origin.
    public func tile(c1: Int, r1: Int, c2: Int, r2: Int, gridLines: Bool = true) throws -> DisplayList {
        try list(call("__qoTile", c1, r1, c2, r2, gridLines))
    }

    public func printCount() throws -> Int { Int(try call("__qoPrintCount").toInt32()) }
    public func printPage(_ index: Int) throws -> DisplayList { try list(call("__qoPrintPage", index)) }

    private func list(_ r: JSValue) throws -> DisplayList { try DisplayList(r) }

    /// Gives back what is not needed now: code that only ran while opening, objects no longer used, and freed memory that was kept for reuse.
    /// The document stays as it is; code is compiled again when it is next needed.
    public func trim() {
        JSGarbageCollect(context.jsGlobalContextRef)
        let vm = context.virtualMachine as NSObject?, shrink = NSSelectorFromString("shrinkFootprintWhenIdle"); if let vm, vm.responds(to: shrink) { vm.perform(shrink) }
        Self.relieve()
    }
    public static func relieve() { DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) } }

    /// Memory this process holds, in MB.
    public static var footprint: Double {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        let r = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return r == KERN_SUCCESS ? Double(i.phys_footprint) / 1e6 : 0
    }

    /// Serialises the document back to its Office format.
    public func save() throws -> Data {
        let r = try run("__qoApi.asc_nativeGetFileData()", "save")
        guard let d = r.bytes, !d.isEmpty else { throw EngineError(description: "The engine returned no data when saving") }
        return d
    }

    @discardableResult
    public func run(_ source: String, _ name: String) throws -> JSValue {
        firstError = nil
        let v = context.evaluateScript(source, withSourceURL: URL(string: "qo:///" + name))
        if let e = firstError { throw EngineError(description: "\(name): \(e)") }
        return v ?? JSValue(undefinedIn: context)
    }

    /// Lets `work` use the engine for so many seconds, then ends whatever script is running. True when it had to.
    public func limited(_ seconds: Double, _ work: () -> Void) -> Bool {
        typealias Stop = @convention(c) (JSContextRef?, UnsafeMutableRawPointer?) -> Bool; typealias Limit = @convention(c) (JSContextGroupRef?, Double, Stop?, UnsafeMutableRawPointer?) -> Void
        guard let s = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit"), let c = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupClearExecutionTimeLimit") else { work(); return false }
        let set = unsafeBitCast(s, to: Limit.self), clear = unsafeBitCast(c, to: (@convention(c) (JSContextGroupRef?) -> Void).self), group = JSContextGetGroup(context.jsGlobalContextRef); var over = false
        withUnsafeMutablePointer(to: &over) { p in set(group, seconds, { _, p in p?.assumingMemoryBound(to: Bool.self).pointee = true; return true }, p); work(); clear(group) }
        return over
    }
    @discardableResult
    public func call(_ function: String, _ args: Any...) throws -> JSValue { try callList(function, args) }
    @discardableResult
    public func callList(_ function: String, _ args: [Any]) throws -> JSValue {
        firstError = nil; running = function
        let v = context.objectForKeyedSubscript(function).call(withArguments: args)
        if let e = firstError { throw EngineError(description: "\(function): \(e)") }
        return v ?? JSValue(undefinedIn: context)
    }

    /// Lets JavaScriptCore read a plain ASCII script from the file itself, so its text takes no memory of ours. Nil where that is not possible.
    private func mapped(_ file: URL) -> JSValue? {
        let make = NSSelectorFromString("scriptOfType:memoryMappedFromASCIIFile:withSourceURL:andBytecodeCache:inVirtualMachine:error:"), run = NSSelectorFromString("evaluateJSScript:")
        guard let c = NSClassFromString("JSScript") as? NSObject.Type, let m = class_getClassMethod(c, make), context.responds(to: run), let r = class_getInstanceMethod(JSContext.self, run), let d = try? Data(contentsOf: file, options: .alwaysMapped), d.withUnsafeBytes({ b in !b.contains { $0 > 127 } }) else { return nil }
        typealias Make = @convention(c) (AnyClass, Selector, Int, NSURL, NSURL, NSURL?, JSVirtualMachine, UnsafeMutablePointer<NSError?>?) -> Unmanaged<NSObject>?; typealias Run = @convention(c) (JSContext, Selector, NSObject) -> Unmanaged<JSValue>?
        guard let script = unsafeBitCast(method_getImplementation(m), to: Make.self)(c, make, 0, file as NSURL, NSURL(string: "qo:///" + file.lastPathComponent)!, nil, context.virtualMachine, nil)?.takeUnretainedValue() else { return nil }
        firstError = nil; return unsafeBitCast(method_getImplementation(r), to: Run.self)(context, run, script)?.takeUnretainedValue()
    }
    private func load(_ path: String) throws {
        let file = sdk.appendingPathComponent(path); if autoreleasepool(invoking: { mapped(file) != nil }) { if let e = firstError { throw EngineError(description: "\(path): \(e)") }; return }
        try autoreleasepool { _ = try run(String(contentsOf: sdk.appendingPathComponent(path), encoding: .utf8), path) }
    }

    private func installNatives() {
        let ctx = context
        let native = JSValue(newObjectIn: ctx)!, qo = JSValue(newObjectIn: ctx)!
        func def(_ o: JSValue, _ name: String, _ block: Any) { o.setObject(block, forKeyedSubscript: name as NSString) }
        let undefined = { JSValue(undefinedIn: ctx)! }

        let kindName = kind.rawValue
        def(native, "GetEditorType", { kindName } as @convention(block) () -> String)
        def(native, "ConsoleLog", { [weak self] s in self?.log(s) } as @convention(block) (String) -> Void)
        def(native, "GetDevicePixelRatio", { 1 } as @convention(block) () -> Double)
        let allowed = Set(fonts.files)
        def(native, "GetFontBinary", { [weak ctx] path in
            guard let ctx else { return nil }
            let known = allowed.contains(path)
            let d = known ? try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) : nil
            return ctx.uint8Array(d ?? Data())
        } as @convention(block) (String) -> JSValue?)
        def(native, "CheckNextChange", { true } as @convention(block) () -> Bool)
        def(native, "Save_End", { _, _ in } as @convention(block) (JSValue, JSValue) -> Void)
        def(native, "GetImageUrl", { $0 } as @convention(block) (String) -> String)
        def(native, "GetImagesPath", { "" } as @convention(block) () -> String)

        def(qo, "schedule", { [weak self] id, ms in
            guard let self else { return }
            if self.heldTimers != nil { self.heldTimers.append((id, ms)) } else { self.schedule(id, ms) }
        } as @convention(block) (Int, Double) -> Void)
        def(qo, "spell", { [weak self] words, langs in self?.checkWords(words, langs) ?? words.map { _ in true } } as @convention(block) ([String], [Int]) -> [Bool])
        let fontDir = sdk.appendingPathComponent("common/libfont/engine")
        def(qo, "resource", { [weak ctx] url in
            // Only the font module's own files can be fetched.
            guard let ctx, let d = try? Data(contentsOf: fontDir.appendingPathComponent((url as NSString).lastPathComponent))
            else { return undefined() }
            return ctx.uint8Array(d)
        } as @convention(block) (String) -> JSValue)
        // SmartArt layouts, and nothing else beside the engine.
        let smart = sdk.appendingPathComponent("common/SmartArts")
        def(qo, "sdkFile", { [weak ctx] path in
            guard let ctx, path.hasPrefix("common/SmartArts/"), !path.contains(".."), let d = try? Data(contentsOf: smart.appendingPathComponent(String(path.dropFirst(17)))) else { return undefined() }
            return ctx.uint8Array(d)
        } as @convention(block) (String) -> JSValue)
        // The password hash of Office files: the salt and the password first, then the last hash with a counter, many times over.
        def(qo, "hash", { password, salt, spin, alg in PasswordHash.make(password, salt: Data(base64Encoded: salt) ?? Data(), spin: spin, alg)?.base64EncodedString() ?? "" } as @convention(block) (String, String, Int, String) -> String)
        def(qo, "ask", { [weak self] t, b, h in self?.ask?(t, b, h) ?? 1 } as @convention(block) (String, Int, String) -> Int)
        def(qo, "answer", { [weak self] t, h, d in self?.answer?(t, h, d) ?? d } as @convention(block) (String, String, String) -> String)
        let catalog = fonts; def(qo, "figure", { family, slot, digit, features in catalog.figure(family, slot, digit, features) ?? [] } as @convention(block) (String, Int, String, [String]) -> [Double])
        def(qo, "imageData", { [weak self] id, v in self?.images[id] = v.bytes } as @convention(block) (String, JSValue) -> Void)
        def(qo, "fontData", { [weak self] id, v in self?.fontBlobs[id] = v.bytes } as @convention(block) (String, JSValue) -> Void)

        def(qo, "zipOpen", { [weak self] v in
            guard let self, let d = v.bytes, let z = try? ZipArchive(data: d) else { return 0 }
            return self.register(z)
        } as @convention(block) (JSValue) -> Int)
        def(qo, "zipCreate", { [weak self] in self?.register(ZipArchive()) ?? 0 } as @convention(block) () -> Int)
        def(qo, "zipPaths", { [weak self] id in self?.zips[id]?.paths ?? [] } as @convention(block) (Int) -> [String])
        def(qo, "zipGet", { [weak self] id, path in
            guard let self, let d = self.zips[id]?.file(path) else { return undefined() }
            return self.context.uint8Array(d)
        } as @convention(block) (Int, String) -> JSValue)
        def(qo, "zipAdd", { [weak self] id, path, v in
            if let d = v.bytes { self?.zips[id]?.add(path, d) }
        } as @convention(block) (Int, String, JSValue) -> Void)
        def(qo, "zipRemove", { [weak self] id, path in self?.zips[id]?.remove(path) } as @convention(block) (Int, String) -> Void)
        def(qo, "zipClose", { [weak self] id in self?.zips[id] = nil } as @convention(block) (Int) -> Void)
        def(qo, "zipSave", { [weak self] id in
            guard let self, let z = self.zips[id] else { return undefined() }
            return self.context.uint8Array(z.serialized())
        } as @convention(block) (Int) -> JSValue)

        ctx.setObject(native, forKeyedSubscript: "native" as NSString)
        ctx.setObject(qo, forKeyedSubscript: "__qo" as NSString)
    }

    private func register(_ z: ZipArchive) -> Int {
        defer { nextZip += 1 }
        zips[nextZip] = z
        return nextZip
    }
}

extension DisplayList {
    /// What the engine recorded: the page size, the drawing and its text.
    public init(_ r: JSValue) throws {
        guard let bytes = r.objectForKeyedSubscript("data").bytes else { throw EngineError(description: "The engine produced no drawing") }
        self.init(width: r.objectForKeyedSubscript("w").toDouble(), height: r.objectForKeyedSubscript("h").toDouble(),
                  ops: bytes.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }, strings: r.objectForKeyedSubscript("strings").toArray() as? [String] ?? [])
    }
}
