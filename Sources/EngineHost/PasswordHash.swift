import CommonCrypto
import Foundation

public enum PasswordHash {
    public static func digest(_ d: Data, _ alg: String) -> Data? {
        func run(_ n: Int32, _ f: (UnsafeRawPointer?, CC_LONG, UnsafeMutablePointer<UInt8>?) -> UnsafeMutablePointer<UInt8>?) -> Data { var out = [UInt8](repeating: 0, count: Int(n)); d.withUnsafeBytes { _ = f($0.baseAddress, CC_LONG(d.count), &out) }; return Data(out) }
        switch alg.uppercased().filter({ $0.isLetter || $0.isNumber }) {
        case "SHA512": return run(CC_SHA512_DIGEST_LENGTH, CC_SHA512); case "SHA384": return run(CC_SHA384_DIGEST_LENGTH, CC_SHA384); case "SHA256": return run(CC_SHA256_DIGEST_LENGTH, CC_SHA256); case "SHA1": return run(CC_SHA1_DIGEST_LENGTH, CC_SHA1)
        default: return nil }
    }
    /// `counterFirst` is how encrypted files do it; protected sheets put the counter after the hash.
    public static func make(_ password: String, salt: Data, spin: Int, _ alg: String, counterFirst: Bool = false) -> Data? {
        guard spin >= 0, spin <= 10_000_000, var h = digest(salt + (password.data(using: .utf16LittleEndian) ?? Data()), alg) else { return nil }
        for i in 0..<spin { let n = withUnsafeBytes(of: UInt32(i).littleEndian) { Data($0) }; h = digest(counterFirst ? n + h : h + n, alg)! }
        return h
    }
}
