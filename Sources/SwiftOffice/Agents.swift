import AgentTools
import AppKit
import EngineHost
import SwiftUI

extension EditorWindow {
    /// Runs one of the assistant's tools here. Gives what it returned, or what went wrong.
    func agent(_ name: String, _ values: [String: Any]) -> (result: [String: Any]?, error: String) {
        finishEditing()
        if editor.context.view ?? "normal" != "normal" { return (nil, "A master view is open. Ask the user to close it first.") }
        if editor.viewing, name != "calculate", !AgentTool.all.contains(where: { $0.engineName == name && $0.reads }) { return (nil, "The user has this document open for viewing only. Ask them to choose Editing first.") }
        guard let d = try? JSONSerialization.data(withJSONObject: values), let v = editor.send("__qoAgent", name, String(decoding: d, as: UTF8.self))?.value.toString(),
              let o = try? JSONSerialization.jsonObject(with: Data(v.utf8)) as? [String: Any] else { editor.message = nil; return (nil, "That could not be done in this document.") }
        return o["ok"] as? Bool == true ? (o["result"] as? [String: Any] ?? [:], "") : (nil, o["error"] as? String ?? "That could not be done.")
    }
}

/// A change an assistant made, which can be undone as long as nothing was changed after it.
struct AgentChange: Equatable {
    let who: String, what: String, from: Int, after: String
    static func mark(_ e: Editor) -> Int { Int((try? e.host.call("__qoAgentMark").toInt32()) ?? -1) }
    func canUndo(_ e: Editor) -> Bool { e.state.edits == after }
    func undo(_ w: EditorWindow) { guard canUndo(w.editor) else { return }; w.editor.send("__qoAgentBack", from); w.focus() }
    /// What a tool did, from what it returned.
    static func words(_ tool: String, _ r: [String: Any]) -> String {
        func n(_ k: String, _ one: String) -> String { let v = r[k] as? Int ?? 0; return "\(v) \(one)\(v == 1 ? "" : "s")" }
        return switch tool {
        case "insert_paragraphs": "Added " + n("inserted", "paragraph"); case "replace_paragraphs": "Rewrote " + n("removed", "paragraph"); case "format_paragraphs": "Formatted " + n("formatted", "paragraph")
        case "insert_table": "Added a table"; case "write_cells": "Wrote " + n("written", "cell"); case "format_cells": "Formatted \(r["formatted"] as? String ?? "cells")"
        case "add_sheet": "Added the sheet “\(r["sheet"] as? String ?? "")”"; case "add_chart": "Added a chart"; case "add_slide": "Added slide \(r["slide"] as? Int ?? 0)"; case "edit_slide": "Changed slide \(r["slide"] as? Int ?? 0)"
        case "delete_slide": "Deleted a slide"; case "replace_text": "Replaced " + n("replaced", "match").replacingOccurrences(of: "matchs", with: "matches"); default: "Undid the last change" }
    }
}

/// Lets assistants in other apps work in open documents, through MCP. Off until the user turns it on, and asks about each app.
final class Agents: ObservableObject {
    static let shared = Agents()
    struct Client: Identifiable { let id: Int, name: String, allowed: Bool }
    @Published private(set) var clients: [Client] = []
    @Published private(set) var problem: String?
    private final class Link { let id: Int, fd: Int32, program: String; var name = "", allowed: Bool?; init(_ i: Int, _ f: Int32, _ p: String) { id = i; fd = f; program = p } }
    private var listener: Int32 = -1, links: [Link] = [], count = 0, path = ""
    static var on: Bool { Prefs.store.bool(forKey: "agents") }

    /// The helper that other apps start.
    static var helper: String { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/swiftoffice-mcp").path }

    func update() { if Self.on, listener < 0 { start() } else if !Self.on { stop() } }
    func stop() {
        guard listener >= 0 else { problem = nil; return }
        close(listener); listener = -1; unlink(path); links.forEach { shutdown($0.fd, SHUT_RDWR) }; links = []; publish()
    }
    func disconnect(_ id: Int) { if let l = links.first(where: { $0.id == id }) { shutdown(l.fd, SHUT_RDWR) } }

    private func start() {
        path = Wire.path(Bundle.main.bundleIdentifier ?? "org.swiftoffice.SwiftOffice"); problem = "SwiftOffice could not start taking requests from other apps."
        let folder = (path as NSString).deletingLastPathComponent, m = FileManager.default
        try? m.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); chmod(folder, 0o700)
        guard let a = Wire.address(path) else { return }
        let probe = socket(AF_UNIX, SOCK_STREAM, 0); let taken = Wire.with(a, { connect(probe, $0, $1) }) == 0; close(probe)
        if taken { problem = "Another copy of SwiftOffice is already taking requests from other apps."; return }
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0); guard fd >= 0 else { return }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        let old = umask(0o177); let bound = Wire.with(a, { bind(fd, $0, $1) }) == 0; umask(old)
        guard bound, listen(fd, 8) == 0 else { close(fd); return }
        listener = fd; problem = nil; signal(SIGPIPE, SIG_IGN)
        Thread.detachNewThread { [weak self] in
            while true {
                let c = accept(fd, nil, nil); if c < 0 { if errno == EINTR || errno == ECONNABORTED { continue }; return }
                // Only this user's own programs, and not too many of them.
                var uid = uid_t(), gid = gid_t(); guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else { close(c); continue }
                _ = fcntl(c, F_SETFD, FD_CLOEXEC)
                let program = Self.program(c)
                DispatchQueue.main.async { guard let self, self.listener == fd, self.links.count < 16 else { close(c); return }; self.serve(c, program) }
            }
        }
    }
    /// The program that started the helper at the other end. Unlike the name it gives, this cannot be made up by it.
    private static func program(_ fd: Int32) -> String {
        var pid = pid_t(), n = socklen_t(MemoryLayout<pid_t>.size); guard getsockopt(fd, 0, 2, &pid, &n) == 0 else { return "" } // SOL_LOCAL, LOCAL_PEERPID
        var i = proc_bsdinfo(), b = [CChar](repeating: 0, count: 4096); let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        func path(_ p: pid_t) -> String { proc_pidpath(p, &b, UInt32(b.count)) > 0 ? String(cString: b) : "" }
        guard path(pid) == helper, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, size) == size else { return path(pid) }
        return path(pid_t(i.pbi_ppid))
    }
    private func serve(_ fd: Int32, _ program: String) {
        count += 1; let l = Link(count, fd, program); links.append(l); publish()
        Thread.detachNewThread { [weak self] in
            let lines = Lines(fd)
            while let d = lines.next(), let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let tool = m["tool"] as? String {
                let wait = DispatchSemaphore(value: 0); var out = ("SwiftOffice is closing.", true)
                DispatchQueue.main.async {
                    guard let self, self.listener >= 0 else { wait.signal(); return }
                    if l.name.isEmpty { l.name = Self.plain(m["client"] as? String ?? ""); if l.name.isEmpty { l.name = (program as NSString).lastPathComponent }; self.publish() }
                    self.handle(tool, m["values"] as? [String: Any] ?? [:], l) { out = ($0, $1); wait.signal() }
                }
                wait.wait()
                guard let r = try? JSONSerialization.data(withJSONObject: ["text": out.0, "failed": out.1]), Wire.send(fd, r) else { break }
            }
            DispatchQueue.main.async { close(fd); self?.links.removeAll { $0 === l }; self?.publish() }
        }
    }
    private static func plain(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) }).prefix(60)).trimmingCharacters(in: .whitespaces) }
    private func publish() { clients = links.filter { !$0.name.isEmpty }.map { Client(id: $0.id, name: $0.name, allowed: $0.allowed == true) } }

    // MARK: requests
    private func handle(_ tool: String, _ values: [String: Any], _ l: Link, _ done: @escaping (String, Bool) -> Void) {
        guard let t = AgentTool.named(tool) else { done("There is no tool called \(tool).", true); return }
        if let p = t.problem(with: values) { done(p, true); return }
        if l.allowed == nil, !Prefs.store.bool(forKey: "agentsAsk") { l.allowed = true; publish() }
        switch l.allowed {
        case true?: perform(t, values, l.name, done)
        case false?: done("The user did not allow this app to work in SwiftOffice. Do not try again unless they ask.", true)
        case nil:
            guard NSApp.modalWindow == nil, Dialogs.current == nil else { done("SwiftOffice is showing a dialog. Ask the user to finish it, then try again.", true); return }
            ask(l) { [weak self] yes in l.allowed = yes; self?.publish(); self?.handle(tool, values, l, done) }
        }
    }
    private func ask(_ l: Link, _ done: @escaping (Bool) -> Void) {
        let a = NSAlert(); a.messageText = "Allow “\(l.name)” to work in your documents?"
        a.informativeText = "It can read and change every document open in SwiftOffice, and make new ones, until it disconnects. It cannot save, close or delete files. What it reads is sent to the AI service that app uses.\n\nStarted by: \(l.program.isEmpty ? "unknown program" : l.program)"
        // Return does not allow it: that needs a click or Tab.
        a.addButton(withTitle: "Don’t Allow"); a.addButton(withTitle: "Allow").keyEquivalent = ""
        NSApp.activate()
        if let w = NSApp.orderedWindows.first(where: { $0.windowController is EditorWindow && $0.isVisible && $0.attachedSheet == nil }) { a.beginSheetModal(for: w) { done($0 == .alertSecondButtonReturn) } } else { done(a.runModal() == .alertSecondButtonReturn) }
    }

    private var open: [EditorWindow] {
        let all = NSDocumentController.shared.documents.compactMap { $0.windowControllers.first as? EditorWindow }, front = NSApp.orderedWindows.compactMap { $0.windowController as? EditorWindow }
        return front.filter { f in all.contains { $0 === f } } + all.filter { a in !front.contains { $0 === a } }
    }
    private func id(_ w: EditorWindow) -> String { (w.document as? OfficeDocument)?.agentID ?? "" }
    private func name(_ w: EditorWindow) -> String { (w.document as? NSDocument)?.displayName ?? "" }

    private func perform(_ t: AgentTool, _ values: [String: Any], _ who: String, _ done: @escaping (String, Bool) -> Void) {
        func json(_ o: Any) -> String { (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }
        let windows = open
        switch t.name {
        case "list_documents": done(windows.isEmpty ? "No documents are open. Use new_document to make one, or ask the user to open one." : json(windows.enumerated().map { ["id": id($1), "name": name($1), "kind": $1.editor.kind.rawValue, "in_front": $0 == 0] as [String: Any] }), false); return
        case "new_document":
            guard let k = DocumentKind(rawValue: values["kind"] as? String ?? "") else { done("kind must be document, spreadsheet or presentation.", true); return }
            OfficeDocument.new(k) { [weak self] e in
                guard let self, e == nil, let w = self.open.first else { done("The document could not be made.", true); return }
                done(json(["id": self.id(w), "name": self.name(w), "kind": k.rawValue]), false)
            }
            return
        default: break
        }
        var v = values; let wanted = v.removeValue(forKey: "document") as? String
        guard let w = wanted == nil ? windows.first : windows.first(where: { id($0) == wanted }) else { done(wanted == nil ? "No document is open. Use new_document to make one, or ask the user to open one." : "No open document has the id \(wanted!). Use list_documents.", true); return }
        guard t.kinds.contains(w.editor.kind.rawValue) else {
            done("\(t.name) does not work in “\(name(w))”, a \(w.editor.kind.rawValue). Use one of: \(AgentTool.all.filter { $0.kinds.contains(w.editor.kind.rawValue) }.map(\.name).joined(separator: ", ")).", true); return
        }
        guard w.window?.attachedSheet == nil, NSApp.modalWindow == nil, Dialogs.current == nil else { done("“\(name(w))” is showing a dialog. Ask the user to finish it, then try again.", true); return }
        let from = AgentChange.mark(w.editor), r = w.agent(t.engineName, v)
        guard var o = r.result else { done(r.error, true); return }
        if t.reads {
            guard t.name == "read_document" else { done(json(o), false); return }
            let text = o.removeValue(forKey: "text") as? String ?? "", forms = o.removeValue(forKey: "formulas") as? [String] ?? []; o["document"] = id(w); o["name"] = name(w)
            done(json(o) + "\n\n" + text + (forms.isEmpty ? "" : "\n\nFormulas:\n" + forms.joined(separator: "\n")), false); return
        }
        if t.name != "undo" { w.editor.notice = AgentChange(who: who, what: AgentChange.words(t.name, o), from: from, after: w.editor.state.edits) }
        o["document"] = id(w); done(json(o), false)
    }
}

/// Says briefly what another app's assistant just changed, with a way to undo it.
struct AgentNotice: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var body: some View {
        if let n = editor.notice {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(.tint); Text("\(n.who): \(n.what)").lineLimit(1)
                if n.canUndo(editor) { Button("Undo") { n.undo(window); editor.notice = nil }.buttonStyle(.link) }
                Button { editor.notice = nil } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }.buttonStyle(.plain).accessibilityLabel("Dismiss")
            }.font(.system(size: 12)).padding(.horizontal, 14).frame(height: 32).background(.regularMaterial, in: Capsule()).overlay(Capsule().strokeBorder(.separator)).shadow(color: .black.opacity(0.15), radius: 8, y: 3).padding(.bottom, 36)
                .transition(.move(edge: .bottom).combined(with: .opacity)).task(id: n) { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled, editor.notice == n { editor.notice = nil } }
        }
    }
}
