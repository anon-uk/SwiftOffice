"""Puts Visual Basic modules into an Office file, written from [MS-OVBA] and [MS-CFB]: vba.py in.xlsx out.xlsm Name=source.bas ..."""
import re, struct, sys, zipfile
def compress(d):
    out = b"\x01"
    for i in range(0, len(d), 4096):
        c = d[i:i+4096]
        if len(c) == 4096: out += struct.pack("<H", 0x3FFF) + c; continue
        t = b"".join(b"\0" + c[k:k+8] for k in range(0, len(c), 8)); out += struct.pack("<H", 0xB000 | (len(t) + 2 - 3)) + t
    return out
def rec(i, d): return struct.pack("<HI", i, len(d)) + d
def project(mods, doc):
    dirs = rec(1, struct.pack("<I", 1)) + rec(2, struct.pack("<I", 0x409)) + rec(0x14, struct.pack("<I", 0x409)) + rec(3, struct.pack("<H", 1252)) + rec(4, b"VBAProject") + rec(5, b"") + rec(0x40, b"") + rec(6, b"") + rec(0x3D, b"") + rec(7, struct.pack("<I", 0)) + rec(8, struct.pack("<I", 0)) + struct.pack("<HIIH", 9, 4, 1, 1) + rec(0x0C, b"") + rec(0x3C, b"")
    dirs += rec(0x0F, struct.pack("<H", len(mods))) + rec(0x13, struct.pack("<H", 0xFFFF)); streams = {}; text = 'ID="{00000000-0000-0000-0000-000000000000}"\r\n'
    for n, src in mods:
        b, u = n.encode("cp1252"), n.encode("utf-16le"); isdoc = n in doc
        dirs += rec(0x19, b) + rec(0x47, u) + rec(0x1A, b) + rec(0x32, u) + rec(0x1C, b"") + rec(0x48, b"") + rec(0x31, struct.pack("<I", 0)) + rec(0x1E, struct.pack("<I", 0)) + rec(0x2C, struct.pack("<H", 0xFFFF)) + rec(0x22 if isdoc else 0x21, b"") + rec(0x2B, b"")
        streams[n] = compress(('Attribute VB_Name = "%s"\r\n' % n + src.replace("\r\n", "\n").replace("\n", "\r\n")).encode("cp1252")); text += ("Document=%s/&H00000000\r\n" if isdoc else "Module=%s\r\n") % n
    streams["dir"] = compress(dirs + rec(0x10, b"")); streams["_VBA_PROJECT"] = b"\xCC\x61\xFF\xFF\x00\x00\x00"
    text += 'Name="VBAProject"\r\nHelpContextID="0"\r\nVersionCompatible32="393222000"\r\nCMG="0000"\r\nDPB="0000"\r\nGC="0000"\r\n\r\n[Host Extender Info]\r\n&H00000001={3832D640-CF90-11CF-8E43-00A0C911005A};VBE;&H00000000\r\n'
    return cfb({"VBA": streams, "PROJECT": text.encode("cp1252")})
def cfb(tree):
    nodes = [["Root Entry", 5, b"", []]]
    def add(t, parent):
        for n, v in t.items(): nodes.append([n, 1 if isinstance(v, dict) else 2, b"" if isinstance(v, dict) else v, []]); i = len(nodes) - 1; nodes[parent][3].append(i); isinstance(v, dict) and add(v, i)
    add(tree, 0); body = b""; fat = []; mini = b""; mfat = []; start = {}
    def chain(table, n, base):
        for k in range(n): table.append(base + k + 1 if k + 1 < n else 0xFFFFFFFE)
    for i, (n, k, d, _) in enumerate(nodes):
        if k != 2: continue
        if not d: start[i] = 0xFFFFFFFE; continue
        if len(d) < 4096: start[i] = len(mfat); c = (len(d) + 63) // 64; chain(mfat, c, len(mfat)); mini += d.ljust(c * 64, b"\0")
        else: start[i] = len(fat); c = (len(d) + 511) // 512; chain(fat, c, len(fat)); body += d.ljust(c * 512, b"\0")
    def put(d):
        nonlocal body; s = len(fat); c = max(1, (len(d) + 511) // 512); chain(fat, c, s); body += d.ljust(c * 512, b"\0"); return s, c
    ms, _ = put(mini); mf, mc = put(struct.pack("<%dI" % len(mfat), *mfat).ljust(((len(mfat) * 4 + 511) // 512) * 512, b"\xFF"))
    right = {}; child = {}
    for i, x in enumerate(nodes):
        kids = sorted(x[3], key=lambda j: (len(nodes[j][0]), nodes[j][0].upper())); child[i] = kids[0] if kids else 0xFFFFFFFF
        for a, b in zip(kids, kids[1:]): right[a] = b
    ds = b""
    for i, (n, k, d, _) in enumerate(nodes):
        u = n.encode("utf-16le"); ds += u.ljust(64, b"\0") + struct.pack("<HBBIII", len(u) + 2, k, 1, 0xFFFFFFFF, right.get(i, 0xFFFFFFFF), child[i]) + b"\0" * 36 + struct.pack("<IQ", ms if i == 0 else start.get(i, 0), len(mini) if i == 0 else len(d))
    while len(ds) % 512: ds += b"\0" * 64 + struct.pack("<HBBIII", 0, 0, 0, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF) + b"\0" * 48
    dd, _ = put(ds); f = len(fat); n = 1
    while (f + n) * 4 > n * 512: n += 1
    fat += [0xFFFFFFFD] * n; table = struct.pack("<%dI" % len(fat), *fat).ljust(n * 512, b"\xFF")
    head = bytes.fromhex("D0CF11E0A1B11AE1") + b"\0" * 16 + struct.pack("<HHHHH", 0x3E, 3, 0xFFFE, 9, 6) + b"\0" * 6 + struct.pack("<IIIIIIIII", 0, n, dd, 0, 4096, mf, mc, 0xFFFFFFFE, 0) + struct.pack("<109I", *([f + k for k in range(n)] + [0xFFFFFFFF] * (109 - n)))
    return head + body + table
if __name__ == "__main__":
    src, out = sys.argv[1:3]; z = zipfile.ZipFile(src); o = zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED); e = out[-4:]; top, main, kind = {"xlsm": ("xl", "workbook", "ms-excel.sheet"), "docm": ("word", "document", "ms-word.document"), "pptm": ("ppt", "presentation", "ms-powerpoint.presentation")}[e]
    mods = [(a.split("=", 1)[0], open(a.split("=", 1)[1]).read()) for a in sys.argv[3:]]
    for n in z.namelist():
        d = z.read(n)
        if n == "[Content_Types].xml":
            t = re.sub(r'(PartName="/%s/%s.xml"\s+ContentType=")[^"]*' % (top, main), r"\1application/vnd.%s.macroEnabled.main+xml" % kind, d.decode()); d = t.replace("</Types>", '<Override PartName="/%s/vbaProject.bin" ContentType="application/vnd.ms-office.vbaProject"/></Types>' % top).encode()
        if n == "%s/_rels/%s.xml.rels" % (top, main): d = d.decode().replace("</Relationships>", '<Relationship Id="rIdVba" Type="http://schemas.microsoft.com/office/2006/relationships/vbaProject" Target="vbaProject.bin"/></Relationships>').encode()
        o.writestr(n, d)
    o.writestr(top + "/vbaProject.bin", project(mods, ("ThisWorkbook", "ThisDocument", "Sheet1"))); o.close()
