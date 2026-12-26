import AppKit
import EngineHost

/// Word's ruler: margins, the paragraph's indents and its tab stops. Drag a marker to change it, click to add a tab, drag a tab off to remove it.
final class RulerView: NSView {
    struct State: Decodable, Equatable { var width, left, right, indentLeft, first, indentRight: Double, tabs: [[Double]] }
    weak var canvas: PagesCanvas?
    static let height: CGFloat = 24
    private var s: State?, drag: Mark?, at = 0.0
    private enum Mark: Equatable { case first, left, right, tab(Int) }
    override var isFlipped: Bool { true }
    override init(frame f: NSRect) { super.init(frame: f); clipsToBounds = true }   // macOS lets views draw outside themselves
    required init?(coder: NSCoder) { fatalError() }
    func reload() { guard canvas?.editor.kind == .document else { return }; let n = canvas.flatMap { Dialogs.read(State.self, $0.editor, "__qoRuler") }; if n != s || drag == nil { s = n; needsDisplay = true } }
    /// Points for one inch, and where the page's left edge is.
    private var k: CGFloat { (canvas?.editor.zoom ?? 1) * 72 }
    private var x0: CGFloat { canvas?.pageLeft ?? 0 }
    private func x(_ inch: Double) -> CGFloat { x0 + inch * k }
    private func place(_ m: Mark, _ s: State) -> Double { switch m { case .first: s.left + s.indentLeft + s.first; case .left: s.left + s.indentLeft; case .right: s.width - s.right - s.indentRight; case .tab(let i): s.left + s.tabs[i][0] } }
    override func draw(_ r: NSRect) {
        Chrome.ribbon.setFill(); bounds.fill(); guard let s else { return }
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, ink = NSColor(white: dark ? 0.75 : 0.35, alpha: 1), u = Prefs.unit, page = NSRect(x: x(0), y: 5, width: s.width * k, height: 14)
        NSColor(white: dark ? 0.26 : 0.82, alpha: 1).setFill(); page.fill(); NSColor(white: dark ? 0.4 : 1, alpha: 1).setFill(); NSRect(x: x(s.left), y: 5, width: (s.width - s.left - s.right) * k, height: 14).fill()
        ink.setFill(); let per = u.perInch == 1 ? 1.0 : 1 / 2.54, parts = u.perInch == 1 ? 8 : 4, a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9), .foregroundColor: ink]
        for i in Int(-s.left / per * Double(parts))...Int((s.width - s.left) / per * Double(parts)) {
            let p = x(s.left + Double(i) * per / Double(parts)); guard p > r.minX - 20, p < r.maxX + 20 else { continue }
            if i % parts == 0 { if i != 0 { let t = "\(abs(i / parts))" as NSString, w = t.size(withAttributes: a).width; t.draw(at: NSPoint(x: p - w / 2, y: 6), withAttributes: a) } } else { let h: CGFloat = i % (parts / 2) == 0 ? 6 : 3; NSRect(x: p, y: 12 - h / 2, width: 1, height: h).fill() }
        }
        for (i, t) in s.tabs.enumerated() { let p = x(drag == .tab(i) ? at : s.left + t[0]), q = NSBezierPath(); q.lineWidth = 1.6; let y: CGFloat = 18; q.move(to: NSPoint(x: p, y: y - 6)); q.line(to: NSPoint(x: p, y: y)); let kind = Int(t[1]); q.move(to: NSPoint(x: kind == 7 || kind == 1 || kind == 3 ? p - 4 : p, y: y)); q.line(to: NSPoint(x: kind == 8 || kind == 1 || kind == 3 ? p + 4 : p, y: y)); ink.setStroke(); if drag != .tab(i) || at >= 0 { q.stroke() } }
        for m in [Mark.first, .left, .right] {
            let p = x(drag == m ? at : place(m, s)), q = NSBezierPath()
            if m == .first { q.move(to: NSPoint(x: p - 5, y: 1)); q.line(to: NSPoint(x: p + 5, y: 1)); q.line(to: NSPoint(x: p + 5, y: 4)); q.line(to: NSPoint(x: p, y: 9)); q.line(to: NSPoint(x: p - 5, y: 4)) }
            else { q.move(to: NSPoint(x: p, y: 15)); q.line(to: NSPoint(x: p + 5, y: 20)); q.line(to: NSPoint(x: p + 5, y: 23)); q.line(to: NSPoint(x: p - 5, y: 23)); q.line(to: NSPoint(x: p - 5, y: 20)) }
            q.close(); NSColor.controlAccentColor.setFill(); q.fill(); NSColor(white: 0.2, alpha: 0.6).setStroke(); q.lineWidth = 0.7; q.stroke()
        }
    }
    private func inch(_ e: NSEvent) -> Double { let v = (convert(e.locationInWindow, from: nil).x - x0) / k, step = Prefs.unit.perInch == 1 ? 1 / 16.0 : 1 / 2.54 / 4; guard let s else { return v }; return e.modifierFlags.contains(.option) ? v : s.left + ((v - s.left) / step).rounded() * step }
    override func mouseDown(with e: NSEvent) {
        guard let s else { return }; let p = convert(e.locationInWindow, from: nil), near = { (m: Mark) in abs(self.x(self.place(m, s)) - p.x) < 7 }
        at = inch(e)
        if p.y < 10, near(.first) { drag = .first } else if p.y > 13, near(.left) { drag = .left } else if p.y > 13, near(.right) { drag = .right } else if let i = s.tabs.indices.first(where: { near(.tab($0)) }) { drag = .tab(i) }
        else if at > s.left, at < s.width - s.right { canvas?.editor.command("paraProps", ["tabs": (s.tabs + [[at - s.left, 8, 4]]).sorted { $0[0] < $1[0] }]) }
    }
    override func mouseDragged(with e: NSEvent) { guard drag != nil else { return }; at = inch(e); if case .tab = drag, !bounds.insetBy(dx: 0, dy: -14).contains(convert(e.locationInWindow, from: nil)) { at = -1 }; needsDisplay = true }
    override func mouseUp(with e: NSEvent) {
        guard let d = drag, let s else { return }; drag = nil; defer { reload() }; guard abs(at - place(d, s)) > 0.005 else { return }
        var v: [String: Any] = [:]
        switch d {
        case .right: v = Self.indents(s.indentLeft, s.first, max(0, s.width - s.right - at))
        case .left: let l = at - s.left; v = Self.indents(l, s.first, s.indentRight)          // the first line moves along, as in Word
        case .first: v = Self.indents(s.indentLeft, at - s.left - s.indentLeft, s.indentRight)
        case .tab(let i): var t = s.tabs; if at < 0 { t.remove(at: i) } else { t[i][0] = at - s.left }; v = ["tabs": t] }
        canvas?.editor.command("paraProps", v)
    }
    /// The dialog's way of saying the same thing: a left edge, and a first line or hanging amount.
    static func indents(_ left: Double, _ first: Double, _ right: Double) -> [String: Any] { ["left": first < 0 ? left + first : left, "right": right, "special": first > 0.001 ? 1 : first < -0.001 ? 2 : 0, "by": abs(first)] }
}
