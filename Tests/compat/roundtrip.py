#!/usr/bin/env python3
"""Open and save Word files with SwiftOffice's engine, and list what changed.

usage: roundtrip.py file.docx ...      (works on copies; the files are never written)
Compares the text, then each property that occurs in the original. Values that mean the same are treated as equal.
"""
import collections, os, re, shutil, subprocess, sys, tempfile, zipfile
import xml.etree.ElementTree as ET
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
W = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"
SKIP = {"rsid", "rsidR", "rsidDel", "rsidP", "rsidRDefault", "rsidRPr", "rsidTr", "paraId", "textId"}
# Written differently, or only when they differ from the default.
SAME = {"proofErr", "lastRenderedPageBreak", "bookmarkStart", "bookmarkEnd", "rtl", "tblGridChange", "noProof", "lang"}

def short(q): return q.split("}")[-1]
def number(v):
    if re.fullmatch(r"-?\d+\.\d+", v): return str(round(float(v)))
    return {"1": "on", "true": "on", "0": "off", "false": "off"}.get(v, v.lower())

def props(root):
    """Every property with its value, counted by how many characters of text it applies to is too strict; count uses."""
    out = collections.Counter()
    for e in root.iter():
        t = short(e.tag)
        if t in SAME or t in ("t", "r", "p", "document", "body"): continue
        for k, v in e.attrib.items():
            if short(k) in SKIP: continue
            out[f"{t}@{short(k)}={number(v)[:60]}"] += 1
        if not e.attrib and len(e) == 0: out[f"{t}=on"] += 1
    return out

def text(root):
    lines = []
    for p in root.iter(W + "p"):
        lines.append("".join(x.text or "" if short(x.tag) == "t" else "\t" if short(x.tag) == "tab" and "val" not in {short(k) for k in x.attrib} else "\n" if short(x.tag) == "br" else "" for x in p.iter()))
    return lines

def effective(z):
    """The run formatting of each stretch of text, after merging equal neighbours."""
    root = ET.fromstring(z.read("word/document.xml")); out = []
    for r in root.iter(W + "r"):
        s = "".join(x.text or "" for x in r.iter(W + "t"))
        if not s: continue
        pr = r.find(W + "rPr"); f = {}
        for e in (pr if pr is not None else []):
            n = short(e.tag)
            if n in SAME or n in ("bCs", "iCs", "szCs"): continue
            a = {short(k): number(v) for k, v in e.attrib.items()}
            if n == "rFonts": a = {"ascii": a.get("ascii", a.get("asciitheme", "")).lower()}
            v = a.get("val", "on") if set(a) <= {"val"} else ",".join(f"{k}={x}" for k, x in sorted(a.items()) if not (n == "shd" and k in ("color", "val")))
            if v in ("off", "none", "baseline") or (n, v) in (("spacing", "off"), ("shd", "fill=auto")): continue
            f[n] = v
        if out and out[-1][1] == f: out[-1][0] += s
        else: out.append([s, f])
    return out

def main(files):
    bad = 0; tmp = tempfile.mkdtemp(prefix="so-round-")
    script = os.path.join(tmp, "save.js"); open(script, "w").write("'ok'")
    for f in files:
        name = os.path.basename(f); copy = os.path.join(tmp, "in-" + re.sub(r"[^\w.]", "_", name)); shutil.copy(f, copy)
        r = subprocess.run([ROOT + "/Scripts/probe.sh", copy], env={**os.environ, "QO_EVAL": script, "QO_OUT": tmp}, capture_output=True, text=True)
        saved = os.path.join(tmp, "saved-" + os.path.basename(copy)); print("==", name)
        if not os.path.exists(saved): print("   could not be saved:", r.stdout[-400:]); bad += 1; continue
        a, b = zipfile.ZipFile(copy), zipfile.ZipFile(saved); ta, tb = (text(ET.fromstring(z.read("word/document.xml"))) for z in (a, b))
        if ta != tb:
            bad += 1; print(f"   TEXT CHANGED: {len(ta)} -> {len(tb)} paragraphs")
            for i, (x, y) in enumerate(zip(ta, tb)):
                if x != y: print(f"     paragraph {i + 1}: {x[:80]!r} -> {y[:80]!r}"); break
        else: print(f"   text identical ({len(ta)} paragraphs)")
        ea, eb = effective(a), effective(b); ca = "".join(s for s, _ in ea); 
        def at(e):
            m = []
            for s, g in e: m += [g] * len(s)
            return m
        ma, mb = at(ea), at(eb)
        if len(ma) == len(mb):
            d = collections.Counter()
            for x, y in zip(ma, mb):
                for k in set(x) | set(y):
                    if x.get(k) != y.get(k): d[(k, x.get(k), y.get(k))] += 1
            print("   character formatting identical" if not d else "   character formatting that differs:")
            for (k, x, y), n in d.most_common(12): print(f"     {k}: {x} -> {y}  ({n} characters)")
        pa, pb = (props(ET.fromstring(z.read("word/document.xml"))) for z in (a, b))
        lost = [(k, n) for k, n in pa.items() if k not in pb]
        print(f"   {len(pa)} kinds of property, {len(lost)} not found after saving"); [print(f"     {k}  x{n}") for k, n in sorted(lost, key=lambda x: -x[1])[:40]]
        gone = sorted({re.sub(r"\d+", "N", n) for n in a.namelist()} - {re.sub(r"\d+", "N", n) for n in b.namelist()}); print("   parts gone:", ", ".join(gone) or "none")
    shutil.rmtree(tmp, ignore_errors=True); return 1 if bad else 0
if __name__ == "__main__": sys.exit(main(sys.argv[1:]))
