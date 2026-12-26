import AppKit
import CoreImage
import EngineHost
import PageRender
import QuartzCore

/// When things may move. Follows Reduce Motion in System Settings, and "Provide feedback with animation" in SwiftOffice's.
enum Motion { static var on: Bool { Prefs.store.bool(forKey: "animate") && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion } }

/// The part of an object an effect shows when it is `t` of the way in, inside `r`. Coordinates run downward.
enum Reveal {
    private static func rects(_ p: CGMutablePath, _ n: Int, _ make: (Int) -> CGRect?) { for i in 0..<n { if let r = make(i), r.width > 0, r.height > 0 { p.addRect(r) } } }
    private static func order(_ n: Int) -> [Int] { var s = UInt64(12345); return (0..<n).map { i in (i, { s = s &* 6364136223846793005 &+ 1442695040888963407; return s >> 33 }()) }.sorted { $0.1 < $1.1 }.map(\.0) }
    private static let bars = order(60), cells = order(32 * 18)
    private static func sector(_ p: CGMutablePath, _ r: CGRect, _ from: Double, _ sweep: Double) {
        guard sweep > 0 else { return }
        let c = CGPoint(x: r.midX, y: r.midY), R = hypot(r.width, r.height); p.move(to: c)
        let n = max(2, Int(sweep / 6)); for i in 0...n { let a = (from + sweep * Double(i) / Double(n) - 90) * .pi / 180; p.addLine(to: CGPoint(x: c.x + R * cos(a), y: c.y + R * sin(a))) }; p.closeSubpath()
    }
    private static func ring(_ p: CGMutablePath, _ r: CGRect, _ inner: CGPath, outside: Bool) { if outside { p.addRect(r) }; p.addPath(inner) }

    /// Filters by the engine's numbers. Nil means the effect does not work by covering part of the object.
    static func path(_ f: Int, _ t: Double, _ r: CGRect) -> CGPath? {
        let p = CGMutablePath(), w = r.width, h = r.height, x = r.minX, y = r.minY, u = 1 - t
        func centered(_ k: Double, _ s: Double = 1) -> CGRect { r.insetBy(dx: w / 2 * (1 - k * s), dy: h / 2 * (1 - k * s)) }
        func diamond(_ k: Double) -> CGPath { let q = CGMutablePath(); q.addLines(between: [CGPoint(x: r.midX, y: r.midY - h * k), CGPoint(x: r.midX + w * k, y: r.midY), CGPoint(x: r.midX, y: r.midY + h * k), CGPoint(x: r.midX - w * k, y: r.midY)]); q.closeSubpath(); return q }
        func plus(_ k: Double) -> CGPath { let q = CGMutablePath(), a = w * k / 2, b = h * k / 2; q.addLines(between: [CGPoint(x: r.midX - a, y: y), CGPoint(x: r.midX + a, y: y), CGPoint(x: r.midX + a, y: r.midY - b), CGPoint(x: r.maxX, y: r.midY - b), CGPoint(x: r.maxX, y: r.midY + b), CGPoint(x: r.midX + a, y: r.midY + b), CGPoint(x: r.midX + a, y: r.maxY), CGPoint(x: r.midX - a, y: r.maxY), CGPoint(x: r.midX - a, y: r.midY + b), CGPoint(x: x, y: r.midY + b), CGPoint(x: x, y: r.midY - b), CGPoint(x: r.midX - a, y: r.midY - b)]); q.closeSubpath(); return q }
        func strips(_ left: Bool, _ down: Bool) { let n = 16, s = h / 16; rects(p, n) { i in let k = Double(down ? i : n - 1 - i) / Double(n), d = min(w, max(0, 2 * t * w - k * w)); return CGRect(x: left ? r.maxX - d : x, y: y + s * Double(i), width: d, height: s + 0.5) } }
        switch f {
        case 0: rects(p, 6) { CGRect(x: x, y: y + h / 6 * Double($0), width: w, height: h / 6 * t) }
        case 1: rects(p, 6) { CGRect(x: x + w / 6 * Double($0), y: y, width: w / 6 * t, height: h) }
        case 2: ring(p, r, CGPath(rect: centered(u), transform: nil), outside: true)
        case 3: p.addRect(centered(t))
        case 4: rects(p, 42) { i in let row = i / 7, c = Double(i % 7) - (row % 2 == 1 ? 0.5 : 0), s = w / 6; return CGRect(x: x + c * s, y: y + h / 6 * Double(row), width: s * t, height: h / 6).intersection(r) }
        case 5: rects(p, 42) { i in let col = i / 7, c = Double(i % 7) - (col % 2 == 1 ? 0.5 : 0), s = h / 6; return CGRect(x: x + w / 6 * Double(col), y: y + c * s, width: w / 6, height: s * t).intersection(r) }
        case 6, 7: ring(p, r, CGPath(ellipseIn: centered(u, 1.42), transform: nil), outside: true)
        case 8: p.addEllipse(in: centered(t, 1.42))
        case 9, 10: ring(p, r, diamond(u), outside: true)
        case 11: p.addPath(diamond(t))
        case 12: let n = Int(Double(cells.count) * t); rects(p, n) { let c = cells[$0]; return CGRect(x: x + w / 32 * Double(c % 32), y: y + h / 18 * Double(c / 32), width: w / 32 + 0.3, height: h / 18 + 0.3) }
        case 18: ring(p, r, plus(u), outside: true)
        case 19: p.addPath(plus(t))
        case 20: rects(p, 2) { CGRect(x: $0 == 0 ? x : r.maxX - w * t / 2, y: y, width: w * t / 2, height: h) }
        case 21: rects(p, 2) { CGRect(x: x, y: $0 == 0 ? y : r.maxY - h * t / 2, width: w, height: h * t / 2) }
        case 22: p.addRect(CGRect(x: r.midX - w * t / 2, y: y, width: w * t, height: h))
        case 23: p.addRect(CGRect(x: x, y: r.midY - h * t / 2, width: w, height: h * t))
        case 24: rects(p, Int(60 * t)) { CGRect(x: x, y: y + h / 60 * Double(bars[$0]), width: w, height: h / 60 + 0.3) }
        case 25: rects(p, Int(60 * t)) { CGRect(x: x + w / 60 * Double(bars[$0]), y: y, width: w / 60 + 0.3, height: h) }
        case 26: strips(true, true); case 27: strips(true, false); case 28: strips(false, true); case 29: strips(false, false)
        case 30: sector(p, r, -180 * t, 360 * t)
        case 31...35: let n = [1, 2, 3, 4, 8][f - 31]; for i in 0..<n { sector(p, r, 360 / Double(n) * Double(i), 360 / Double(n) * t) }
        case 36: p.addRect(CGRect(x: r.maxX - w * t, y: y, width: w * t, height: h))
        case 37: p.addRect(CGRect(x: x, y: y, width: w * t, height: h))
        case 38: p.addRect(CGRect(x: x, y: r.maxY - h * t, width: w, height: h * t))
        case 39: p.addRect(CGRect(x: x, y: y, width: w, height: h * t))
        default: return nil
        }
        return p
    }
}

struct SlideTransition: Decodable, Equatable { var type = 0, option = 0, duration = 0.0, click = true, after: Double? }

/// Shows slides with their transitions and effects. Core Animation layers do the drawing; the engine says where everything is.
final class Stage: NSView {
    private struct Begin: Decodable { var animated: Bool, layers: [[Double]], transition: SlideTransition }
    /// One object: `move` is as large as the slide and carries its position, `image` holds its picture.
    private final class Piece { let move = CALayer(), image = CALayer(), mask = CAShapeLayer(); var paint = 0, box = CGRect.zero, at = CGRect.zero }
    private final class Page { let root = CALayer(); var pieces: [Piece] = [], info: Begin!, index = 0 }

    let editor: Editor
    private let host = CALayer()
    private var page: Page?, leaving: Page?, link: CADisplayLink?, started = 0.0, shownAt = 0.0, last: [Double] = [], still = 0, entering: SlideTransition?, ready: (() -> Void)?
    /// Goes through every click by itself, for previews.
    var plays = false, onIdle: () -> Void = {}
    private var k: CGFloat { guard let p = page ?? leaving, editor.pages.indices.contains(p.index) else { return 1 }; return host.bounds.width / editor.pages[p.index].width }

    init(editor: Editor, frame: NSRect) {
        self.editor = editor; super.init(frame: frame)
        layer = CALayer(); wantsLayer = true; layer!.masksToBounds = true; layer!.addSublayer(host); host.masksToBounds = true
    }
    required init?(coder: NSCoder) { fatalError() }
    /// Time comes from the display, or from whoever films the show.
    var clock: (() -> Double)?, silent = false
    func step() { tick() }
    /// Nothing has moved for a few frames and no slide is coming in.
    var settled: Bool { entering == nil && still > 2 }
    /// In a frame, the moment it will be on the screen. Taking the clock instead would make the steps uneven, by as much as the frame was late to start.
    private func now() -> Double { clock?() ?? moment ?? CACurrentMediaTime() }
    private var moment: Double?, fresh = false
    private func quiet(_ run: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); run(); CATransaction.commit() }

    /// After the window changes size the slide is drawn again at the new size, as it stood.
    override func setFrameSize(_ n: NSSize) {
        let was = frame.size; super.setFrameSize(n); guard was != n, page != nil else { return }
        NSObject.cancelPreviousPerformRequests(withTarget: self); perform(#selector(refit), with: nil, afterDelay: 0.15)
    }
    @objc private func refit() { guard let p = page else { return }; let done = finished && p.info.animated; show(p.index, animated: false, finished: done) }

    // MARK: getting a slide ready
    private lazy var atlas = Graphics.gpu?.makeAtlas()
    private func gpuScene(_ list: DisplayList, _ scale: CGFloat, clear: Bool) -> PageScene? {
        guard let gpu = Graphics.gpu else { return nil }
        if atlas?.full == true { atlas = gpu.makeAtlas() }
        guard let atlas else { return nil }
        return PageScene(list, gpu: gpu, atlas: atlas, resources: editor.resources, scale: scale, paper: !clear)
    }
    private func refreshResources() {
        editor.resources.images = editor.host.images
        editor.resources.fontBlobs = editor.host.fontBlobs
    }
    /// Draw into an immutable IOSurface for Core Animation, with a CG fallback.
    private func picture(_ list: DisplayList, _ scale: CGFloat, _ box: CGRect?, clear: Bool) -> Any? {
        refreshResources()
        if let gpu = Graphics.gpu,
           let s = Self.note("draw", {
               gpuScene(list, scale, clear: clear)?.render(gpu, box: box ?? CGRect(x: 0, y: 0, width: list.width, height: list.height))
           }) { return s }
        return CGPageCanvas.snapshot(list, editor.resources, scale: scale, box: box, clear: clear)
    }

    private struct Drawing {
        let layer: CALayer, list: DisplayList, box: CGRect?, clear: Bool
        var renderBox: CGRect { box ?? CGRect(x: 0, y: 0, width: list.width, height: list.height) }
    }
    /// Independent images used to submit one command buffer and synchronously wait
    /// for *each* object. Submit small groups instead, and publish only after the
    /// GPU is done. Limit retained scenes/resources for extremely dense decks.
    private func pictures(_ drawings: [Drawing], _ scale: CGFloat) {
        refreshResources()
        func fallback(_ d: Drawing) {
            d.layer.contents = CGPageCanvas.snapshot(d.list, editor.resources, scale: scale, box: d.box, clear: d.clear)
        }
        guard !drawings.isEmpty else { return }
        guard let command = Graphics.gpu?.queue.makeCommandBuffer() else { drawings.forEach(fallback); return }
        var pending: [(Drawing, IOSurface)] = []
        for d in drawings {
            if let surface = Self.note("draw encode", {
                gpuScene(d.list, scale, clear: d.clear)?.encodeSurface(box: d.renderBox, on: command)
            }) { pending.append((d, surface)) } else { fallback(d) }
        }
        guard !pending.isEmpty else { return }
        Self.note("draw wait") { command.commit(); command.waitUntilCompleted() }
        if command.status == .completed { pending.forEach { $0.0.layer.contents = $0.1 } }
        else { pending.forEach { fallback($0.0) } }
    }
    private func build(_ i: Int) -> Page? {
        guard editor.pages.indices.contains(i), let j = try? Self.note("begin", { try editor.host.call("__qoShowBegin", i).toString() }), let b = try? JSONDecoder().decode(Begin.self, from: Data(j.utf8)) else { return nil }
        let size = editor.pages[i], r = min(bounds.width / size.width, bounds.height / size.height), backing = window?.backingScaleFactor ?? 2, scale = r * backing, p = Page(); p.info = b; p.index = i
        let frame = CGRect(x: ((bounds.width - size.width * r) / 2).rounded(), y: ((bounds.height - size.height * r) / 2).rounded(), width: size.width * r, height: size.height * r)
        quiet {
            host.frame = frame; p.root.frame = CGRect(origin: .zero, size: frame.size); p.root.contentsScale = backing; p.root.masksToBounds = true
            guard b.animated else { p.root.contents = (try? Self.note("page", { try editor.host.printPage(i) })).flatMap { picture($0, scale, nil, clear: false) }; return }
            var drawings: [Drawing] = []
            func enqueue(_ drawing: Drawing) {
                drawings.append(drawing)
                if drawings.count == 16 { pictures(drawings, scale); drawings.removeAll(keepingCapacity: true) }
            }
            if let list = try? Self.note("behind", { try DisplayList(editor.host.call("__qoShowBehind")) }) {
                enqueue(Drawing(layer: p.root, list: list, box: nil, clear: false))
            }
            for (n, q) in b.layers.enumerated() {
                let c = Piece(), whole = CGRect(origin: .zero, size: size)
                // Room around the object for its outline and shadow.
                c.box = q[2] <= 0 && q[3] <= 0 ? whole : CGRect(x: q[0], y: q[1], width: q[2], height: q[3]).insetBy(dx: -8, dy: -8).intersection(whole.insetBy(dx: -size.width, dy: -size.height))
                c.move.anchorPoint = .zero; c.move.frame = p.root.bounds; c.image.anchorPoint = .zero
                c.at = up(c.box, r, size.height); c.image.frame = c.at; c.image.contentsScale = backing
                if let list = layerDrawing(n) { enqueue(Drawing(layer: c.image, list: list, box: c.box, clear: true)) }
                c.move.addSublayer(c.image); p.root.addSublayer(c.move); p.pieces.append(c)
            }
            pictures(drawings, scale)
        }
        return p
    }
    private func layerDrawing(_ n: Int) -> DisplayList? { try? Self.note("layers", { try DisplayList(editor.host.call("__qoShowLayer", n)) }) }
    private func draw(_ c: Piece, _ n: Int, _ scale: CGFloat) { c.image.contents = layerDrawing(n).flatMap { picture($0, scale, c.box, clear: true) } }
    /// Slide millimetres run downward; layers run upward.
    private func up(_ r: CGRect, _ k: CGFloat, _ height: CGFloat) -> CGRect { CGRect(x: r.minX * k, y: (height - r.maxY) * k, width: r.width * k, height: r.height * k) }

    // MARK: moving through the slides
    var index: Int { page?.index ?? 0 }
    var transition: SlideTransition { page?.info.transition ?? .init() }
    /// True once every effect that waits for a click has run.
    var finished: Bool { entering == nil && ((try? editor.host.call("__qoShowDone").toBool()) ?? true) }

    /// `finished` shows a slide as it is after all its effects, which is how going back works.
    func show(_ i: Int, animated: Bool, finished: Bool = false, then: (() -> Void)? = nil) {
        endEntrance(); quietClips(); let from = page?.index; guard let p = build(i) else { then?(); return }
        if !silent, !finished { sound(i) }
        let old = page; leaving?.root.removeFromSuperlayer(); leaving = nil; page = p; last = []; still = 0; ready = then
        quiet { host.addSublayer(p.root) }
        if finished { _ = try? editor.host.call("__qoShowFinish") }; placeClips(p); _ = finished ? try? editor.host.call("__qoMediaCalls") : nil
        let t = p.info.transition
        shownAt = now(); started = shownAt; frame(finished ? 1e7 : 0)
        // Morph draws each moment from the two slides, over the slide that is coming in.
        if animated, Motion.on || clock != nil, t.type == 9, let from, (try? editor.host.call("__qoMorphBegin", from, i, t.option).toBool()) == true { morph = CALayer(); morph!.frame = p.root.bounds; morph!.zPosition = 20; quiet { p.root.addSublayer(morph!) } }
        if animated, Motion.on || clock != nil, Theater.kinds.contains(t.type), let old, let a = Self.note("photo", { photo(old) }), let b = Self.note("photo", { photo(p) }) { theater = Theater(t.type, t.option, p.root.bounds.size, old: a, new: b); quiet { theater!.root.zPosition = 30; theater!.show(0); host.addSublayer(theater!.root) } }
        if animated, Motion.on || clock != nil, t.type != 0, t.type != 11, let old { leaving = old; entering = t; enter(0) } else { old?.root.removeFromSuperlayer(); arrived() }
        fresh = clock == nil; run()
    }
    /// Plays the next effect. False when there is none left, so the show should go to the next slide.
    func next() -> Bool {
        if entering != nil { endEntrance(); return true }
        if finished { return false }
        catchUp(); let went = (try? editor.host.call("__qoShowNext").toBool()) ?? false; still = 0; run(); return went
    }
    /// While nothing moves the engine is asked only now and then, so its time is behind. An effect must not start in the past.
    private func catchUp() { guard let p = page, p.info.animated, clock == nil else { return }; if fresh { fresh = false; started = now() }; frame(max(0, (now() - started) * 1000)) }
    /// Whether something under the pointer started effects of its own. `p` is in this view.
    func click(_ p: NSPoint) -> Bool {
        guard entering == nil, let r = page?.root, let l = layer, let size = editor.pages.first, r.bounds.width > 0 else { return false }
        var q = r.convert(p, from: l); if !r.contentsAreFlipped() { q.y = r.bounds.height - q.y }
        catchUp(); let l2 = r.bounds; let hit = (try? editor.host.call("__qoShowClick", q.x / r.bounds.width * size.width, q.y / r.bounds.height * size.height).toBool()) ?? false
        if hit { still = 0; run(); hearClips() }
        if !hit, let c = clips.last(where: { m in let r = CGRect(x: m.media.x, y: m.media.y, width: m.media.w, height: m.media.h); return r.contains(CGPoint(x: q.x / l2.width * size.width, y: q.y / l2.height * size.height)) && !(m.media.hide && !m.media.video) }) { quiet { c.toggle(now()) }; still = 0; run(); return true }
        return hit
    }
    func stop() { quietClips(); link?.invalidate(); link = nil; if !silent { Sounds.stop() }; _ = try? editor.host.call("__qoShowEnd") }
    private func arrived() { started = now(); shownAt = started; let r = ready; ready = nil; r?() }
    // MARK: video and sound
    private(set) var clips: [Clip] = []
    /// Sounds heard so far, for whoever films the show.
    private(set) var heard: [Clip.Cue] = []
    /// Something is playing that the next slide should wait for.
    var busy: Bool { clips.contains { $0.busy } }
    private func quietClips() { for c in clips { c.pause(now()); if let q = c.cue { var q = q; if q.end == nil { q.end = now() }; heard.append(q) } }; quiet { clips.forEach { $0.layer.removeFromSuperlayer() } }; clips = [] }
    private func placeClips(_ p: Page) {
        quietClips(); guard !plays, editor.pages.indices.contains(p.index) else { return }; let size = editor.pages[p.index], k = p.root.bounds.width / size.width
        for m in Media.of(editor, p.index) where FileManager.default.fileExists(atPath: m.url(editor).path) {
            let c = Clip(m, editor, film: clock != nil), n = (try? editor.host.call("__qoShowPlace", m.id).toInt32()).map(Int.init) ?? -1
            quiet {
                let r = up(CGRect(x: m.x, y: m.y, width: m.w, height: m.h), k, size.height); c.layer.bounds = CGRect(origin: .zero, size: r.size); c.fit()
                if p.pieces.indices.contains(n), p.pieces[n].box.width < size.width { let i = p.pieces[n].image; c.layer.position = CGPoint(x: r.midX - p.pieces[n].at.minX, y: r.midY - p.pieces[n].at.minY); i.addSublayer(c.layer) } else { c.layer.position = CGPoint(x: r.midX, y: r.midY); c.layer.zPosition = 5; p.root.addSublayer(c.layer) }
                c.layer.setAffineTransform(CGAffineTransform(rotationAngle: -m.rot))
            }
            clips.append(c)
        }
        // In a film nobody clicks, so what waits for a click on itself starts with the slide.
        if clock != nil { for c in clips where c.media.start == "object" { c.play(from: 0, now()) } }
    }
    private func hearClips() {
        guard !clips.isEmpty else { return }; quiet { clips.forEach { $0.step(now()) } }
        guard let j = try? editor.host.call("__qoMediaCalls").toString(), j.count > 2, let l = try? JSONDecoder().decode([[String: String]].self, from: Data(j.utf8)) else { return }
        for q in l { if let c = clips.first(where: { $0.media.id == q["id"] }) { quiet { c.order(q["cmd"] ?? "", now()) }; still = 0 } }
    }
    private var morph: CALayer?, theater: Theater?
    private static let mixer = Graphics.gpu.map { CIContext(mtlCommandQueue: $0.queue, options: [.workingColorSpace: NSNull(), .cacheIntermediates: false]) }
    /// A slide as it stands, as one picture.
    private func photo(_ p: Page) -> Any? {
        let l = p.root, m = l.contentsScale
        let visible = p.pieces.filter { !$0.move.isHidden && $0.move.opacity > 0.002 }
        // The immutable background is already a GPU-rendered slide when there are no visible pieces.
        // Masks and child layers must be preserved; the simple CI composite cannot represent them.
        let simple = l.mask == nil && (l.sublayers ?? []).count == p.pieces.count && visible.allSatisfy {
            $0.move.mask == nil && $0.image.mask == nil && ($0.image.sublayers ?? []).isEmpty && $0.image.contents is IOSurface
        }
        if simple, let base = l.contents as? IOSurface, visible.isEmpty { return base }
        if simple, let base = l.contents as? IOSurface, let c = Self.mixer, let s = PageScene.surface(base.width, base.height) {
            var i = CIImage(ioSurface: unsafeBitCast(base, to: IOSurfaceRef.self), options: [.colorSpace: NSNull()])
            for q in visible { guard let o = q.image.contents as? IOSurface else { return nil }
                let t = CGAffineTransform(scaleX: 1 / m, y: 1 / m).concatenating(CGAffineTransform(translationX: q.image.position.x, y: q.image.position.y)).concatenating(q.move.affineTransform()).concatenating(CGAffineTransform(scaleX: m, y: m)); var k = CIImage(ioSurface: unsafeBitCast(o, to: IOSurfaceRef.self), options: [.colorSpace: NSNull()]).transformed(by: t)
                if q.move.opacity < 0.999 { let a = CGFloat(q.move.opacity); k = k.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: a)]) }; i = k.composited(over: i) }
            c.render(i, to: unsafeBitCast(s, to: IOSurfaceRef.self), bounds: CGRect(x: 0, y: 0, width: base.width, height: base.height), colorSpace: nil); return s
        }
        let s = window?.backingScaleFactor ?? (clock == nil ? 2 : 1), w = Int(l.bounds.width * s), h = Int(l.bounds.height * s); guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Core Animation's CGContext renderer does not reliably draw IOSurface-backed contents.
        // Temporarily convert only the snapshots that need the fallback; restore before committing.
        var replacements: [(CALayer, IOSurface, CGImage)] = []
        for layer in [l] + visible.map(\.image) {
            guard let surface = layer.contents as? IOSurface else { continue }
            guard let mixer = Self.mixer else { return nil }
            let image = CIImage(ioSurface: unsafeBitCast(surface, to: IOSurfaceRef.self), options: [.colorSpace: NSNull()])
            guard let cg = mixer.createCGImage(image, from: image.extent) else { return nil }
            replacements.append((layer, surface, cg))
        }
        c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.scaleBy(x: s, y: s)
        quiet {
            replacements.forEach { $0.0.contents = $0.2 }
            l.render(in: c)
            replacements.forEach { $0.0.contents = $0.1 }
        }
        return c.makeImage()
    }
    private func sound(_ i: Int) { if let n = (try? editor.host.call("__qoSounds").toArray() as? [String]), n.indices.contains(i), !n[i].isEmpty { Sounds.play(n[i], editor) } }
    private func endEntrance() { guard entering != nil else { return }; entering = nil; if theater != nil { quiet { theater?.root.removeFromSuperlayer() }; theater = nil }; if morph != nil { quiet { morph?.removeFromSuperlayer() }; morph = nil; _ = try? editor.host.call("__qoMorphEnd") }; quiet { leaving?.root.removeFromSuperlayer(); leaving = nil; if let p = page { settle(p.root) } }; arrived() }
    private func settle(_ l: CALayer) { l.mask = nil; l.opacity = 1; l.transform = CATransform3DIdentity; l.position = CGPoint(x: l.bounds.midX, y: l.bounds.midY); l.zPosition = 0 }

    // MARK: every frame
    private func run() { guard clock == nil else { return }; if link == nil { link = displayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common) }; link?.isPaused = false; link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120) }
    #if DEBUG
    /// When each frame was made and how long it took, for checks.
    static var log: [(at: Double, cost: Double, engine: Double, moving: Bool)] = []
    static var engineTime = 0.0, parts: [String: Double] = [:]
    static func note<T>(_ n: String, _ f: () throws -> T) rethrows -> T { let t = CACurrentMediaTime(); defer { parts[n, default: 0] += (CACurrentMediaTime() - t) * 1000 }; return try f() }
    #else
    @inline(__always) static func note<T>(_ n: String, _ f: () throws -> T) rethrows -> T { try f() }
    #endif
    @objc private func tick() {
        #if DEBUG
        let t0 = CACurrentMediaTime(); Self.engineTime = 0; defer { if Self.log.count < 10000 { Self.log.append((t0, CACurrentMediaTime() - t0, Self.engineTime, still == 0 || entering != nil)) } }
        #endif
        if clock == nil, let l = link { moment = l.targetTimestamp }; defer { moment = nil }
        // Getting a slide ready takes a moment. Its movement starts with the first frame after that, not somewhere in the middle.
        if fresh { fresh = false; shownAt = now(); started = shownAt }
        if let t = entering { let q = (now() - shownAt) * 1000 / max(50, t.duration > 0 ? t.duration : 700); if q >= 1 { endEntrance() } else { enter(q) }; return }
        guard let p = page else { return }
        let ms = max(0, (now() - started) * 1000)
        if p.info.animated { frame(ms) } else { still += 1 }; hearClips()
        if clock == nil, let after = p.info.transition.after, !plays, !busy, finished, still > 2, ms >= after { onIdle(); return }
        if plays, still > 20 { if finished { onIdle() } else { _ = next() }; return }
        // Nothing is moving: look again only now and then, so waiting costs almost nothing.
        if still > 60 { if p.info.transition.after == nil, finished, !busy { link?.isPaused = true } else { link?.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10) } }
        else if still == 0 { link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120) }
    }
    private func frame(_ ms: Double) {
        #if DEBUG
        let t1 = CACurrentMediaTime(); defer { _ = t1 }
        #endif
        guard let p = page, p.info.animated, let v = try? editor.host.call("__qoShowFrame", ms).toArray() as? [NSNumber] else { return }
        #if DEBUG
        Self.engineTime = CACurrentMediaTime() - t1
        #endif
        let a = v.map(\.doubleValue); if a == last { still += 1; return }; last = a; still = 0
        let size = editor.pages[p.index], k = k
        quiet {
            for (n, c) in p.pieces.enumerated() where a.count >= (n + 1) * 17 {
                let s = Array(a[n * 17..<(n + 1) * 17]), on = s[0] == 1; c.move.isHidden = !on; guard on else { continue }
                if Int(s[12]) != c.paint { c.paint = Int(s[12]); draw(c, n, k * (window?.backingScaleFactor ?? 2)) }
                var opacity = s[1]
                // The same movement, seen from the other end of the height axis.
                c.move.setAffineTransform(s[2] == 1 ? CGAffineTransform(a: s[3], b: -s[4], c: -s[5], d: s[6], tx: (s[7] + s[5] * size.height) * k, ty: (size.height - s[6] * size.height - s[8]) * k) : .identity)
                let f = Int(s[9]), out = s[11] == 1, t = min(1, max(0, s[10])), box = CGRect(x: s[13], y: s[14], width: s[15], height: s[16]).insetBy(dx: -1, dy: -1)
                c.image.position = c.at.origin; c.image.mask = nil; c.move.mask = nil
                if f == 13 || f > 39 { opacity *= out ? 1 - t : t }
                else if (14...17).contains(f) {
                    // Slides in from an edge, seen only inside its own frame.
                    let d = (out ? t : 1 - t), dx = f == 16 ? -box.width * d : f == 17 ? box.width * d : 0, dy = f == 14 ? box.height * d : f == 15 ? -box.height * d : 0
                    c.image.position = CGPoint(x: c.at.minX + dx * k, y: c.at.minY + dy * k); c.mask.fillRule = .nonZero; c.mask.path = CGPath(rect: up(box, k, size.height), transform: nil); c.move.mask = c.mask
                } else if f >= 0, let q = Reveal.path(f, t, box) {
                    var flip = CGAffineTransform(a: k, b: 0, c: 0, d: -k, tx: -c.at.minX, ty: size.height * k - c.at.minY); let m = CGMutablePath(); if out { m.addRect(box, transform: flip) }
                    if let g = q.copy(using: &flip) { m.addPath(g) }; c.mask.fillRule = .evenOdd; c.mask.path = m; c.image.mask = c.mask
                }
                c.move.opacity = Float(opacity)
            }
        }
    }

    /// One moment of the change from the last slide to this one.
    private func enter(_ q: Double) {
        guard let t = entering, let new = page?.root, let old = leaving?.root else { return }
        let e = q < 0.5 ? 2 * q * q : 1 - pow(-2 * q + 2, 2) / 2, w = new.bounds.width, h = new.bounds.height, mid = CGPoint(x: w / 2, y: h / 2), o = t.option
        // The side the slide comes from: 2 left, 3 top, 4 right, 5 bottom, then the corners.
        let dx: CGFloat = [2, 6, 8].contains(o) ? -1 : [4, 7, 9].contains(o) ? 1 : 0, dy: CGFloat = [3, 6, 7].contains(o) ? 1 : [5, 8, 9].contains(o) ? -1 : 0
        func reveal(_ f: Int, _ on: CALayer, _ t: Double) { let m = on.mask as? CAShapeLayer ?? CAShapeLayer(); m.fillRule = .evenOdd; var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h); m.path = Reveal.path(f, t, new.bounds)?.copy(using: &flip); on.mask = m }
        if let theater { quiet { theater.show(q) }; return }
        quiet {
            switch t.type {
            case 9: if let m = morph, let l = try? DisplayList(editor.host.call("__qoMorphFrame", e)) { m.contents = picture(l, k * (window?.backingScaleFactor ?? (clock == nil ? 2 : 1)), nil, clear: false) } else { new.opacity = Float(e) }
            case 2: new.position = CGPoint(x: mid.x + dx * w * (1 - e), y: mid.y + dy * h * (1 - e)); old.position = CGPoint(x: mid.x - dx * w * e, y: mid.y - dy * h * e)
            case 3: if dx != 0, dy != 0 { let p = CGMutablePath(), d = (w + h) * e, x0 = dx < 0 ? 0 : w, y0 = dy > 0 ? h : 0; p.addLines(between: [CGPoint(x: x0, y: y0), CGPoint(x: x0 - dx * d, y: y0), CGPoint(x: x0, y: y0 - dy * d)]); p.closeSubpath(); let m = CAShapeLayer(); m.path = p; new.mask = m }
                else { reveal(o == 2 ? 37 : o == 3 ? 39 : o == 5 ? 38 : 36, new, e) }
            case 4: reveal([10: 20, 11: 22, 12: 21, 13: 23][o] ?? 22, new, e)
            case 5: old.zPosition = 1; old.position = CGPoint(x: mid.x - (dx == 0 && dy == 0 ? -1 : dx) * w * e, y: mid.y - dy * h * e)
            case 6: new.position = CGPoint(x: mid.x + (dx == 0 && dy == 0 ? 1 : dx) * w * (1 - e), y: mid.y + dy * h * (1 - e))
            case 7: if o == 16 { reveal(30, new, e) } else if o == 15 { old.zPosition = 1; reveal(31, old, 1 - e) } else { reveal(31, new, e) }
            case 8: if o == 18 { old.zPosition = 1; old.transform = CATransform3DMakeScale(max(0.001, 1 - e), max(0.001, 1 - e), 1) } else { let s = max(0.001, e); new.transform = o == 19 ? CATransform3DRotate(CATransform3DMakeScale(s, s, 1), (1 - e) * 2 * .pi, 0, 0, 1) : CATransform3DMakeScale(s, s, 1) }
            case 12, 14: reveal(o == 25 || o == 29 ? 0 : 1, new, e)
            case 13: reveal(o == 28 ? 5 : 4, new, e)
            case 15: reveal(8, new, e); case 16: reveal(11, new, e); case 17: reveal(12, new, e); case 18: reveal(19, new, e)
            case 19: reveal(o == 35 ? 24 : 25, new, e)
            case 1 where o == 1: old.opacity = Float(max(0, 1 - 2 * q)); new.opacity = Float(max(0, 2 * q - 1))
            default: new.opacity = Float(e)
            }
        }
    }
}
