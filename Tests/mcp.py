#!/usr/bin/env python3
"""Speaks MCP to the helper, as any MCP app would, and works in the documents open in a running copy of SwiftOffice.
Usage: mcp.py <path of swiftoffice-mcp> [new|old]. The copy must have "Let other assistants work in open documents" on. Makes new untitled documents only."""
import json, subprocess, sys, threading, time
helper, era = sys.argv[1], (sys.argv[2:] or ["new"])[0]
p = subprocess.Popen([helper], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
threading.Timer(float((sys.argv[3:] or ["55"])[0]), p.kill).start()
n, bad = 0, []
M = "io.modelcontextprotocol/"
def ask(method, **params):
    global n; n += 1
    if era == "new": params["_meta"] = {M+"protocolVersion": "2026-07-28", M+"clientCapabilities": {}, M+"clientInfo": {"name": "Test Client", "version": "1"}}
    p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": n, "method": method, "params": params}) + "\n"); p.stdin.flush()
    r = json.loads(p.stdout.readline()); assert r["id"] == n; return r
def tool(name, fails=False, **a):
    r = ask("tools/call", name=name, arguments=a)["result"]; t = r["content"][0]["text"]
    if r["isError"] != fails: bad.append(f"{name}: {t}")
    if era == "new" and r.get("resultType") != "complete": bad.append(name + " has no resultType")
    return t
def expect(what, ok): 
    if not ok: bad.append(what)
if era == "new": expect("discover", ask("server/discover")["result"]["supportedVersions"] == ["2026-07-28"])
else:
    r = ask("initialize", protocolVersion="2025-06-18", capabilities={}, clientInfo={"name": "Older Client", "version": "1"}); expect("version", r["result"]["protocolVersion"] == "2025-06-18")
    p.stdin.write('{"jsonrpc":"2.0","method":"notifications/initialized"}\n')
tools = ask("tools/list")["result"]["tools"]; expect("tools", len(tools) == 17 and all(t["inputSchema"]["type"] == "object" for t in tools))
print(tool("list_documents")[:300])
if bad: print("\n".join(bad)); p.kill(); sys.exit(1)
d = json.loads(tool("new_document", kind="presentation"))["id"]
for i in range(3): tool("add_slide", document=d, title=f"Slide about topic {i+1}", bullets=["First point", "Second point"], notes="Say this")
expect("slides", "Slide about topic 3" in tool("read_document", document=d)); tool("undo", document=d); expect("undo", "topic 3" not in tool("read_document", document=d))
expect("wrong kind", "does not work" in tool("write_cells", True, document=d, start="A1", values=[["x"]]))
s = json.loads(tool("new_document", kind="spreadsheet"))["id"]
tool("write_cells", document=s, start="A1", values=[["Month", "Sales"], ["Jan", "120"], ["Feb", "150"], ["Mar", "90"], ["Total", "=SUM(B2:B4)"]]); tool("format_cells", document=s, range="A1:B1", bold=True, fill="#DDEBF7"); tool("add_chart", document=s, range="A1:B4", type="column")
expect("sum", "Total\t360" in tool("read_document", document=s)); expect("calculate", json.loads(tool("calculate", document=s, formula="=MAX(B2:B4)"))["value"] == "150")
w = json.loads(tool("new_document", kind="document"))["id"]
tool("replace_paragraphs", document=w, **{"from": 0}, paragraphs=[{"text": "Quarterly report", "style": "Heading 1"}, {"text": "Sales **rose** in February."}, {"text": "New customers", "list": "bullet"}]); tool("insert_table", document=w, rows=[["Month", "Sales", "Change"], ["Jan", "120", ""], ["Feb", "150", "+30"]])
expect("table", "| Feb | 150 | +30 |" in tool("read_document", document=w)); expect("bad value", "must be" in tool("format_paragraphs", True, document=w, **{"from": "x"})); tool("read_document", True, document="doc-999")
p.stdin.close(); p.wait(); print(f"{era}: {n} requests,", "all right" if not bad else "WRONG:\n" + "\n".join(bad)); sys.exit(bool(bad))
