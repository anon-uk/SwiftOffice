import AgentTools
import Foundation

// The MCP server that assistants start. It speaks MCP on standard input and output, and passes tool calls to the running SwiftOffice.
signal(SIGPIPE, SIG_IGN)
setvbuf(stdout, nil, _IONBF, 0)
let contents = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
let plist = NSDictionary(contentsOf: (Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent() ?? contents).appendingPathComponent("Info.plist"))
let bundle = ProcessInfo.processInfo.environment["SWIFTOFFICE_BUNDLE_ID"] ?? plist?["CFBundleIdentifier"] as? String ?? "org.swiftoffice.SwiftOffice"

var link: (fd: Int32, lines: Lines)?
func connected() -> Bool {
    if link != nil { return true }
    guard let a = Wire.address(Wire.path(bundle)) else { return false }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0); guard fd >= 0 else { return false }
    guard Wire.with(a, { connect(fd, $0, $1) }) == 0 else { close(fd); return false }
    link = (fd, Lines(fd)); return true
}
let server = MCPServer(version: plist?["CFBundleShortVersionString"] as? String ?? "0") { tool, values, who in
    let closed = ("SwiftOffice is not taking requests. Ask the user to open SwiftOffice, and to turn on \"Let other assistants work in open documents\" in Settings > Assistant.", true)
    guard let d = try? JSONSerialization.data(withJSONObject: ["tool": tool, "values": values, "client": who.name, "version": who.version]) else { return ("Those values could not be sent.", true) }
    for _ in 0..<2 {
        guard connected(), let l = link else { return closed }
        // A link that broke before the request went out is opened again once. After that the change may have been made, so it is not repeated.
        guard Wire.send(l.fd, d) else { close(l.fd); link = nil; continue }
        guard let r = l.lines.next(), let o = try? JSONSerialization.jsonObject(with: r) as? [String: Any], let t = o["text"] as? String else {
            close(l.fd); link = nil; return ("SwiftOffice closed the connection before it answered. Read the document to see whether the change was made.", true)
        }
        return (t, o["failed"] as? Bool ?? false)
    }
    return closed
}

// Requests run one at a time, in order, while more can arrive. One that is cancelled before it starts is never run, and none that is cancelled gets an answer.
final class Desk: @unchecked Sendable {
    let lock = NSLock(); var cancelled = Set<String>()
    func key(_ v: Any?) -> String? { v.flatMap { try? JSONSerialization.data(withJSONObject: [$0]) }.flatMap { String(data: $0, encoding: .utf8) } }
    func cancel(_ k: String) { lock.lock(); cancelled.insert(k); lock.unlock() }
    func isCancelled(_ k: String?) -> Bool { lock.lock(); defer { lock.unlock() }; return k.map(cancelled.contains) ?? false }
    func forget(_ k: String?) { lock.lock(); if let k { cancelled.remove(k) }; lock.unlock() }
}
let desk = Desk(), work = DispatchQueue(label: "requests"), input = Lines(0)
while let line = input.next() {
    let m = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any]
    if m?["method"] as? String == "notifications/cancelled" { if let k = desk.key((m?["params"] as? [String: Any])?["requestId"]) { desk.cancel(k) }; continue }
    let k = desk.key(m?["id"])
    work.async {
        defer { desk.forget(k) }
        guard !desk.isCancelled(k), let out = server.answer(line), !desk.isCancelled(k) else { return }
        _ = Wire.send(1, out)
    }
}
work.sync {}
