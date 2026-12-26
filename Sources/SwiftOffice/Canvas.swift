import AppKit
import EngineHost
import Metal
import PageRender
import QuartzCore

enum Graphics {
    /// One GPU context for the whole app. Each window has its own glyph atlas.
    static let gpu: GPU? = try? GPU()
}

/// Draws when Core Animation commits, at most once per frame.
private final class SurfaceLayer: CAMetalLayer {
    weak var surface: MetalSurface?
    override func display() { surface?.draw() }
}

/// A Metal layer that draws only when asked, in step with AppKit's own drawing.
final class MetalSurface: NSView {
    var render: (MTLRenderCommandEncoder, CGSize, CGFloat) -> Void = { _, _, _ in }
    var background: NSColor?
    private let metal = SurfaceLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        metal.surface = self
        metal.device = Graphics.gpu?.device; metal.pixelFormat = GPU.format; metal.framebufferOnly = true
        metal.maximumDrawableCount = 2; metal.presentsWithTransaction = true; metal.isOpaque = true
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func makeBackingLayer() -> CALayer { metal }
    override var isFlipped: Bool { true }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); redraw() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); redraw() }
    func redraw() { metal.setNeedsDisplay() }

    private func resolved(_ c: NSColor) -> NSColor { var out = c; effectiveAppearance.performAsCurrentDrawingAppearance { out = c.usingColorSpace(.sRGB) ?? c }; return out }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); redraw() }
    fileprivate func draw() {
        guard let gpu = Graphics.gpu, let window, bounds.width >= 1, bounds.height >= 1 else { return }
        let k = window.backingScaleFactor
        let size = CGSize(width: (bounds.width * k).rounded(), height: (bounds.height * k).rounded())
        metal.contentsScale = k
        if metal.drawableSize != size { metal.drawableSize = size }
        guard let drawable = metal.nextDrawable(), let cb = gpu.queue.makeCommandBuffer() else { return }
        let bg = (background ?? (Chrome.office ? resolved(Chrome.page) : nil))?.usingColorSpace(.sRGB) ?? (NSColor.underPageBackgroundColor.usingColorSpace(.sRGB) ?? .gray).blended(withFraction: 0.35, of: .windowBackgroundColor)?.usingColorSpace(.sRGB) ?? .gray
        let clear = MTLClearColor(red: bg.redComponent, green: bg.greenComponent, blue: bg.blueComponent, alpha: 1)
        guard let e = cb.makeRenderCommandEncoder(descriptor: PageScene.pass(gpu, into: drawable.texture, clear: clear)) else { return }
        render(e, size, k)
        e.endEncoding(); cb.commit(); cb.waitUntilScheduled(); drawable.present()
    }
}

/// Shared parts of the page view and the sheet view: scrolling, zooming, drawing and keyboard focus.
class CanvasView: NSView {
    let editor: Editor
    let surface = MetalSurface(), scroll = NSScrollView(), input: InputView
    var atlas: GlyphAtlas?
    /// Office for Mac shows an inch as 72 points at 100%.
    static let pointsPerMM = 72 / 25.4

    init(editor: Editor, input: InputView) {
        self.editor = editor; self.input = input
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        addSubview(surface); addSubview(scroll)
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true; scroll.automaticallyAdjustsContentInsets = false; scroll.scrollerStyle = .overlay; scroll.contentView.drawsBackground = false
        scroll.documentView = input; input.canvas = self
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        surface.render = { [weak self] e, size, k in self?.render(e, size, k) }
        editor.onUpdate = { [weak self] in self?.update($0) }
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { NotificationCenter.default.removeObserver(self) }

    /// Space covered by the glass bars. Pages scroll beneath them.
    var insets = NSEdgeInsets() {
        didSet {
            guard insets.top != oldValue.top || insets.bottom != oldValue.bottom || insets.left != oldValue.left || insets.right != oldValue.right else { return }
            applyInsets(); needsLayout = true
        }
    }
    func applyInsets() { scroll.contentInsets = insets }
    /// The part of the scrolling view that no bar covers.
    var clearSize: CGSize { let s = scroll.contentView.frame.size, i = scroll.contentInsets; return CGSize(width: max(1, s.width - i.left - i.right), height: max(1, s.height - i.top - i.bottom)) }

    var offset: CGPoint { scroll.contentView.bounds.origin }
    var viewSize: CGSize { scroll.contentView.bounds.size }
    override var isFlipped: Bool { true }

    // Overridden by each kind of canvas.
    func render(_ e: MTLRenderCommandEncoder, _ size: CGSize, _ k: CGFloat) {}
    func update(_ dirty: Set<Int>?) {}
    func relayout() {}
    func dropScenes() { atlas = nil }
    func mouse(_ type: Int, _ event: NSEvent) {}
    /// A right click: moves the caret there unless it is inside the selection.
    func pointed(_ event: NSEvent) {}
    func key(_ event: NSEvent) -> Bool { false }
    func insert(_ text: String) {}
    func caretRect() -> NSRect { .zero }
    @objc func scrolled() { surface.redraw() }

    override func layout() {
        super.layout()
        scroll.frame = contentFrame; surface.frame = contentFrame
        relayout()
    }
    var contentFrame: NSRect { bounds }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); dropScenes(); surface.redraw() }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.makeFirstResponder(input)
        NotificationCenter.default.addObserver(self, selector: #selector(occlusion), name: NSWindow.didChangeOcclusionStateNotification, object: window)
    }
    /// A hidden window keeps no GPU data.
    @objc private func occlusion() {
        if window?.occlusionState.contains(.visible) == true { surface.redraw() } else { dropScenes() }
    }

    func setZoom(_ z: Double, around point: CGPoint? = nil) {
        let new = min(max(z, 0.1), 5), old = editor.zoom
        guard new != old else { return }
        let c = clearSize, i = scroll.contentInsets
        let p = point ?? CGPoint(x: offset.x + i.left + c.width / 2, y: offset.y + i.top + c.height / 2)
        let inView = CGPoint(x: p.x - offset.x, y: p.y - offset.y), hold = anchor(p)
        editor.zoom = new
        dropScenes(); relayout()
        // Keep what was under the pointer, or in the middle, where it was.
        let q = hold(), size = input.frame.size, full = scroll.contentView.frame.size
        scroll.contentView.scroll(to: CGPoint(x: min(max(-i.left, q.x - inView.x), max(-i.left, size.width - full.width + i.right)), y: min(max(-i.top, q.y - inView.y), max(-i.top, size.height - full.height + i.bottom))))
        scroll.reflectScrolledClipView(scroll.contentView); zoomed(); surface.redraw()
    }
    /// Remembers a point of the content, and gives its position again after the layout changed.
    func anchor(_ p: CGPoint) -> () -> CGPoint { let z = editor.zoom; return { [editor] in CGPoint(x: p.x * editor.zoom / z, y: p.y * editor.zoom / z) } }
    func zoomed() {}

    /// The next step up or down: 10, 20, … 100, 110 … percent.
    func stepZoom(_ up: Bool) {
        let p = editor.zoom * 100, step = p < 200 ? 10.0 : 25
        setZoom((up ? (floor(p / step + 0.001) + 1) * step : (ceil(p / step - 0.001) - 1) * step) / 100)
    }

    func freshAtlas() -> GlyphAtlas {
        if let a = atlas, !a.full { return a }
        if atlas != nil { dropScenes() }
        let a = Graphics.gpu!.makeAtlas(); atlas = a; return a
    }
}

/// Receives the mouse and keyboard, including input methods, and holds the caret and selection layers.
final class InputView: NSView, NSTextInputClient {
    weak var canvas: CanvasView?
    let selection = CAShapeLayer(), outline = CAShapeLayer(), caret = CALayer(), handles = CAShapeLayer(), adjust = CAShapeLayer(), turn = CAShapeLayer()
    private let marked = CATextLayer()
    private var markedText = ""

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for l in [selection, outline, handles, adjust, turn, caret, marked] as [CALayer] {
            l.actions = ["position": NSNull(), "bounds": NSNull(), "path": NSNull(), "hidden": NSNull(), "contents": NSNull(), "frame": NSNull(), "opacity": NSNull()]
            layer?.addSublayer(l)
        }
        for (l, c) in [(handles, NSColor.white), (adjust, NSColor(srgbRed: 1, green: 0.85, blue: 0.4, alpha: 1))] { l.fillColor = c.cgColor; l.strokeColor = NSColor(white: 0.45, alpha: 1).cgColor; l.lineWidth = 1 }
        turn.fillColor = nil; turn.strokeColor = NSColor(white: 0.3, alpha: 1).cgColor; turn.lineWidth = 1.2
        outline.fillColor = nil; caret.isHidden = true; marked.isHidden = true
        marked.foregroundColor = NSColor.black.cgColor; marked.backgroundColor = NSColor(calibratedWhite: 0.94, alpha: 1).cgColor
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 0]; blink.keyTimes = [0, 0.5, 1]; blink.calculationMode = .discrete
        blink.duration = 1.06; blink.repeatCount = .infinity; blink.isRemovedOnCompletion = false
        caret.add(blink, forKey: "blink")
    }
    required init?(coder: NSCoder) { fatalError() }
    /// Draws the frame of each selected object as Office does: white squares at the corners and sides, a round handle above for turning, and yellow ones that change the shape.
    func frame(_ tracks: [[Double]], _ out: CGMutablePath, _ place: (Int, CGRect, [Double]) -> CGPath) {
        let h = CGMutablePath(), a = CGMutablePath(), r = CGMutablePath()
        for t in tracks where t.count >= 13 {
            let box = place(Int(t[1]), CGRect(x: t[2], y: t[3], width: t[4], height: t[5]), Array(t[7...]))
            if t[0] == 8 { let p = box.boundingBox; a.addRect(CGRect(x: p.midX - 4, y: p.midY - 4, width: 8, height: 8)); continue }
            var p: [CGPoint] = []; box.applyWithBlock { e in if e.pointee.type != .closeSubpath, p.count < 4 { p.append(e.pointee.points[0]) } }
            guard p.count == 4 else { continue }
            let f = Int(t[6]), line = f & 1 == 1
            if line { out.move(to: p[0]); out.addLine(to: p[2]) } else { out.addPath(box) }
            guard t[0] != 9, f & 4 == 0 else { continue }
            func mid(_ i: Int, _ j: Int) -> CGPoint { CGPoint(x: (p[i].x + p[j].x) / 2, y: (p[i].y + p[j].y) / 2) }
            func far(_ i: Int, _ j: Int) -> Bool { hypot(p[i].x - p[j].x, p[i].y - p[j].y) > 30 }
            var at = line ? [p[0], p[2]] : p; if !line { if far(0, 1) { at += [mid(0, 1), mid(2, 3)] }; if far(1, 2) { at += [mid(1, 2), mid(3, 0)] } }
            for q in at { h.addRect(CGRect(x: q.x - 4, y: q.y - 4, width: 8, height: 8)) }
            if f & 2 == 2, !line {
                // Away from the middle of the object, however it is turned.
                let top = mid(0, 1), c = mid(0, 2), up = hypot(top.x - c.x, top.y - c.y); guard up > 0 else { continue }
                let u = CGPoint(x: (top.x - c.x) / up, y: (top.y - c.y) / up), q = CGPoint(x: top.x + u.x * 25, y: top.y + u.y * 25)
                out.move(to: top); out.addLine(to: CGPoint(x: q.x - u.x * 6, y: q.y - u.y * 6)); h.addEllipse(in: CGRect(x: q.x - 6, y: q.y - 6, width: 12, height: 12))
                r.move(to: CGPoint(x: q.x + 3, y: q.y)); r.addArc(center: q, radius: 3, startAngle: 0, endAngle: -1.6 * .pi / 2 * 2, clockwise: true); r.move(to: CGPoint(x: q.x + 1, y: q.y - 1.5)); r.addLine(to: CGPoint(x: q.x + 3, y: q.y + 0.6)); r.addLine(to: CGPoint(x: q.x + 4.6, y: q.y - 1.6))
            }
        }
        handles.path = h; adjust.path = a; turn.path = r
    }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }   // as in Office, the first click already selects
    override func resetCursorRects() { addCursorRect(visibleRect, cursor: canvas?.editor.context.placing == true || !(canvas?.editor.context.ink ?? "").isEmpty ? .crosshair : canvas is GridCanvas ? .arrow : .iBeam) }

    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); inputContext?.discardMarkedText(); unmarkText(); canvas?.mouse(0, e) }
    override func mouseDragged(with e: NSEvent) { autoscroll(with: e); canvas?.mouse(1, e) }
    override func mouseUp(with e: NSEvent) { canvas?.mouse(2, e) }
    /// Command or Control with the scroll wheel zooms around the pointer.
    override func scrollWheel(with e: NSEvent) {
        guard let canvas, !e.modifierFlags.isDisjoint(with: [.command, .control]), e.momentumPhase == [] else { super.scrollWheel(with: e); return }
        let d = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY * 0.005 : e.scrollingDeltaY * 0.05
        if d != 0 { canvas.setZoom(canvas.editor.zoom * exp(d), around: convert(e.locationInWindow, from: nil)) }
    }
    override func magnify(with e: NSEvent) {
        guard let canvas else { return }
        canvas.setZoom(canvas.editor.zoom * (1 + e.magnification), around: convert(e.locationInWindow, from: nil))
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let canvas else { return nil }
        window?.makeFirstResponder(self); canvas.pointed(event)
        return EditorActions.contextMenu(for: canvas.editor)
    }

    override func keyDown(with e: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(true)
        if markedText.isEmpty, canvas?.key(e) == true { return }
        interpretKeyEvents([e])
    }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if window?.firstResponder === self, let w = window?.windowController as? EditorWindow, Shortcuts.run(e, w) { return true }
        return super.performKeyEquivalent(with: e)
    }
    override func doCommand(by selector: Selector) {}   // keys the engine does not use

    // MARK: text input
    func insertText(_ s: Any, replacementRange: NSRange) {
        unmarkText()
        let text = (s as? NSAttributedString)?.string ?? s as? String ?? ""
        if !text.isEmpty { canvas?.insert(text) }
    }
    func setMarkedText(_ s: Any, selectedRange: NSRange, replacementRange: NSRange) {
        markedText = (s as? NSAttributedString)?.string ?? s as? String ?? ""
        marked.isHidden = markedText.isEmpty
        guard !markedText.isEmpty, let r = canvas?.caretRect() else { return }
        let size = max(r.height * 0.75, 9), font = NSFont.systemFont(ofSize: size)
        marked.string = NSAttributedString(string: markedText, attributes: [.font: font, .underlineStyle: 1, .foregroundColor: NSColor.black])
        marked.contentsScale = window?.backingScaleFactor ?? 2
        marked.frame = CGRect(x: r.minX, y: r.minY, width: (markedText as NSString).size(withAttributes: [.font: font]).width + 4, height: r.height)
    }
    func unmarkText() { markedText = ""; marked.isHidden = true }
    func selectedRange() -> NSRange { NSRange(location: 0, length: 0) }
    func markedRange() -> NSRange { markedText.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: (markedText as NSString).length) }
    func hasMarkedText() -> Bool { !markedText.isEmpty }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let r = canvas?.caretRect(), let window else { return .zero }
        return window.convertToScreen(convert(r, to: nil))
    }
    func characterIndex(for point: NSPoint) -> Int { 0 }

    /// Keeps the caret solid while typing.
    func showCaret(_ r: NSRect?) {
        guard let r else { caret.isHidden = true; return }
        // The caret glides along the line while typing, and jumps when it goes far.
        let from = caret.presentation()?.position ?? caret.position, was = caret.isHidden, size = caret.bounds.height
        caret.isHidden = false; caret.frame = r
        if Motion.on, !was, abs(from.y - caret.position.y) < 1, abs(size - r.height) < 1, abs(from.x - caret.position.x) < 60, from != caret.position {
            let a = CABasicAnimation(keyPath: "position"); a.fromValue = from; a.duration = 0.08; a.timingFunction = CAMediaTimingFunction(name: .easeOut); caret.add(a, forKey: "glide")
        } else { caret.removeAnimation(forKey: "glide") }
        if let a = caret.animation(forKey: "blink") { caret.removeAnimation(forKey: "blink"); caret.add(a, forKey: "blink") }
    }
}

/// Word documents and slides.
final class PagesCanvas: CanvasView {
    private var scenes: [Int: PageScene] = [:], sceneScale: CGFloat = 0
    private var frames: [NSRect] = [], fitted = false, placed = false
    /// In the web and draft layouts the text runs on without gaps between pages.
    private var flowing: Bool { editor.kind == .document && ["web", "draft"].contains(editor.layoutMode) }
    private var gap: CGFloat { flowing ? 0 : 16 }
    private var flowed = 0.0
    /// Lays the text out again as wide as the window, after the layout, the window or the zoom changed.
    func reflow() {
        surface.background = flowing ? .white : nil; dropScenes(); flowed = Double(clearSize.width / ppm)
        editor.command("layout", ["mode": flowing ? editor.layoutMode : "print", "width": flowed] as [String: Any]); relayout(); surface.redraw()
    }
    @objc private func reflowed() { if flowing, editor.layoutMode == "web", abs(Double(clearSize.width / ppm) - flowed) > 1 { reflow() } }
    private var single: Bool { editor.kind == .presentation }

    init(editor: Editor) {
        super.init(editor: editor, input: InputView(frame: .zero))
        editor.visiblePages = { [weak self] in self?.visible() ?? 0...3 }
        let accent = Style.selection(editor.kind)
        input.selection.fillColor = accent.withAlphaComponent(0.28).cgColor
        input.outline.strokeColor = NSColor(white: 0.45, alpha: 1).cgColor; input.outline.lineWidth = 1
        input.caret.backgroundColor = NSColor.black.cgColor
        update(nil); showRuler()
    }
    required init?(coder: NSCoder) { fatalError() }

    private lazy var ruler: RulerView = { let r = RulerView(); r.canvas = self; return r }()
    var pageLeft: CGFloat { (frames.first?.minX ?? 0) - offset.x }
    func showRuler() {
        let on = editor.kind == .document && Prefs.store.bool(forKey: "ruler"); if on, ruler.superview == nil { addSubview(ruler) } else if !on { ruler.removeFromSuperview() }
        needsLayout = true; ruler.reload()
    }
    override var contentFrame: NSRect { ruler.superview == nil ? super.contentFrame : NSRect(x: 0, y: RulerView.height, width: bounds.width, height: max(1, bounds.height - RulerView.height)) }
    override func layout() { super.layout(); if ruler.superview != nil { ruler.frame = NSRect(x: 0, y: 0, width: bounds.width, height: RulerView.height); ruler.needsDisplay = true } }
    private var ppm: CGFloat { Self.pointsPerMM * editor.zoom }
    private func visible() -> ClosedRange<Int> {
        if single { return editor.pageIndex...editor.pageIndex }
        let r = CGRect(origin: offset, size: viewSize)
        let hit = frames.indices.filter { frames[$0].intersects(r) }
        return (hit.first ?? 0)...(hit.last ?? min(3, max(0, frames.count - 1)))
    }

    override func relayout() {
        let area = clearSize
        if single, !fitted, area.width > 100, area.height > 100, let p = editor.pages.first {
            editor.zoom = max(0.1, min((area.width - 60) / p.width, (area.height - 60) / p.height) / Self.pointsPerMM)
        }
        let shown = single ? editor.pages.indices.filter { $0 == editor.pageIndex } : Array(editor.pages.indices)
        let widest = shown.map { editor.pages[$0].width * ppm }.max() ?? 0
        let width = max(area.width, widest + 2 * gap)
        var y: CGFloat = flowing ? 20 : gap
        frames = Array(repeating: .zero, count: editor.pages.count)
        if single, let i = shown.first { y = max(gap, (area.height - editor.pages[i].height * ppm) / 2) }
        for i in shown {
            let s = CGSize(width: editor.pages[i].width * ppm, height: editor.pages[i].height * ppm)
            frames[i] = NSRect(x: ((width - s.width) / 2).rounded(), y: y.rounded(), width: s.width, height: s.height)
            y += s.height + gap
        }
        let size = NSSize(width: width, height: max(area.height, y))
        if input.frame.size != size { input.setFrameSize(size) }
        if !placed || single && size.height <= area.height { placed = area.width > 200; scroll.contentView.scroll(to: CGPoint(x: -insets.left, y: -insets.top)); scroll.reflectScrolledClipView(scroll.contentView) }
        overlays(scrollToCaret: false); surface.redraw()
        if flowing, editor.layoutMode == "web", abs(Double(area.width / ppm) - flowed) > 1 { NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(reflowed), object: nil); perform(#selector(reflowed), with: nil, afterDelay: 0.15) }
    }

    override func update(_ dirty: Set<Int>?) {
        if let dirty { for i in dirty { scenes[i] = nil } } else { scenes.removeAll() }
        let before = shownPage
        shownPage = editor.pageIndex
        if frames.count != editor.pages.count || editor.state.pages != nil || (single && before != shownPage) { relayout() }
        overlays(scrollToCaret: following); surface.redraw(); if ruler.superview != nil { ruler.reload() }
    }
    private var spoken = "", shownPage = 0, following = false, scaled: CGFloat = 0
    override func scrolled() {
        super.scrolled(); if ruler.superview != nil { ruler.needsDisplay = true }; guard !single, !frames.isEmpty else { return }
        let y = offset.y + scroll.contentInsets.top + clearSize.height / 2, i = frames.indices.min { gapTo(frames[$0], y) < gapTo(frames[$1], y) } ?? 0
        if editor.viewPage != i { DispatchQueue.main.async { [editor] in editor.viewPage = i } }
    }
    override func dropScenes() { scenes.removeAll(); super.dropScenes() }

    override func render(_ e: MTLRenderCommandEncoder, _ size: CGSize, _ k: CGFloat) {
        guard !frames.isEmpty else { return }
        let scale = ppm * k
        if scale != sceneScale { scenes.removeAll(); sceneScale = scale }
        let atlas = freshAtlas(), seen = visible()
        for i in seen where frames.indices.contains(i) {
            if scenes[i] == nil, let list = try? editor.host.page(i) {
                editor.resources.images = editor.host.images; editor.resources.fontBlobs = editor.host.fontBlobs
                scenes[i] = PageScene(list, gpu: Graphics.gpu!, atlas: atlas, resources: editor.resources, scale: scale)
            }
            scenes[i]?.encode(e, origin: CGPoint(x: (frames[i].minX - offset.x) * k, y: (frames[i].minY - offset.y) * k), viewport: size)
        }
        for i in scenes.keys where i < seen.lowerBound - 2 || i > seen.upperBound + 2 { scenes[i] = nil }
    }

    // MARK: caret and selection
    private func place(_ page: Int, _ r: CGRect, _ m: [Double]?) -> CGPath {
        guard frames.indices.contains(page) else { return CGMutablePath() }
        var t = CGAffineTransform(translationX: frames[page].minX, y: frames[page].minY).scaledBy(x: ppm, y: ppm)
        if let m, m.count >= 6 { t = CGAffineTransform(a: m[0], b: m[1], c: m[2], d: m[3], tx: m[4], ty: m[5]).concatenating(t) }
        return CGPath(rect: r, transform: &t)
    }
    override func caretRect() -> NSRect {
        guard let c = editor.state.caret else { return .zero }
        return place(c.page, CGRect(x: c.x, y: c.y, width: 0.01, height: c.h), c.m).boundingBox
    }
    private func overlays(scrollToCaret: Bool) {
        guard let s = editor.state else { return }
        let sel = CGMutablePath(), out = CGMutablePath()
        for r in s.rects ?? [] where r.count >= 5 { sel.addPath(place(Int(r[0]), CGRect(x: r[1], y: r[2], width: r[3], height: r[4]), r.count >= 11 ? Array(r[5...]) : nil)) }
        input.frame(s.tracks ?? [], out) { place($0, $1, $2) }
        if scaled != ppm { scaled = ppm; _ = try? editor.host.call("__qoScale", Double(ppm)) }
        input.selection.path = sel; input.outline.path = out
        if spoken != "\(s.edits) \(String(describing: s.caret))" { spoken = "\(s.edits) \(String(describing: s.caret))"; input.speak(true) }
        let c = caretRect()
        input.showCaret(s.caret == nil || c.isEmpty && c.height == 0 ? nil : NSRect(x: c.minX.rounded(), y: c.minY, width: max(1.5, c.width), height: c.height))
        if scrollToCaret {
            following = false
            let target = s.caret != nil ? c : (sel.isEmpty ? .null : CGRect(x: sel.boundingBox.minX, y: sel.boundingBox.minY, width: 1, height: min(40, sel.boundingBox.height)))
            if !target.isNull { input.scrollToVisible(target.insetBy(dx: -24, dy: -24)) }
        }
    }
    override func setZoom(_ z: Double, around point: CGPoint? = nil) { fitted = true; super.setZoom(z, around: point) }
    override func anchor(_ p: CGPoint) -> () -> CGPoint {
        guard !frames.isEmpty else { return { p } }
        let i = single ? editor.pageIndex : frames.indices.min { gapTo(frames[$0], p.y) < gapTo(frames[$1], p.y) }!
        guard frames.indices.contains(i), frames[i].width > 0 else { return { p } }
        let u = (p.x - frames[i].minX) / frames[i].width, v = (p.y - frames[i].minY) / frames[i].height
        return { [weak self] in guard let f = self?.frames, f.indices.contains(i) else { return p }; return CGPoint(x: f[i].minX + u * f[i].width, y: f[i].minY + v * f[i].height) }
    }
    /// Plays the slide's effects, or how it comes in, in place of the slide. Any click or key ends it.
    private var stage: Stage?
    func preview(transition: Bool) {
        endPreview(); let i = editor.pageIndex; guard single, frames.indices.contains(i), Motion.on || !transition else { return }
        layoutSubtreeIfNeeded()
        let s = Stage(editor: editor, frame: scroll.contentView.convert(frames[i], from: input).offsetBy(dx: scroll.frame.minX, dy: scroll.frame.minY)); s.layer?.zPosition = 5
        addSubview(s); stage = s
        s.onIdle = { [weak self] in self?.endPreview() }
        if transition { s.show(max(0, i - 1), animated: false, finished: true); s.show(i, animated: true) { [weak self] in DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.endPreview() } } }
        else { s.plays = true; s.show(i, animated: false) }
    }
    func endPreview() { stage?.stop(); stage?.removeFromSuperview(); stage = nil }
    func zoomToFit() {
        guard let p = editor.pages.first else { return }
        let m = single ? 60 : 2 * gap, w = (clearSize.width - m) / p.width, h = (clearSize.height - m) / p.height
        setZoom((single ? min(w, h) : w) / Self.pointsPerMM); if single { fitted = false }
    }
    /// Scrolls to the caret or selection after the next update.
    func follow() { following = true }
    func revealSelection() { overlays(scrollToCaret: true) }

    // MARK: input
    private func position(_ e: NSEvent) -> (page: Int, x: Double, y: Double)? {
        let p = input.convert(e.locationInWindow, from: nil)
        guard !frames.isEmpty else { return nil }
        let i = single ? editor.pageIndex : frames.indices.min { gapTo(frames[$0], p.y) < gapTo(frames[$1], p.y) }!
        guard frames.indices.contains(i) else { return nil }
        return (i, (p.x - frames[i].minX) / ppm, (p.y - frames[i].minY) / ppm)
    }
    private func gapTo(_ r: NSRect, _ y: CGFloat) -> CGFloat { y < r.minY ? r.minY - y : max(0, y - r.maxY) }

    override func mouse(_ type: Int, _ e: NSEvent) {
        if type == 0 { endPreview() }
        guard let p = position(e) else { return }
        defer { if type != 1 { window?.invalidateCursorRects(for: input) } }
        editor.send("__qoMouse", type, p.page, p.x, p.y, max(1, e.clickCount), EngineKey.modifiers(e.modifierFlags))
    }
    override func pointed(_ e: NSEvent) {
        let p = input.convert(e.locationInWindow, from: nil)
        if input.selection.path?.contains(p) == true || editor.context.object != nil && input.outline.path?.contains(p) == true { return }
        mouse(0, e); mouse(2, e)
    }
    override func insert(_ text: String) { follow(); editor.type(text) }
    override func key(_ e: NSEvent) -> Bool {
        endPreview()
        guard let (code, mods) = EngineKey.translate(e) else { return false }
        if code == 13 || code == 9 { editor.correct("\n") }
        follow(); editor.send("__qoKey", code, mods); return true
    }
}

enum EngineKey {
    static func modifiers(_ f: NSEvent.ModifierFlags) -> Int { (f.contains(.shift) ? 1 : 0) | (f.contains(.command) ? 2 : 0) | (f.contains(.option) ? 4 : 0) }

    /// Maps a Mac key press to the engine's key code and modifiers (1 shift, 2 control, 4 alt).
    /// Option moves by word and Command to the line or document edge, as elsewhere on the Mac.
    static func translate(_ e: NSEvent) -> (Int, Int)? {
        let codes: [UInt16: Int] = [123: 37, 124: 39, 125: 40, 126: 38, 36: 13, 76: 13, 48: 9, 51: 8, 117: 46, 115: 36, 119: 35, 116: 33, 121: 34, 53: 27]
        guard var code = codes[e.keyCode] else { return nil }
        let f = e.modifierFlags
        var mods = f.contains(.shift) ? 1 : 0
        if f.contains(.command) {
            switch code { case 37: code = 36; case 39: code = 35; case 38: code = 36; mods |= 2; case 40: code = 35; mods |= 2
            case 13: mods |= 2; default: break }
        } else if f.contains(.option) || f.contains(.control) { mods |= 2 }
        return (code, mods)
    }
}

/// Microsoft Office's Mac shortcuts for things that have no fixed place in the menu bar.
enum Shortcuts {
    static func run(_ e: NSEvent, _ w: EditorWindow) -> Bool {
        let f = e.modifierFlags.intersection([.command, .option, .shift, .control]), k = e.charactersIgnoringModifiers?.lowercased() ?? "", ed = w.editor
        func heading(_ n: Int) -> Bool { guard let s = ed.styles.first(where: { $0.lowercased() == "heading \(n)" }) else { return false }; w.run("style", s); return true }
        switch (ed.kind, f, k) {
        case (_, .command, "k"): w.insertLink(nil)
        case (_, [.command, .control], "v"): Dialogs.pasteSpecial(w)
        case (_, [.command, .option], "g") where ed.kind != .presentation, (.spreadsheet, .control, "g"): Dialogs.goTo(w)
        case (.spreadsheet, [.command, .shift], "r"): Dialogs.sort(w)
        case (.spreadsheet, .command, "l"), (.spreadsheet, [.command, .control], "n"): Dialogs.names(w)
        case (.document, [.command, .option], "a"), (.presentation, [.command, .shift], "m"), (.spreadsheet, [.command, .shift], "m"): w.insertComment(nil)
        case (.document, .command, "1"): w.run("lineSpacing", 1.0)
        case (.document, .command, "2"): w.run("lineSpacing", 2.0)
        case (.document, .command, "5"): w.run("lineSpacing", 1.5)
        case (.document, [.command, .option], "1"): return heading(1)
        case (.document, [.command, .option], "2"): return heading(2)
        case (.document, [.command, .option], "3"): return heading(3)
        case (.document, [.command, .shift], "n"): guard let s = ed.styles.first(where: { $0 == "Normal" }) else { return false }; w.run("style", s)
        case (.document, [.command, .shift], "l"): w.run("bullets", 1)
        case (.document, [.command, .shift], "e"): w.run("track", ed.context.track != true)
        case (.document, [.command, .option], "f"): w.run("footnote")
        // Command with + or - zooms, as everywhere on the Mac. The = key is + without Shift.
        case (_, .command, "="), (_, [.command, .shift], "="), (_, [.command, .shift], "+"), (_, .command, "+"): w.zoomIn(nil)
        case (_, .command, "-"), (_, [.command, .shift], "_"): w.zoomOut(nil)
        case (_, .command, "0"): w.actualSize(nil)
        case (.document, [.command, .shift], "c"), (.presentation, [.command, .shift], "c"): w.run("copyStyle")
        case (.document, [.command, .shift], "v"), (.presentation, [.command, .shift], "v"): w.run("pasteStyle")
        case (.presentation, [.command, .shift], "n"): w.run("addSlide")
        case (.presentation, .command, "d"): w.run("duplicateSlide")
        case (.presentation, [.command, .option], "g"): w.run("group")
        case (.spreadsheet, .command, "1"): Dialogs.cells(w)
        case (.document, .command, "d"), (.presentation, .command, "t"): Dialogs.font(w)
        case (.document, [.command, .option], "m"), (.presentation, [.command, .option], "m"): Dialogs.paragraph(w)
        case (.presentation, [.command, .shift], "1"): w.show(.format)
        case (.document, [.command, .shift], "k"): Dialogs.read(FontProps.self, ed, "__qoFontProps").map { w.run("fontProps", ["smallCaps": !($0.smallCaps ?? false)]) }
        case (.document, [.command, .shift], "a"): Dialogs.read(FontProps.self, ed, "__qoFontProps").map { w.run("fontProps", ["caps": !($0.caps ?? false)]) }
        case (.document, [.command, .shift], "d"): Dialogs.read(FontProps.self, ed, "__qoFontProps").map { w.run("fontProps", ["dstrike": !($0.dstrike ?? false)]) }
        case (_, .control, "m"), (.document, [.control, .shift], "m"): w.run(f.contains(.shift) ? "outdent" : "indent")
        case (.document, .command, "y"), (.spreadsheet, .command, "y"), (.presentation, .command, "y"): w.redo(nil)
        case (.document, [.control], "h"), (.presentation, [.control], "h"): w.showFind(nil)
        case (.spreadsheet, [.command, .shift], "t"): w.run("sum", "SUM")
        case (.spreadsheet, [.command, .shift], "f"): w.run("filter")
        case (.spreadsheet, [.control], "d"), (.spreadsheet, .command, "d"): w.run("fillDown")
        case (.spreadsheet, [.control], "r"), (.spreadsheet, .command, "r"): w.run("fillRight")
        case (.spreadsheet, [.control, .shift], "$"), (.spreadsheet, [.control, .shift], "4"): w.run("format", "$#,##0.00")
        case (.spreadsheet, [.control, .shift], "%"), (.spreadsheet, [.control, .shift], "5"): w.run("format", "0%")
        case (.spreadsheet, [.control], ";"): w.typeInCell(Date().formatted(date: .numeric, time: .omitted))
        default: return false
        }
        return true
    }
}
