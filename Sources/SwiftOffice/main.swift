import AppKit
import EngineHost
import SwiftUI

EngineHost.scripts = AppFiles.scripts
FontCatalog.bundled = AppFiles.fonts
FontCatalog.useOffice = UserDefaults.standard.object(forKey: "officeFonts") as? Bool ?? true
FontCatalog.cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("org.swiftoffice.SwiftOffice/fonts.plist")
let app = NSApplication.shared
// SwiftOffice --pdf in.docx out.pdf converts a file without opening a window.
if let i = CommandLine.arguments.firstIndex(of: "--pdf"), CommandLine.arguments.count > i + 2 {
    do {
        let d = OfficeDocument(), u = URL(fileURLWithPath: CommandLine.arguments[i + 1])
        try d.read(from: u, ofType: ""); d.makeWindowControllers()
        try d.writePDF(to: URL(fileURLWithPath: CommandLine.arguments[i + 2])); d.close(); exit(0)
    } catch { FileHandle.standardError.write(Data("\(error)\n".utf8)); exit(1) }
}
#if DEBUG
// SwiftOffice --assistant file "request" … runs requests in a file, one after another, and prints what happened. Nothing is saved.
if let i = CommandLine.arguments.firstIndex(of: "--assistant"), CommandLine.arguments.count > i + 2 {
    Prefs.register(); app.setActivationPolicy(.accessory)
    setvbuf(stdout, nil, _IONBF, 0);     let d = OfficeDocument(); try d.read(from: URL(fileURLWithPath: CommandLine.arguments[i + 1]), ofType: ""); d.makeWindowControllers()
    let w = d.windowControllers[0] as! EditorWindow, a = w.assistant
    for r in CommandLine.arguments[(i + 2)...] {
        if r == "select all" { w.editor.command("selectAll"); continue }; if r.hasPrefix("cell ") { let c = r.dropFirst(5).split(separator: ",").compactMap { Int($0) }; w.editor.send("__qoSelect", c[0], c[1], c[0], c[1], c[0], c[1]); continue }
        if r.hasPrefix("find ") { w.editor.send("__qoFind", String(r.dropFirst(5)), true, true); continue }
        if r == "replace" || r == "below", let l = a.notes.last { a.use(l, below: r == "below"); print("  \(a.notes.last!.change?.what ?? "nothing done")\n" + String((w.agent("read", ["from": 0, "to": 3]).result?["text"] as? String ?? "").prefix(700))); continue }
        let t = Date(), n = a.notes.count; a.send(r); while a.doing != nil { RunLoop.main.run(until: Date() + 0.05) }
        print("> \(r)  (\(Int(Date().timeIntervalSince(t)))s)"); for x in a.notes.dropFirst(n + 1) { print("  \(x.text)\(x.offer == nil ? "" : "  [offered]")\(x.change == nil ? "" : "  [change: \(x.change!.what)]")") }
        let now = w.agent("read", [:]).result?["text"] as? String ?? ""; if let c = a.notes.last?.change { print(now.prefix(1800)); let e = w.editor; print("  undoable \(c.canUndo(e))"); if ProcessInfo.processInfo.environment["KEEP"] == nil { c.undo(w); print("  after undo: \((w.agent("read", [:]).result?["text"] as? String ?? "").count) characters") } }
    }
    exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--stage-profile"), CommandLine.arguments.count > i + 1 {
    Prefs.register(); app.setActivationPolicy(.accessory); setvbuf(stdout, nil, _IONBF, 0)
    do { exit(try StageProfile.run(URL(fileURLWithPath: CommandLine.arguments[i + 1])) ? 0 : 1) } catch { print("FAILED profile:", error); exit(1) }
}
if let i = CommandLine.arguments.firstIndex(of: "--stage-live-profile"), CommandLine.arguments.count > i + 1 {
    Prefs.register(); app.setActivationPolicy(.accessory); setvbuf(stdout, nil, _IONBF, 0)
    do {
        let ok = try MainActor.assumeIsolated {
            try StageLiveProfile.run(URL(fileURLWithPath: CommandLine.arguments[i + 1]), capture: CommandLine.arguments.contains("--capture-frames"))
        }
        exit(ok ? 0 : 1)
    } catch { print("FAILED live profile:", error); exit(1) }
}
if let i = CommandLine.arguments.firstIndex(of: "--stage-regression"), CommandLine.arguments.count > i + 1 {
    Prefs.register(); app.setActivationPolicy(.accessory); setvbuf(stdout, nil, _IONBF, 0)
    do { exit(try StageRegression.run(URL(fileURLWithPath: CommandLine.arguments[i + 1])) ? 0 : 1) } catch { print("FAILED", error); exit(1) }
}
if let i = CommandLine.arguments.firstIndex(of: "--checks"), CommandLine.arguments.count > i + 2 {
    Prefs.register(); app.setActivationPolicy(.accessory); setvbuf(stdout, nil, _IONBF, 0)
    do { exit(try Checks.run(URL(fileURLWithPath: CommandLine.arguments[i + 1]), CommandLine.arguments[(i + 2)...].map { URL(fileURLWithPath: $0) }) == 0 ? 0 : 1) } catch { print("FAILED", error); exit(1) }
}
if let i = CommandLine.arguments.firstIndex(of: "--snapshots"), CommandLine.arguments.count > i + 2 {
    Prefs.register(); app.setActivationPolicy(.accessory)
    do { try Dialogs.all(Array(CommandLine.arguments[(i + 2)...]), URL(fileURLWithPath: CommandLine.arguments[i + 1])); exit(0) } catch { print(error); exit(1) }
}
#endif
let delegate = AppDelegate()
app.delegate = delegate
app.run()
