import AppKit
import EngineHost
import SwiftUI

/// Letters sent as email, one for each person on the list, through the Mail app.
enum MergeMail {
    struct Message { var to, subject, text: String, file: URL? }
    enum Form: Int, CaseIterable { case text, pdf, word; var title: String { ["Text in the message", "PDF attachment", "Word attachment"][rawValue] } }
    /// What each person's data is comes in as values, never as part of the script.
    static let source = """
    on compose(theAddress, theSubject, theText, thePath, sendNow)
        tell application "Mail"
            set m to make new outgoing message with properties {subject:theSubject, content:theText, visible:false}
            tell m to make new to recipient at end of to recipients with properties {address:theAddress}
            if thePath is not "" then
                tell content of m to make new attachment with properties {file name:(POSIX file thePath)} at after last paragraph
                delay 0.5
            end if
            if sendNow then
                send m
            else
                save m
                close windows of m
            end if
        end tell
    end compose
    """
    static func script() -> NSAppleScript? { guard let s = NSAppleScript(source: source) else { return nil }; var e: NSDictionary?; return s.compileAndReturnError(&e) ? s : nil }
    /// Nil when Mail took it, or why not.
    static func hand(_ m: Message, send: Bool, _ s: NSAppleScript) -> String? {
        // The numbers are the codes for calling a handler of a script by its name.
        let l = NSAppleEventDescriptor.list(); for (i, v) in [m.to, m.subject, m.text, m.file?.path ?? ""].enumerated() { l.insert(NSAppleEventDescriptor(string: v), at: i + 1) }; l.insert(NSAppleEventDescriptor(boolean: send), at: 5)
        let e = NSAppleEventDescriptor(eventClass: 0x61736372, eventID: 0x70736272, targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)); e.setDescriptor(NSAppleEventDescriptor(string: "compose"), forKeyword: 0x736E616D); e.setDescriptor(l, forKeyword: keyDirectObject)
        var wrong: NSDictionary?; s.executeAppleEvent(e, error: &wrong); guard let w = wrong else { return nil }
        return (w[NSAppleScript.errorNumber] as? Int) == -1743 ? "SwiftOffice may not use Mail. Allow it in System Settings > Privacy & Security > Automation." : (w[NSAppleScript.errorMessage] as? String) ?? "Mail did not accept the message."
    }
    static func good(_ a: String) -> Bool { a.range(of: "^[^@\\s,;<>]+@[^@\\s,;<>]+\\.[^@\\s,;<>]+$", options: .regularExpression) != nil }
    /// Makes one message for a record. The document shows that record while it is made.
    static func make(_ w: EditorWindow, _ i: Int, _ row: [String: String], field: String, subject: String, form: Form, folder: URL) throws -> Message? {
        let to = (row[field] ?? "").trimmingCharacters(in: .whitespacesAndNewlines); guard good(to), let doc = w.document as? OfficeDocument else { return nil }
        var s = subject; for (k, v) in row { s = s.replacingOccurrences(of: "«\(k)»", with: v) }
        w.run("mergePreview", i); let text = (try? w.editor.host.call("__qoWholeText").toString()) ?? ""; var file: URL?
        if form != .text {
            let dir = folder.appendingPathComponent("\(i + 1)"), name = doc.displayName.map { ($0 as NSString).deletingPathExtension.replacingOccurrences(of: "/", with: "-") } ?? "Letter"; try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if form == .pdf { file = dir.appendingPathComponent(name + ".pdf"); try doc.writePDF(to: file!) }
            else { file = dir.appendingPathComponent(name + ".docx"); guard let d = try w.editor.host.call("__qoMerged", i, i).bytes, !d.isEmpty else { throw EngineError(description: "The letter could not be made.") }; try AppFiles.converter.save(d, from: w.editor.folder, to: file!) }
        }
        return Message(to: to, subject: s, text: form == .text ? text : "", file: file)
    }
}
extension Dialogs { static func mergeMail(_ w: EditorWindow) { show("Merge to Email", over: w.window) { MailDialog(window: w, done: $0) } } }
private struct MailDialog: View {
    let window: EditorWindow, done: () -> Void
    @State private var field = ""
    @State private var subject = ""
    @State private var form = MergeMail.Form.text
    @State private var send = false
    @State private var sure = false
    @State private var progress: Double?
    @State private var wrong = ""
    private func rows() -> [[String: String]] { guard let j = try? window.editor.host.call("__qoMergeRows").toString(), let l = try? JSONSerialization.jsonObject(with: Data(j.utf8)) as? [[String: Any]] else { return [] }; return l.map { $0.mapValues { "\($0)" } } }
    private func go() {
        let all = rows(), shown = window.editor.merge.shown; guard let script = MergeMail.script() else { wrong = "Mail is not available on this Mac."; return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftOffice-mail-\(UUID().uuidString)"); var i = 0, made = 0, skipped = 0; progress = 0; wrong = ""
        func finish(_ e: String?) { window.run("mergePreview", shown); if let e { wrong = "\(made) \(send ? "sent" : "saved"). " + e; progress = nil } else { window.editor.message = "\(made) \(made == 1 ? "message was" : "messages were") \(send ? "handed to Mail to send" : "saved in Mail's drafts")." + (skipped > 0 ? " \(skipped) without a valid address \(skipped == 1 ? "was" : "were") left out." : ""); done() }; if form == .text || e != nil { try? FileManager.default.removeItem(at: folder) } }
        func next() {
            guard i < all.count else { finish(nil); return }
            do { if let m = try MergeMail.make(window, i, all[i], field: field, subject: subject, form: form, folder: folder) { if let e = MergeMail.hand(m, send: send, script) { finish(e); return }; made += 1 } else { skipped += 1 } } catch { finish("\(error)"); return }
            i += 1; progress = Double(i) / Double(all.count); DispatchQueue.main.async(execute: next)
        }
        DispatchQueue.main.async(execute: next)
    }
    var body: some View {
        let n = window.editor.merge.count
        Frame(width: 420, ok: { if field.isEmpty { wrong = "Choose the field that holds the email addresses." } else if send { sure = true } else { go() } }, cancel: done) {
            VStack(alignment: .leading, spacing: 11) {
                Line("To:", 110) { Picker("", selection: $field) { ForEach(window.editor.merge.fields, id: \.self) { Text($0).tag($0) } }.labelsHidden() }
                Line("Subject line:", 110) { TextField("«\(window.editor.merge.fields.first ?? "Name")» puts in a field", text: $subject) }
                Line("Send as:", 110) { Picker("", selection: $form) { ForEach(MergeMail.Form.allCases, id: \.self) { Text($0.title).tag($0) } }.labelsHidden() }
                Picker("", selection: $send) { Text("Save as drafts in Mail, to look over first").tag(false); Text("Send now").tag(true) }.pickerStyle(.radioGroup).labelsHidden()
                Text(wrong.isEmpty ? "One message for each of the \(n) people on the list, through the Mail app. macOS asks once whether SwiftOffice may use Mail." : wrong).font(.callout).foregroundStyle(wrong.isEmpty ? Color.secondary : .red).fixedSize(horizontal: false, vertical: true)
                if let progress { ProgressView(value: progress) }
            }.disabled(progress != nil)
        }
        .onAppear { let f = window.editor.merge.fields; field = f.first { $0.lowercased().replacingOccurrences(of: "-", with: "").contains("email") } ?? f.first { $0.lowercased().contains("mail") } ?? ""; subject = (window.document as? NSDocument)?.fileURL?.deletingPathExtension().lastPathComponent ?? "" }
        .alert("Send \(n) \(n == 1 ? "message" : "messages") now?", isPresented: $sure) { Button("Cancel", role: .cancel) {}; Button("Send") { go() } } message: { Text("They leave from your account in Mail. This cannot be undone.") }
    }
}
