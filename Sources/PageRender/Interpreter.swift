import CoreGraphics
import CoreText
import EngineHost
import Foundation

extension DisplayList {
    /// Replays the page onto a canvas.
    public func draw(on canvas: PageCanvas, _ res: PageResources) {
        var i = 0
        func f() -> CGFloat { defer { i += 1 }; return i < ops.count ? CGFloat(ops[i]) : 0 }
        func n() -> Int { let v = f(); return v.isFinite ? Int(v) : 0 }
        func name(_ k: Int) -> String { strings.indices.contains(k) ? strings[k] : "" }
        func color() -> RGBA {
            let r = f(), g = f(), b = f(), a = f()
            return RGBA(r: Float(r / 255), g: Float(g / 255), b: Float(b / 255), a: Float(min(max(a / 255, 0), 1)))
        }
        var m = CGAffineTransform.identity
        var path = CGMutablePath()
        var paint = Paint.color(RGBA(r: 0, g: 0, b: 0, a: 1)), brush = RGBA(r: 0, g: 0, b: 0, a: 1)
        var pen = brush, width: CGFloat = 0, join = CGLineJoin.round, dash: [CGFloat] = []
        var font: PageFont?
        var layers: [Float] = []
        var alpha: Float { layers.reduce(1, *) }
        func faded(_ c: RGBA) -> RGBA { var c = c; c.a *= alpha; return c }

        func glyph(_ g: CGGlyph, _ x: CGFloat, _ y: CGFloat) {
            guard let font else { return }
            // Fonts are y-up; the page is y-down.
            canvas.glyph(font, g, CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x, ty: y).concatenating(m), faded(brush))
        }
        func text(_ s: String, _ x: CGFloat, _ y: CGFloat) {
            guard let font else { return }
            let u = Array(s.utf16)
            var g = [CGGlyph](repeating: 0, count: u.count), adv = [CGSize](repeating: .zero, count: u.count)
            CTFontGetGlyphsForCharacters(font.font, u, &g, u.count)
            CTFontGetAdvancesForGlyphs(font.font, .horizontal, g, &adv, u.count)
            var at = x
            for k in 0..<u.count { if g[k] != 0 { glyph(g[k], at, y) }; at += adv[k].width }
        }

        while i < ops.count {
            guard let op = Op(rawValue: Int(ops[i])) else { return assertionFailure("bad opcode \(ops[i]) at \(i)") }
            i += 1
            switch op {
            case .transform:
                let a = f(), b = f(), c = f(), d = f(), tx = f(), ty = f()
                m = CGAffineTransform(a: a, b: b, c: c, d: d, tx: tx, ty: ty)
            case .begin: path = CGMutablePath()
            case .move: path.move(to: CGPoint(x: f(), y: f()), transform: m)
            case .line:
                let p = CGPoint(x: f(), y: f())
                if path.isEmpty { path.move(to: p, transform: m) } else { path.addLine(to: p, transform: m) }
            case .curve:
                let a = CGPoint(x: f(), y: f()), b = CGPoint(x: f(), y: f()), c = CGPoint(x: f(), y: f())
                if path.isEmpty { path.move(to: a, transform: m) }
                path.addCurve(to: c, control1: a, control2: b, transform: m)
            case .close: if !path.isEmpty { path.closeSubpath() }
            case .fill:
                switch paint {
                case .color(let c): if c.a > 0 { canvas.fill(path, .color(faded(c))) }
                case .gradient(var g):
                    g.stops = g.stops.map { ($0.position, faded($0.color)) }
                    canvas.fill(path, .gradient(g))
                case .image(let s, let a, let t): canvas.fill(path, .image(s, alpha: a * alpha, tiled: t))
                }
            case .stroke:
                guard pen.a > 0, !path.isEmpty else { break }
                let scale = sqrt(abs(m.a * m.d - m.b * m.c))
                let w = max(width * scale, 0.05)
                let base = dash.isEmpty ? path : path.copy(dashingWithPhase: 0, lengths: dash.map { max($0 * scale, 0.01) })
                canvas.fill(base.copy(strokingWithWidth: w, lineCap: .butt, lineJoin: join, miterLimit: 10), .color(faded(pen)))
            case .brush: brush = color(); paint = .color(brush)
            case .pen:
                pen = color(); width = f()
                switch n() { case 0: join = .bevel; case 2: join = .miter; default: join = .round }
            case .dash: dash = (0..<n()).map { _ in f() }; if dash.reduce(0, +) <= 0 { dash = [] }
            case .font:
                let s = name(n()), face = n(), size = f(), b = n() == 1, it = n() == 1
                font = res.font(file: s, face: face, size: size, bold: b, italic: it)
            case .glyph: let g = n(), x = f(), y = f(); glyph(CGGlyph(truncatingIfNeeded: g), x, y)
            case .unicode:
                let code = n(), x = f(), y = f()
                if let u = UnicodeScalar(UInt32(max(code, 0))) { text(String(Character(u)), x, y) }
            case .text: let s = name(n()), x = f(), y = f(); text(s, x, y)
            case .image:
                let s = name(n()), x = f(), y = f(), w = f(), h = f(), a = f(), l = f(), t = f(), r = f(), b = f()
                canvas.image(s, CGAffineTransform(a: w, b: 0, c: 0, d: h, tx: x, ty: y).concatenating(m),
                             crop: CGRect(x: l, y: t, width: r - l, height: b - t), alpha: Float(a / 255) * alpha)
            case .clipRect: canvas.pushClip(CGPath(rect: CGRect(x: f(), y: f(), width: f(), height: f()), transform: &m))
            case .clipPath: canvas.pushClip(path.copy()!); path = CGMutablePath()
            case .clipPop: canvas.popClip(n())
            case .hline, .vline:
                let align = n(), at = f(), from = f(), to = f(), w = f()
                let off: CGFloat = align == 0 ? 0 : align == 1 ? -w / 2 : -w
                let r = op == .hline ? CGRect(x: from, y: at + off, width: to - from, height: w)
                                     : CGRect(x: at + off, y: from, width: w, height: to - from)
                if m.b == 0, m.c == 0 { canvas.line(r.applying(m), vertical: op == .vline, faded(pen)) }
                else { canvas.fill(CGPath(rect: r, transform: &m), .color(faded(pen))) }
            case .fillRect:
                let r = CGRect(x: f(), y: f(), width: f(), height: f())
                if brush.a > 0 { canvas.fill(CGPath(rect: r, transform: &m), .color(faded(brush))) }
            case .texture: let s = name(n()), mode = n(), a = f(); paint = .image(s, alpha: Float(a / 255), tiled: mode == 1)
            case .gradient:
                let radial = n() == 1, x0 = f(), y0 = f(), x1 = f(), y1 = f(), r0 = f(), r1 = f(), count = n()
                let stops = (0..<count).map { _ in (position: f(), color: color()) }
                paint = .gradient(Gradient(radial: radial, start: CGPoint(x: x0, y: y0), end: CGPoint(x: x1, y: y1),
                                           r0: r0, r1: r1, stops: stops.sorted { $0.position < $1.position }, transform: m))
            case .layerBegin: layers.append(Float(f()))
            case .layerEnd: _ = layers.popLast()
            case .effect:
                // What follows, up to `length` values, is drawn by the effect instead of here.
                let kind = Effect.Kind(rawValue: n()), length = n(), p = (0..<8).map { _ in f() }, box = CGRect(x: f(), y: f(), width: f(), height: f()), end = min(ops.count, i + max(0, length))
                if let kind { Effect.draw(kind, p, box, DisplayList(width: width, height: height, ops: Array(ops[i..<end]), strings: strings), on: canvas, res, alpha: alpha) }
                i = end
            case .effectEnd: break
            }
        }
    }
}
