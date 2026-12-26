"""Check saved Office files strictly: every part parses, every relationship leads somewhere, every 3-D model is a sound GLB."""
import json, posixpath, re, struct, sys, zipfile
import xml.dom.minidom as dom
def glb(g):
    mg, v, ln = struct.unpack("<4sII", g[:12]); jl, jt = struct.unpack("<I4s", g[12:20]); j = json.loads(g[20:20+jl]); bl, bt = struct.unpack("<I4s", g[20+jl:28+jl])
    ok = mg == b"glTF" and v == 2 and ln == len(g) == 28+jl+bl and jt == b"JSON" and bt == b"BIN\0" and bl == j["buffers"][0]["byteLength"]
    for a in j["accessors"]:
        w = j["bufferViews"][a["bufferView"]]; n = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]*4*a["count"]; ok &= n == w["byteLength"] and w["byteOffset"] % 4 == 0 and w["byteOffset"]+n <= bl
    for q in j["meshes"][0]["primitives"]:
        a = j["accessors"][q["indices"]]; w = j["bufferViews"][a["bufferView"]]; ok &= max(struct.unpack("<%dI" % a["count"], g[28+jl+w["byteOffset"]:][:w["byteLength"]])) < j["accessors"][q["attributes"]["POSITION"]]["count"]
    return ok
bad = 0
for f in sys.argv[1:]:
    z = zipfile.ZipFile(f); names = set(z.namelist()); wrong = []
    for n in names:
        if n.endswith((".xml", ".rels")):
            try: dom.parseString(z.read(n))
            except Exception as e: wrong.append("%s: %s" % (n, e))
        if n.endswith(".rels"):
            base = posixpath.dirname(posixpath.dirname(n)); text = z.read(n).decode(); ids = []
            for r in re.findall(r"<Relationship\b[^>]*>", text):
                ids.append(re.search(r'\bId="([^"]*)"', r)[1]); t = re.search(r'Target="([^"]*)"', r)[1]
                if "External" not in r and (t[1:] if t[0] == "/" else posixpath.normpath(posixpath.join(base, t))) not in names: wrong.append("%s leads to missing %s" % (n, t))
            if len(ids) != len(set(ids)): wrong.append("%s repeats an id" % n)
            part = posixpath.join(base, posixpath.basename(n)[:-5])
            if part in names:
                for i in set(re.findall(r'r:(?:embed|link|id)="([^"]+)"', z.read(part).decode("utf-8", "replace"))) - set(ids): wrong.append("%s uses unknown %s" % (part, i))
        if n.endswith(".glb") and not glb(z.read(n)): wrong.append(n + " is not a sound model")
    print("ok    " if not wrong else "FAILED", f.split("/")[-1], "" if not wrong else wrong[:4]); bad += bool(wrong)
sys.exit(bad)
