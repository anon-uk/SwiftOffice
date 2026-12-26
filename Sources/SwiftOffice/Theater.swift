import AppKit
import QuartzCore

/// The transitions that need depth. Both slides become pictures on cards, tiles or strips that Core Animation moves in space.
final class Theater {
    static let kinds: Set<Int> = [14, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49]
    let root = CALayer()
    private let type: Int, option: Int, w: CGFloat, h: CGFloat, old: CGImage, new: CGImage
    private var a: [CALayer] = [], b: [CALayer] = [], shade = CALayer(), spots: [(x: CGFloat, y: CGFloat, r: CGFloat)] = []
    private var mid: CGPoint { CGPoint(x: w / 2, y: h / 2) }

    init(_ type: Int, _ option: Int, _ size: CGSize, old: CGImage, new: CGImage) {
        self.type = type; self.option = option; w = size.width; h = size.height; self.old = old; self.new = new
        root.frame = CGRect(origin: .zero, size: size); root.backgroundColor = .black; root.masksToBounds = true; var p = CATransform3DIdentity; p.m34 = -1 / (w * 1.5); root.sublayerTransform = p
        switch type {
        case 14: b = [card(new)]; a = option == 30 ? tiles(old, 24, 1) : tiles(old, 1, 16)
        case 21: a = tiles(old, 24, 14); b = tiles(new, 24, 14)
        case 24: b = tiles(new, 32, 18); a = tiles(old, 32, 18)
        case 25: b = tiles(new, 14, 9); a = tiles(old, 14, 9); (a + b).forEach { hexagon($0) }
        case 33: a = tiles(old, 26, 15); b = tiles(new, 26, 15); if option < 87 { (a + b).forEach { diamond($0) } }; b.insert(card(new), at: 0); root.insertSublayer(b[0], at: 0); b[0].opacity = 0
        case 36: let strips = option < 98; a = strips ? tiles(old, 20, 1) : tiles(old, 12, 8); b = strips ? tiles(new, 20, 1) : tiles(new, 12, 8)
        case 27: b = [card(new)]; a = option == 69 ? tiles(old, 1, 2) : tiles(old, 2, 1)
        case 28: a = [card(old)]; b = option == 71 ? tiles(new, 1, 2) : tiles(new, 2, 1)
        case 40, 39, 41: b = [card(new)]; a = type == 39 ? tiles(old, 1, 24) : tiles(old, 32, 1)
        case 42: b = [card(new)]; a = tiles(old, 10, 6)
        case 43: b = [card(new)]; a = shards(old)
        case 44: b = [card(new)]; a = tiles(old, 12, 8)
        case 45, 47: b = [card(new)]; a = chain(old, 0, 1, 20)
        case 46: b = [card(new)]; a = chain(old, 0.5, 1, 14); let l = part(old, CGRect(x: 0, y: 0, width: 0.5, height: 1)); l.zPosition = -0.5; root.addSublayer(l); a.append(l)
        case 48, 49: b = [card(new)]; a = chain(old, 0, 1, type == 48 ? 4 : 8)
        default: b = [card(new)]; a = [card(old)]
        }
        shade.frame = root.bounds; shade.backgroundColor = type == 35 ? .white : .black; shade.opacity = 0; shade.zPosition = w * 2; root.addSublayer(shade)
        // Numbers that look random but are the same every time.
        var s = UInt64(987654321); func r() -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(s >> 40) / CGFloat(1 << 24) }; spots = (0..<max(a.count, b.count)).map { _ in (r(), r(), r()) }
    }
    private func card(_ i: CGImage) -> CALayer { let l = CALayer(); l.contents = i; l.bounds = CGRect(x: 0, y: 0, width: w, height: h); l.position = mid; l.isDoubleSided = true; root.addSublayer(l); return l }
    /// A piece of a picture where it belongs. `r` is in parts of the slide, measured from the bottom left.
    private func part(_ i: CGImage, _ r: CGRect) -> CALayer { let l = CALayer(); l.contents = i; l.contentsRect = r; l.bounds = CGRect(x: 0, y: 0, width: r.width * w + 0.6, height: r.height * h + 0.6); l.position = CGPoint(x: r.midX * w, y: r.midY * h); return l }
    private func tiles(_ i: CGImage, _ c: Int, _ n: Int) -> [CALayer] { (0..<(c * n)).map { k in let l = part(i, CGRect(x: CGFloat(k % c) / CGFloat(c), y: CGFloat(k / c) / CGFloat(n), width: 1 / CGFloat(c), height: 1 / CGFloat(n))); root.addSublayer(l); return l } }
    private func cut(_ l: CALayer, _ p: [CGPoint]) { let m = CAShapeLayer(), q = CGMutablePath(); q.addLines(between: p.map { CGPoint(x: $0.x * l.bounds.width, y: $0.y * l.bounds.height) }); q.closeSubpath(); m.path = q; l.mask = m }
    private func grown(_ l: CALayer, _ k: CGFloat) { // a larger piece, so shapes with corners still cover the slide
        let r = l.contentsRect, x = r.width * (k - 1) / 2, y = r.height * (k - 1) / 2; l.contentsRect = r.insetBy(dx: -x, dy: -y); l.bounds.size = CGSize(width: l.bounds.width * k, height: l.bounds.height * k) }
    private func hexagon(_ l: CALayer) { grown(l, 1.5); cut(l, [.init(x: 0.5, y: 1), .init(x: 1, y: 0.75), .init(x: 1, y: 0.25), .init(x: 0.5, y: 0), .init(x: 0, y: 0.25), .init(x: 0, y: 0.75)]) }
    private func diamond(_ l: CALayer) { grown(l, 1.9); cut(l, [.init(x: 0.5, y: 1), .init(x: 1, y: 0.5), .init(x: 0.5, y: 0), .init(x: 0, y: 0.5)]) }
    private func shards(_ i: CGImage) -> [CALayer] { (tiles(i, 9, 6) + tiles(i, 9, 6)).enumerated().map { k, l in let up = k < 54, flip = (k % 54) % 2 == 0; cut(l, up ? (flip ? [.init(x: 0, y: 0), .init(x: 1, y: 0), .init(x: 0, y: 1)] : [.init(x: 0, y: 0), .init(x: 1, y: 0), .init(x: 1, y: 1)]) : (flip ? [.init(x: 1, y: 1), .init(x: 1, y: 0), .init(x: 0, y: 1)] : [.init(x: 0, y: 1), .init(x: 0, y: 0), .init(x: 1, y: 1)])); return l } }
    /// Strips hinged one to the next, so that turning each a little bends the whole sheet.
    private func chain(_ i: CGImage, _ from: CGFloat, _ to: CGFloat, _ n: Int) -> [CALayer] {
        let s = (to - from) / CGFloat(n); var up: CALayer = root, out: [CALayer] = []
        for k in 0..<n { let hinge = CATransformLayer(); hinge.anchorPoint = CGPoint(x: 0, y: 0.5); hinge.bounds = CGRect(x: 0, y: 0, width: s * w, height: h); hinge.position = CGPoint(x: k == 0 ? from * w : s * w, y: h / 2)
            let f = part(i, CGRect(x: from + s * CGFloat(k), y: 0, width: s, height: 1)); f.position = CGPoint(x: s * w / 2, y: h / 2); hinge.addSublayer(f); let back = CALayer(); back.frame = f.frame; back.backgroundColor = NSColor(white: 0.86, alpha: 1).cgColor; back.zPosition = -0.4; hinge.addSublayer(back); up.addSublayer(hinge); up = hinge; out.append(hinge) }
        return out
    }
    private func ease(_ t: CGFloat) -> CGFloat { let t = min(1, max(0, t)); return t < 0.5 ? 2 * t * t : 1 - (2 - 2 * t) * (2 - 2 * t) / 2 }
    /// How far a piece is when each starts `late` (0 to 1) after the first, and all take `span` of the time.
    private func turn(_ q: CGFloat, _ late: CGFloat, _ span: CGFloat) -> CGFloat { ease((q - late * (1 - span)) / span) }
    private func move(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CATransform3D { CATransform3DMakeTranslation(x, y, z) }
    private func spin(_ t: CATransform3D, _ deg: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat = 0) -> CATransform3D { CATransform3DRotate(t, deg * .pi / 180, x, y, z) }
    private func hinge(_ l: CALayer, _ ax: CGFloat, _ ay: CGFloat) { guard l.anchorPoint != CGPoint(x: ax, y: ay) else { return }; let f = l.bounds, p = l.position, o = l.anchorPoint; l.anchorPoint = CGPoint(x: ax, y: ay); l.position = CGPoint(x: p.x + (ax - o.x) * f.width, y: p.y + (ay - o.y) * f.height) }
    private func dim(_ l: CALayer, _ v: CGFloat) { l.opacity = Float(min(1, max(0, v))) }

    /// The scene when `q` of the time has passed.
    func show(_ q: Double) {
        let t = CGFloat(q), e = ease(t), o = a.first!, n = b.first!, k = CGFloat(max(1, a.count - 1))
        func sign(_ left: Set<Int>) -> CGFloat { left.contains(option) ? -1 : 1 }
        // Kept well behind whatever leaves, and as much larger as it is farther away, so it looks the same size.
        if [38, 39, 40, 41, 43, 44, 45, 46, 47, 48, 49].contains(type) { n.transform = CATransform3DScale(move(0, 0, -w * 1.2), 1.8, 1.8, 1) }
        switch type {
        case 14: for (i, l) in a.enumerated() { let d: CGFloat = i % 2 == 0 ? 1 : -1; l.transform = option == 30 ? move(0, d * h * e, 1) : move(d * w * e, 0, 1) }
        case 20: if option == 38 { o.zPosition = 1; o.transform = CATransform3DMakeScale(max(0.001, 1 - e), max(0.001, 1 - e), 1) } else { n.zPosition = 1; n.transform = CATransform3DMakeScale(max(0.001, e), max(0.001, e), 1) }
        case 21: // every tile is drawn into the middle, and the new ones come back out
            for (all, inward) in [(a, true), (b, false)] { for (i, l) in all.enumerated() { let p = l.position, dx = p.x - mid.x, dy = p.y - mid.y, late = option == 39 ? 1 - p.x / w : option == 40 ? p.x / w : option == 41 ? p.y / h : 1 - p.y / h, u = inward ? turn(min(1, t * 2), late, 0.55) : 1 - turn(max(0, t * 2 - 1), late, 0.55)
                l.transform = CATransform3DScale(spin(spin(move(-dx * u, -dy * u, 0), 200 * u, 0, 0, 1), 180 * u * spots[i].x, 1, 1), max(0.02, 1 - u * 0.9), max(0.02, 1 - u * 0.9), 1); dim(l, u >= 0.99 ? 0 : 1) } }
        case 22: let s = sign([43]), x = sin(.pi * t) * w * 0.62; o.transform = spin(move(s * x, 0, -w * 0.5 * e), s * 40 * sin(.pi * t), 0, 1); n.transform = spin(move(-s * x, 0, -w * 0.5 * (1 - e)), -s * 40 * sin(.pi * t), 0, 1); o.zPosition = t < 0.5 ? 1 : 0; n.zPosition = t < 0.5 ? 0 : 1
        case 23: let s = sign([45]), back = -sin(.pi * t) * w * 0.35; o.transform = spin(move(0, 0, back), s * 180 * e, 0, 1); n.transform = spin(move(0, 0, back), s * (180 * e - 180), 0, 1); o.isHidden = e > 0.5; n.isHidden = e <= 0.5
        case 24: // a wave runs over the slide and leaves the new one behind it
            let c: CGPoint = switch option { case 47: .init(x: 0, y: h); case 48: .init(x: w, y: h); case 49: .zero; case 50: .init(x: w, y: 0); default: mid }, far = option == 51 ? hypot(w, h) / 2 : hypot(w, h)
            for i in a.indices { let p = a[i].position, d = hypot(p.x - c.x, p.y - c.y) / far, x = (t * 1.5 - d) / 0.5, wave = x > 0 && x < 1 ? sin(x * .pi * 2) * (1 - x) : 0, r = max(1, hypot(p.x - c.x, p.y - c.y)), m = move((p.x - c.x) / r * wave * w * 0.012, (p.y - c.y) / r * wave * w * 0.012, wave * w * 0.05); a[i].transform = m; b[i].transform = m; dim(b[i], ease(x * 1.4)); a[i].zPosition = -1 }
        case 25: for i in a.indices { let p = a[i].position, d = hypot(p.x - mid.x, p.y - mid.y) / hypot(w, h) * 2, u = turn(min(1, t * 1.8), d * 0.6 + spots[i].x * 0.4, 0.5), v = turn(max(0, t * 1.8 - 0.8), (1 - d) * 0.6 + spots[i].y * 0.4, 0.5); a[i].transform = spin(move(0, 0, u * w * 1.3), 120 * u, 0, 0, 1); dim(a[i], 1 - u); b[i].transform = spin(move(0, 0, -(1 - v) * w * 1.2), -120 * (1 - v), 0, 0, 1); dim(b[i], v) }
        case 26: // two sides of a turning box, seen from outside or, when inverted, from inside
            let v = (option - 53) % 4, inside = [57, 58, 59, 60, 65, 66, 67, 68].contains(option), flat = v < 2, d = (flat ? w : h) / 2, s: CGFloat = v == 0 || v == 3 ? -1 : 1, g: CGFloat = inside ? -1 : 1, back = -sin(.pi * t) * w * 0.22 * (inside ? 0 : 1)
            func side(_ deg: CGFloat) -> CATransform3D { CATransform3DTranslate(spin(CATransform3DTranslate(CATransform3DIdentity, 0, 0, back - g * d), deg, flat ? 0 : 1, flat ? 1 : 0), 0, 0, g * d) }
            let dir = flat ? s : -s; o.transform = side(dir * 90 * e * g); n.transform = side(dir * (90 * e - 90) * g); o.zPosition = e < 0.5 ? 1 : 0; n.zPosition = e < 0.5 ? 0 : 1; if [61, 62, 63, 64, 65, 66, 67, 68].contains(option) { dim(o, 1.6 - 1.6 * e); dim(n, 1.6 * e) }
        case 27: n.transform = move(0, 0, -w * 0.9 * (1 - e)); dim(n, 0.3 + e); let up = option == 69; hinge(a[0], up ? 0.5 : 0, up ? 0 : 0.5); hinge(a[1], up ? 0.5 : 1, up ? 1 : 0.5); for (i, l) in a.enumerated() { let s: CGFloat = i == 0 ? -1 : 1; l.zPosition = 1; l.transform = spin(CATransform3DIdentity, s * 105 * e * (up ? -1 : 1), up ? 1 : 0, up ? 0 : 1); dim(l, 3.2 - 3.2 * t) }
        case 28: o.transform = move(0, 0, -w * 1.2 * e); dim(o, 1 - e); let up = option == 71; hinge(b[0], up ? 0.5 : 0, up ? 0 : 0.5); hinge(b[1], up ? 0.5 : 1, up ? 1 : 0.5); for (i, l) in b.enumerated() { let s: CGFloat = i == 0 ? 1 : -1; l.zPosition = 1; l.transform = spin(CATransform3DIdentity, s * 100 * (1 - e) * (up ? -1 : 1) * -1, up ? 1 : 0, up ? 0 : 1); dim(l, t * 4) }
        case 29: let s = sign([73]); func at(_ d: CGFloat) -> CATransform3D { let r = h * 2.4; return CATransform3DTranslate(spin(move(0, -r, 0), d, 0, 0, 1), 0, r, 0) }; o.transform = at(s * -48 * e); n.transform = at(s * 48 * (1 - e)); dim(o, 2 - 2 * t); dim(n, 2 * t)
        case 30: let s = sign([75]), z = -sin(.pi * t) * w * 0.55; func at(_ x: CGFloat) -> CATransform3D { spin(move(x * w * 1.12, 0, z - abs(x) * w * 0.35), -x * 38, 0, 1) }; o.transform = at(s * e); n.transform = at(-s * (1 - e))
        case 31: let s = sign([77]), z = -sin(.pi * t) * w * 0.3; for (l, x) in [(o, s * e), (n, -s * (1 - e))] { l.transform = spin(move(x * w * 1.05, 0, z), x * 25, 0, 1) }
        case 32: let v = option - 79, x: CGFloat = v == 0 ? -1 : v == 1 ? 1 : 0, y: CGFloat = v == 2 ? 1 : v == 3 ? -1 : 0; o.transform = move(x * w * e, y * h * e, 0); n.transform = move(-x * w * (1 - e), -y * h * (1 - e), 0)
        case 33: let v = (option - 83) % 4, m = Array(b.dropFirst()); for i in a.indices { let p = a[i].position, d = v == 0 ? 1 - p.x / w : v == 1 ? p.x / w : v == 2 ? p.y / h : 1 - p.y / h, u = turn(t, d * 0.75 + spots[i].x * 0.25, 0.35), r = spin(move(0, 0, sin(.pi * u) * w * 0.1), 180 * u, v < 2 ? 0 : 1, v < 2 ? 1 : 0), q = spin(move(0, 0, sin(.pi * u) * w * 0.1), 180 * u - 180, v < 2 ? 0 : 1, v < 2 ? 1 : 0); a[i].transform = r; m[i].transform = q; a[i].isHidden = u > 0.5; m[i].isHidden = u <= 0.5 }; b[0].opacity = t > 0.97 ? 1 : 0
        case 34: let inward = option < 93, bounce = option == 92 || option == 94 ? sin(e * .pi) * 0.08 : 0; o.transform = CATransform3DMakeScale(inward ? 1 + e * 1.2 : max(0.05, 1 - e * 0.6), inward ? 1 + e * 1.2 : max(0.05, 1 - e * 0.6), 1); let s = inward ? 0.4 + 0.6 * e + bounce : 1.9 - 0.9 * e - bounce; n.transform = CATransform3DMakeScale(s, s, 1); dim(o, 1 - 1.7 * t); dim(n, 1.7 * t - 0.4); root.backgroundColor = .white
        case 35: shade.opacity = Float(t < 0.25 ? t * 4 : max(0, 1 - (t - 0.25) / 0.75)); o.isHidden = t > 0.25; n.isHidden = t <= 0.25
        case 36: let out: CGFloat = option == 97 || option == 99 ? 1 : -1; for i in a.indices { let r = spots[i], u = turn(min(1, t * 1.9), r.x, 0.55), v = 1 - turn(max(0, t * 1.9 - 0.9), r.y, 0.55); a[i].transform = spin(move((r.y - 0.5) * w * 0.5 * u, (r.r - 0.5) * h * 0.6 * u, out * w * 0.9 * u), 160 * (r.x - 0.5) * u, r.y, 1); dim(a[i], 1.4 - 1.4 * u); b[i].transform = spin(move((r.r - 0.5) * w * 0.5 * v, (r.x - 0.5) * h * 0.6 * v, -out * w * 0.9 * v), 160 * (r.r - 0.5) * v, r.x, 1); dim(b[i], 1.4 - 1.4 * v) }
        case 37: let s = sign([100, 102]), black = option >= 102; o.transform = move(s * w * 0.12 * e, 0, 0); n.transform = move(-s * w * 0.12 * (1 - e), 0, 0); if black { dim(o, 1 - 2 * t); dim(n, 2 * t - 1) } else { n.zPosition = 1; dim(n, e) }
        case 38: let s: CGFloat = option == 105 || option == 107 ? -1 : 1; hinge(o, 0.5, 0); o.zPosition = 1; let f = t * t; o.transform = spin(CATransform3DIdentity, -s * 95 * f, 1, 0.06 * s); dim(o, 6 - 6 * t)
        case 39: for (i, l) in a.enumerated() { let d = CGFloat(i) / k, u = turn(t, 1 - d, 0.5); l.zPosition = 1; l.transform = spin(move(0, h * 1.3 * u, sin(d * 9 + t * 12) * w * 0.04 * sin(.pi * min(1, u * 1.5)) + w * 0.1 * u), 40 * sin(d * 7 + t * 10) * u, 1, 0) }
        case 40: for (i, l) in a.enumerated() { let d = CGFloat(i) / k, left = d < 0.5, edge: CGFloat = left ? 0 : 1, x = (edge - d) * w * 0.86 * e, out = (left ? -1 : 1) * w * 0.2 * max(0, e - 0.7) / 0.3; l.zPosition = 1; l.transform = spin(move(x + out, 0, sin(CGFloat(i) * 1.7) * w * 0.03 * e), (i % 2 == 0 ? 62 : -62) * e, 0, 1) }
        case 41: let s: CGFloat = option == 117 || option == 119 ? -1 : 1; for (i, l) in a.enumerated() { let d = CGFloat(i) / k, u = turn(t, s > 0 ? 1 - d : d, 0.6); l.zPosition = 1; l.transform = spin(move(s * w * 1.4 * u, sin(d * 6 + t * 9) * h * 0.05 * u, sin(d * 8 - t * 14) * w * 0.08 * sin(.pi * min(1, t * 1.3))), 50 * sin(d * 8 - t * 14) * min(1, t * 3), 0, 1) }
        case 42: for (i, l) in a.enumerated() { let p = l.position, u = turn(t, spots[i].x * 0.5 + p.x / w * 0.5, 0.5); l.zPosition = 1; l.transform = spin(CATransform3DScale(move((mid.x - p.x) * 0.3 * u, h * 0.15 * u, w * 0.3 * u), 1 - 0.5 * u, 1 - 0.5 * u, 1), 90 * u, 0, 1); dim(l, 1 - u) }; dim(n, 0.2 + e)
        case 43: for (i, l) in a.enumerated() { let r = spots[i % spots.count], p = l.position, u = max(0, t - 0.08 - r.x * 0.15) / 0.77, g = u * u; l.zPosition = 1; l.transform = spin(move((p.x - mid.x) * 0.9 * u, (p.y - mid.y) * 0.5 * u - h * 1.5 * g, w * 0.45 * u * r.y), 260 * u * (r.r - 0.5), r.x, r.y, 0.4); dim(l, 5 - 5 * t) }
        case 44: for (i, l) in a.enumerated() { let r = spots[i], p = l.position, u = ease(min(1, t * 1.6)), f = max(0, t * 1.6 - 0.75) / 0.85; l.zPosition = 1; l.transform = spin(move((mid.x - p.x) * 0.88 * u + w * 0.1 * f, (mid.y - p.y) * 0.85 * u - h * 1.1 * f * f, (r.x - 0.5) * w * 0.2 * u), 230 * (r.y - 0.5) * u, r.x, r.r, 0.3); dim(l, 4 - 4 * t) }
        case 45, 46, 47: // the sheet bends as it is lifted by its right edge and turned over to the left
            let strips = a.filter { $0 is CATransformLayer }, c = CGFloat(strips.count); for (i, l) in strips.enumerated() { let bend = sin(.pi * min(1, t * 1.1)) * (type == 45 ? 9 : 7); l.transform = spin(CATransform3DIdentity, i == 0 ? -min(178, 178 * e + (type == 45 ? 0 : 1)) + bend * c * 0.35 : -bend * (CGFloat(i) / c), type == 45 ? 0.08 : 0, 1) }; strips.first?.zPosition = 2; if type != 46 { strips.first.map { dim($0, 5.5 - 5.5 * t) } } else if t > 0.98 { a.forEach { $0.isHidden = true } } else { a.forEach { $0.isHidden = false } }
        case 48, 49: // folded up, then flown away
            let f = ease(min(1, t * 2)), g = max(0, t * 2 - 1); for (i, l) in a.enumerated() where i > 0 { l.transform = spin(CATransform3DIdentity, (i % 2 == 0 ? -1 : 1) * (type == 48 ? 150 : 165) * f, 0, 1) }; let s: CGFloat = type == 48 ? 0.75 : 0.6; o.zPosition = 2; o.transform = CATransform3DScale(spin(move(w * 0.3 * f + w * 1.1 * g * g, h * 0.12 * f + h * 0.9 * g, -w * 0.4 * g), 28 * f * (type == 48 ? 1 : 0.4), 0.2, 0.3, 1), 1 - f * s * 0.6, 1 - f * s, 1); dim(o, 5 - 5 * t)
        default: dim(n, e)
        }
    }
}

#if DEBUG
import Metal
extension Theater {
    /// Each transition at three moments, drawn by the graphics chip, for looking over.
    static func sheet(_ a: CGImage, _ b: CGImage) -> Data {
        let size = CGSize(width: 320, height: 180), all = kinds.sorted(), dev = MTLCreateSystemDefaultDevice()!, q = dev.makeCommandQueue()!, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 320, height: 180, mipmapped: false); d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        let c = CGContext(data: nil, width: 320 * 12, height: 200 * ((all.count + 3) / 4), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.setFillColor(CGColor(gray: 0.2, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        for (n, k) in all.enumerated() { for (m, t) in [0.25, 0.5, 0.75].enumerated() {
            let first = Effects.transitionOptions(k).first?.1 ?? 0, s = Theater(k, first, size, old: a, new: b), stand = CALayer(); stand.frame = CGRect(origin: .zero, size: size); stand.addSublayer(s.root); s.root.transform = CATransform3DMakeScale(1, -1, 1); CATransaction.begin(); CATransaction.setDisableActions(true); s.show(t); CATransaction.commit(); CATransaction.flush()
            let x = dev.makeTexture(descriptor: d)!, r = CARenderer(mtlTexture: x, options: [kCARendererMetalCommandQueue: q]); r.layer = stand; r.bounds = stand.bounds; CATransaction.flush(); r.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil); r.addUpdate(stand.bounds); r.render(); r.endFrame(); let cb = q.makeCommandBuffer()!; cb.commit(); cb.waitUntilCompleted()
            var px = [UInt8](repeating: 0, count: 320 * 180 * 4); x.getBytes(&px, bytesPerRow: 1280, from: MTLRegionMake2D(0, 0, 320, 180), mipmapLevel: 0); let at = CGPoint(x: (n % 4 * 3 + m) * 320, y: c.height - (n / 4 + 1) * 200)
            if let p = CGDataProvider(data: Data(px) as CFData), let i = CGImage(width: 320, height: 180, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 1280, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent) { c.draw(i, in: CGRect(x: at.x + 2, y: at.y + 2, width: 316, height: 178)) }
        } }
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }
}
#endif
