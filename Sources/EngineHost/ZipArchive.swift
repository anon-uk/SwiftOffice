import Compression
import Foundation

/// Minimal ZIP reader/writer for Office packages: stored and deflated entries.
final class ZipArchive {
    enum ZipError: Error { case malformed, unsupported(UInt16), tooLarge }
    private struct Entry { var method: UInt16; var compressed: Data; var size: Int }
    private var entries: [String: Entry] = [:]
    private(set) var paths: [String] = []
    /// Guards against zip bombs: no single Office part should be this large.
    static let maxPartSize = 1 << 30

    init() {}

    init(data input: Data) throws {
        let d = Data(input)  // rebase indices to zero
        func u16(_ o: Int) throws -> Int {
            guard o >= 0, o + 2 <= d.count else { throw ZipError.malformed }
            return Int(d[o]) | Int(d[o + 1]) << 8
        }
        func u32(_ o: Int) throws -> Int { try u16(o) | (try u16(o + 2)) << 16 }

        guard d.count >= 22 else { throw ZipError.malformed }
        var eocd = d.count - 22
        let lowest = max(0, d.count - 22 - 65535)
        while eocd >= lowest, try u32(eocd) != 0x0605_4b50 { eocd -= 1 }
        guard eocd >= lowest else { throw ZipError.malformed }

        let count = try u16(eocd + 10)
        var p = try u32(eocd + 16)
        for _ in 0..<count {
            guard try u32(p) == 0x0201_4b50 else { throw ZipError.malformed }
            let method = UInt16(try u16(p + 10))
            let csize = try u32(p + 20), size = try u32(p + 24)
            let nameLen = try u16(p + 28), extra = try u16(p + 30), comment = try u16(p + 32)
            let local = try u32(p + 42)
            guard p + 46 + nameLen <= d.count else { throw ZipError.malformed }
            let name = String(decoding: d[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
            p += 46 + nameLen + extra + comment
            if name.hasSuffix("/") { continue }
            guard method == 0 || method == 8 else { throw ZipError.unsupported(method) }
            guard size <= Self.maxPartSize else { throw ZipError.tooLarge }
            guard try u32(local) == 0x0403_4b50 else { throw ZipError.malformed }
            let start = local + 30 + (try u16(local + 26)) + (try u16(local + 28))
            guard start + csize <= d.count else { throw ZipError.malformed }
            set(name, Entry(method: method, compressed: d.subdata(in: start..<(start + csize)), size: size))
        }
    }

    private func set(_ path: String, _ e: Entry) {
        if entries.updateValue(e, forKey: path) == nil { paths.append(path) }
    }

    func file(_ path: String) -> Data? {
        let key = path.hasPrefix("/") ? String(path.dropFirst()) : path
        guard let e = entries[key] else { return nil }
        if e.method == 0 || e.size == 0 { return e.size == 0 ? Data() : e.compressed }
        var out = Data(count: e.size)
        let n = out.withUnsafeMutableBytes { dst in
            e.compressed.withUnsafeBytes { src in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, e.size,
                                          src.bindMemory(to: UInt8.self).baseAddress!, e.compressed.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        return n == e.size ? out : nil
    }

    func add(_ path: String, _ data: Data) {
        let key = path.hasPrefix("/") ? String(path.dropFirst()) : path
        guard !data.isEmpty else { return set(key, Entry(method: 0, compressed: Data(), size: 0)) }
        var out = Data(count: data.count)
        let n = out.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                compression_encode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, data.count,
                                          src.bindMemory(to: UInt8.self).baseAddress!, data.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        // 0 means the output did not fit, i.e. the data does not compress.
        if n == 0 { set(key, Entry(method: 0, compressed: Data(data), size: data.count)) }
        else { set(key, Entry(method: 8, compressed: out.prefix(n), size: data.count)) }
    }

    func remove(_ path: String) {
        let key = path.hasPrefix("/") ? String(path.dropFirst()) : path
        if entries.removeValue(forKey: key) != nil { paths.removeAll { $0 == key } }
    }

    func serialized() -> Data {
        var out = Data(), dir = Data()
        func p16(_ d: inout Data, _ v: Int) { d.append(UInt8(v & 255)); d.append(UInt8(v >> 8 & 255)) }
        func p32(_ d: inout Data, _ v: Int) { p16(&d, v & 0xffff); p16(&d, v >> 16 & 0xffff) }
        for path in paths {
            guard let e = entries[path], let raw = file(path) else { continue }
            let name = Data(path.utf8), crc = Int(Self.crc32(raw)), offset = out.count
            func common(_ d: inout Data) {
                p16(&d, 20); p16(&d, 0x0800); p16(&d, Int(e.method)); p16(&d, 0); p16(&d, 0x21)
                p32(&d, crc); p32(&d, e.compressed.count); p32(&d, e.size); p16(&d, name.count); p16(&d, 0)
            }
            p32(&out, 0x0403_4b50); common(&out); out.append(name); out.append(e.compressed)
            p32(&dir, 0x0201_4b50); p16(&dir, 20); common(&dir)
            p16(&dir, 0); p16(&dir, 0); p16(&dir, 0); p32(&dir, 0); p32(&dir, offset); dir.append(name)
        }
        let start = out.count
        out.append(dir)
        p32(&out, 0x0605_4b50); p16(&out, 0); p16(&out, 0); p16(&out, paths.count); p16(&out, paths.count)
        p32(&out, dir.count); p32(&out, start); p16(&out, 0)
        return out
    }

    private static let table: [UInt32] = (0..<256).map { i in
        (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }
    static func crc32(_ d: Data) -> UInt32 {
        ~d.withUnsafeBytes { $0.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 255)] ^ ($0 >> 8) } }
    }
}
