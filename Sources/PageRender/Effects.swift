import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import EngineHost
import Foundation

/// Shadows, glow, soft edges and reflections: part of a page drawn on its own, then blurred, tinted or mirrored. Each result is kept, so it is made once.
enum Effect {
    /// Kinds in the order host.js sends them.
    enum Kind: Int { case shadow = 1, glow, soft, reflection, inner, solid }
    private static let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, .cacheIntermediates: false])

    /// Draws one effect. `p` holds eight settings, lengths in millimetres; `box` is where the shape is.
    static func draw(_ kind: Kind, _ p: [CGFloat], _ box: CGRect, _ part: DisplayList, on canvas: PageCanvas, _ res: PageResources, alpha: Float) {
        var p = p; if kind == .solid { let n = (p[6] / 1000).rounded(.down); p[6] -= n * 1000; p.append(n) }
        guard box.width.isFinite, box.height.isFinite, box.width < 3000, box.height < 3000, !part.ops.isEmpty else { return }
        var h = Hasher(); h.combine(kind.rawValue); p.forEach { h.combine($0) }; h.combine(box.minX); h.combine(box.minY); h.combine(box.width); h.combine(box.height); part.ops.forEach { h.combine($0) }; part.strings.forEach { h.combine($0) }
        let name = "effect:\(h.finalize())"
        let grow: CGFloat = switch kind { case .shadow: p[0] * 1.6 + max(abs(p[1]), abs(p[2])); case .glow: p[0] * 1.8; case .reflection: p[4] * 1.6; case .solid: p[0] + p[1] + (p[3] == 0 && p[4] == 0 && p[5] == 0 ? 0 : max(box.width, box.height) * (p[6] > 0 ? 0.6 : 0.25)); default: 0 }
        var frame = box.insetBy(dx: -grow - 1.5, dy: -grow - 1.5)
        if kind == .reflection { frame.size.height += box.height + p[3] }
        if !res.has(name) {
            let sharp = kind == .soft || kind == .reflection || kind == .solid, most = 2400 / max(frame.width, frame.height), scale = min(sharp ? 9 : 5, most)
            guard let image = make(kind, p, box, frame, part, res, scale) else { return }
            res.put(name, image)
        }
        canvas.image(name, CGAffineTransform(a: frame.width, b: 0, c: 0, d: frame.height, tx: frame.minX, ty: frame.minY), crop: CGRect(x: 0, y: 0, width: 1, height: 1), alpha: alpha)
    }

    /// The profile of each bevel, from the edge (0) to its full width (1): which way it faces, how steep it is, and whether it is flat rather than round.
    /// Angle, art deco, circle, convex, cool slant, cross, divot, hard edge, relaxed inset, riblet, slope, soft round.
    private static let bands: [[(CGFloat, CGFloat, CGFloat, CGFloat, Bool)]] = [
        [(0, 1, 1, 0.55, true)], [(0, 0.35, 1, 0.9, true), (0.35, 0.6, 1, 0.15, true), (0.6, 1, 1, 0.55, true)], [(0, 1, 1, 1, false)], [(0, 0.5, 1, 1.2, false), (0.5, 1, 1, 0.4, false)],
        [(0, 0.55, 1, 0.75, true), (0.55, 1, 1, 0.6, false)], [(0, 0.4, 1, 0.8, true), (0.6, 1, 1, 0.8, true)], [(0, 0.5, -1, 1, false), (0.5, 1, 1, 0.8, false)], [(0, 0.3, 1, 1, true), (0.3, 1, 1, 0.3, true)],
        [(0, 0.45, 1, 0.9, false), (0.45, 1, -1, 0.9, false)], [(0, 0.35, -1, 0.7, true), (0.35, 0.7, 1, 0.8, true), (0.7, 1, -1, 0.4, true)], [(0, 1, 1, 0.32, true)], [(0, 1, 1, 0.75, false)]]
    private static func make(_ kind: Kind, _ p: [CGFloat], _ box: CGRect, _ frame: CGRect, _ part: DisplayList, _ res: PageResources, _ k: CGFloat) -> CGImage? {
        guard let cg = CGPageCanvas.snapshot(part, res, scale: k, box: frame, clear: true) else { return nil }
        let source = CIImage(cgImage: cg), all = source.extent, empty = CIImage(color: .clear).cropped(to: all)
        func blur(_ i: CIImage, _ mm: CGFloat) -> CIImage { mm <= 0 ? i : i.applyingGaussianBlur(sigma: Double(mm * k / 2)).cropped(to: all) }
        /// The shape in one color.
        func tint(_ i: CIImage, _ c: ArraySlice<CGFloat>) -> CIImage {
            let v = Array(c)
            let flat = CIImage(color: CIColor(red: v[0], green: v[1], blue: v[2], alpha: v[3])).cropped(to: all), f = CIFilter.sourceInCompositing(); f.inputImage = flat; f.backgroundImage = i; return f.outputImage ?? i
        }
        func moved(_ i: CIImage, _ x: CGFloat, _ y: CGFloat) -> CIImage { i.transformed(by: CGAffineTransform(translationX: x * k, y: -y * k)).composited(over: empty).cropped(to: all) }
        func masked(_ i: CIImage, _ by: CIImage) -> CIImage { let f = CIFilter.sourceInCompositing(); f.inputImage = i; f.backgroundImage = by; return (f.outputImage ?? i).cropped(to: all) }
        func outside(_ i: CIImage, _ by: CIImage) -> CIImage { let f = CIFilter.sourceOutCompositing(); f.inputImage = i; f.backgroundImage = by; return (f.outputImage ?? i).cropped(to: all) }
        let out: CIImage
        switch kind {
        case .shadow: out = blur(tint(moved(source, p[1], p[2]), p[3..<7]), p[0])
        case .glow:
            let wide = CIFilter.morphologyMaximum(); wide.inputImage = source; wide.radius = Float(min(p[0] * k * 0.55, 90)); out = blur(tint((wide.outputImage ?? source).cropped(to: all), p[1..<5]), p[0] * 0.75)
        case .soft:
            let thin = CIFilter.morphologyMinimum(); thin.inputImage = source; thin.radius = Float(min(p[0] * k * 0.6, 90)); out = masked(source, blur((thin.outputImage ?? source).cropped(to: all), p[0] * 0.8))
        case .inner:
            let solid = CIImage(color: CIColor(red: p[3], green: p[4], blue: p[5], alpha: p[6])).cropped(to: all); out = masked(blur(outside(solid, moved(source, p[1], p[2])), p[0]), source)
        case .solid:
            // A bevel lights the edges toward the top left and shades the others.
            let bevel = min(p[1], min(box.width, box.height) / 2), strength = p[1] > 0 ? min(1, p[2] / p[1]) : 0; var face = source
            if bevel > 0.05, strength > 0 {
                let kind = p.count > 8 ? Int(p[8]) : 2, soft = blur(source, bevel * (kind == 11 ? 1.6 : 1)), d = bevel * 0.5, light = outside(moved(soft, -d, -d), moved(soft, d, d)), dark = outside(moved(soft, d, d), moved(soft, -d, -d))
                // The part of the shape that is at least this far from its edge.
                func within(_ mm: CGFloat) -> CIImage { guard mm > 0 else { return source }; let f = CIFilter.morphologyMinimum(); f.inputImage = source; f.radius = Float(min(mm * k, 120)); return (f.outputImage ?? source).cropped(to: all) }
                func even(_ i: CIImage) -> CIImage { let f = CIFilter.colorMatrix(); f.inputImage = i; f.aVector = CIVector(x: 0, y: 0, z: 0, w: 9); let c = CIFilter.colorClamp(); c.inputImage = f.outputImage; return (c.outputImage ?? i).cropped(to: all) }
                for q in bands[min(max(0, kind), 11)] {
                    let ring = q.0 == 0 && q.1 == 1 && !q.4 ? source : outside(within(bevel * q.0), within(bevel * q.1)), l = q.4 ? outside(even(light), even(dark)) : light, s = q.4 ? outside(even(dark), even(light)) : dark, up = q.2 > 0
                    face = masked(tint(up ? l : s, [1, 1, 1, 0.8 * strength * q.3][...]), ring).composited(over: masked(tint(up ? s : l, [0, 0, 0, 0.6 * strength * q.3][...]), ring).composited(over: face))
                }
            }
            // Turned about its middle: left and right, then up and down, then in its own plane. Nearer parts look larger with perspective.
            let c = CGPoint(x: (box.midX - frame.minX) * k, y: (frame.maxY - box.midY) * k), a = p[3] * .pi / 180, b = p[4] * .pi / 180, r = p[5] * .pi / 180, far = p[6] > 0 ? max(box.width, box.height) * k / 2 / tan(min(120, p[6]) * .pi / 360) + max(box.width, box.height) * k / 2 : 0
            func at(_ q: CGPoint, _ z: CGFloat) -> CGPoint {
                let x = q.x - c.x, y = q.y - c.y, x1 = x * cos(a) - z * sin(a), z1 = x * sin(a) + z * cos(a), y1 = y * cos(b) - z1 * sin(b), z2 = y * sin(b) + z1 * cos(b), s = far > 0 ? far / max(far * 0.1, far - z2) : 1
                return CGPoint(x: c.x + (x1 * cos(r) - y1 * sin(r)) * s, y: c.y + (x1 * sin(r) + y1 * cos(r)) * s)
            }
            func turned(_ i: CIImage, _ z: CGFloat) -> CIImage { let f = CIFilter.perspectiveTransform(); f.inputImage = i; f.topLeft = at(CGPoint(x: all.minX, y: all.maxY), z); f.topRight = at(CGPoint(x: all.maxX, y: all.maxY), z); f.bottomLeft = at(CGPoint(x: all.minX, y: all.minY), z); f.bottomRight = at(CGPoint(x: all.maxX, y: all.minY), z); return (f.outputImage ?? i).cropped(to: all) }
            var solid = empty; let deep = p[0] * k
            if deep > 0.5, p[3] != 0 || p[4] != 0 || p[6] > 0 {
                let n = Int(p[7]), v = [CGFloat(n >> 16 & 255), CGFloat(n >> 8 & 255), CGFloat(n & 255)].map { $0 / 255 }, steps = min(48, max(2, Int(deep / 1.5)))
                for i in 0...steps { let t = CGFloat(i) / CGFloat(steps), shade = 0.5 + 0.18 * t; solid = turned(tint(source, [v[0] * shade, v[1] * shade, v[2] * shade, 1][...]), -deep * (1 - t)).composited(over: solid) }
            }
            out = (p[3] == 0 && p[4] == 0 && p[5] == 0 && p[6] == 0 ? face : turned(face, 0)).composited(over: solid)
        case .reflection:
            // Mirrored below the shape, and fading out with distance.
            let foot = (frame.maxY - box.maxY) * k, flipped = source.transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 2 * foot - p[3] * k)).composited(over: empty).cropped(to: all), g = CIFilter.linearGradient()
            g.point0 = CGPoint(x: 0, y: foot - p[3] * k); g.color0 = CIColor(red: 1, green: 1, blue: 1, alpha: p[0]); g.point1 = CGPoint(x: 0, y: foot - (p[3] + box.height * p[2]) * k); g.color1 = CIColor(red: 1, green: 1, blue: 1, alpha: p[1])
            guard let fade = g.outputImage?.cropped(to: CGRect(x: all.minX, y: g.point1.y, width: all.width, height: max(1, g.point0.y - g.point1.y))).composited(over: empty) else { return nil }
            out = blur(masked(flipped, fade), p[4])
        }
        return context.createCGImage(out, from: all, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }
}
