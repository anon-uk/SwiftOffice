"""Report which probes of a compatibility fixture are missing from saved packages.
usage: check.py word|excel|powerpoint saved-file [more-saved-files...]   (one column per file)"""
import os, re, sys, zipfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))


def text(path):
    out = []
    with zipfile.ZipFile(path) as z:
        for n in z.namelist():
            out.append(f"\n@@{n}\n" + (z.read(n).decode("utf-8", "replace") if n.endswith((".xml", ".rels", ".vml", ".svg")) else ""))
    return "".join(out)


def probes(kind):
    if kind == "word":
        import word_cases as w
        return ([(n, r) for n, _, want in w.C for r in want] + [(n, r) for n, rs in w.PARTS.items() for r in rs] +
                [("settings " + k, "<(w|m|w14|w15):" + k.split()[0] + "[ />]") for k in w.SET] + [("compat " + k, f"<w:{k}[ />]") for k in w.COMPAT] + [("compatSetting " + k, f'w:name="{k}"') for k in w.CSET])
    m = __import__(kind + "_cases")
    return [(n, r) for n, rs in m.PROBES for r in rs]


if __name__ == "__main__":
    ps = probes(sys.argv[1]); texts = [text(f) for f in sys.argv[2:]]; lost = 0
    for n, r in ps:
        got = [bool(re.search(r, t, re.S)) for t in texts]
        if not all(got): lost += 1; print(" ".join("ok  " if g else "LOST" for g in got), n, "|", r)
    print(f"{lost} of {len(ps)} probes lost in at least one column")
