// SwiftOffice: runs Visual Basic macros that came with a file. The language follows [MS-VBAL]; the objects are those macros use most,
// carried out through the engine's own interface. Nothing here can reach files, other programs or the network.
(function (g) {
	"use strict";
	var kind = native.GetEditorType(), isCell = kind === "spreadsheet", isWord = kind === "document", isSlide = kind === "presentation";
	var NULL = { vbNull: true }, MISSING = { missing: true };
	function Err(n, d) { this.number = n; this.message = d; } Err.prototype.toString = function () { return this.message; };
	var texts = { 5: "Invalid procedure call or argument", 6: "Overflow", 9: "Subscript out of range", 11: "Division by zero", 13: "Type mismatch", 91: "Object variable not set", 94: "Invalid use of Null", 424: "Object required", 438: "Object doesn't support this property or method", 449: "Argument not optional", 450: "Wrong number of arguments", 457: "This key is already associated with an element of this collection" };
	function fail(n, more) { throw new Err(n, (texts[n] || "Application-defined or object-defined error") + (more ? ": " + more : "")); }
	function Day(n) { this.n = n; } // a date, counted in days from 30 December 1899
	function Arr(dims) { this.dims = dims; this.data = []; } // dims: [[low, high], ...]; empty until ReDim
	Arr.prototype.at = function (ix) { if (ix.length !== this.dims.length) fail(9); var k = 0; for (var i = 0; i < ix.length; i++) { var d = this.dims[i], n = Math.round(num(ix[i])); if (n < d[0] || n > d[1]) fail(9); k = k * (d[1] - d[0] + 1) + n - d[0]; } return k; };
	Arr.prototype.size = function () { return this.dims.reduce(function (a, d) { return a * (d[1] - d[0] + 1); }, this.dims.length ? 1 : 0); };
	function list(l, low) { low = low || 0; var a = new Arr([[low, low + l.length - 1]]); a.data = l.slice(); return a; }

	// --- values ---
	function isObj(v) { return v instanceof Thing; }
	function plain(v) { if (isObj(v)) { if (!v.dflt) fail(438); return plain(v.dflt()); } return v; }
	function dateParts(n) { var t = Math.round((n - 25569) * 86400000); return new Date(t); }
	function serial(y, m, d, h, i, s) { return Date.UTC(y < 100 && y >= 0 ? (y < 30 ? 2000 + y : 1900 + y) : y, m - 1, d, h || 0, i || 0, s || 0) / 86400000 + 25569; }
	function readDate(s) {
		s = String(s).trim(); var m = /^(\d{1,4})[\/\-.](\d{1,2})[\/\-.](\d{1,4})(?:\s+(.*))?$/.exec(s), day = 0, rest = s, names = "jan feb mar apr may jun jul aug sep oct nov dec".split(" ");
		if (m) { day = m[1].length === 4 ? serial(+m[1], +m[2], +m[3]) : +m[1] > 12 ? serial(+m[3], +m[2], +m[1]) : serial(+m[3], +m[1], +m[2]); rest = m[4] || ""; if (+m[2] > 31 || (m[1].length === 4 && +m[2] > 12)) return null; }
		else if ((m = /^(?:(\d{1,2})\s+)?([a-z]{3,9})\.?\s*(\d{1,2})?,?\s+(\d{4})(?:\s+(.*))?$/i.exec(s)) && names.indexOf(m[2].slice(0, 3).toLowerCase()) >= 0) { day = serial(+m[4], names.indexOf(m[2].slice(0, 3).toLowerCase()) + 1, +(m[1] || m[3] || 1)); rest = m[5] || ""; }
		if (rest) { var t = /^(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([ap]m)?$/i.exec(rest); if (!t) return null; var h = +t[1]; if (t[4]) h = h % 12 + (/p/i.test(t[4]) ? 12 : 0); day += (h * 3600 + +t[2] * 60 + +(t[3] || 0)) / 86400; } else if (!m) return null; return day;
	}
	function num(v) {
		v = plain(v); if (typeof v === "number") return v; if (v === undefined) return 0; if (typeof v === "boolean") return v ? -1 : 0; if (v instanceof Day) return v.n; if (v === NULL) fail(94); if (v === null) fail(91);
		if (typeof v === "string") { var s = v.trim().replace(/,(?=\d{3})/g, ""); if (/^&h[0-9a-f]+&?$/i.test(s)) return parseInt(s.slice(2), 16); if (/^[+-]?(\d+\.?\d*|\.\d+)([ed][+-]?\d+)?$/i.test(s)) return Number(s.replace(/d/i, "e")); if (/^true$/i.test(s)) return -1; if (/^false$/i.test(s)) return 0; } fail(13);
	}
	function whole(v) { var n = num(v), f = Math.floor(n), r = n - f; return r > 0.5 || r === 0.5 && f % 2 !== 0 ? f + 1 : f; }
	function pad(n, k) { n = String(n); while (n.length < (k || 2)) n = "0" + n; return n; }
	function numText(n) { if (!isFinite(n)) return String(n); var s = String(Number(n.toPrecision(15))); return s.replace(/e([+-])(\d)$/, "E$10$2").replace("e", "E"); }
	function str(v) { v = plain(v); if (typeof v === "string") return v; if (v === undefined) return ""; if (v === null) fail(91); if (v === NULL) fail(94); if (typeof v === "boolean") return v ? "True" : "False"; if (v instanceof Day) { var d = dateParts(v.n), whole = Math.floor(v.n), day = (d.getUTCMonth() + 1) + "/" + d.getUTCDate() + "/" + d.getUTCFullYear(), h = d.getUTCHours(), t = (h % 12 || 12) + ":" + pad(d.getUTCMinutes()) + ":" + pad(d.getUTCSeconds()) + (h < 12 ? " AM" : " PM"); return whole === 0 && v.n !== 0 ? t : v.n === whole ? day : day + " " + t; } if (typeof v === "number") return numText(v); fail(13); }
	function bool(v) { v = plain(v); if (typeof v === "boolean") return v; if (v === NULL) return false; if (typeof v === "string") { if (/^true$/i.test(v)) return true; if (/^false$/i.test(v)) return false; } return num(v) !== 0; }
	function same(a, b) { a = plain(a); b = plain(b); return compare(a, b) === 0; }
	var fold = false; // Option Compare Text
	function compare(a, b) {
		a = plain(a); b = plain(b); if (a === null || b === null) fail(91); if (typeof a === "string" && typeof b === "string" || typeof a === "string" && b === undefined || typeof b === "string" && a === undefined) { a = a || ""; b = b || ""; if (fold) { a = a.toLowerCase(); b = b.toLowerCase(); } return a < b ? -1 : a > b ? 1 : 0; }
		if (typeof a === "string" && isNaN(Number(a)) || typeof b === "string" && isNaN(Number(b))) { if (typeof a === "string" && typeof b !== "string") return b instanceof Day && readDate(a) !== null ? Math.sign(readDate(a) - b.n) : 1; return a instanceof Day && readDate(b) !== null ? Math.sign(a.n - readDate(b)) : -1; }
		var x = num(a), y = num(b); return x < y ? -1 : x > y ? 1 : 0;
	}
	function like(s, p) { var r = "", i = 0; if (fold) { s = s.toLowerCase(); p = p.toLowerCase(); } while (i < p.length) { var c = p[i++]; if (c === "*") r += "[\\s\\S]*"; else if (c === "?") r += "[\\s\\S]"; else if (c === "#") r += "\\d"; else if (c === "[") { var e = p.indexOf("]", i), q = p.slice(i, e); i = e + 1; r += "[" + (q[0] === "!" ? "^" + q.slice(1) : q).replace(/\\/g, "\\\\") + "]"; } else r += c.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"); } return new RegExp("^" + r + "$").test(s); }

	// --- things: objects a macro can hold. m: members by lower-case name, a function that both gives and (with a value) sets ---
	function Thing(type, m, dflt, each) { this.type = type; this.m = m || {}; if (dflt) this.dflt = dflt; if (each) this.each = each; }
	Thing.prototype.get = function (n, args) { var f = this.m[n]; if (f === undefined) fail(438, this.type + "." + n); return typeof f === "function" ? f.call(this, args || [], undefined, false) : f; };
	Thing.prototype.set = function (n, args, v) { var f = this.m[n]; if (typeof f !== "function") fail(438, this.type + "." + n); f.call(this, args || [], v, true); };
	Thing.prototype.item = function (args) { if (this.m.item) return this.get("item", args); if (this.m["_default"]) return this.get("_default", args); fail(438, this.type); };
	Thing.prototype.itemSet = function (args, v) { if (this.m.item) this.set("item", args, v); else if (!args.length && this.dfltSet) this.dfltSet(v); else fail(438, this.type); };
	function prop(get, set) { return function (a, v, w) { if (w) { if (!set) fail(438); set(v, a); } else return get ? get(a) : undefined; }; }
	function collection(type, count, at, find) { // count() and at(i) from 1; find by name
		return new Thing(type, { count: function () { return count(); }, item: function (a) { var k = plain(a[0]); if (typeof k === "string") { for (var i = 1; i <= count(); i++) if (find && find(i).toLowerCase() === k.toLowerCase()) return at(i); fail(9, k); } k = whole(k); if (k < 1 || k > count()) fail(9); return at(k); } }, null, function () { var l = []; for (var i = 1; i <= count(); i++) l.push(at(i)); return l; });
	}
	function makeCollection() {
		var l = [], t = new Thing("Collection", { count: function () { return l.length; }, add: function (a) { var k = a[1] === undefined || a[1] === MISSING ? null : str(a[1]).toLowerCase(); if (k !== null && l.some(function (x) { return x.k === k; })) fail(457); var x = { v: a[0], k: k }, b = a[2] !== undefined && a[2] !== MISSING ? where(a[2]) : a[3] !== undefined && a[3] !== MISSING ? where(a[3]) + 1 : l.length; l.splice(b, 0, x); },
			item: function (a) { return l[where(a[0])].v; }, remove: function (a) { l.splice(where(a[0]), 1); } }, null, function () { return l.map(function (x) { return x.v; }); });
		function where(k) { k = plain(k); if (typeof k === "string") { for (var i = 0; i < l.length; i++) if (l[i].k === k.toLowerCase()) return i; fail(5); } k = whole(k); if (k < 1 || k > l.length) fail(9); return k - 1; } return t;
	}
	function makeDictionary() {
		var keys = [], vals = [], text = false, key = function (k) { k = isObj(k) ? k : plain(k); return typeof k === "string" ? "s" + (text ? k.toLowerCase() : k) : typeof k + ":" + (k instanceof Day ? k.n : k); }, at = function (k) { k = key(k); for (var i = 0; i < keys.length; i++) if (index[i] === k) return i; return -1; }, index = [];
		return new Thing("Dictionary", { count: function () { return keys.length; }, add: function (a) { if (at(a[0]) >= 0) fail(457); keys.push(plain(a[0])); index.push(key(a[0])); vals.push(a[1]); }, exists: function (a) { return at(a[0]) >= 0; }, comparemode: prop(function () { return text ? 1 : 0; }, function (v) { text = num(v) === 1; }),
			item: function (a, v, w) { var i = at(a[0]); if (i < 0) { keys.push(plain(a[0])); index.push(key(a[0])); vals.push(undefined); i = keys.length - 1; } if (w) vals[i] = v; else return vals[i]; }, remove: function (a) { var i = at(a[0]); if (i < 0) fail(5); keys.splice(i, 1); index.splice(i, 1); vals.splice(i, 1); }, removeall: function () { keys = []; index = []; vals = []; }, keys: function (a) { var l = list(keys); return a.length ? l.data[whole(a[0])] : l; }, items: function (a) { var l = list(vals); return a.length ? l.data[whole(a[0])] : l; } }, null, function () { return keys.slice(); });
	}

	// --- reading the source ---
	function lex(src) {
		var out = [], i = 0, line = 1, n = src.length, fresh = true; src = src.replace(/\r\n?/g, "\n"); n = src.length;
		var re = /[ \t\u00a0]+|_[ \t]*\n|\n|'[^\n]*|"(?:[^"\n]|"")*"|#[^#\n]*#|&[hH][0-9a-fA-F]+&?|&[oO][0-7]+&?|(?:\d+\.?\d*|\.\d+)(?:[eEdD][+-]?\d+)?[%&!#@^]?|\[[^\]\n]*\]|[A-Za-z_\u0080-\uffff][\w\u0080-\uffff]*[$%&!#@]?|:=|<>|<=|>=|=<|=>|[-+*\/\\^=<>(),.:;&!?{}]/y;
		while (i < n) {
			re.lastIndex = i; var m = re.exec(src); if (!m) throw new Err(0, "Line " + line + ": “" + src[i] + "” was not expected"); var s = m[0], c = s[0]; i += s.length;
			if (c === " " || c === "\t" || c === "\u00a0") continue; if (c === "_" && s.slice(-1) === "\n") { line++; continue; } if (c === "\n") { out.push({ t: "nl", line: line }); line++; fresh = true; continue; } if (c === "'") continue;
			var last = out[out.length - 1], k = { line: line, space: src[i - s.length - 1] === " " || src[i - s.length - 1] === "\t" };
			if (c === '"') { k.t = "str"; k.v = s.slice(1, -1).replace(/""/g, '"'); } else if (c === "#" && s.length > 1) { var d = readDate(s.slice(1, -1)); if (d === null) { i -= s.length - 1; k.t = "op"; k.v = "#"; } else { k.t = "date"; k.v = d; } }
			else if (/^&h/i.test(s)) { k.t = "num"; k.v = parseInt(s.slice(2), 16); if (!/&$/.test(s) && k.v > 32767 && k.v <= 65535) k.v -= 65536; if (k.v > 2147483647) k.v -= 4294967296; } else if (/^&o/i.test(s)) { k.t = "num"; k.v = parseInt(s.slice(2), 8); } else if (/^[.\d]/.test(s) && s !== ".") { k.t = "num"; k.v = Number(s.replace(/[%&!#@^]$/, "").replace(/d/i, "e")); }
			else if (c === "[") { k.t = "br"; k.v = s.slice(1, -1); } else if (/[A-Za-z_\u0080-\uffff]/.test(c)) { k.t = "id"; k.raw = s.replace(/[$%&!#@]$/, ""); if (/[&!]$/.test(s) && /[A-Za-z0-9_"(\[]/.test(src[i] || "")) { i--; } k.v = k.raw.toLowerCase(); if (k.v === "rem" && (!last || last.t === "nl" || last.v === ":")) { while (i < n && src[i] !== "\n") i++; continue; } } else { k.t = "op"; k.v = s === "=<" ? "<=" : s === "=>" ? ">=" : s; }
			out.push(k);
		}
		out.push({ t: "nl", line: line }); out.push({ t: "end", line: line }); return out;
	}

	// Turns a module into procedures. Each is a flat list of steps, so GoTo and Resume can go anywhere.
	function parse(src, modName) {
		var T = lex(src), p = 0, mod = { name: modName, procs: {}, order: [], vars: [], consts: [], types: {}, enums: {}, text: false, base: 0 }, code = null, proc = null, hidden = 0;
		var peek = function (v) { return T[p].v === v && (T[p].t === "op" || T[p].t === "id"); }, at = function (v, k) { var x = T[p + k]; return x && x.v === v && (x.t === "op" || x.t === "id"); }, take = function (v) { if (peek(v)) { p++; return true; } return false; };
		function bad(m) { throw new Err(0, "Line " + T[p].line + (modName ? " of " + modName : "") + ": " + (m || "“" + (T[p].raw || T[p].v || "end of line") + "” was not expected")); }
		function need(v) { if (!take(v)) bad("“" + v + "” is missing"); } function name() { if (T[p].t !== "id" && T[p].t !== "br") bad(); return T[p++].v.toLowerCase(); } function eol() { return T[p].t === "nl" || T[p].t === "end" || peek(":") ; } function skip() { while (T[p].t === "nl" || peek(":")) p++; }
		// expressions become functions of the frame f
		var bin = { "^": [12, function (a, b) { return Math.pow(num(a), num(b)); }], "*": [10, function (a, b) { return num(a) * num(b); }], "/": [10, function (a, b) { b = num(b); if (b === 0) fail(11); return num(a) / b; }], "\\": [9, function (a, b) { b = whole(b); if (b === 0) fail(11); return Math.trunc(whole(a) / b); }], mod: [8, function (a, b) { b = whole(b); if (b === 0) fail(11); return whole(a) % b; }],
			"+": [7, function (a, b) { a = plain(a); b = plain(b); if (a === NULL || b === NULL) return NULL; if (typeof a === "string" && (typeof b === "string" || b === undefined)) return a + (b || ""); if (typeof b === "string" && a === undefined) return b; var r = num(a) + num(b); return a instanceof Day || b instanceof Day ? new Day(r) : r; }], "-": [7, function (a, b) { a = plain(a); b = plain(b); var r = num(a) - num(b); return a instanceof Day && !(b instanceof Day) ? new Day(r) : r; }],
			"&": [6, function (a, b) { a = plain(a); b = plain(b); return (a === NULL ? "" : str(a)) + (b === NULL ? "" : str(b)); }], "=": [5, function (a, b) { return same(a, b); }], "<>": [5, function (a, b) { return !same(a, b); }], "<": [5, function (a, b) { return compare(a, b) < 0; }], ">": [5, function (a, b) { return compare(a, b) > 0; }], "<=": [5, function (a, b) { return compare(a, b) <= 0; }], ">=": [5, function (a, b) { return compare(a, b) >= 0; }],
			is: [5, function (a, b) { return a === b || isObj(a) && isObj(b) && a.same !== undefined && a.same === b.same || a === undefined && b === null || a === null && b === undefined; }], like: [5, function (a, b) { return like(str(a), str(b)); }], and: [3, function (a, b) { return logic(a, b, function (x, y) { return x & y; }); }], or: [2, function (a, b) { return logic(a, b, function (x, y) { return x | y; }); }], xor: [2, function (a, b) { return logic(a, b, function (x, y) { return x ^ y; }); }], eqv: [1, function (a, b) { return logic(a, b, function (x, y) { return ~(x ^ y); }); }], imp: [1, function (a, b) { return logic(a, b, function (x, y) { return ~x | y; }); }] };
		function logic(a, b, f) { a = plain(a); b = plain(b); var r = f(typeof a === "boolean" ? a ? -1 : 0 : whole(a), typeof b === "boolean" ? b ? -1 : 0 : whole(b)); return typeof a === "boolean" && typeof b === "boolean" ? r !== 0 : r; }
		function expr(min) {
			var a = unary(); for (;;) { var k = T[p], o = (k.t === "op" || k.t === "id") && Object.prototype.hasOwnProperty.call(bin, k.v) ? bin[k.v] : null; if (!o || o[0] < (min || 0)) return a; p++; a = both(a, expr(o[0] + 1), o[1]); }
		}
		function both(a, b, f) { return function (fr) { var x = a(fr); return f(x, b(fr)); }; }
		function unary() { if (take("-")) { var a = expr(11); return function (f) { var v = plain(a(f)); return v instanceof Day ? -v.n : -num(v); }; } if (take("+")) return expr(11); if (take("not")) { var b = expr(4); return function (f) { var v = plain(b(f)); return typeof v === "boolean" ? !v : ~whole(v); }; } return post(primary()); }
		function args() { // ( ... ) or, for a statement, the rest of the line
			var l = [], names = null; if (peek(")") || eol()) return { l: l, n: names }; for (;;) { if (peek(",") || peek(")") || eol()) { l.push(null); } else { if (take("byval")) {} if ((T[p].t === "id") && at(":=", 1)) { var n = T[p].v; p += 2; (names = names || {})[n] = expr(); } else l.push(expr()); } if (!take(",")) break; } return { l: l, n: names };
		}
		function primary() {
			var k = T[p++]; if (k.t === "num" || k.t === "str") return constant(k.v); if (k.t === "date") return constant(new Day(k.v)); if (k.t === "op" && k.v === "(") { var e = expr(); need(")"); var w = function (f) { return isObj(e(f)) ? plain(e(f)) : e(f); }; return w; }
			if (k.t === "op" && (k.v === "." || k.v === "!")) { var slot = withs[withs.length - 1], own = function (f) { return f.h[slot]; }; if (slot === undefined) { p--; bad("There is no With for this"); } if (T[p].t !== "id" && T[p].t !== "br") bad(); return k.v === "." ? member(own, T[p++].v.toLowerCase()) : indexed(own, { l: [constant(T[p++].raw)], n: null }); } if (k.t === "br") { var addr = k.v; return function () { return globals.evaluate([addr]); }; } if (k.t !== "id") { p--; bad(); }
			switch (k.v) {
				case "true": return constant(true); case "false": return constant(false); case "nothing": return constant(null); case "empty": return constant(undefined); case "null": return constant(NULL); case "me": return function (f) { return f.me || fail(424); };
				case "new": var c = name(); while (take(".")) c = name(); return function (f) { return f.run.make(c); };
				case "typeof": var o = post(primary()); need("is"); var t = name(); while (take(".")) t = name(); return function (f) { var v = o(f); return isObj(v) && v.type.toLowerCase() === t; };
				case "addressof": bad("AddressOf cannot be used here"); break;
			}
			return variable(k.v);
		}
		function constant(v) { var f = function () { return v; }; f.fixed = true; return f; }
		function variable(n) { var f = function (fr) { return fr.run.read(fr, n, null); }; f.vn = n; f.put = function (fr, v) { fr.run.write(fr, n, v); }; f.go = function (fr, a, stmt) { return fr.run.read(fr, n, a, stmt); }; f.ref = function (fr) { return fr.run.ref(fr, n); }; return f; }
		function post(a) {
			for (;;) {
				if (peek("(") ) { p++; var g1 = args(); need(")"); a = indexed(a, g1); } else if (peek(".") && !T[p].space || peek(".") && T[p].space === false || peek(".") && p > 0 && T[p - 1].t !== "nl") { p++; a = member(a, T[p].t === "id" || T[p].t === "br" ? T[p++].v.toLowerCase() : bad()); } else if (peek("!") && T[p + 1].t === "id") { p++; a = indexed(a, { l: [constant(T[p++].raw)], n: null }); } else return a;
			}
		}
		function values(g1, fr) { var l = g1.l.map(function (e) { return e ? e(fr) : MISSING; }); if (g1.n) { l.named = {}; for (var k in g1.n) l.named[k] = g1.n[k](fr); } l.refs = g1.l.map(function (e) { return e && e.ref ? e.ref(fr) : null; }); return l; }
		function member(a, n) { var f = function (fr) { return give(a(fr), n, []); }; f.put = function (fr, v) { place(a(fr), n, [], v); }; f.go = function (fr, l) { return give(a(fr), n, l); }; f.ref = function (fr) { var o = a(fr); return o instanceof Record ? { get: function () { return o.f[n]; }, set: function (v) { place(o, n, [], v); } } : null; }; f.args = function (fr, l, v) { place(a(fr), n, l, v); }; return f; }
		function indexed(a, g1) {
			var f = function (fr) { var l = values(g1, fr); if (a.go) return a.go(fr, l); return element(a(fr), l); };
			f.put = function (fr, v) { var l = values(g1, fr); if (a.vn !== undefined) { var o = fr.run.held(fr, a.vn); if (o === undefined) { if (!Object.prototype.hasOwnProperty.call(globals, a.vn)) { fr.run.write(fr, a.vn, v, l); return; } o = fr.run.read(fr, a.vn, l); if (isObj(o) && o.dfltSet) { o.dfltSet(v); return; } fail(438); } if (o instanceof Arr) { o.data[o.at(l)] = v; return; } if (isObj(o)) { o.itemSet(l, v); return; } fail(13); } if (a.args) { a.args(fr, l, v); return; } var x = a(fr); if (x instanceof Arr) x.data[x.at(l)] = v; else if (isObj(x)) x.itemSet(l, v); else fail(13); };
			f.ref = function (fr) { var o = a.vn !== undefined ? fr.run.held(fr, a.vn) : null; if (!(o instanceof Arr)) return null; var k = o.at(values(g1, fr)); return { get: function () { return o.data[k]; }, set: function (v) { o.data[k] = v; } }; }; return f;
		}
		// statements
		var withs = [], loops = [];
		function emit(o) { o.line = T[Math.min(p, T.length - 1)].line; code.push(o); return code.length - 1; } function step(f, line) { var i = emit({ x: f }); if (line) code[i].line = line; return i; } function jump(to) { return emit({ j: to === undefined ? -1 : to }); } function unless(f) { return emit({ u: f, j: -1 }); } function land(l) { l.forEach(function (i) { code[i].j = code.length; }); }
		function body(ends) { skip(); while (!ends.some(function (e) { return e.split(" ").every(function (w, i) { return at(w, i); }); })) { if (T[p].t === "end") bad("“" + ends[0] + "” is missing"); var was = p; statement(); if (p === was) bad(); skip(); } }
		function dims() { var l = []; if (peek("(")) { p++; while (!peek(")")) { var a = expr(), b = null; if (take("to")) b = expr(); l.push([b ? a : null, b || a]); take(","); } need(")"); return l; } return null; }
		function declare(where, stat) { do { var n = name(), d = dims(), t = "variant", fresh = false; if (take("as")) { fresh = take("new"); t = name(); while (take(".")) t = name(); if (take("*")) unary(); } where.push({ n: n, d: d, t: t, fresh: fresh, stat: stat }); } while (take(",")); }
		function constants(where) { do { var n = name(); if (take("as")) name(); need("="); where.push({ n: n, e: expr() }); } while (take(",")); }
		function statement() {
			var k = T[p], line = k.line; if (k.t === "num" && T[p + 1] && !peek(":")) { proc.labels[String(k.v)] = code.length; p++; if (eol()) return; return statement(); }
			if (k.t === "id" && at(":", 1) && !at("=", 2) && T[p + 1].t === "op" && ["else", "loop", "wend", "next", "end", "stop", "return", "resume", "beep", "do"].indexOf(k.v) < 0 && (p === 0 || T[p - 1].t === "nl")) { proc.labels[k.v] = code.length; p += 2; return; }
			if (k.t !== "id" && k.t !== "br" && k.v !== "." && k.v !== "!") bad();
			switch (k.t === "id" ? k.v : "") {
				case "dim": case "static": p++; var l1 = [], st = k.v === "static"; declare(l1, st); l1.forEach(function (d) { proc.locals.push(d); if (!st) step(function (f) { f.v[d.n] = f.run.fresh(d, f); }, line); }); return;
				case "const": p++; var l2 = []; constants(l2); l2.forEach(function (c) { proc.locals.push({ n: c.n, t: "variant" }); step(function (f) { f.v[c.n] = c.e(f); }, line); }); return;
				case "redim": p++; var keep = take("preserve"); do { (function () { var a = variable(name()); while (take(".")) a = member(a, name()); var d = dims() || bad(); if (take("as")) { name(); while (take(".")) name(); } step(function (f) { var was = a.vn !== undefined ? f.run.held(f, a.vn) : a(f), n = new Arr(bounds(d, f)); n.type = was instanceof Arr ? was.type : "variant"; fill(n, f); if (keep && was instanceof Arr && was.dims.length) copyOver(was, n); if (a.vn !== undefined && was instanceof Arr) { was.dims = n.dims; was.data = n.data; } else a.put(f, n); }, line); })(); } while (take(",")); return;
				case "erase": p++; do { (function () { var a = expr(); step(function (f) { var v = a(f); if (v instanceof Arr) { if (v.fixed) { v.data = []; fill(v, f); } else { v.dims = []; v.data = []; } } }, line); })(); } while (take(",")); return;
				case "call": p++; var c = post(primary()); step(function (f) { c(f); }, line); return;
				case "set": case "let": p++; var set = k.v === "set", l = post(primary()); need("="); var r = expr(); step(function (f) { var v = r(f); if (set) { if (v !== null && v !== undefined && !isObj(v)) fail(424); if (v === undefined) v = null; } else v = value(v); if (!l.put) fail(424); l.put(f, v, set); }, line); return;
				case "if": return conditional(line); case "select": return selection(line);
				case "for": return repeat(line);
				case "do": p++; var top = code.length, out = [], kind1 = take("while") ? 1 : take("until") ? 2 : 0, cond = kind1 ? expr() : null; if (cond) out.push(unless(kind1 === 1 ? cond : function (f) { return !bool(cond(f)); })); loops.push(["do", out]); body(["loop"]); p++; loops.pop(); if (take("while")) { var c1 = expr(); emit({ u: function (f) { return !bool(c1(f)); }, j: top }); } else if (take("until")) { var c2 = expr(); emit({ u: c2, j: top }); } else jump(top); land(out); return;
				case "while": p++; var top2 = code.length, ex = [unless(expr())]; loops.push(["while", ex]); body(["wend"]); p++; loops.pop(); jump(top2); land(ex); return;
				case "with": p++; var o = expr(), slot = hidden++; step(function (f) { f.h[slot] = o(f); }, line); withs.push(slot); body(["end with"]); p += 2; withs.pop(); return;
				case "exit": p++; var what = name(); if (what === "sub" || what === "function" || what === "property") { emit({ r: true }); return; } for (var i = loops.length - 1; i >= 0; i--) if (loops[i][0] === what) { loops[i][1].push(jump()); return; } bad("There is nothing to leave here"); return;
				case "goto": p++; emit({ g: T[p++].v + "" }); return; case "gosub": p++; emit({ g: T[p++].v + "", sub: true }); return; case "return": p++; emit({ back: true }); return;
				case "on": p++; if (take("error")) { if (take("resume")) { need("next"); step(function (f) { f.trap = "next"; }, line); } else { need("goto"); var lab = take("-") ? "-" + T[p++].v : T[p++].v + ""; step(function (f) { f.trap = lab === "0" ? null : lab === "-1" ? f.trap : lab.toLowerCase(); f.busy = false; }, line); } return; } bad("On … GoTo with a list is not supported"); return;
				case "resume": p++; if (eol()) emit({ again: 0 }); else if (take("next")) emit({ again: 1 }); else emit({ g: T[p++].v + "", clear: true }); return;
				case "end": if (at(":", 1) || T[p + 1].t === "nl") { p++; step(function () { throw { stop: true }; }, line); return; } bad(); return; case "stop": p++; return; case "doevents": p++; if (take("(")) need(")"); return; case "beep": p++; return;
				case "debug": if (at(".", 1)) { p += 2; var w = name(); if (w === "assert") { expr(); return; } var ps = []; while (!eol()) { if (take(";") || take(",")) continue; ps.push(expr()); } step(function (f) { f.run.say(ps.map(function (e) { var v = plain(e(f)); return v === NULL ? "Null" : str(v); }).join(" ")); }, line); return; } break;
				case "randomize": p++; if (!eol()) expr(); return; case "open": case "close": case "print": case "kill": case "name": case "mkdir": case "rmdir": case "chdir": case "filecopy": case "input": case "line": if (!at("=", 1) && !at(".", 1) && !at("(", 1)) bad("Macros here may not read or write files"); break;
				case "raiseevent": bad("Events of your own are not supported"); break;
			}
			if (k.t === "id" && k.v === "mid" && at("(", 1)) { var save = p; p += 2; var tgt = post(primary()), g2; if (take(",")) { g2 = [expr()]; if (take(",")) g2.push(expr()); need(")"); if (take("=")) { var nv = expr(); step(function (f) { var s = str(tgt(f)), b = whole(g2[0](f)) - 1, x = str(nv(f)), n = Math.min(x.length, s.length - b, g2[1] ? whole(g2[1](f)) : 1e9); tgt.put(f, s.slice(0, b) + x.slice(0, n) + s.slice(b + n)); }, line); return; } } p = save; }
			// an assignment, or a call without brackets
			var head = primary(); for (;;) { if (peek("(") && !T[p].space) { p++; var a1 = args(); need(")"); head = indexed(head, a1); } else if (peek("(") && head.vn !== undefined && closes("=")) { p++; var a3 = args(); need(")"); head = indexed(head, a3); } else if (peek(".") && (!T[p].space || T[p - 1].t === "op" && T[p - 1].v !== ")")) { p++; head = member(head, T[p++].v.toLowerCase()); } else if (peek(".") && T[p - 1].t !== "nl" && !T[p].space) { p++; head = member(head, T[p++].v.toLowerCase()); } else if (peek("!") && T[p + 1].t === "id") { p++; head = indexed(head, { l: [constant(T[p++].raw)], n: null }); } else break; }
			if (take("=")) { var rhs = expr(); step(function (f) { var v = value(rhs(f)); if (!head.put) fail(424); if (!(head.vn !== undefined) || true) head.put(f, v); }, line); return; }
			if (eol() || peek("else")) { step(function (f) { if (head.go && head.vn !== undefined) head.go(f, [], true); else head(f); }, line); return; }
			var a2 = args(); step(function (f) { var l = values(a2, f); if (head.go) head.go(f, l, true); else element(head(f), l); }, line);
		}
		function closes(v) { var d = 0; for (var i = p; T[i].t !== "nl" && T[i].t !== "end"; i++) { if (T[i].t === "op") { if (T[i].v === "(") d++; else if (T[i].v === ")") { d--; if (d === 0) return T[i + 1].t === "op" && (T[i + 1].v === v || T[i + 1].v === "."); } } } return false; }
		function conditional(line) {
			p++; var c = expr(); need("then"); if (!eol()) { var no = unless(c); do { if (peek("else")) break; if (T[p].t === "num") { emit({ g: T[p++].v + "" }); } else statement(); } while (take(":")); if (take("else")) { var e = jump(); land([no]); do { if (eol()) break; if (T[p].t === "num") emit({ g: T[p++].v + "" }); else statement(); } while (take(":")); land([e]); } else land([no]); if (at("end", 0) && at("if", 1)) p += 2; return; }
			var ends = [], next = unless(c); for (;;) { body(["elseif", "else", "end if"]); if (take("elseif")) { ends.push(jump()); land([next]); var c3 = expr(); take("then"); next = unless(c3); } else if (take("else")) { if (peek("if")) { bad(); } ends.push(jump()); land([next]); next = null; body(["end if"]); p += 2; break; } else { p += 2; break; } } if (next !== null) land([next]); land(ends);
		}
		function selection(line) {
			p++; need("case"); var e = expr(), slot = hidden++, ends = []; step(function (f) { f.h[slot] = plain(e(f)); }, line); skip();
			while (take("case")) { var next = null; if (take("else")) {} else { var tests = []; do { (function () { if (take("is")) { var op = bin[T[p++].v][1], b = expr(); tests.push(function (f) { return op(f.h[slot], b(f)); }); } else { var a = expr(); if (take("to")) { var z = expr(); tests.push(function (f) { var v = f.h[slot]; return compare(v, a(f)) >= 0 && compare(v, z(f)) <= 0; }); } else tests.push(function (f) { return same(f.h[slot], a(f)); }); } })(); } while (take(",")); next = unless(tests.length === 1 ? tests[0] : (function (l) { return function (f) { return l.some(function (t) { return t(f); }); }; })(tests)); } body(["case", "end select"]); ends.push(jump()); if (next !== null) land([next]); } need("end"); need("select"); land(ends);
		}
		function repeat(line) {
			p++; var out = [];
			if (take("each")) { var v = post(primary()); need("in"); var e = expr(), s = hidden++; step(function (f) { var o = e(f), l; if (o instanceof Arr) l = o.data.slice(0, o.size()); else if (isObj(o) && o.each) l = o.each(); else fail(438); f.h[s] = { l: l, i: 0 }; }, line); var top = code.length; out.push(unless(function (f) { return f.h[s].i < f.h[s].l.length; })); step(function (f) { v.put(f, f.h[s].l[f.h[s].i++]); }, line); loops.push(["for", out]); body(["next"]); p++; if (!eol()) post(primary()); loops.pop(); jump(top); land(out); return; }
			var i = post(primary()); need("="); var a = expr(4), b, c = null; need("to"); b = expr(); if (take("step")) c = expr(); var h = hidden++; step(function (f) { var x = num(a(f)), z = num(b(f)), k = c ? num(c(f)) : 1; i.put(f, x); f.h[h] = { z: z, k: k }; }, line); var t2 = code.length; out.push(unless(function (f) { var q = f.h[h], n = num(i(f)); return q.k >= 0 ? n <= q.z : n >= q.z; })); loops.push(["for", out]); body(["next"]); p++; var more = null; if (!eol()) { post(primary()); if (peek(",")) more = true; } loops.pop(); step(function (f) { i.put(f, num(i(f)) + f.h[h].k); }, line); jump(t2); land(out); if (more) { p--; T[p] = { t: "id", v: "next", raw: "Next", line: T[p].line }; T[p + 1] = { t: "op", v: ":", line: T[p].line, ghost: true }; }
		}
		function bounds(d, f) { return d.map(function (b) { return [b[0] ? whole(b[0](f)) : mod.base, whole(b[1](f))]; }); }
		mod.bounds = bounds;
		function procedure(what, priv, stat) {
			var acc = ""; if (what === "property") acc = name(); var raw = T[p].raw || T[p].v, n = name(); proc = { name: n, raw: raw, what: what, acc: acc, priv: priv, params: [], locals: [], labels: {}, code: [], line: T[p].line, mod: mod, stat: stat, type: "variant" }; code = proc.code; withs = []; loops = []; hidden = 0;
			if (take("(")) { while (!peek(")")) { var q = { opt: take("optional") }; q.byval = take("byval"); take("byref"); q.arr = take("paramarray"); q.n = name(); if (peek("(")) { p++; need(")"); q.isArr = true; } if (take("as")) { q.t = name(); while (take(".")) q.t = name(); if (take("*")) unary(); } if (take("=")) q.def = expr(); proc.params.push(q); take(","); } need(")"); } if (take("as")) { proc.type = name(); while (take(".")) proc.type = name(); if (take("(")) need(")"); }
			body(["end " + what]); p += 2; proc.hidden = hidden; var key = what === "property" ? acc + " " + n : n; if (mod.procs[key]) bad("“" + raw + "” is there twice"); mod.procs[key] = proc; mod.order.push(proc); for (var i = 0; i < code.length; i++) if (code[i].g !== undefined) { var to = proc.labels[code[i].g.toLowerCase()]; if (to === undefined) throw new Err(0, "Line " + code[i].line + ": there is no label “" + code[i].g + "”"); code[i].j = to; }
		}
		skip();
		while (T[p].t !== "end") {
			var priv = false, stat = false, k = T[p]; if (k.t !== "id") bad();
			if (k.v === "attribute" || k.v === "implements" || k.v.slice(0, 3) === "def" && k.v.length === 6) { while (T[p].t !== "nl") p++; skip(); continue; } if (k.v === "version" || k.v === "begin") { while (T[p].t !== "nl") p++; skip(); if (k.v === "begin") { while (!(at("end", 0) && T[p + 1].t === "nl")) p++; p++; skip(); } continue; }
			if (take("option")) { if (take("compare")) mod.text = name() === "text"; else if (take("base")) mod.base = T[p++].v; else p++; if (T[p].t === "id" && !eol()) p++; skip(); continue; }
			for (;;) { if (take("private")) priv = true; else if (take("public") || take("friend") || take("global")) {} else if (take("static")) stat = true; else break; }
			if (peek("sub") || peek("function") || peek("property")) { p++; procedure(T[p - 1].v, priv, stat); skip(); continue; }
			if (take("declare")) bad("Macros here may not call other libraries"); if (take("type")) { var tn = name(), fs = []; skip(); while (!(at("end", 0) && at("type", 1))) { declare(fs); skip(); } p += 2; mod.types[tn] = fs; skip(); continue; } if (take("enum")) { name(); skip(); var prev = null; while (!(at("end", 0) && at("enum", 1))) { var en = name(); (function (before) { var ev = take("=") ? expr() : before === null ? constant(0) : function (f) { return num(f.run.read(f, before, null)) + 1; }; mod.consts.push({ n: en, e: ev }); })(prev); prev = en; skip(); } p += 2; skip(); continue; }
			if (take("event")) { while (T[p].t !== "nl") p++; skip(); continue; } if (take("const")) { constants(mod.consts); skip(); continue; } take("dim"); take("withevents"); declare(mod.vars); skip();
		}
		return mod;
	}
	function Record(f, type) { this.f = f; this.type = type; } // a value of a Type
	function value(v) { if (v instanceof Arr) { var a = new Arr(v.dims); a.data = v.data.map(value); a.type = v.type; return a; } if (v instanceof Record) { var o = {}; for (var k in v.f) o[k] = value(v.f[k]); return new Record(o, v.type); } return isObj(v) ? v.dflt ? plain(v) : v : v; }
	function copyOver(a, b) { var walk = function (i, ix) { if (i === a.dims.length) { b.data[b.at(ix)] = a.data[a.at(ix)]; return; } for (var n = Math.max(a.dims[i][0], b.dims[i][0]); n <= Math.min(a.dims[i][1], b.dims[i][1]); n++) walk(i + 1, ix.concat(n)); }; if (a.dims.length !== b.dims.length) fail(9); walk(0, []); }
	function fill(a, f) { var n = a.size(); if (n > 5e6) fail(6); for (var i = 0; i < n; i++) a.data[i] = f.run.blank(a.type, f); }
	function element(o, l) { if (o instanceof Arr) return o.data[o.at(l)]; if (isObj(o)) return l.length || !o.dflt ? o.item(l) : o; if (o === null) fail(91); fail(13); }
	function give(o, n, l) { if (o instanceof Record) { if (!(n in o.f)) fail(438, n); return l.length ? element(o.f[n], l) : o.f[n]; } if (!isObj(o)) fail(o === null || o === undefined ? 91 : 424); var direct = o.m[n], v = o.get(n, l); if (l.length && direct !== undefined && typeof direct !== "function") return element(v, l); return v; }
	function place(o, n, l, v) { if (o instanceof Record) { if (!(n in o.f)) fail(438, n); if (l.length) { var a = o.f[n]; a.data[a.at(l)] = v; } else o.f[n] = o.f[n] !== null && typeof o.f[n] !== "undefined" ? coerceLike(o.f[n], v) : v; return; } if (!isObj(o)) fail(o === null || o === undefined ? 91 : 424); o.set(n, l, v); }
	function coerceLike(old, v) { return typeof old === "number" && typeof plain(v) !== "number" && !isObj(v) ? num(v) : typeof old === "string" && !isObj(v) ? str(v) : v; }
	function coerce(t, v) { if (v === MISSING) return v; switch (t) { case "integer": v = whole(v); if (v > 32767 || v < -32768) fail(6); return v; case "long": v = whole(v); if (v > 2147483647 || v < -2147483648) fail(6); return v; case "byte": v = whole(v); if (v < 0 || v > 255) fail(6); return v; case "longlong": case "longptr": return whole(v); case "double": case "currency": case "decimal": v = num(v); return t === "currency" ? Math.round(v * 1e4) / 1e4 : v; case "single": return Number(Math.fround(num(v)).toPrecision(7)); case "string": return v instanceof Arr ? v : str(v); case "boolean": return bool(v); case "date": v = plain(v); if (v instanceof Day) return v; if (typeof v === "string") { var d = readDate(v); if (d === null) fail(13); return new Day(d); } return new Day(num(v)); } return v; }

	// --- running ---
	function Run(mods, io) {
		var self = this, spaces = {}, classes = {}, depth = 0; this.io = io;
		mods.forEach(function (m) { if (m.klass) classes[m.name.toLowerCase()] = m; else spaces[m.name.toLowerCase()] = m; });
		this.say = function (s) { io.print(s); };
		this.blank = function (t, f) { switch (t) { case "integer": case "long": case "double": case "single": case "byte": case "currency": case "longlong": case "longptr": case "decimal": return 0; case "string": return ""; case "boolean": return false; case "date": return new Day(0); case "variant": return undefined; case "object": return null; } var ty = f && f.mod && f.mod.types[t]; if (!ty) for (var k in spaces) if (spaces[k].types[t]) ty = spaces[k].types[t]; if (ty) { var o = {}; ty.forEach(function (d) { o[d.n] = self.fresh(d, f); }); return new Record(o, t); } return known[t] ? 0 : null; };
		this.fresh = function (d, f) { if (d.d) { var a = new Arr(d.d.length ? f.mod.bounds(d.d, f) : []); a.type = d.t; a.fixed = d.d.length > 0; fill(a, f); return a; } if (d.fresh) return this.make(d.t); return this.blank(d.t, f); };
		this.make = function (c) { if (c === "collection") return makeCollection(); if (c === "dictionary") return makeDictionary(); var m = classes[c]; if (!m) fail(429 === 0 ? 5 : 424, "“" + c + "” cannot be made here"); var t = new Thing(m.name, {}), sp = this.space(m); sp.me = t; t.space = sp;
			m.order.forEach(function (q) { if (q.what !== "property" && !q.priv) t.m[q.name] = function (a) { return self.call(q, a, sp); }; else if (q.what === "property") { var n = q.name; t.m[n] = function (a, v, w) { if (w) { var s = m.procs[(isObj(v) && m.procs["set " + n] ? "set " : m.procs["let " + n] ? "let " : "set ") + n]; if (!s) fail(438, n); var l = a.slice(); l.push(v); self.call(s, l, sp); } else { var g1 = m.procs["get " + n]; if (!g1) fail(438, n); return self.call(g1, a, sp); } }; } }); m.vars.forEach(function (d) { t.m[d.n] = function (a, v, w) { if (w) sp.v[d.n] = v; else return a.length ? element(sp.v[d.n], a) : sp.v[d.n]; }; }); if (m.procs.class_initialize) this.call(m.procs.class_initialize, [], sp); return t; };
		this.space = function (m) { var sp = { v: Object.create(null), t: Object.create(null), mod: m, me: null }, f = { run: self, v: sp.v, h: [], mod: m, sp: sp }; m.consts.forEach(function (c) { sp.v[c.n] = c.e(f); }); m.vars.forEach(function (d) { sp.v[d.n] = self.fresh(d, f); sp.t[d.n] = d.t; }); return sp; };
		var open = {}; function spaceOf(m) { var k = m.name.toLowerCase(); if (!open[k]) { open[k] = { v: Object.create(null), t: Object.create(null), mod: m }; var made = self.space(m); open[k] = made; if (m.doc) made.me = m.doc(); } return open[k]; }
		this.spaceOf = spaceOf;
		function find(f, n) { // where a name lives
			if (n in f.v) return f.v; if (f.sp && n in f.sp.v) return f.sp.v; for (var k in spaces) { var s = spaceOf(spaces[k]); if (n in s.v) return s.v; } return null;
		}
		function sub(f, n, acc) { var m = f.mod, key = acc ? acc + " " + n : n; if (m && m.procs[key]) return [m.procs[key], f.sp]; for (var k in spaces) { var q = spaces[k].procs[key]; if (q && (!q.priv || spaces[k] === m)) return [q, spaceOf(spaces[k])]; } return null; }
		this.held = function (f, n) { var w = find(f, n); return w ? w[n] : undefined; };
		this.ref = function (f, n) { var w = find(f, n); if (!w) return null; return { get: function () { return w[n]; }, set: function (v) { w[n] = v; } }; };
		this.read = function (f, n, a, stmt) {
			if (a === null || !(f.proc && n === f.proc.name)) { var w = find(f, n); if (w) { var v = w[n]; return a && a.length ? element(v, a) : v; } }
			var q = sub(f, n) || sub(f, n, "get"); if (q) return this.call(q[0], a || [], q[1]);
			if (spaces[n]) { var m = spaces[n]; return new Thing(m.name, Object.assign({}, m.doc ? m.doc().m : {}, m.order.reduce(function (o, x) { o[x.name] = function (l) { return self.call(x, l, spaceOf(m)); }; return o; }, {}), m.vars.reduce(function (o, d) { o[d.n] = function (l, v, w2) { var s = spaceOf(m).v; if (w2) s[d.n] = v; else return s[d.n]; }; return o; }, {}))); }
			if (f.me && f.me.m && f.me.m[n] !== undefined && !(n in globals)) return give(f.me, n, a || []);
			if (Object.prototype.hasOwnProperty.call(globals, n)) { var x = globals[n]; return typeof x === "function" ? x.call(this, a || []) : a && a.length ? element(x, a) : x; }
			if (n in known) return known[n]; if (/^(vb|xl|wd|pp|mso)[a-z]/.test(n)) fail(424, "The constant " + n + " is not known here"); if (a && a.length || stmt) throw new Err(35, "Sub or Function not defined: " + n); return undefined;
		};
		this.write = function (f, n, v, args) {
			var w = find(f, n); if (w) { var t = w === f.v ? f.t[n] : f.sp && w === f.sp.v ? f.sp.t[n] : undefined; if (!t) for (var k in open) if (open[k].v === w) t = open[k].t[n]; if (isObj(w[n]) && !isObj(v) && v !== null && w[n].dfltSet) { w[n].dfltSet(v); return; } w[n] = t ? coerce(t, v) : v; return; }
			var q = sub(f, n, isObj(v) ? "set" : "let") || sub(f, n, "let"); if (q) { this.call(q[0], (args || []).concat([v]), q[1]); return; } if (Object.prototype.hasOwnProperty.call(globals, n) && !(f.proc && f.proc.name === n)) { var o = this.read(f, n, []); if (isObj(o) && o.dfltSet) { o.dfltSet(v); return; } } f.v[n] = v;
		};
		this.call = function (q, a, sp) {
			if (++depth > 400) { depth = 0; throw new Err(28, "Out of stack space"); } sp = sp || spaceOf(q.mod); var f = { run: self, v: Object.create(null), t: Object.create(null), h: [], mod: q.mod, sp: sp, me: sp.me, proc: q, trap: null, busy: false }, back = [], names = a.named || {}; fold = q.mod.text;
			q.params.forEach(function (d, i) { if (d.arr) { f.v[d.n] = list(a.slice(i)); return; } var v = d.n in names ? names[d.n] : i < a.length ? a[i] : MISSING; if (v === MISSING || v === undefined && i >= a.length) { if (d.def) v = d.def(f); else if (d.opt) v = d.t && d.t !== "variant" ? self.blank(d.t, f) : MISSING; else if (i >= a.length || a[i] === MISSING) fail(449); } var r = !d.byval && a.refs && a.refs[i]; if (r) back.push([d.n, r, v]); else if (!isObj(v)) v = value(v); if (d.t && !(v instanceof Arr) && !(v instanceof Record) && !isObj(v) && v !== null) v = coerce(d.t, v); f.v[d.n] = v; if (d.t) f.t[d.n] = d.t; });
			q.locals.forEach(function (d) { if (!d.d) f.t[d.n] = d.t; f.v[d.n] = d.stat ? undefined : d.d ? undefined : self.blank(d.t, f); if (d.stat) { var key = q.name + "." + d.n; if (!sp.stat) sp.stat = {}; if (!(key in sp.stat)) sp.stat[key] = self.fresh(d, f); f.v[d.n] = sp.stat[key]; } }); if (q.what === "function" || q.acc === "get") { f.v[q.name] = self.blank(q.type, f); f.t[q.name] = q.type; }
			var pc = 0, at = 0, code = q.code, subs = [], n = code.length;
			while (pc < n) {
				var c = code[pc]; at = pc;
				try {
					if (c.x) { c.x(f); pc++; } else if (c.u) pc = bool(c.u(f)) ? pc + 1 : c.j; else if (c.g !== undefined) { if (c.sub) subs.push(pc + 1); if (c.clear) { err.clear(); f.busy = false; } pc = c.j; } else if (c.back) { if (!subs.length) fail(3); pc = subs.pop(); } else if (c.again !== undefined) { if (!f.busy) throw new Err(20, "Resume without error"); f.busy = false; err.clear(); pc = f.wrong + c.again; } else if (c.r) break; else pc = c.j;
				} catch (e) {
					if (e && e.stop) throw e; if (!(e instanceof Err)) e = new Err(e instanceof RangeError ? 28 : 1004, String(e && e.message || e)); if (!e.at) { e.at = c.line; e.where = q.raw; e.mod = q.mod.name; }
					if (!f.trap || f.busy) { depth--; throw e; } err.keep(e); if (f.trap === "next") { pc = at + 1; continue; } var to = q.labels[f.trap]; if (to === undefined) { depth--; throw e; } f.wrong = at; f.busy = true; pc = to;
				}
			}
			back.forEach(function (b) { if (f.v[b[0]] !== b[2]) b[1].set(f.v[b[0]]); }); q.locals.forEach(function (d) { if (d.stat) sp.stat[q.name + "." + d.n] = f.v[d.n]; }); depth--; return q.what === "function" || q.acc === "get" ? f.v[q.name] : undefined;
		};
	}
	var err = { n: 0, d: "", keep: function (e) { this.n = e.number; this.d = e.message; }, clear: function () { this.n = 0; this.d = ""; } };
	g.__qoVbaParts = { Thing: Thing, Err: Err, Arr: Arr, Day: Day, Record: Record, fail: fail, prop: prop, collection: collection, list: list, num: num, whole: whole, str: str, bool: bool, plain: plain, isObj: isObj, compare: compare, same: same, like: like, serial: serial, dateParts: dateParts, readDate: readDate, pad: pad, NULL: NULL, MISSING: MISSING, makeCollection: makeCollection, makeDictionary: makeDictionary, err: err, globals: null, known: null, settable: null };
	var globals = g.__qoVbaParts.globals = {}, known = g.__qoVbaParts.known = {}, settable = g.__qoVbaParts.settable = {};

	// --- what the app asks for ---
	function modules() {
		var v = g.__qoApi.vbaProject, x = v && v.vbaXml; if (!x) return []; var out = [], re = /<Module\b([^>]*)>([\s\S]*?)<\/Module>/g, m, un = function (s) { return s.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&apos;/g, "'").replace(/&#x([0-9a-f]+);/gi, function (a, h) { return String.fromCharCode(parseInt(h, 16)); }).replace(/&#(\d+);/g, function (a, h) { return String.fromCharCode(+h); }).replace(/&amp;/g, "&"); };
		while ((m = re.exec(x))) { var n = /\bName="([^"]*)"/.exec(m[1]), t = /\bType="([^"]*)"/.exec(m[1]), s = /<SourceCode>([\s\S]*?)<\/SourceCode>/.exec(m[2]), raw = s ? un(s[1]) : ""; out.push({ name: n ? un(n[1]) : "", klass: !!t && t[1] === "Class", raw: raw, code: shown(raw) }); } return out;
	}
	// Without the lines the editor hides, so line numbers are those people see.
	function shown(code) { return code.replace(/\r\n?/g, "\n").replace(/^VERSION 1\.0 CLASS\nBEGIN\n[\s\S]*?\nEND\n/i, "").split("\n").filter(function (l) { return !/^\s*Attribute\s+(VB_|\w+\.VB_)/i.test(l); }).join("\n").replace(/\s+$/, ""); }
	function isDocument(m) { return m.klass && /Attribute VB_PredeclaredId = True/i.test(m.raw) && /VB_Base = "0\{0002/i.test(m.raw) || /^(ThisWorkbook|ThisDocument|Sheet\d+|Slide\d+)$/i.test(m.name); }
	// The modules, as shown to people: without the lines the editor hides.
	g.__qoVba = function () {
		return JSON.stringify(modules().map(function (m) { var code = m.code, subs = [], wrong = ""; try { subs = parse(m.code, m.name).order.filter(function (q) { return q.what === "sub" && !q.priv && !q.params.some(function (d) { return !d.opt; }); }).map(function (q) { return q.raw; }); } catch (e) { wrong = String(e.message || e); } return { name: m.name, code: code, subs: m.klass && !isDocument(m) ? [] : subs, wrong: wrong }; }));
	};
	g.__qoHasVba = function () { var v = g.__qoApi && g.__qoApi.vbaProject; return !!(v && v.filename); };
	// Runs one Sub as one step to undo. Gives what it printed and what went wrong.
	g.__qoRunVba = function (module, name, source) {
		var out = [], wrong = "", io = { print: function (s) { if (out.length < 2000) out.push(s); } };
		var code = function () {
			try {
				var l = (source ? [{ name: module, raw: "", code: source }] : modules()).filter(function (m) { return m.code; }), mods = []; l.forEach(function (m) { var doc = isDocument(m); try { var q = parse(m.code, m.name); q.klass = m.klass && !doc; if (doc && g.__qoVbaDoc) q.doc = function () { return g.__qoVbaDoc(m.name); }; mods.push(q); } catch (e) { if (m.name === module) throw e; } });
				var run = new Run(mods, io), home = mods.filter(function (m) { return m.name === module; })[0], q = home && home.procs[name.toLowerCase()]; if (!q) throw new Err(0, "There is no macro called " + name); err.clear(); g.__qoVbaBegin && g.__qoVbaBegin(run); run.call(q, [], run.spaceOf(home));
			} catch (e) { if (e && e.stop) return; wrong = e instanceof Err ? (e.at ? (e.mod ? e.mod + ", " : "") + "line " + e.at + ": " : "") + e.message + (e.number ? " (" + e.number + ")" : "") : String(e && e.message || e); }
		};
		g.__qoVbaNow = code; var other = g.__qoRunMacro("__qoVbaNow()"); g.__qoVbaNow = null; return JSON.stringify({ out: out.join("\n"), wrong: wrong || other || "" });
	};
})(this);
