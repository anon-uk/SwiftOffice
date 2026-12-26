import CoreGraphics
import CoreText
import EngineHost
import Foundation

/// Draws pages with Core Graphics. Used for printing, PDF export and as the reference in tests.
public final class CGPageCanvas: PageCanvas {
    private let ctx: CGContext, res: PageResources, pixel: CGFloat

    /// `ctx` must already map page millimetres (y down) to the output.
    public init(_ ctx: CGContext, _ res: PageResources) {
        self.ctx = ctx; self.res = res
        let t = ctx.ctm
        pixel = 1 / max(hypot(t.a, t.b), 0.0001)
    }

    /// Draws a page to a bitmap.
    /// `box` limits the picture to part of the page, in page units. A `clear` picture has nothing behind what is drawn.
    public static func snapshot(_ list: DisplayList, _ res: PageResources, scale: CGFloat, box: CGRect? = nil, clear: Bool = false) -> CGImage? {
        let b = box ?? CGRect(x: 0, y: 0, width: list.width, height: list.height), w = Int((b.width * scale).rounded()), h = Int((b.height * scale).rounded())
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: (clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue) else { return nil }
        if !clear { c.setFillColor(gray: 1, alpha: 1); c.fill([CGRect(x: 0, y: 0, width: w, height: h)]) }
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale); c.translateBy(x: -b.minX, y: -b.minY)
        list.draw(on: CGPageCanvas(c, res), res)
        return c.makeImage()
    }

    private func cg(_ c: RGBA) -> CGColor { CGColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: CGFloat(c.a)) }

    public func fill(_ path: CGPath, _ paint: Paint) {
        switch paint {
        case .color(let c):
            ctx.setFillColor(cg(c)); ctx.addPath(path); ctx.fillPath()
        case .gradient(let g):
            guard let cgg = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: g.stops.map { cg($0.color) } as CFArray,
                                       locations: g.stops.map(\.position)) else { return }
            ctx.saveGState(); ctx.addPath(path); ctx.clip(); ctx.concatenate(g.transform)
            let o: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            if g.radial { ctx.drawRadialGradient(cgg, startCenter: g.start, startRadius: g.r0, endCenter: g.end, endRadius: g.r1, options: o) }
            else { ctx.drawLinearGradient(cgg, start: g.start, end: g.end, options: o) }
            ctx.restoreGState()
        case .image(let name, let alpha, let tiled):
            guard let img = res.image(name) else { return }
            let b = path.boundingBox
            ctx.saveGState(); ctx.addPath(path); ctx.clip(); ctx.setAlpha(CGFloat(alpha))
            let size = tiled ? res.tile(name, img) : b.size
            var y = b.minY
            while y < b.maxY, size.width > 0, size.height > 0 {
                var x = b.minX
                while x < b.maxX { draw(img, CGRect(origin: CGPoint(x: x, y: y), size: size)); x += size.width }
                y += size.height
            }
            ctx.restoreGState()
        }
    }

    private func draw(_ img: CGImage, _ r: CGRect) {
        ctx.saveGState(); ctx.translateBy(x: r.minX, y: r.maxY); ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(origin: .zero, size: r.size)); ctx.restoreGState()
    }

    public func line(_ r: CGRect, vertical: Bool, _ color: RGBA) {
        ctx.setFillColor(cg(color)); ctx.fill([snapLine(r, vertical: vertical, pixel: pixel)])
    }

    public func glyph(_ font: PageFont, _ glyph: CGGlyph, _ t: CGAffineTransform, _ color: RGBA) {
        ctx.saveGState(); ctx.concatenate(t); ctx.setFillColor(cg(color)); ctx.textMatrix = .identity
        if font.bold { ctx.setTextDrawingMode(.fillStroke); ctx.setStrokeColor(cg(color)); ctx.setLineWidth(CTFontGetSize(font.font) / 32) }
        var g = glyph, p = CGPoint.zero
        CTFontDrawGlyphs(font.font, &g, &p, 1, ctx); ctx.restoreGState()
    }

    public func image(_ name: String, _ t: CGAffineTransform, crop: CGRect, alpha: Float) {
        guard var img = res.image(name) else { return }
        if crop != CGRect(x: 0, y: 0, width: 1, height: 1) {
            let w = CGFloat(img.width), h = CGFloat(img.height)
            guard let c = img.cropping(to: CGRect(x: crop.minX * w, y: crop.minY * h, width: crop.width * w, height: crop.height * h)) else { return }
            img = c
        }
        ctx.saveGState(); ctx.concatenate(t); ctx.setAlpha(CGFloat(alpha)); draw(img, CGRect(x: 0, y: 0, width: 1, height: 1)); ctx.restoreGState()
    }

    public func pushClip(_ path: CGPath) { ctx.saveGState(); ctx.addPath(path); ctx.clip() }
    public func popClip(_ count: Int) { for _ in 0..<count { ctx.restoreGState() } }
}

/// Keeps a border at least one device pixel thick, starting on a pixel boundary.
func snapLine(_ r: CGRect, vertical: Bool, pixel: CGFloat) -> CGRect {
    let thick = max(((vertical ? r.width : r.height) / pixel).rounded(), 1) * pixel
    if vertical { return CGRect(x: (r.midX - thick / 2) / pixel, y: r.minY, width: thick, height: r.height).snapX(pixel) }
    return CGRect(x: r.minX, y: (r.midY - thick / 2) / pixel, width: r.width, height: thick).snapY(pixel)
}
private extension CGRect {
    func snapX(_ p: CGFloat) -> CGRect { CGRect(x: origin.x.rounded() * p, y: minY, width: width, height: height) }
    func snapY(_ p: CGFloat) -> CGRect { CGRect(x: minX, y: origin.y.rounded() * p, width: width, height: height) }
}
