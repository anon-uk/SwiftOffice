"""Opens a file encrypted by SwiftOffice with nothing of SwiftOffice's: encryption.py password file…  Uses hashlib and the openssl tool."""
import base64, hashlib, hmac, re, struct, subprocess, sys
def aes(data, key, iv): return subprocess.run(["openssl", "enc", "-d", f"-aes-{len(key) * 8}-cbc", "-nopad", "-K", key.hex(), "-iv", iv.hex()], input=data, capture_output=True, check=True).stdout
def container(b):
    u = lambda o: struct.unpack_from("<I", b, o)[0]; size = 1 << struct.unpack_from("<H", b, 30)[0]; sector = lambda n: b[(n + 1) * size:(n + 2) * size]
    difat = [u(76 + 4 * i) for i in range(109)]; n = u(68)
    while n < 0xFFFFFFFA: s = sector(n); v = struct.unpack(f"<{size // 4}I", s); difat += v[:-1]; n = v[-1]
    fat = [x for d in difat if d < 0xFFFFFFFA for x in struct.unpack(f"<{size // 4}I", sector(d))]
    def chain(n):
        out = []
        while n < 0xFFFFFFFA: out.append(sector(n)); n = fat[n]
        return b"".join(out)
    d = chain(u(48)); m = chain(u(60)); mini = struct.unpack(f"<{len(m) // 4}I", m); out = {}; root = None
    for i in range(0, len(d), 128):
        e = d[i:i + 128]; n = struct.unpack_from("<H", e, 64)[0]; name = e[:max(0, n - 2)].decode("utf-16le"); start, length = struct.unpack_from("<IQ", e, 116)
        if e[66] == 5: root = chain(start)
        if e[66] == 2:
            if length >= 4096: out[name] = chain(start)[:length]
            else:
                p = []
                while start < 0xFFFFFFFA and length: p.append(root[start * 64:start * 64 + 64]); start = mini[start]
                out[name] = b"".join(p)[:length]
    return out
def opens(path, password):
    c = container(open(path, "rb").read()); info, pack = c["EncryptionInfo"], c["EncryptedPackage"]; assert info[:8] == bytes([4, 0, 4, 0, 0x40, 0, 0, 0]); x = info[8:].decode()
    get = lambda tag, a: re.search(rf"<{tag}\b[^>]*\b{a}=\"([^\"]*)\"", x)[1]; b64 = lambda t, a: base64.b64decode(get(t, a)); H = lambda d: hashlib.sha512(d).digest(); salt = b64("p:encryptedKey", "saltValue"); h = H(salt + password.encode("utf-16le"))
    for i in range(int(get("p:encryptedKey", "spinCount"))): h = H(struct.pack("<I", i) + h)
    part = lambda a, block: aes(b64("p:encryptedKey", a), H(h + bytes.fromhex(block))[:32], salt); v = part("encryptedVerifierHashInput", "fea7d2763b4b9e79")[:16]
    if H(v) != part("encryptedVerifierHashValue", "d7aa0f6d3061344e")[:64]: return None
    key = part("encryptedKeyValue", "146e0be7abacd0d6")[:32]; ks = b64("keyData", "saltValue"); iv = lambda s: H(ks + s)[:16]
    mac = aes(b64("dataIntegrity", "encryptedHmacKey"), key, iv(bytes.fromhex("5fb2ad010cb9e1f6")))[:64]; want = aes(b64("dataIntegrity", "encryptedHmacValue"), key, iv(bytes.fromhex("a0677f02b22c8433")))[:64]
    assert hmac.new(mac, pack, hashlib.sha512).digest() == want, "integrity value"; size = struct.unpack_from("<Q", pack)[0]; body = pack[8:]
    assert set(c) >= {"Version", "DataSpaceMap", "StrongEncryptionDataSpace", "\x06Primary"}, "data spaces"
    return b"".join(aes(body[i:i + 4096], key, iv(struct.pack("<I", i // 4096))) for i in range(0, len(body), 4096))[:size]
bad = 0
for f in sys.argv[2:]:
    try: d = opens(f, sys.argv[1]); ok = d is not None and d[:2] == b"PK" and b"[Content_Types].xml" in d and opens(f, "wrong") is None
    except Exception as e: ok = False; print(type(e).__name__, e)
    bad += not ok; print("ok    " if ok else "FAILED", f.split("/")[-1])
sys.exit(bad)
