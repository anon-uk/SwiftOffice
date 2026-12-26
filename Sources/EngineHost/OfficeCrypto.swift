import CommonCrypto
import Foundation

/// Office files with a password to open them: an old-style container (CFB) that holds the encrypted file. Follows Microsoft's published MS-OFFCRYPTO and MS-CFB.
public enum OfficeCrypto {
    public enum Problem: Error { case wrongPassword, unsupported }
    private static let magic = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])
    public static func isEncrypted(_ file: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: file) else { return false }; defer { try? h.close() }
        guard (try? h.read(upToCount: 8)) == magic, let d = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }; return Container.read(d)["EncryptionInfo"] != nil
    }
    private static func cat(_ parts: Data...) -> Data { parts.reduce(into: Data()) { $0.append($1) } }
    private static func le(_ v: Int, _ n: Int = 4) -> Data { Data((0..<n).map { UInt8(v >> (8 * $0) & 255) }) }
    private static func aes(_ d: Data, _ key: Data, _ iv: Data?, _ op: Int) throws -> Data {
        var out = Data(count: d.count + 16), n = 0; let size = out.count
        let r = out.withUnsafeMutableBytes { o in d.withUnsafeBytes { i in key.withUnsafeBytes { k in (iv ?? Data(count: 16)).withUnsafeBytes { v in CCCrypt(CCOperation(op), CCAlgorithm(kCCAlgorithmAES), CCOptions(iv == nil ? kCCOptionECBMode : 0), k.baseAddress, key.count, v.baseAddress, i.baseAddress, d.count, o.baseAddress, size, &n) } } } }
        guard r == kCCSuccess else { throw Problem.unsupported }; return out.prefix(n)
    }
    private static func fit(_ d: Data, _ n: Int) -> Data { d.count >= n ? Data(d.prefix(n)) : d + Data(repeating: 0x36, count: n - d.count) }
    private static func padded(_ d: Data) -> Data { d + Data(count: (16 - d.count % 16) % 16) }
    private static let input = Data([0xfe, 0xa7, 0xd2, 0x76, 0x3b, 0x4b, 0x9e, 0x79]), value = Data([0xd7, 0xaa, 0x0f, 0x6d, 0x30, 0x61, 0x34, 0x4e]), wrapped = Data([0x14, 0x6e, 0x0b, 0xe7, 0xab, 0xac, 0xd0, 0xd6])
    private static let macKey = Data([0x5f, 0xb2, 0xad, 0x01, 0x0c, 0xb9, 0xe1, 0xf6]), macValue = Data([0xa0, 0x67, 0x7f, 0x02, 0xb2, 0x2c, 0x84, 0x33])

    public static func decrypt(_ file: Data, _ password: String) throws -> Data {
        let parts = Container.read(file); guard let info = parts["EncryptionInfo"], let body = parts["EncryptedPackage"], info.count > 8, body.count > 8 else { throw Problem.unsupported }
        let size = (0..<8).reduce(0) { $0 | Int(body[body.startIndex + $1]) << (8 * $1) }, coded = Data(body.dropFirst(8)); let major = Int(info[0]), minor = Int(info[2])
        guard size >= 0, size <= coded.count else { throw Problem.unsupported }
        if major == 4, minor == 4 {
            guard let x = try? XMLDocument(data: info.dropFirst(8)), let kd = (try? x.nodes(forXPath: "//*[local-name()='keyData']"))?.first as? XMLElement, let ek = (try? x.nodes(forXPath: "//*[local-name()='encryptedKey']"))?.first as? XMLElement else { throw Problem.unsupported }
            func s(_ e: XMLElement, _ n: String) -> String { e.attribute(forName: n)?.stringValue ?? "" }; func b(_ e: XMLElement, _ n: String) -> Data { Data(base64Encoded: s(e, n)) ?? Data() }
            guard s(kd, "cipherAlgorithm") == "AES", s(kd, "cipherChaining").hasSuffix("CBC"), s(ek, "cipherChaining").hasSuffix("CBC"), let bits = Int(s(ek, "keyBits")), let spin = Int(s(ek, "spinCount")) else { throw Problem.unsupported }
            let alg = s(ek, "hashAlgorithm"), salt = b(ek, "saltValue"); guard let h = PasswordHash.make(password, salt: salt, spin: spin, alg, counterFirst: true) else { throw Problem.unsupported }
            func open(_ n: String, _ block: Data) throws -> Data { try aes(b(ek, n), fit(PasswordHash.digest(h + block, alg)!, bits / 8), fit(salt, 16), kCCDecrypt) }
            let check = PasswordHash.digest(Data(try open("encryptedVerifierHashInput", input).prefix(Int(s(ek, "saltSize")) ?? 16)), alg)!; guard Data(try open("encryptedVerifierHashValue", value).prefix(check.count)) == check else { throw Problem.wrongPassword }
            let key = Data(try open("encryptedKeyValue", wrapped).prefix(bits / 8)); return try segments(coded, key, b(kd, "saltValue"), s(kd, "hashAlgorithm"), kCCDecrypt).prefix(size)
        }
        if [2, 3, 4].contains(major), minor == 2 { // Office 2007: AES with SHA-1 and a fixed 50,000 rounds
            let head = info.dropFirst(8), n = (0..<4).reduce(0) { $0 | Int(head[head.startIndex + $1]) << (8 * $1) }, h = Data(head.dropFirst(4)), v = Data(h.dropFirst(n)); guard n >= 20, v.count >= 72 else { throw Problem.unsupported }
            let bits = (0..<4).reduce(0) { $0 | Int(h[16 + $1]) << (8 * $1) }, salt = Data(v[4..<20]); guard let p = PasswordHash.make(password, salt: salt, spin: 50000, "SHA1", counterFirst: true) else { throw Problem.unsupported }
            let f = PasswordHash.digest(p + le(0), "SHA1")!; func x(_ c: UInt8) -> Data { var b = [UInt8](repeating: c, count: 64); for (i, y) in f.enumerated() { b[i] ^= y }; return PasswordHash.digest(Data(b), "SHA1")! }
            let key = Data((x(0x36) + x(0x5c)).prefix(bits / 8)), a = try aes(Data(v[20..<36]), key, nil, kCCDecrypt), hash = try aes(Data(v[40..<72]), key, nil, kCCDecrypt)
            guard Data(hash.prefix(20)) == PasswordHash.digest(a, "SHA1") else { throw Problem.wrongPassword }; return Data(try aes(Data(coded.prefix(coded.count / 16 * 16)), key, nil, kCCDecrypt).prefix(size))
        }
        throw Problem.unsupported
    }
    private static func segments(_ d: Data, _ key: Data, _ salt: Data, _ alg: String, _ op: Int) throws -> Data {
        var out = Data(capacity: d.count), i = 0, at = d.startIndex
        while at < d.endIndex { let to = min(d.endIndex, at + 4096), part = padded(Data(d[at..<to])); out.append(try aes(part, key, fit(PasswordHash.digest(salt + le(i), alg)!, 16), op)); at = to; i += 1 }
        return out
    }
    private static func random(_ n: Int) -> Data { var d = Data(count: n); _ = d.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, n, $0.baseAddress!) }; return d }

    /// Encrypts as current versions of Office do: AES-256, SHA-512, 100,000 rounds.
    public static func encrypt(_ file: Data, _ password: String) throws -> Data {
        let alg = "SHA512", salt = random(16), dataSalt = random(16), key = random(32), verifier = random(16), hmac = random(64), h = PasswordHash.make(password, salt: salt, spin: 100_000, alg, counterFirst: true)!
        func seal(_ d: Data, _ block: Data) throws -> String { try aes(padded(d), fit(PasswordHash.digest(h + block, alg)!, 32), salt, kCCEncrypt).base64EncodedString() }
        let package = le(file.count, 8) + (try segments(file, key, dataSalt, alg, kCCEncrypt)); var mac = [UInt8](repeating: 0, count: 64)
        hmac.withUnsafeBytes { k in package.withUnsafeBytes { CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA512), k.baseAddress, 64, $0.baseAddress, package.count, &mac) } }
        func guardd(_ d: Data, _ block: Data) throws -> String { try aes(padded(d), key, fit(PasswordHash.digest(dataSalt + block, alg)!, 16), kCCEncrypt).base64EncodedString() }
        let common = "saltSize=\"16\" blockSize=\"16\" keyBits=\"256\" hashSize=\"64\" cipherAlgorithm=\"AES\" cipherChaining=\"ChainingModeCBC\" hashAlgorithm=\"SHA512\""
        let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n<encryption xmlns=\"http://schemas.microsoft.com/office/2006/encryption\" xmlns:p=\"http://schemas.microsoft.com/office/2006/keyEncryptor/password\" xmlns:c=\"http://schemas.microsoft.com/office/2006/keyEncryptor/certificate\"><keyData \(common) saltValue=\"\(dataSalt.base64EncodedString())\"/><dataIntegrity encryptedHmacKey=\"\(try guardd(hmac, macKey))\" encryptedHmacValue=\"\(try guardd(Data(mac), macValue))\"/><keyEncryptors><keyEncryptor uri=\"http://schemas.microsoft.com/office/2006/keyEncryptor/password\"><p:encryptedKey spinCount=\"100000\" \(common) saltValue=\"\(salt.base64EncodedString())\" encryptedVerifierHashInput=\"\(try seal(verifier, input))\" encryptedVerifierHashValue=\"\(try seal(PasswordHash.digest(verifier, alg)!, value))\" encryptedKeyValue=\"\(try seal(key, wrapped))\"/></keyEncryptor></keyEncryptors></encryption>"
        func text(_ s: String) -> Data { let d = s.data(using: .utf16LittleEndian)!; return le(d.count) + d + Data(count: (4 - d.count % 4) % 4) }; let one = cat(le(1, 2), le(0, 2)), versions = cat(one, one, one)
        let entry = cat(le(1), le(0), text("EncryptedPackage"), text("StrongEncryptionDataSpace")), id = text("{FF9A3F03-56EF-4613-BDD5-5A41C1D07246}")
        let primary = cat(le(8 + id.count), le(1), id, text("Microsoft.Container.EncryptionTransform"), versions, le(0), le(0), le(0), le(4))
        let info = cat(le(4, 2), le(4, 2), le(0x40), Data(xml.utf8)), map = cat(le(8), le(1), le(entry.count + 4), entry), space = cat(le(8), le(1), text("StrongEncryptionTransform"))
        typealias N = Container.Node
        let transform = N("TransformInfo", kids: [N("StrongEncryptionTransform", kids: [N("\u{6}Primary", primary)])]), spaces = N("DataSpaceInfo", kids: [N("StrongEncryptionDataSpace", space)])
        let data = N("\u{6}DataSpaces", kids: [N("Version", cat(text("Microsoft.Container.DataSpaces"), versions)), N("DataSpaceMap", map), spaces, transform])
        return Container.write([N("EncryptionInfo", info), N("EncryptedPackage", package), data])
    }

    /// Compound files: a small file system in one file.
    enum Container {
        final class Node { let name: String, data: Data?, kids: [Node]; var left = -1, right = -1, child = -1, start = -2, id = 0; init(_ n: String, _ d: Data) { name = n; data = d; kids = [] }; init(_ n: String, kids k: [Node]) { name = n; data = nil; kids = k } }
        /// The streams at the top level, by name.
        static func read(_ d: Data) -> [String: Data] {
            let b = [UInt8](d); func u(_ o: Int, _ n: Int = 4) -> Int { o >= 0 && o + n <= b.count ? (0..<n).reduce(0) { $0 | Int(b[o + $1]) << (8 * $1) } : 0 }
            guard b.count > 512, u(30, 2) == 9 || u(30, 2) == 12 else { return [:] }; let size = 1 << u(30, 2), free = 0xFFFFFFFA; var table: [Int] = []
            var lists = (0..<109).map { u(76 + 4 * $0) }, next = u(68), seen = 0; while next < free, seen < 100_000 { let o = (next + 1) * size; lists += (0..<(size / 4 - 1)).map { u(o + 4 * $0) }; next = u(o + size - 4); seen += 1 }
            for s in lists where s < free { let o = (s + 1) * size; guard o + size <= b.count + size else { continue }; for i in 0..<(size / 4) { table.append(u(o + 4 * i)) } }
            func chain(_ s: Int) -> Data { var out = Data(), s = s, n = 0; while s < free, s < table.count, n <= table.count { let o = (s + 1) * size; guard o < b.count else { break }; out.append(contentsOf: b[o..<min(b.count, o + size)]); s = table[s]; n += 1 }; return out }
            let dir = [UInt8](chain(u(48))), small = chain(u(60)).withUnsafeBytes { p in (0..<(p.count / 4)).map { Int(p.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self)) } }
            func e(_ i: Int, _ o: Int, _ n: Int = 4) -> Int { let p = i * 128 + o; return p + n <= dir.count ? (0..<n).reduce(0) { $0 | Int(dir[p + $1]) << (8 * $1) } : 0xFFFFFFFF }
            let root = chain(e(0, 116)); var out: [String: Data] = [:], left = [e(0, 76)], visited = Set<Int>()
            while let i = left.popLast() { guard i < dir.count / 128, visited.insert(i).inserted else { continue }; left += [e(i, 68), e(i, 72)]; guard e(i, 66, 1) == 2 else { continue }
                let n = max(0, min(64, e(i, 64, 2)) - 2), name = String(data: Data(dir[(i * 128)..<(i * 128 + n)]), encoding: .utf16LittleEndian) ?? "", len = e(i, 120)
                if len >= 4096 { out[name] = Data(chain(e(i, 116)).prefix(len)) } else { var s = e(i, 116), v = Data(), k = 0; while s < free, s < small.count, k <= small.count { v.append(contentsOf: root.dropFirst(s * 64).prefix(64)); s = small[s]; k += 1 }; out[name] = Data(v.prefix(len)) } }
            return out
        }
        static func write(_ top: [Node]) -> Data {
            let root = Node("Root Entry", kids: top); var all: [Node] = []
            func number(_ n: Node) { n.id = all.count; all.append(n); n.kids.forEach(number) }; number(root)
            // Names are ordered by length, then letter by letter, in a balanced tree.
            func tree(_ l: ArraySlice<Node>) -> Int { guard !l.isEmpty else { return -1 }; let m = l.startIndex + l.count / 2, n = l[m]; n.left = tree(l[l.startIndex..<m]); n.right = tree(l[(m + 1)..<l.endIndex]); return n.id }
            for n in all { let k = n.kids.sorted { $0.name.utf16.count != $1.name.utf16.count ? $0.name.utf16.count < $1.name.utf16.count : $0.name.uppercased() < $1.name.uppercased() }; n.child = tree(k[...]) }
            var body = Data(), fat: [Int] = [], mini = Data(), miniFat: [Int] = []
            func put(_ d: Data) -> Int { guard !d.isEmpty else { return -2 }; let s = fat.count, n = (d.count + 511) / 512; body.append(cat(d, Data(count: n * 512 - d.count))); for i in 0..<n { fat.append(i == n - 1 ? -2 : s + i + 1) }; return s }
            for n in all { guard let d = n.data else { continue }; if d.count >= 4096 { n.start = put(d) } else if !d.isEmpty { n.start = miniFat.count; let c = (d.count + 63) / 64; mini.append(cat(d, Data(count: c * 64 - d.count))); for i in 0..<c { miniFat.append(i == c - 1 ? -2 : n.start + i + 1) } } }
            func l(_ v: Int) -> Data { le(v & 0xFFFFFFFF) }
            root.start = put(mini); while miniFat.count % 128 != 0 { miniFat.append(-1) }; let miniAt = put(miniFat.reduce(into: Data()) { $0.append(l($1)) }); var dir = Data()
            for n in all {
                var name = n.name.data(using: .utf16LittleEndian)!; let c = name.count + 2, kind: UInt8 = n === root ? 5 : n.data == nil ? 1 : 2, at = n === root || n.data != nil ? n.start : 0, size = n === root ? mini.count : n.data?.count ?? 0; name.append(Data(count: 64 - name.count))
                dir.append(cat(name, le(c, 2), Data([kind, 1]), l(n.left), l(n.right), l(n.child), Data(count: 36), l(at), le(size, 8)))
            }
            while dir.count % 512 != 0 { dir.append(cat(Data(count: 68), l(-1), l(-1), l(-1), Data(count: 48))) }; let dirAt = put(dir)
            // The sector table also covers itself and, for big files, the list of where it is.
            var f = 0, x = 0; while true { let need = (fat.count + f + x + 127) / 128, ext = max(0, (need - 109 + 126) / 127); if need == f, ext == x { break }; f = need; x = ext }
            let first = fat.count; for _ in 0..<f { fat.append(-3) }; for _ in 0..<x { fat.append(-4) }; while fat.count < f * 128 { fat.append(-1) }; let table = fat.reduce(into: Data(capacity: fat.count * 4)) { $0.append(l($1)) }; var ext = Data()
            for i in 0..<x { for j in 0..<127 { let k = 109 + i * 127 + j; ext.append(l(k < f ? first + k : -1)) }; ext.append(l(i == x - 1 ? -2 : first + f + i + 1)) }
            var head = cat(magic, Data(count: 16), le(0x3E, 2), le(3, 2), le(0xFFFE, 2), le(9, 2), le(6, 2), Data(count: 6), le(0), le(f), le(dirAt), le(0), le(4096))
            head.append(cat(l(miniAt), le(miniFat.count / 128), l(x > 0 ? first + f : -2), le(x)))
            for i in 0..<109 { head.append(l(i < f ? first + i : -1)) }; return cat(head, body, table, ext)
        }
    }
}
