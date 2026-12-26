import CoreGraphics
import CoreText
import EngineHost
import IOSurface
import Metal
import simd

struct Vertex { var pos: SIMD2<Float>; var uv: SIMD2<Float>; var color: SIMD4<Float>; var mode: Float; var pad: Float = 0 }

/// Shared GPU state: pipelines, glyph atlas and image textures.
public final class GPU {
    public let device: MTLDevice, queue: MTLCommandQueue
    public static let samples = 4, format = MTLPixelFormat.bgra8Unorm
    enum Mode: Float { case solid = 0, glyph, image, linear, radial }
    enum Stencil: CaseIterable { case open, clipped, fan, fanClipped, cover, clipClear, clipSet, clipReset }
    let color: MTLRenderPipelineState, stencilOnly: MTLRenderPipelineState
    let depth: [Stencil: MTLDepthStencilState]
    let clamp: MTLSamplerState, tile: MTLSamplerState
    private var images: [String: MTLTexture] = [:]
    let blank: MTLTexture

    public init() throws {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { throw EngineError(description: "This Mac has no Metal GPU") }
        device = d; queue = q
        let lib = try d.makeLibrary(source: Self.shader, options: nil)
        func pipeline(_ write: MTLColorWriteMask) throws -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = lib.makeFunction(name: "vert"); p.fragmentFunction = lib.makeFunction(name: "frag")
            p.rasterSampleCount = Self.samples; p.stencilAttachmentPixelFormat = .stencil8
            let c = p.colorAttachments[0]!
            c.pixelFormat = Self.format; c.writeMask = write; c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
            c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try d.makeRenderPipelineState(descriptor: p)
        }
        color = try pipeline(.all); stencilOnly = try pipeline([])
        // Bit 7 marks the clip region; bits 0-6 hold the winding count while a path is filled.
        func state(_ s: Stencil) -> MTLDepthStencilState {
            let front = MTLStencilDescriptor(), back = MTLStencilDescriptor()
            for f in [front, back] {
                switch s {
                case .open: f.stencilCompareFunction = .always; f.writeMask = 0
                case .clipped: f.stencilCompareFunction = .equal; f.readMask = 0x80; f.writeMask = 0
                case .fan, .fanClipped:
                    f.stencilCompareFunction = s == .fan ? .always : .equal; f.readMask = 0x80; f.writeMask = 0x7F
                    f.depthStencilPassOperation = f === front ? .incrementWrap : .decrementWrap
                case .cover: f.stencilCompareFunction = .notEqual; f.readMask = 0x7F; f.writeMask = 0x7F; f.depthStencilPassOperation = .zero
                case .clipClear: f.stencilCompareFunction = .equal; f.readMask = 0x7F; f.writeMask = 0x80; f.depthStencilPassOperation = .zero
                case .clipSet: f.stencilCompareFunction = .notEqual; f.readMask = 0x7F; f.writeMask = 0xFF; f.depthStencilPassOperation = .replace
                case .clipReset: f.stencilCompareFunction = .always; f.writeMask = 0xFF; f.depthStencilPassOperation = .zero
                }
            }
            let ds = MTLDepthStencilDescriptor(); ds.frontFaceStencil = front; ds.backFaceStencil = back
            return d.makeDepthStencilState(descriptor: ds)!
        }
        depth = Dictionary(uniqueKeysWithValues: Stencil.allCases.map { ($0, state($0)) })
        func sampler(_ m: MTLSamplerAddressMode) -> MTLSamplerState {
            let s = MTLSamplerDescriptor(); s.minFilter = .linear; s.magFilter = .linear; s.mipFilter = .linear
            s.sAddressMode = m; s.tAddressMode = m; s.maxAnisotropy = 4
            return d.makeSamplerState(descriptor: s)!
        }
        clamp = sampler(.clampToEdge); tile = sampler(.repeat)
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        blank = d.makeTexture(descriptor: t)!
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt32(0)], bytesPerRow: 4)
    }

    public func makeAtlas() -> GlyphAtlas { GlyphAtlas(self) }

    /// Drops decoded pictures, for example when a document closes.
    public func purge() { images.removeAll() }
    /// Drops the pictures of one document.
    public func purge(_ r: PageResources) { images = images.filter { !$0.key.hasPrefix("\(r.id)|") } }

    func texture(_ name: String, _ res: PageResources) -> MTLTexture? {
        // Different documents use the same picture names, so the document is part of the key.
        let key = "\(res.id)|" + name
        if let t = images[key] { return t }
        guard let img = res.image(name) else { return nil }
        let k = min(1, 4096 / Double(max(img.width, img.height)))
        let w = max(1, Int(Double(img.width) * k)), h = max(1, Int(Double(img.height) * k))
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * 4)
        if t.mipmapLevelCount > 1, let cb = queue.makeCommandBuffer(), let b = cb.makeBlitCommandEncoder() {
            b.generateMipmaps(for: t); b.endEncoding(); cb.commit()
        }
        images[key] = t
        return t
    }

    // Compiled when the app starts, so building needs only the command line tools and not full Xcode.
    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct V { float2 pos; float2 uv; float4 color; float mode; float pad; };
    struct U { float2 offset; float2 size; };
    struct F { float4 pos [[position]]; float2 uv; float4 color [[flat]]; int mode [[flat]]; };
    vertex F vert(uint i [[vertex_id]], const device V* v [[buffer(0)]], constant U& u [[buffer(1)]]) {
        F o; float2 p = (v[i].pos + u.offset) / u.size;
        o.pos = float4(p.x * 2 - 1, 1 - p.y * 2, 0, 1);
        o.uv = v[i].uv; o.color = v[i].color; o.mode = int(v[i].mode); return o;
    }
    fragment float4 frag(F f [[stage_in]], texture2d<float> atlas [[texture(0)]], texture2d<float> img [[texture(1)]],
                         texture2d<float> ramp [[texture(2)]], sampler s [[sampler(0)]]) {
        constexpr sampler nearest(coord::pixel, filter::nearest);
        constexpr sampler smooth(filter::linear, address::clamp_to_edge);
        switch (f.mode) {
            case 1: return f.color * atlas.sample(nearest, f.uv).r;
            case 2: return img.sample(s, f.uv) * f.color;
            case 3: return ramp.sample(smooth, float2(f.uv.x, f.color.x));
            case 4: { float t = (length(f.uv) - f.color.y) / max(1 - f.color.y, 1e-4); return ramp.sample(smooth, float2(t, f.color.x)); }
            default: return f.color;
        }
    }
    """
}

/// Coverage masks for glyphs, packed in rows. One atlas serves every page at a zoom level.
public final class GlyphAtlas {
    struct Slot { var x: Int, y: Int, w: Int, h: Int, left: Int, top: Int }
    private struct Key: Hashable { var font: Int; var glyph: CGGlyph; var size: Int; var phase: Int; var light: Bool }
    /// macOS draws letters a little heavier than their outlines, and so do Word and print. Without it text looks thin. People who turn it off in macOS keep it off here.
    private static let heavier = UserDefaults.standard.object(forKey: "AppleFontSmoothing") as? Int != 0
    static let side = 2048
    /// Set once a glyph did not fit. Large glyphs are then drawn as paths until the view starts a new atlas.
    public private(set) var full = false
    let texture: MTLTexture
    private var slots: [Key: Slot?] = [:], fonts: [SIMD2<Int>: CTFont] = [:]
    private var x = 1, y = 1, row = 0

    init(_ gpu: GPU) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: Self.side, height: Self.side, mipmapped: false)
        texture = gpu.device.makeTexture(descriptor: d)!
    }

    /// Nil when the glyph is empty or cannot fit; `fits` tells the two apart.
    func slot(_ f: PageFont, _ g: CGGlyph, px: CGFloat, phase: Int, light: Bool) -> (slot: Slot?, fits: Bool) {
        let size = Int((px * 64).rounded()), key = Key(font: f.id, glyph: g, size: size, phase: phase, light: light)
        if let s = slots[key] { return (s, true) }
        let fk = SIMD2(f.id, size)
        let font = fonts[fk] ?? {
            var m = CTFontGetMatrix(f.font)
            let c = CTFontCreateCopyWithAttributes(f.font, px, &m, nil); fonts[fk] = c; return c
        }()
        var glyph = g
        let grow = f.bold ? px / 32 : 0
        let b = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1).insetBy(dx: -1.5 - grow, dy: -1.5 - grow)
        if b.width <= 3.01 + 2 * grow, b.height <= 3.01 + 2 * grow { slots[key] = .some(nil); return (nil, true) }
        let left = Int(b.minX.rounded(.down)), bottom = Int(b.minY.rounded(.down))
        let w = Int(b.maxX.rounded(.up)) - left + 1, h = Int(b.maxY.rounded(.up)) - bottom
        if x + w + 1 > Self.side { x = 1; y += row + 1; row = 0 }
        guard y + h + 1 <= Self.side, w < Self.side else { full = true; return (nil, false) }
        // How much heavier depends on the color, so dark text is drawn dark on light and then turned over.
        let ink: CGFloat = light ? 1 : 0
        var mask = [UInt8](repeating: light ? 0 : 255, count: w * h)
        mask.withUnsafeMutableBytes { p in
            let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            c.setAllowsFontSmoothing(Self.heavier); c.setShouldSmoothFonts(Self.heavier); c.setShouldSubpixelPositionFonts(true); c.setShouldSubpixelQuantizeFonts(false)
            c.setFillColor(gray: ink, alpha: 1)
            if f.bold { c.setTextDrawingMode(.fillStroke); c.setStrokeColor(gray: ink, alpha: 1); c.setLineWidth(grow) }
            var at = CGPoint(x: CGFloat(-left) + CGFloat(phase) / 4, y: CGFloat(-bottom))
            CTFontDrawGlyphs(font, &glyph, &at, 1, c)
        }
        if !light { for i in mask.indices { mask[i] = 255 - mask[i] } }
        texture.replace(region: MTLRegionMake2D(x, y, w, h), mipmapLevel: 0, withBytes: mask, bytesPerRow: w)
        let s = Slot(x: x, y: y, w: w, h: h, left: left, top: bottom + h)
        slots[key] = s; x += w + 1; row = max(row, h)
        return (s, true)
    }
}

/// A page converted to GPU buffers at one zoom level. Drawing it again at another scroll position is nearly free.
public final class PageScene: PageCanvas {
    private enum Step {
        case draw(Range<Int>, GPU.Stencil, texture: MTLTexture?, tiled: Bool, scissor: CGRect?)
        case stencil(Range<Int>, GPU.Stencil, scissor: CGRect?)
    }
    private let gpu: GPU, res: PageResources, atlas: GlyphAtlas, scale: CGFloat
    private var verts: [Vertex] = [], steps: [Step] = [], ramps: [[UInt8]] = []
    private var clips: [(rect: CGRect?, path: CGPath?)] = []
    private var scissor: CGRect?, masked = false
    private var buffer: MTLBuffer?, ramp: MTLTexture?
    public let size: CGSize   // device pixels
    static let maxRamps = 256

    /// `scale` is device pixels per millimetre.
    public init(_ list: DisplayList, gpu: GPU, atlas: GlyphAtlas, resources: PageResources, scale: CGFloat, paper: Bool = true) {
        self.gpu = gpu; self.atlas = atlas; res = resources; self.scale = scale
        size = CGSize(width: (list.width * scale).rounded(), height: (list.height * scale).rounded())
        if paper { quad(CGRect(origin: .zero, size: size), SIMD4(1, 1, 1, 1)) }
        list.draw(on: self, resources)
        if !verts.isEmpty { buffer = gpu.device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<Vertex>.stride) }
        if !ramps.isEmpty {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 256, height: ramps.count, mipmapped: false)
            ramp = gpu.device.makeTexture(descriptor: d)
            ramp?.replace(region: MTLRegionMake2D(0, 0, 256, ramps.count), mipmapLevel: 0, withBytes: ramps.flatMap { $0 }, bytesPerRow: 1024)
        }
        verts = []; ramps = []
    }

    // MARK: recording
    private func premul(_ c: RGBA) -> SIMD4<Float> { SIMD4(c.r * c.a, c.g * c.a, c.b * c.a, c.a) }

    private func add(_ r: Range<Int>, _ s: GPU.Stencil, texture: MTLTexture? = nil, tiled: Bool = false) {
        // Join neighbouring draws that share state, so a page of text is one call.
        if case .draw(let prev, let ps, let pt, let pl, let pc)? = steps.last, ps == s, pc == scissor, pl == tiled,
           prev.upperBound == r.lowerBound, s != .cover, texture == nil || pt == nil || pt === texture {
            steps[steps.count - 1] = .draw(prev.lowerBound..<r.upperBound, s, texture: pt ?? texture, tiled: tiled, scissor: scissor)
        } else { steps.append(.draw(r, s, texture: texture, tiled: tiled, scissor: scissor)) }
    }
    private func corners(_ p: [CGPoint], _ uv: [CGPoint], _ c: SIMD4<Float>, _ mode: GPU.Mode) -> Range<Int> {
        let start = verts.count
        for i in [0, 1, 2, 0, 2, 3] {
            verts.append(Vertex(pos: SIMD2(Float(p[i].x), Float(p[i].y)), uv: SIMD2(Float(uv[i].x), Float(uv[i].y)), color: c, mode: mode.rawValue))
        }
        return start..<verts.count
    }
    private func pts(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
    }
    private func quad(_ r: CGRect, _ c: SIMD4<Float>) {
        add(corners(pts(r), [.zero, .zero, .zero, .zero], c, .solid), masked ? .clipped : .open)
    }

    private func fan(_ path: CGPath) -> Range<Int>? {
        let start = verts.count
        var origin = CGPoint.zero, last = CGPoint.zero, first = CGPoint.zero, started = false
        func v(_ p: CGPoint) { verts.append(Vertex(pos: SIMD2(Float(p.x * scale), Float(p.y * scale)), uv: .zero, color: .zero, mode: 0)) }
        func to(_ p: CGPoint) { if p != last { v(origin); v(last); v(p); last = p } }
        path.applyWithBlock { e in
            let p = e.pointee.points
            switch e.pointee.type {
            case .moveToPoint:
                if started { to(first) } else { origin = p[0]; started = true }
                first = p[0]; last = p[0]
            case .addLineToPoint: to(p[0])
            case .addQuadCurveToPoint, .addCurveToPoint:
                let a = last, cubic = e.pointee.type == .addCurveToPoint
                let c1 = cubic ? p[0] : CGPoint(x: a.x + (p[0].x - a.x) * 2 / 3, y: a.y + (p[0].y - a.y) * 2 / 3)
                let end = cubic ? p[2] : p[1]
                let c2 = cubic ? p[1] : CGPoint(x: end.x + (p[0].x - end.x) * 2 / 3, y: end.y + (p[0].y - end.y) * 2 / 3)
                let length = (hypot(c1.x - a.x, c1.y - a.y) + hypot(c2.x - c1.x, c2.y - c1.y) + hypot(end.x - c2.x, end.y - c2.y)) * scale
                let n = min(max(Int(sqrt(length) * 1.5), 2), 128)
                for i in 1...n {
                    let t = CGFloat(i) / CGFloat(n), u = 1 - t
                    let k0 = u * u * u, k1 = 3 * u * u * t, k2 = 3 * u * t * t, k3 = t * t * t
                    to(CGPoint(x: k0 * a.x + k1 * c1.x + k2 * c2.x + k3 * end.x, y: k0 * a.y + k1 * c1.y + k2 * c2.y + k3 * end.y))
                }
            case .closeSubpath: to(first)
            @unknown default: break
            }
        }
        if started { to(first) }
        return verts.count > start ? start..<verts.count : nil
    }

    public func fill(_ path: CGPath, _ paint: Paint) {
        let b = path.boundingBoxOfPath
        guard !b.isNull, !b.isInfinite else { return }
        let px = b.applying(CGAffineTransform(scaleX: scale, y: scale))
        var rect = CGRect.zero
        let isRect = path.isRect(&rect)
        var color = SIMD4<Float>(1, 1, 1, 1), mode = GPU.Mode.solid, tex: MTLTexture?, tiled = false
        var uv: (CGPoint) -> CGPoint = { _ in .zero }
        switch paint {
        case .color(let c): color = premul(c)
        case .image(let name, let a, let t):
            guard let x = gpu.texture(name, res), let img = res.image(name) else { return }
            tex = x; tiled = t; mode = .image; color = SIMD4(repeating: a)
            let s = t ? res.tile(name, img) : b.size
            uv = { CGPoint(x: ($0.x - b.minX) / max(s.width, 1e-6), y: ($0.y - b.minY) / max(s.height, 1e-6)) }
        case .gradient(let g):
            guard let row = addRamp(g.stops) else { return }
            let inv = g.transform.inverted()
            if g.radial {
                mode = .radial; color = SIMD4(row, Float(g.r1 > 0 ? g.r0 / g.r1 : 0), 0, 1)
                uv = { let p = $0.applying(inv); return CGPoint(x: (p.x - g.end.x) / max(g.r1, 1e-6), y: (p.y - g.end.y) / max(g.r1, 1e-6)) }
            } else {
                mode = .linear; color = SIMD4(row, 0, 0, 1)
                let dx = g.end.x - g.start.x, dy = g.end.y - g.start.y, len = max(dx * dx + dy * dy, 1e-9)
                uv = { let p = $0.applying(inv); return CGPoint(x: ((p.x - g.start.x) * dx + (p.y - g.start.y) * dy) / len, y: 0) }
            }
        }
        if !isRect {
            guard let f = fan(path) else { return }
            steps.append(.stencil(f, masked ? .fanClipped : .fan, scissor: scissor))
        }
        // One pixel of margin so antialiased edges are covered.
        let page = isRect ? b : b.insetBy(dx: -1 / scale, dy: -1 / scale), dev = isRect ? px : px.insetBy(dx: -1, dy: -1)
        add(corners(pts(dev), pts(page).map(uv), color, mode), isRect ? (masked ? .clipped : .open) : .cover, texture: tex, tiled: tiled)
    }

    private func addRamp(_ stops: [(position: CGFloat, color: RGBA)]) -> Float? {
        guard let first = stops.first, let last = stops.last, ramps.count < Self.maxRamps else { return nil }
        var row = [UInt8](); row.reserveCapacity(1024)
        for i in 0..<256 {
            let t = CGFloat(i) / 255
            var a = first, b = last
            for (p, q) in zip(stops, stops.dropFirst()) where t >= p.position && t <= q.position { a = p; b = q; break }
            if t <= first.position { b = first; a = first } else if t >= last.position { a = last; b = last }
            let span = b.position - a.position, k = Float(span > 0 ? (t - a.position) / span : 0)
            let c = premul(a.color) * (1 - k) + premul(b.color) * k
            for j in 0..<4 { row.append(UInt8(max(0, min(255, c[j] * 255 + 0.5)))) }
        }
        ramps.append(row)
        rampCount += 1
        return Float(rampCount - 1)
    }
    private var rampCount = 0

    public func line(_ r: CGRect, vertical: Bool, _ c: RGBA) {
        let s = snapLine(r, vertical: vertical, pixel: 1 / scale)
        quad(CGRect(x: s.minX * scale, y: s.minY * scale, width: s.width * scale, height: s.height * scale), premul(c))
    }

    public func glyph(_ font: PageFont, _ g: CGGlyph, _ t: CGAffineTransform, _ color: RGBA) {
        guard color.a > 0 else { return }
        let px = CTFontGetSize(font.font) * scale * t.a
        if t.b == 0, t.c == 0, t.a > 0, abs(t.a + t.d) < 1e-4, px <= 160 {
            // Quarter-pixel positions across, whole pixels down: even spacing and crisp baselines.
            let x = t.tx * scale, y = (t.ty * scale).rounded(), q = ((x - x.rounded(.down)) * 4).rounded(.down)
            let r = atlas.slot(font, g, px: px, phase: Int(q), light: 0.299 * color.r + 0.587 * color.g + 0.114 * color.b > 0.6)
            if r.fits {
                guard let s = r.slot else { return }
                let at = CGRect(x: x.rounded(.down) + CGFloat(s.left), y: y - CGFloat(s.top), width: CGFloat(s.w), height: CGFloat(s.h))
                let uv = pts(CGRect(x: s.x, y: s.y, width: s.w, height: s.h))
                return add(corners(pts(at), uv, premul(color), .glyph), masked ? .clipped : .open)
            }
        }
        var m = t
        guard let outline = CTFontCreatePathForGlyph(font.font, g, &m) else { return }
        fill(outline, .color(color))
        if font.bold { fill(outline.copy(strokingWithWidth: CTFontGetSize(font.font) / 32, lineCap: .butt, lineJoin: .round, miterLimit: 4), .color(color)) }
    }

    public func image(_ name: String, _ t: CGAffineTransform, crop: CGRect, alpha: Float) {
        guard let tex = gpu.texture(name, res) else { return }
        let p = pts(CGRect(x: 0, y: 0, width: 1, height: 1)).map { $0.applying(t) }.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
        add(corners(p, pts(crop), SIMD4(repeating: alpha), .image), masked ? .clipped : .open, texture: tex)
    }

    public func pushClip(_ path: CGPath) {
        var r = CGRect.zero
        clips.append(path.isRect(&r) ? (r, nil) : (nil, path))
        applyScissor()
        if let p = clips.last!.path { mask(p) }
    }
    public func popClip(_ count: Int) {
        let removed = clips.suffix(count); clips.removeLast(min(count, clips.count))
        if removed.contains(where: { $0.path != nil }) {
            scissor = nil
            steps.append(.stencil(corners(pts(CGRect(origin: .zero, size: size)), [.zero, .zero, .zero, .zero], .zero, .solid), .clipReset, scissor: nil))
            masked = false
            for c in clips { if let p = c.path { mask(p) } }
        }
        applyScissor()
    }
    private func applyScissor() {
        scissor = clips.compactMap(\.rect).reduce(nil as CGRect?) { a, r in
            let x0 = (r.minX * scale).rounded(), y0 = (r.minY * scale).rounded()
            let d = CGRect(x: x0, y: y0, width: max(0, (r.maxX * scale).rounded() - x0), height: max(0, (r.maxY * scale).rounded() - y0))
            guard let a else { return d }
            let i = a.intersection(d); return i.isNull ? CGRect(origin: a.origin, size: .zero) : i
        }
    }
    private func mask(_ path: CGPath) {
        if let f = fan(path) { steps.append(.stencil(f, masked ? .fanClipped : .fan, scissor: nil)) }
        let all = corners(pts(CGRect(origin: .zero, size: size)), [.zero, .zero, .zero, .zero], .zero, .solid)
        steps.append(.stencil(all, .clipClear, scissor: nil)); steps.append(.stencil(all, .clipSet, scissor: nil))
        masked = true
    }

    // MARK: drawing
    /// Draws the page with its top left corner at `origin`, in device pixels.
    /// `clip` limits drawing to part of the viewport, for example one pane of a frozen sheet.
    public func encode(_ e: MTLRenderCommandEncoder, origin: CGPoint, viewport: CGSize, clip pane: CGRect? = nil, unbound: Bool = false) {
        guard let buffer else { return }
        var u = (SIMD2(Float(origin.x.rounded()), Float(origin.y.rounded())), SIMD2(Float(viewport.width), Float(viewport.height)))
        e.setVertexBuffer(buffer, offset: 0, index: 0)
        e.setVertexBytes(&u, length: MemoryLayout.size(ofValue: u), index: 1)
        e.setFragmentTexture(atlas.texture, index: 0); e.setFragmentTexture(gpu.blank, index: 1); e.setFragmentTexture(ramp ?? gpu.blank, index: 2)
        e.setStencilReferenceValue(0x80)
        let whole = CGRect(origin: .zero, size: viewport), bounds = pane.map { $0.intersection(whole).integral } ?? whole
        guard !bounds.isNull else { return }
        func clip(_ r: CGRect?) -> Bool {
            // An object on a slide of a show may reach past the edge and come in from there.
            if r == nil, unbound { e.setScissorRect(MTLScissorRect(x: 0, y: 0, width: Int(viewport.width), height: Int(viewport.height))); return true }
            let d = (r ?? CGRect(origin: .zero, size: size)).offsetBy(dx: origin.x.rounded(), dy: origin.y.rounded()).intersection(bounds)
            guard !d.isNull, d.width >= 1, d.height >= 1 else { return false }
            e.setScissorRect(MTLScissorRect(x: Int(d.minX), y: Int(d.minY), width: Int(d.width), height: Int(d.height)))
            return true
        }
        for s in steps {
            switch s {
            case .stencil(let r, let st, let sc):
                guard clip(sc) else { continue }
                e.setRenderPipelineState(gpu.stencilOnly); e.setDepthStencilState(gpu.depth[st])
                // The cover test compares the winding bits with zero, so its reference must be zero there.
                e.setStencilReferenceValue(0x80)
                e.drawPrimitives(type: .triangle, vertexStart: r.lowerBound, vertexCount: r.count)
            case .draw(let r, let st, let t, let tiled, let sc):
                guard clip(sc) else { continue }
                e.setRenderPipelineState(gpu.color); e.setDepthStencilState(gpu.depth[st])
                e.setFragmentSamplerState(tiled ? gpu.tile : gpu.clamp, index: 0)
                if let t { e.setFragmentTexture(t, index: 1) }
                e.drawPrimitives(type: .triangle, vertexStart: r.lowerBound, vertexCount: r.count)
            }
        }
    }

    /// The render pass for one frame. Antialiasing samples live only in tile memory.
    public static func pass(_ gpu: GPU, into target: MTLTexture, clear: MTLClearColor) -> MTLRenderPassDescriptor {
        func transient(_ f: MTLPixelFormat) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: target.width, height: target.height, mipmapped: false)
            d.textureType = .type2DMultisample; d.sampleCount = GPU.samples; d.usage = .renderTarget; d.storageMode = .memoryless
            return gpu.device.makeTexture(descriptor: d)!
        }
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = transient(GPU.format); p.colorAttachments[0].resolveTexture = target
        p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].clearColor = clear; p.colorAttachments[0].storeAction = .multisampleResolve
        p.stencilAttachment.texture = transient(.stencil8); p.stencilAttachment.loadAction = .clear; p.stencilAttachment.storeAction = .dontCare
        return p
    }

    /// Memory that Core Animation can show without copying it.
    public static func surface(_ w: Int, _ h: Int) -> IOSurface? {
        guard w > 0, h > 0, w <= 16384, h <= 16384, let s = IOSurface(properties: [.width: w, .height: h, .bytesPerElement: 4, .pixelFormat: UInt32(0x42475241)]) else { return nil }
        if let c = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() { IOSurfaceSetValue(unsafeBitCast(s, to: IOSurfaceRef.self), "IOSurfaceColorSpace" as CFString, c) }; return s
    }
    /// Draws the part `box` (millimetres) of the page into memory the screen can show, on the graphics chip. Clear where nothing is drawn.
    public func render(_ gpu: GPU, box: CGRect, into given: IOSurface? = nil) -> IOSurface? {
        guard let command = gpu.queue.makeCommandBuffer(), let surface = encodeSurface(box: box, into: given, on: command) else { return nil }
        command.commit(); command.waitUntilCompleted()
        return command.status == .completed ? surface : nil
    }

    /// Append an independent surface render to a command buffer from this GPU.
    /// Do not display/read the surface until that buffer completes successfully.
    public func encodeSurface(box: CGRect, into given: IOSurface? = nil, on command: MTLCommandBuffer) -> IOSurface? {
        let width = (box.width * scale).rounded(), height = (box.height * scale).rounded()
        guard width.isFinite, height.isFinite, width > 0, height > 0, width <= 16384, height <= 16384 else { return nil }
        let w = Int(width), h = Int(height)
        guard let s = (given.flatMap { $0.width == w && $0.height == h ? $0 : nil }) ?? Self.surface(w, h) else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: GPU.format, width: s.width, height: s.height, mipmapped: false); d.usage = [.renderTarget, .shaderRead]
        guard let t = gpu.device.makeTexture(descriptor: d, iosurface: unsafeBitCast(s, to: IOSurfaceRef.self), plane: 0),
              let e = command.makeRenderCommandEncoder(descriptor: Self.pass(gpu, into: t, clear: MTLClearColor())) else { return nil }
        encode(e, origin: CGPoint(x: -box.minX * scale, y: -box.minY * scale), viewport: CGSize(width: s.width, height: s.height), unbound: true)
        e.endEncoding()
        return s
    }

    /// Draws the page off screen, for tests and thumbnails.
    public func snapshot(_ gpu: GPU) -> CGImage? {
        let w = Int(size.width), h = Int(size.height)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: GPU.format, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        guard let t = gpu.device.makeTexture(descriptor: d), let cb = gpu.queue.makeCommandBuffer(),
              let e = cb.makeRenderCommandEncoder(descriptor: Self.pass(gpu, into: t, clear: MTLClearColor(red: 1, green: 1, blue: 1, alpha: 1)))
        else { return nil }
        encode(e, origin: .zero, viewport: size); e.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: w * h * 4)
        t.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let p = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
