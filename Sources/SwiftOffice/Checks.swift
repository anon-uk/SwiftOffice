#if DEBUG
import AppKit
import AVFoundation
import EngineHost
import PageRender
import SceneKit

/// `--checks folder word.docx sheet.xlsx show.pptx` tries what needs the app itself: passwords, sounds, video. Prints one line for each.
enum Checks {
    private static var bad = 0
    static func say(_ ok: Bool, _ t: String) { if !ok { bad += 1 }; print(ok ? "ok    " : "FAILED", t) }
    static func wait(_ s: Double, _ ok: () -> Bool) { let end = Date() + s; while !ok(), Date() < end { RunLoop.main.run(until: Date() + 0.02) } }
    static func open(_ u: URL) throws -> (OfficeDocument, EditorWindow) { let d = OfficeDocument(); try d.read(from: u, ofType: ""); d.makeWindowControllers(); return (d, d.windowControllers[0] as! EditorWindow) }
    static func picture(_ l: DisplayList, _ e: Editor, _ to: URL, _ scale: CGFloat = 4) { e.resources.images = e.host.images; e.resources.fontBlobs = e.host.fontBlobs; if let i = CGPageCanvas.snapshot(l, e.resources, scale: scale) { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: to) } }
    /// Presses the real Share button and looks for the menu it opens.
    static func share(_ w: EditorWindow, _ name: String, _ file: URL) {
        guard let win = w.window else { return }; win.setFrameOrigin(NSPoint(x: -4000, y: 200)); win.orderFrontRegardless(); RunLoop.main.run(until: Date() + 0.8)
        guard let bar = win.toolbar?.items.first(where: { $0.itemIdentifier == .shareButton })?.view else { say(false, "\(name): no bar"); return }
        func opens(_ how: String, _ act: () -> Void) -> Bool { let before = Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber)); act(); RunLoop.main.run(until: Date() + 0.8); let new = NSApp.windows.filter { !before.contains($0.windowNumber) && $0.isVisible }; print("share", how, new.map { "\(type(of: $0)) \($0.frame)" }); new.forEach { $0.close() }; RunLoop.main.run(until: Date() + 0.3); return !new.isEmpty }
        let direct = opens("directly") { w.share(from: bar) }
        func pump(_ t: Double) { let end = Date() + t; while Date() < end { if let e = NSApp.nextEvent(matching: .any, until: Date() + 0.02, inMode: .default, dequeue: true) { NSApp.sendEvent(e) } } }
        func click(_ x: CGFloat) { let p = bar.convert(NSPoint(x: x, y: bar.bounds.midY), to: nil); print("share hit", bar.bounds, win.contentView?.superview?.hitTest(p).map { "\(type(of: $0))" } ?? "nothing"); for (n, t) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() { NSApp.postEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + Double(n) * 0.05, windowNumber: win.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: n == 0 ? 1 : 0)!, atStart: false) }; pump(0.4) }
        w.closeFind(); click(bar.bounds.maxX - 14); RunLoop.main.run(until: Date() + 0.4); print("share control: Search opens", w.findIsOpen); w.closeFind()
        let clicked = opens("by click") { click(bar.bounds.maxX - 28 - 7 - 45) }
        // Both an unsaved document and a saved file must have somewhere to go.
        let u = w.fileToShare(), l = NSSharingService.sharingServices(forItems: [u ?? file]).map(\.title), size = u.flatMap { (try? FileManager.default.attributesOfItem(atPath: $0.path)[.size]) as? Int } ?? 0
        say(u != nil && size > 2000 && l.count > 1, "\(name): an unsaved document can be shared, \(size) bytes, with \(l.joined(separator: ", "))")
        say(direct, "\(name): the share menu opens"); say(clicked, "\(name): the Share button opens it"); win.orderOut(nil)
    }
    static func run(_ out: URL, _ files: [URL]) throws -> Int {
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for f in files {
            if f.pathExtension.hasSuffix("m") { basic(f, out); continue }
            let (d, w) = try open(f), e = w.editor; defer { d.updateChangeCount(.changeCleared); d.close() }
            share(w, "\(d.kind)", f)
            // A password to open.
            d.password = "Pässword 1"; let locked = out.appendingPathComponent("locked." + d.kind.fileExtension); try d.write(to: locked, ofType: d.kind.typeName); d.password = nil
            say(OfficeCrypto.isEncrypted(locked) && !OfficeCrypto.isEncrypted(f), "\(d.kind) is encrypted")
            let data = try Data(contentsOf: locked); say((try? OfficeCrypto.decrypt(data, "wrong")) == nil, "\(d.kind) refuses a wrong password"); let plain = try OfficeCrypto.decrypt(data, "Pässword 1"); say(plain.prefix(2) == Data("PK".utf8), "\(d.kind) opens with the right one")
            let (again, word) = try Passwords.open(locked, given: "Pässword 1"); let q = try OfficeDocument.load(again, d.kind); say(word == "Pässword 1" && (try? q.0.printCount()) == (try? e.host.printCount()), "\(d.kind) has the same pages after encryption"); try? FileManager.default.removeItem(at: q.1); try? FileManager.default.removeItem(at: again)
            switch d.kind {
            case .document:
                // A macro that never ends, after a change it has made.
                let was = (try? e.host.call("__qoCount").objectForKeyedSubscript("words").toInt32()) ?? 0, t0 = Date(), why = e.macroTest("Api.GetDocument().Push(Api.CreateParagraph()); while (true) {}", 2), took = Date().timeIntervalSince(t0); e.type("more "); let now = (try? e.host.call("__qoCount").objectForKeyedSubscript("words").toInt32()) ?? 0
                say(why != nil && took < 6 && now == was + 1, "a macro without an end is stopped after \(Int(took)) s, and typing still works (\(was) and \(now) words)"); e.command("undo")
                say((w.canvas.input.accessibilityValue() as? String)?.isEmpty == false && w.canvas.input.accessibilityRole() == .textArea, "VoiceOver reads the paragraph")
                for (name, script) in [("labels", LabelSheet.all[0].script((1...35).map { "Person \($0)\n\($0) Main Street\nOslo" })), ("labels-a4", LabelSheet.all[6].script(["One\nTwo"]))] {
                    let f = Prefs.store.string(forKey: "none"); _ = f; let (l, dir) = try OfficeDocument.load(AppFiles.template(.document), .document); defer { try? FileManager.default.removeItem(at: dir) }; let err = try l.call("__qoRunMacro", script).toString() ?? "", pages = try l.printCount(); let le = Editor(host: l, folder: dir)
                    picture(try l.printPage(0), le, out.appendingPathComponent(name + ".png"), 3); say(err.isEmpty && pages == (name == "labels" ? 2 : 1), "\(name) on \(pages) pages \(err)"); try AppFiles.converter.save(try l.save(), from: dir, to: out.appendingPathComponent(name + ".docx"))
                }
                let n = e.pageCount; for m in ["web", "draft"] { w.layout(m); picture(try e.host.page(0), e, out.appendingPathComponent("layout-\(m).png"), 2); say(e.layoutMode == m, "\(m) layout, \(e.pages.count) parts, \(e.pages.first.map { "\(Int($0.width))x\(Int($0.height))" } ?? "")") }
                mail(e, w, out)
                let pdf = out.appendingPathComponent("web.pdf"); try d.writePDF(to: pdf); say(CGPDFDocument(pdf as CFURL)?.numberOfPages == n, "PDF keeps its \(n) pages in web layout"); w.layout("outline"); say(!e.outlineRows.isEmpty, "outline has \(e.outlineRows.count) rows"); w.layout("print"); say(e.pageCount == n, "print layout has \(e.pageCount) pages")
            case .spreadsheet:
                w.run("sheetView", 2); let p = Dialogs.read([SheetPages.Page].self, e, "__qoSheetPages") ?? []; say(!p.isEmpty && p[0].box != nil, "page layout has \(p.count) pages"); let c = (try? e.host.call("__qoPageCell", 0, p[0].box![0] + 1, p[0].box![1] + 1).toArray() as? [NSNumber]) ?? []; say(c.map(\.intValue) == [e.active.col, e.active.row], "a click finds its cell")
                w.run("headerFooter", ["header": ["", "&A", ""], "footer": ["", "Page &P of &N", ""]]); picture(try { _ = Dialogs.read([SheetPages.Page].self, e, "__qoSheetPages"); return try e.host.printPage(0) }(), e, out.appendingPathComponent("sheet-page.png"), 3)
            case .presentation:
                w.sound("Chime"); w.run("transition", 9); w.run("duplicateSlide"); let to = out.appendingPathComponent("sounds.pptx"); Sounds.stop(); try d.write(to: to, ofType: d.kind.typeName)
                let (d2, w2) = try open(to); say(((try? w2.editor.host.call("__qoSounds").toArray() as? [String]) ?? []).first == "Chime.wav" && FileManager.default.fileExists(atPath: Sounds.file("Chime", w2.editor).path), "a slide's sound is saved and opened again"); d2.close()
                for n in Sounds.names { let s = Sounds.wav(n); if NSSound(data: s) == nil || s.count < 1000 { say(false, "sound " + n) } }
                if let a = e.thumbnail(0, width: 480), let b = e.thumbnail(e.pageCount - 1, width: 480) { try Theater.sheet(a, b).write(to: out.appendingPathComponent("transitions.png")) }
                let film = out.appendingPathComponent("show.mp4"); try? FileManager.default.removeItem(at: film); var over = false, problem: String?; let t = Date(), m = VideoMaker(e, to: film, height: 720, seconds: 1); m.run { _ in } done: { problem = $0; over = true }; wait(50) { over }
                let a = AVURLAsset(url: film), g = AVAssetImageGenerator(asset: a); say(over && problem == nil && a.duration.seconds > 1, "video of \(e.pageCount) slides: \((a.duration.seconds * 10).rounded() / 10) s, \(a.tracks(withMediaType: .audio).count) sound track, made in \(Int(Date().timeIntervalSince(t))) s \(problem ?? "")")
                g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero; for (n, s) in [0.5, a.duration.seconds - 0.3].enumerated() { if let i = try? g.copyCGImage(at: CMTime(seconds: s, preferredTimescale: 600), actualTime: nil) { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("film-\(n).png")) } }
                media(e, w, film, out, say)
            }
            models(e, w, out)
        }
        return bad
    }

    /// Puts a film and a recording on slides, saves, opens the file again and films the show.
    static func media(_ e: Editor, _ w: EditorWindow, _ film: URL, _ out: URL, _ say: (Bool, String) -> Void) {
        func list(_ e: Editor, _ i: Int) -> [Media] { Media.of(e, i) }
        e.send("__qoGoto", 1); guard let v = Media.store(film, e) else { say(false, "a video can be added"); return }; w.run("addMedia", v); w.run("mediaSet", ["start": "auto", "volume": 1.0] as [String: Any]); let one = list(e, 1)
        say(one.count == 1 && one[0].video && one[0].start == "auto" && one[0].volume == 1, "a video on a slide: \(one.map { "\($0.file) \($0.start) \($0.volume)" })"); say(e.context.media == "video", "the Playback tab appears for it")
        let voice = out.appendingPathComponent("voice.wav"); try? Sounds.wav("Applause").write(to: voice)
        if var n = Media.store(voice, e) { n["slide"] = 0; w.run("narrate", [n]) }; w.run("animate", [1, 10, 0, false] as [Any]); let two = list(e, 0)
        say(two.count == 1 && two[0].narration && two[0].hide && two[0].start == "auto", "a narration on a slide: \(two.map { "\($0.file) \($0.start) hidden \($0.hide)" })")
        say(list(e, 1).first?.volume == 1, "adding an animation keeps how the video plays")
        let to = out.appendingPathComponent("media.pptx")
        do {
            let d = w.document as! OfficeDocument; try d.write(to: to, ofType: d.kind.typeName); let (again, _) = try open(to); guard let f = again.editor else { say(false, "the file with media opens again"); return }
            let a = list(f, 0), b = list(f, 1); say(a.first?.narration == true && a.first?.start == "auto" && b.first?.video == true && b.first?.start == "auto" && FileManager.default.fileExists(atPath: b[0].url(f).path), "saved and opened again: \((a + b).map { "\($0.file) \($0.start) \($0.volume) \($0.narration)" })")
            let target = out.appendingPathComponent("media.mp4"); try? FileManager.default.removeItem(at: target); var over = false, problem: String?; VideoMaker(f, to: target, height: 720, seconds: 1).run { _ in } done: { problem = $0; over = true }
            let until = Date() + 40; while !over, Date() < until { RunLoop.main.run(until: Date() + 0.05) }
            let x = AVURLAsset(url: target), g = AVAssetImageGenerator(asset: x); g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero; say(over && problem == nil && x.duration.seconds > 4, "its film waits for the clips: \((x.duration.seconds * 10).rounded() / 10) s, \(x.tracks(withMediaType: .audio).count) sound tracks \(problem ?? "")")
            for (n, t) in [1.0, 4.4].enumerated() { if let i = try? g.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("media-\(n).png")) } }
        } catch { say(false, "the file with media is saved: \(error)") }
    }

    /// Keeps a 3-D model through placing, saving, opening, moving and saving again, in every kind of file.
    static func models(_ e: Editor, _ w: EditorWindow, _ out: URL) {
        let scene = SCNScene(), ring = SCNNode(geometry: SCNTorus(ringRadius: 2, pipeRadius: 0.6)), box = SCNNode(geometry: SCNBox(width: 1.5, height: 1.5, length: 1.5, chamferRadius: 0.1)); ring.geometry?.firstMaterial?.diffuse.contents = NSColor.systemOrange; box.geometry?.firstMaterial?.diffuse.contents = NSColor.systemTeal; box.position = SCNVector3(0, 1, 0); scene.rootNode.addChildNode(ring); scene.rootNode.addChildNode(box)
        let eye = SCNNode(); eye.camera = SCNCamera(); eye.position = SCNVector3(3, 4, 7); eye.look(at: SCNVector3(0, 0.5, 0)); scene.rootNode.addChildNode(eye); let v = Model.view(scene); v.pointOfView = eye
        let ext = e.kind.fileExtension, d = w.document as! OfficeDocument, one = out.appendingPathComponent("model." + ext), two = out.appendingPathComponent("model-again." + ext); w.placeModel(v, keep: true)
        func inside(_ u: URL) -> (Int, Int) { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); p.arguments = ["-p", u.path, "ppt/slides/*.xml", "word/document.xml", "xl/drawings/*.xml"]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; try? p.run(); let s = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
            let q = Process(), l = Pipe(); q.executableURL = p.executableURL; q.arguments = ["-l", u.path]; q.standardOutput = l; try? q.run(); let n = String(decoding: l.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); q.waitUntilExit(); return (s.components(separatedBy: "<am3d:model3d ").count - 1, n.components(separatedBy: ".glb").count - 1) }
        do { try d.write(to: one, ofType: d.kind.typeName); let a = inside(one); let (again, _) = try open(one); try again.write(to: two, ofType: d.kind.typeName); let b = inside(two); say(a == (1, 1) && b == (1, 1), "\(e.kind): a 3-D model is in the file, and still there after opening and saving: \(a) \(b)") } catch { say(false, "model \(error)") }
    }

    /// Opens a file with Visual Basic, runs a macro, saves with and without it.
    static func basic(_ f: URL, _ out: URL) {
        do {
            let (d, w) = try open(f), e = w.editor; defer { d.updateChangeCount(.changeCleared); d.close() }; let l = Dialogs.read([VbaModule].self, e, "__qoVba") ?? [], sub = e.kind == .spreadsheet ? "Everything" : e.kind == .document ? "Letter" : "Deck"
            say(d.hasMacros && l.count == 1 && l[0].subs.contains(sub) && l[0].wrong.isEmpty, "\(e.kind): its macros are listed: \(l.flatMap(\.subs))"); let r = e.visualBasic("Module1", sub); say(r.wrong.isEmpty && !r.out.isEmpty, "\(e.kind): \(sub) runs and prints “\(r.out.replacingOccurrences(of: "\n", with: " / ").prefix(40))” \(r.wrong)")
            if e.kind == .spreadsheet { let t = Date(), x = e.visualBasic("Module1", "Endless", limit: 1); say(x.wrong.contains("stopped") && Date().timeIntervalSince(t) < 8, "a macro without an end is stopped after \((Date().timeIntervalSince(t) * 10).rounded() / 10) s"); say(e.visualBasic("Module1", "Forbidden").wrong.contains("may not"), "a macro may not start programs") }
            let types = d.writableTypes(for: .saveAsOperation); say(types.first == d.kind.macroType && d.fileNameExtension(forType: types[0], saveOperation: .saveAsOperation) == f.pathExtension, "\(e.kind): it is saved as .\(f.pathExtension)")
            let with = out.appendingPathComponent("macros." + f.pathExtension), without = out.appendingPathComponent("no-macros." + d.kind.fileExtension); try d.write(to: with, ofType: types[0]); try d.write(to: without, ofType: d.kind.typeName)
            func bin(_ u: URL) -> Data { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); p.arguments = ["-p", u.path, "*vbaProject.bin"]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; try? p.run(); let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return d }
            let a = bin(f), b = bin(with); say(!a.isEmpty && a == b && bin(without).isEmpty, "\(e.kind): the macros are kept byte for byte (\(b.count)), and left out of .\(d.kind.fileExtension)"); let (again, _) = try open(with); say(again.hasMacros, "\(e.kind): and are there after opening again"); again.close()
        } catch { say(false, "macros \(error)") }
    }

    /// Prepares the messages of an email merge. Mail itself is never told anything here.
    static func mail(_ e: Editor, _ w: EditorWindow, _ out: URL) {
        // The same call into a script that only looks at what it was given.
        let echo = NSAppleScript(source: "on compose(a, b, c, d, e)\nif a is \"x@y.zz\" and b is \"S \\\"q\\\"\" and c is \"T\" and d is \"\" and e is false then return true\nerror \"wrong\"\nend compose")!
        say(MergeMail.hand(.init(to: "x@y.zz", subject: "S \"q\"", text: "T", file: nil), send: false, echo) == nil && MergeMail.hand(.init(to: "other", subject: "", text: "", file: nil), send: false, echo) != nil, "values reach a script unchanged")
        say(MergeMail.script() != nil, "the script for Mail compiles"); w.run("mergeRecords", ["fields": ["First", "Email"], "rows": [["Ann", "ann@example.com"], ["Bob", "not an address"], ["Cy \"x\" & y", "cy@example.org"]]] as [String: Any]); w.greeting()
        let l = Dialogs.read([[String: String]].self, e, "__qoMergeRows") ?? []; var made: [MergeMail.Message?] = []
        for (i, r) in l.enumerated() { made.append(try? MergeMail.make(w, i, r, field: "Email", subject: "For «First»", form: i == 0 ? .pdf : .text, folder: out.appendingPathComponent("mail"))) }; let word = try? MergeMail.make(w, 2, l[2], field: "Email", subject: "", form: .word, folder: out.appendingPathComponent("mail")); w.run("mergePreview", -1)
        say(made.count == 3 && made[0]?.to == "ann@example.com" && made[0]?.subject == "For Ann" && made[1] == nil && made[2]?.text.contains("Dear Cy \"x\" & y,") == true, "email merge: \(made.compactMap { $0 }.map { "\($0.to), \($0.subject)" }), one without an address left out")
        say(made[0]?.file.flatMap { CGPDFDocument($0 as CFURL)?.numberOfPages } ?? 0 > 0 && word?.file.map { FileManager.default.fileExists(atPath: $0.path) } == true, "email merge: PDF and Word attachments")
    }
}
#endif
