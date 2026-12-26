#!/usr/bin/env python3
"""Remove comments and indentation from an engine bundle, and write it in plain ASCII.

usage: strip-js.py in.js out.js
JavaScriptCore keeps a script's source in memory while it is in use, at two bytes a character if any
character is outside Latin-1. The first licence notice is kept. Line breaks are kept, so meaning cannot change.
"""
import re, sys

TOKEN = re.compile(r'''(?P<c>//[^\n]*|/\*.*?\*/)|(?P<s>"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|(?P<n>[\s\ufeff]+)|(?P<w>[\w$]+)|(?P<t>`)|(?P<d>/)|(?P<p>[^\s\ufeff\w$/"'`]+)''', re.S)
REGEX = re.compile(r'/(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\[\n])+/[a-z]*')
BEFORE_REGEX = {"return", "typeof", "case", "in", "of", "delete", "void", "throw", "new", "else", "do", "instanceof"}

def ascii_(s):
    return s if s.isascii() else re.sub(r"[^\x00-\x7f]", lambda m: "".join("\\u%04x" % u for u in memoryview(m.group().encode("utf-16-le")).cast("H")), s)

def template_end(s, i):
    """Index just past the template literal that starts at i."""
    i += 1
    while s[i] != "`":
        if s[i] == "\\": i += 2
        elif s.startswith("${", i):
            depth, i = 1, i + 2
            while depth:
                ch = s[i]
                if ch == "`": i = template_end(s, i); continue
                if ch in "\"'": i = string_end(s, i); continue
                depth += (ch == "{") - (ch == "}"); i += 1
        else: i += 1
    return i + 1

def string_end(s, i):
    q = s[i]; i += 1
    while s[i] != q: i += 2 if s[i] == "\\" else 1
    return i + 1

def strip(s):
    out, i, n, last, licence = [], 0, len(s), "", True
    put = out.append
    while i < n:
        m = TOKEN.match(s, i); k, v = m.lastgroup, m.group()
        if k == "c":
            i = m.end()
            if licence and v.startswith("/*") and "Ascensio" in v: put(ascii_(v) + "\n"); licence = False
            elif v.startswith("/*"):
                nl = "\n" in v
                if out and out[-1] in ("\n", " "):
                    if nl: out[-1] = "\n"
                else: put("\n" if nl else " ")
            continue
        if k == "n":
            i = m.end(); nl = "\n" in v
            if out and out[-1] in ("\n", " "):
                if nl: out[-1] = "\n"
            else: put("\n" if nl else " ")
            continue
        if k == "d":
            regex = not last or last in BEFORE_REGEX or (last[-1] in "(,=:[!&|?{};+-*%~^<>" )
            r = REGEX.match(s, i) if regex else None
            if r: put(ascii_(r.group())); i = r.end(); last = ")"; continue
        if k == "t": e = template_end(s, i); put(ascii_(s[i:e])); i = e; last = ")"; continue
        put(ascii_(v)); i = m.end(); last = v if k != "s" else ")"
    return "".join(out)

if __name__ == "__main__":
    src = open(sys.argv[1], encoding="utf-8").read()
    out = strip(src); open(sys.argv[2], "w", encoding="ascii").write(out)
    print(f"{sys.argv[2].rsplit('/', 2)[-2]}/{sys.argv[2].rsplit('/', 1)[-1]}: {len(src) / 1e6:.1f} -> {len(out) / 1e6:.1f} MB")
