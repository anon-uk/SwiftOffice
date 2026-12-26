import Foundation

/// How the helper that MCP apps start reaches the running app: a socket in the user's own Library folder, one JSON message per line.
public enum Wire {
    public static let limit = 16 << 20
    /// Each copy of the app, known by its bundle id, has its own.
    public static func path(_ bundle: String) -> String {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("SwiftOffice/\(bundle).sock").path
    }
    public static func address(_ path: String) -> sockaddr_un? {
        var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX); let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: a.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &a.sun_path) { p in p.copyBytes(from: bytes) }
        a.sun_len = UInt8(MemoryLayout<sockaddr_un>.size); return a
    }
    public static func with<R>(_ a: sockaddr_un, _ f: (UnsafePointer<sockaddr>, socklen_t) -> R) -> R {
        withUnsafePointer(to: a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    }
    public static func send(_ fd: Int32, _ d: Data) -> Bool {
        (d + Data([10])).withUnsafeBytes { p in var i = 0; while i < p.count { let n = write(fd, p.baseAddress! + i, p.count - i); if n < 0, errno == EINTR { continue }; if n <= 0 { return false }; i += n }; return true }
    }
}
/// Reads lines from a file or socket.
public final class Lines {
    private let fd: Int32; private var rest = Data(), seen = 0
    public init(_ fd: Int32) { self.fd = fd }
    /// The next line that is not empty, or nil at the end or if one is far too long.
    public func next() -> Data? {
        while true {
            if let i = rest[(rest.startIndex + seen)...].firstIndex(of: 10) { let l = Data(rest[rest.startIndex..<i]); rest = Data(rest[(i + 1)...]); seen = 0; if l.allSatisfy({ $0 == 32 || $0 == 13 || $0 == 9 }) { continue }; return l }
            seen = rest.count; if rest.count > Wire.limit { return nil }
            var b = [UInt8](repeating: 0, count: 65536); let n = read(fd, &b, b.count)
            if n < 0, errno == EINTR { continue }; if n <= 0 { return nil }; rest.append(contentsOf: b[0..<n])
        }
    }
}
