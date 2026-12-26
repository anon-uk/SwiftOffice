"""Read ONLYOFFICE .pro files without Qt: a small evaluator for the qmake subset they use."""
import os, re

class Pro:
    def __init__(self, path, config):
        self.vars = {"CONFIG": list(config)}
        self.seen = set()
        self.load(os.path.abspath(path))

    def expand(self, text, pwd):
        def sub(m):
            n = m.group(1) or m.group(2)
            return pwd.replace(" ", "\x01") if n in ("PWD", "_PRO_FILE_PWD_") else " ".join(v.replace(" ", "\x01") for v in self.vars.get(n, []))
        return re.sub(r"\$\$(?:\{(\w+)\}|(\w+))", sub, text)

    def true(self, cond):
        ok = True
        for part in re.split(r":(?![^(]*\))", cond):
            alts = []
            for p in part.split("|"):
                p = p.strip(); neg = p.startswith("!"); p = p.lstrip("!")
                alts.append((not neg) if p in self.vars["CONFIG"] else (neg if re.fullmatch(r"\w+", p) else False))
            ok = ok and any(alts)
        return ok

    def load(self, path):
        if path in self.seen or not os.path.exists(path): return
        self.seen.add(path); pwd = os.path.dirname(path)
        text = "\n".join(re.sub(r"(?<!\$)#.*", "", l) for l in open(path, encoding="utf-8", errors="replace").read().splitlines())
        # Comment lines inside a continued list must not end it.
        lines = []; buf = ""
        for l in text.split("\n"):
            s = l.strip()
            if buf and not s: continue
            if s.endswith("\\"): buf += s[:-1] + " "; continue
            lines.append(buf + s); buf = ""
        lines.append(buf)
        stack = []; last = False      # stack of (active, branch_taken)
        for s in lines:
            s = s.strip()
            while s.startswith("}"):
                act, last = stack.pop() if stack else (True, True); s = s[1:].strip()
            if not s: continue
            active = all(a for a, _ in stack)
            m = re.fullmatch(r"(.*?)\{(.*)", s)
            if m and "=" not in m.group(1):
                c = m.group(1).strip().rstrip(":")
                if c.startswith("else"):
                    c = c[4:].strip(": "); t = not last and (not c or self.true(c)); t_all = last or t
                elif c.startswith("define"): t = False; t_all = True
                else: t = self.true(c); t_all = t
                rest = m.group(2).strip()
                if rest.endswith("}"):
                    if active and t: self.stmt(rest[:-1].strip(), pwd)
                    last = t_all
                else:
                    stack.append((t, t_all))
                    if rest and active and t: self.stmt(rest, pwd)
                continue
            if active: self.stmt(s, pwd)

    def stmt(self, s, pwd):
        m = re.match(r"^(?:([^=]*?):)?\s*(include\((.*)\)|(\w+)\s*(\+=|-=|\*=|=)\s*(.*))$", s)
        if not m or (m.group(1) and not self.true(m.group(1))): return
        if m.group(3) is not None:
            return self.load(os.path.normpath(os.path.join(pwd, self.expand(m.group(3), pwd).strip().replace("\x01", " "))))
        name, op, vals = m.group(4), m.group(5), self.expand(m.group(6), pwd).split()
        vals = [v.replace("\x01", " ") for v in vals]
        if name in ("SOURCES", "INCLUDEPATH", "OBJECTIVE_SOURCES"):
            vals = [os.path.normpath(v if os.path.isabs(v) else os.path.join(pwd, v)) for v in vals]
        cur = self.vars.setdefault(name, [])
        if op == "=": self.vars[name] = vals
        elif op == "-=": self.vars[name] = [v for v in cur if v not in vals]
        else: cur += [v for v in vals if v not in cur or op == "+="]
