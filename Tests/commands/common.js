var out = [], bad = 0, S = function () { return JSON.parse(__qoState()); };
// expect: "edit" the command must change the document and undo cleanly; "view" it only has to run.
function t(name, value, expect, setup) {
	var label = name + "(" + JSON.stringify(value) + ")", undos = 0;
	try {
		if (setup) setup();
		var a = S().edits; __qoCommand(name, value === undefined ? null : value); var s = S(), b = s.edits;
		var msg = s.error ? "ENGINE ERROR " + s.error : expect === "edit" && a === b ? "NO CHANGE" : "ok";
		if (msg !== "ok") bad++; if (msg !== "ok") out.push(msg + "  " + label);
		if (expect === "edit" && a !== b) { if (!s.undo) { bad++; out.push("UNDO NOT OFFERED  " + label); } while (S().edits !== a && undos++ < 6) __qoCommand("undo"); if (!S().redo) { bad++; out.push("REDO NOT OFFERED  " + label); } if (S().edits !== a) { out.push("UNDO LEFT CHANGES  " + label); bad++; } }
	} catch (e) { bad++; out.push("THREW  " + label + "  " + e + " @" + String(e.stack || "").split("\n").slice(0, 3).join(" < ")); }
	tested++;
}
var tested = 0;
var A = function (n, v) { var r = JSON.parse(__qoAgent(n, JSON.stringify(v || {}))); return r; };
function agent(name, value, check) {
	tested++; var a = S().edits, before = check ? JSON.stringify(A("read", check.read).result.text) : "", r = A(name, value); if (!r.ok) { bad++; out.push("AGENT " + name + ": " + r.error); return; }
	var after = JSON.stringify(A("read", check.read).result.text); if (check.has && after.indexOf(check.has) < 0) { bad++; out.push("AGENT " + name + " LEFT " + after.slice(0, 500)); }
	__qoCommand("undo"); var back = JSON.stringify(A("read", check.read).result.text); if (back !== before) { bad++; out.push("AGENT " + name + " IS MORE THAN ONE UNDO"); }
}

function finish() { return tested + " commands, " + bad + " problems\n" + out.join("\n"); }
