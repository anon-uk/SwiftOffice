import AppKit
import EngineHost
import Metal
import PageRender

func columnName(_ c: Int) -> String {
    var n = c + 1, s = ""
    while n > 0 { s = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + s; n = (n - 1) / 26 }
    return s
}

/// Spreadsheets. Cells are drawn in blocks, so only blocks near the visible area exist in memory.
final class GridCanvas: CanvasView, NSTextFieldDelegate {
    private struct Block: Hashable { var c: Int, r: Int }
    private static let across = 16, down = 64
    private var blocks: [Block: PageScene] = [:], blockScale: CGFloat = 0
    private var anchor = (c: 0, r: 0), head = (c: 0, r: 0)
    private let columns = HeaderView(vertical: false), rows = HeaderView(vertical: true), corner = NSView()
    private let field = CellField()
    private(set) var editing = false
    private var typed = false, reference: NSRange?, referenceStart = (c: 0, r: 0)
    private let border = CAShapeLayer()
    /// Page Break Preview: what is not printed is dimmed, with a blue line around each page and its number behind the cells.
    private let outside = CAShapeLayer(), breaks = CAShapeLayer(); private var numbers: [CATextLayer] = []

    init(editor: Editor) {
        super.init(editor: editor, input: InputView(frame: .zero))
        for v in [columns, rows] { v.grid = self; addSubview(v) }
        corner.wantsLayer = true; addSubview(corner)
        let accent = Style.selection(.spreadsheet)
        input.selection.fillColor = accent.withAlphaComponent(0.14).cgColor
        border.fillColor = nil; border.strokeColor = accent.cgColor; border.lineWidth = 2
        border.actions = ["path": NSNull()]
        outside.fillColor = NSColor(white: 0.45, alpha: 0.45).cgColor; outside.fillRule = .evenOdd; breaks.fillColor = nil; breaks.strokeColor = NSColor.systemBlue.cgColor; breaks.lineWidth = 2
        for l in [outside, breaks] { l.actions = ["path": NSNull()]; input.layer?.addSublayer(l) }
        input.layer?.addSublayer(border)
        field.isHidden = true; field.isBordered = false; field.focusRingType = .none; field.drawsBackground = true
        field.backgroundColor = .white; field.textColor = .black; field.delegate = self
        field.cell?.isScrollable = true; field.cell?.wraps = false
        input.addSubview(field)
        input.outline.strokeColor = NSColor(white: 0.45, alpha: 1).cgColor; input.outline.lineWidth = 1
        editor.viewport = { [weak self] in self.map { CGRect(x: $0.offset.x / $0.z, y: $0.offset.y / $0.z, width: $0.viewSize.width / $0.z, height: $0.viewSize.height / $0.z) } }
        update(nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var headings: Bool { editor.context.headings != false }
    private var headerWidth: CGFloat { headings ? 48 : 0 }
    private var headerHeight: CGFloat { headings ? 22 : 0 }
    override var contentFrame: NSRect { NSRect(x: headerWidth, y: insets.top + headerHeight, width: bounds.width - headerWidth, height: max(1, bounds.height - headerHeight - insets.top - insets.bottom)) }
    /// Cells stop above the bar at the bottom, so it never hides any.
    override func applyInsets() {}
    /// Sheets are measured in pixels of 96 to the inch.
    var z: CGFloat { editor.zoom * 0.75 }
    private static let pixelsPerMM = 96 / 25.4
    var frozen: CGSize { CGSize(width: editor.grid.x(editor.grid.frozenCols) * z, height: editor.grid.y(editor.grid.frozenRows) * z) }

    override func layout() {
        super.layout()
        for v in [columns, rows, corner] { v.isHidden = !headings }
        columns.frame = NSRect(x: headerWidth, y: insets.top, width: bounds.width - headerWidth, height: headerHeight)
        rows.frame = NSRect(x: 0, y: insets.top + headerHeight, width: headerWidth, height: max(1, bounds.height - headerHeight - insets.top - insets.bottom))
        corner.frame = NSRect(x: 0, y: insets.top, width: headerWidth, height: headerHeight)
        corner.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }
    override func relayout() {
        // The sheet grows as you scroll, so the scroll bars stay useful on small sheets.
        let g = editor.grid, v = scroll.contentSize
        let w = max(g.x(g.cols.count + 8) * z, offset.x + v.width * 1.5), h = max(g.y(g.rows.count + 30) * z, offset.y + v.height * 1.5)
        let size = NSSize(width: min(w, g.x(GridLayout.maxCols) * z), height: min(h, g.y(GridLayout.maxRows) * z))
        if input.frame.size != size { input.setFrameSize(size) }
        overlays(); surface.redraw()
    }
    override func zoomed() { columns.needsDisplay = true; rows.needsDisplay = true; overlays() }
    override func scrolled() {
        super.scrolled()
        if offset.x + viewSize.width * 1.2 > input.frame.width || offset.y + viewSize.height * 1.2 > input.frame.height { relayout() }
        columns.needsDisplay = true; rows.needsDisplay = true
        if editor.grid.frozenCols + editor.grid.frozenRows > 0 { overlays() }
    }
    override func update(_ dirty: Set<Int>?) {
        // The engine reports sheet changes as a whole; blocks are rebuilt only when next drawn.
        if dirty == nil { blocks.removeAll(); if corner.isHidden == headings { needsLayout = true }; relayout() }
        if let a = editor.state?.active, let r = editor.state?.ranges?.last, r.count == 4 {
            anchor = (a[0], a[1]); head = (a[0] == r[0] ? r[2] : r[0], a[1] == r[1] ? r[3] : r[1])
        }
        overlays(); columns.needsDisplay = true; rows.needsDisplay = true; surface.redraw()
    }
    override func dropScenes() { blocks.removeAll(); super.dropScenes() }

    override func render(_ e: MTLRenderCommandEncoder, _ size: CGSize, _ k: CGFloat) {
        let g = editor.grid, scale = z * k * Self.pixelsPerMM
        if scale != blockScale { blocks.removeAll(); blockScale = scale }
        let atlas = freshAtlas(), f = frozen
        var used: Set<Block> = []
        /// Draws the cells whose sheet position falls in `area`, shifted by `shift`, clipped to `pane` (view points).
        func pane(_ pane: CGRect, _ shift: CGPoint) {
            guard pane.width > 0, pane.height > 0 else { return }
            let x0 = (pane.minX + shift.x) / z, y0 = (pane.minY + shift.y) / z
            let c0 = g.col(at: x0) / Self.across, c1 = g.col(at: x0 + pane.width / z) / Self.across
            let r0 = g.row(at: y0) / Self.down, r1 = g.row(at: y0 + pane.height / z) / Self.down
            let clip = CGRect(x: pane.minX * k, y: pane.minY * k, width: pane.width * k, height: pane.height * k)
            for r in r0...r1 { for c in c0...c1 {
                let b = Block(c: c, r: r), left = c * Self.across, top = r * Self.down
                used.insert(b)
                if blocks[b] == nil, let list = try? editor.host.tile(c1: left, r1: top, c2: min(left + Self.across, GridLayout.maxCols) - 1,
                                                                      r2: min(top + Self.down, GridLayout.maxRows) - 1, gridLines: g.gridLines) {
                    editor.resources.images = editor.host.images; editor.resources.fontBlobs = editor.host.fontBlobs
                    blocks[b] = PageScene(list, gpu: Graphics.gpu!, atlas: atlas, resources: editor.resources, scale: scale)
                }
                blocks[b]?.encode(e, origin: CGPoint(x: (g.x(left) * z - shift.x) * k, y: (g.y(top) * z - shift.y) * k), viewport: size, clip: clip)
            } }
        }
        let v = CGSize(width: size.width / k, height: size.height / k), o = offset
        pane(CGRect(x: f.width, y: f.height, width: v.width - f.width, height: v.height - f.height), o)
        pane(CGRect(x: f.width, y: 0, width: v.width - f.width, height: f.height), CGPoint(x: o.x, y: 0))
        pane(CGRect(x: 0, y: f.height, width: f.width, height: v.height - f.height), CGPoint(x: 0, y: o.y))
        pane(CGRect(x: 0, y: 0, width: f.width, height: f.height), .zero)
        if blocks.count > used.count + 12 { blocks = blocks.filter { used.contains($0.key) } }
    }

    // MARK: geometry
    /// A cell's rectangle in the scrolling view, allowing for frozen rows and columns.
    func rect(_ c1: Int, _ r1: Int, _ c2: Int, _ r2: Int) -> CGRect {
        let g = editor.grid, dx = c1 < g.frozenCols ? offset.x : 0, dy = r1 < g.frozenRows ? offset.y : 0
        let dx2 = c2 < g.frozenCols ? offset.x : 0, dy2 = r2 < g.frozenRows ? offset.y : 0
        let x = g.x(c1) * z + dx, y = g.y(r1) * z + dy
        return CGRect(x: x, y: y, width: max(0, g.x(c2 + 1) * z + dx2 - x), height: max(0, g.y(r2 + 1) * z + dy2 - y))
    }
    private func cell(at p: CGPoint) -> (c: Int, r: Int) {
        let g = editor.grid, f = frozen, vx = p.x - offset.x, vy = p.y - offset.y
        return (g.col(at: max(0, (vx < f.width ? vx : p.x) / z)), g.row(at: max(0, (vy < f.height ? vy : p.y) / z)))
    }
    var ranges: [[Int]] { editor.state?.ranges ?? [] }

    private var scaled: CGFloat = 0, glideFrom: (ranges: [[Int]], z: CGFloat, sheet: Int)?
    /// The selection's frame moves to the next cell instead of jumping there, as in Excel.
    private func glide(_ before: CGPath?) {
        let now = (ranges: ranges, z: z, sheet: editor.sheet); defer { glideFrom = now }
        guard Motion.on, let last = glideFrom, last.ranges != now.ranges, last.z == now.z, last.sheet == now.sheet, now.ranges.count == 1, last.ranges.count == 1, let before, let after = border.path, !before.isEmpty else { return }
        let a = CABasicAnimation(keyPath: "path"); a.fromValue = before; a.toValue = after; a.duration = 0.09; a.timingFunction = CAMediaTimingFunction(name: .easeOut); border.add(a, forKey: "glide")
    }
    private func pageBreaks() {
        let pages = editor.printed; guard !pages.isEmpty else { if breaks.path != nil { outside.path = nil; breaks.path = nil; numbers.forEach { $0.removeFromSuperlayer() }; numbers = [] }; return }
        let lines = CGMutablePath(), dim = CGMutablePath(); dim.addRect(input.bounds)
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        while numbers.count > pages.count { numbers.removeLast().removeFromSuperlayer() }
        while numbers.count < pages.count, numbers.count < 200 { let t = CATextLayer(); t.alignmentMode = .center; t.foregroundColor = NSColor(white: 0.5, alpha: 0.35).cgColor; t.contentsScale = window?.backingScaleFactor ?? 2; input.layer?.insertSublayer(t, below: border); numbers.append(t) }
        for (i, p) in pages.enumerated() where p.count == 4 {
            let r = rect(p[0], p[1], p[2], p[3]); lines.addRect(r); dim.addRect(r); guard numbers.indices.contains(i) else { continue }
            let t = numbers[i], size = min(60, r.width / 6, r.height / 2); t.string = "Page \(i + 1)"; t.fontSize = max(1, size); t.frame = CGRect(x: r.minX, y: r.midY - size * 0.6, width: r.width, height: size * 1.25)
        }
        breaks.path = lines; outside.path = dim
    }
    private var spoken = ""
    private func overlays() {
        pageBreaks(); let here = "\(editor.sheet) \(editor.active) \(editor.cellText)"; if here != spoken { spoken = here; input.speak(false) }
        let sel = CGMutablePath(), edge = CGMutablePath()
        for r in ranges where r.count == 4 {
            // Whole rows and columns stop at the edge of the scrolling area.
            var box = rect(r[0], r[1], min(r[2], GridLayout.maxCols - 1), min(r[3], GridLayout.maxRows - 1)).intersection(input.bounds.insetBy(dx: 0, dy: 0))
            guard !box.isNull else { continue }
            let g = editor.grid
            if r[0] >= g.frozenCols, box.minX < offset.x + frozen.width { box = box.intersection(CGRect(x: offset.x + frozen.width, y: box.minY, width: 1e8, height: box.height)) }
            if !box.isNull, r[1] >= g.frozenRows, box.minY < offset.y + frozen.height { box = box.intersection(CGRect(x: box.minX, y: offset.y + frozen.height, width: box.width, height: 1e8)) }
            guard !box.isNull else { continue }
            edge.addRect(box)
            if r[0] != r[2] || r[1] != r[3] { sel.addRect(box) }
        }
        // Selected charts, pictures and shapes.
        let out = CGMutablePath(), mm = Self.pixelsPerMM * z
        input.frame(editor.state?.tracks ?? [], out) { _, r, t in
            var m = CGAffineTransform(a: t[0], b: t[1], c: t[2], d: t[3], tx: t[4], ty: t[5]).concatenating(CGAffineTransform(scaleX: mm, y: mm)); return CGPath(rect: r, transform: &m)
        }
        if scaled != mm { scaled = mm; _ = try? editor.host.call("__qoScale", Double(mm)) }
        // While the fill handle is dragged: the range that will be filled.
        if let f = filling { out.addRect(rect(f[0], f[1], f[2], f[3])) }
        input.outline.path = out
        let shape = editor.context.object != nil
        input.selection.path = shape ? nil : sel; let before = border.presentation()?.path ?? border.path; border.path = shape ? nil : edge
        if !shape, !editing, let h = handle { edge.addRect(h.insetBy(dx: 1, dy: 1)); edge.addRect(h.insetBy(dx: 2.5, dy: 2.5)); border.path = edge }
        glide(before)
        if editing { placeField() }
    }
    /// The small square at the corner of the selection. Dragging it continues a series.
    private var handle: CGRect? {
        guard ranges.count == 1, let r = ranges.first, r.count == 4, r[2] < GridLayout.maxCols - 1, r[3] < GridLayout.maxRows - 1 else { return nil }
        let b = rect(r[0], r[1], r[2], r[3]); return CGRect(x: b.maxX - 3.5, y: b.maxY - 3.5, width: 7, height: 7)
    }
    private var filling: [Int]?
    /// The selection stretched to a cell, along whichever direction it is further away.
    private func stretched(to at: (c: Int, r: Int)) -> [Int] {
        guard let r = ranges.first else { return [at.c, at.r, at.c, at.r] }
        let dx = max(at.c - r[2], r[0] - at.c, 0), dy = max(at.r - r[3], r[1] - at.r, 0)
        if dx == 0, dy == 0 { return r }
        return dy >= dx ? [r[0], min(r[1], at.r), r[2], max(r[3], at.r)] : [min(r[0], at.c), r[1], max(r[2], at.c), r[3]]
    }
    override func caretRect() -> NSRect { rect(anchor.c, anchor.r, anchor.c, anchor.r) }

    // MARK: selection
    func select(_ a: (c: Int, r: Int), _ h: (c: Int, r: Int), reveal: Bool = true) {
        editor.send("__qoSelect", min(a.c, h.c), min(a.r, h.r), max(a.c, h.c), max(a.r, h.r), a.c, a.r)
        anchor = a; head = h
        if reveal { self.reveal(h.c, h.r) }
    }
    func reveal(_ c: Int, _ r: Int) {
        let g = editor.grid
        var box = CGRect(x: g.x(c) * z, y: g.y(r) * z, width: (g.x(c + 1) - g.x(c)) * z, height: (g.y(r + 1) - g.y(r)) * z)
        if box.maxX > input.frame.width || box.maxY > input.frame.height {
            input.setFrameSize(NSSize(width: max(input.frame.width, box.maxX + viewSize.width), height: max(input.frame.height, box.maxY + viewSize.height)))
        }
        var o = offset; let v = viewSize, f = frozen
        if c >= g.frozenCols { if box.minX < o.x + f.width { o.x = box.minX - f.width } else if box.maxX > o.x + v.width { o.x = box.maxX - v.width } }
        if r >= g.frozenRows { if box.minY < o.y + f.height { o.y = box.minY - f.height } else if box.maxY > o.y + v.height { o.y = box.maxY - v.height } }
        box.origin = CGPoint(x: max(0, o.x), y: max(0, o.y))
        if box.origin != offset { scroll.contentView.scroll(to: box.origin); scroll.reflectScrolledClipView(scroll.contentView) }
    }

    private var pulling: (from: Int, columns: Bool)?
    /// The page break under the pointer: the first row or column of the next page, unless that is the end of the sheet.
    private func pageBreak(at p: CGPoint) -> (from: Int, columns: Bool)? {
        for r in editor.printed where r.count == 4 {
            let b = rect(r[0], r[1], r[2], r[3])
            if abs(p.x - b.maxX) < 4, p.y > b.minY, p.y < b.maxY, editor.printed.contains(where: { $0[0] == r[2] + 1 }) { return (r[2] + 1, true) }
            if abs(p.y - b.maxY) < 4, p.x > b.minX, p.x < b.maxX, editor.printed.contains(where: { $0[1] == r[3] + 1 }) { return (r[3] + 1, false) }
        }
        return nil
    }
    private var onShape = false
    override func mouse(_ type: Int, _ e: NSEvent) {
        let p = input.convert(e.locationInWindow, from: nil), mm = Self.pixelsPerMM * z
        if type == 0, !editing, editor.context.object == nil, let h = handle, h.insetBy(dx: -3, dy: -3).contains(p), let r = ranges.first {
            if e.clickCount == 2, r[0] > 0 {   // double-click: fill down as far as the column beside it goes
                let end = edge((r[0] - 1, r[3]), 0, 1).r
                if end > r[3], end < GridLayout.maxRows - 1 { editor.command("fillTo", [r[0], r[1], r[2], end]); editor.send("__qoSelect", r[0], r[1], r[2], end, r[0], r[1]) }
            } else { filling = r }
            return
        }
        if type == 0, let b = pageBreak(at: p) { pulling = b; return }
        if let b = pulling {
            let at = cell(at: p), to = b.columns ? at.c : at.r; if type == 1 { (b.columns ? NSCursor.resizeLeftRight : .resizeUpDown).set() }
            if type == 2 { pulling = nil; if to != b.from, to > 0 { editor.command("moveBreak", ["from": b.from, "to": to, "columns": b.columns] as [String: Any]) } }
            return
        }
        if let f = filling {
            if type == 1 { filling = stretched(to: cell(at: p)); overlays() }
            if type == 2 { filling = nil; if f != ranges.first { editor.command("fillTo", f); editor.send("__qoSelect", f[0], f[1], f[2], f[3], anchor.c, anchor.r) } else { overlays() } }
            return
        }
        if type == 0 { if editing, !takesReference { commit() }; onShape = false }
        if type == 0 && !editing || onShape {
            let hit = editor.send("__qoSheetMouse", type, p.x / mm, p.y / mm, max(1, e.clickCount), EngineKey.modifiers(e.modifierFlags))?.value.toBool() ?? false
            if type == 0 { onShape = hit }
            if type != 1 { window?.invalidateCursorRects(for: input) }
            if type == 2 { onShape = false; return }
            if onShape { return }
        }
        let at = cell(at: input.convert(e.locationInWindow, from: nil))
        if editing, type == 0, takesReference { reference = nil; referenceStart = at; insertReference(at); return }
        if editing, type == 1, reference != nil { insertReference(at); return }
        if editing, type == 2, reference != nil { return }
        switch type {
        case 0:
            if editing { commit() }
            if e.clickCount == 2 { beginEdit(nil); return }
            select(e.modifierFlags.contains(.shift) ? anchor : at, at, reveal: false)
        case 1: if at != head { select(anchor, at) }
        case 2: if editor.context.painter == true { editor.send("__qoPaint") }
        default: break
        }
    }

    override func insert(_ text: String) { if editor.context.object == nil { beginEdit(text) } }

    override func key(_ e: NSEvent) -> Bool {
        if editor.context.object != nil {
            if e.keyCode == 53 { select(anchor, head, reveal: false); return true }
            if [51, 117].contains(e.keyCode) { editor.send("__qoSheetKey", 46, 0); return true }
        }
        let f = e.modifierFlags, shift = f.contains(.shift), jump = f.contains(.command) || f.contains(.control)
        var h = shift ? head : anchor
        let page = max(1, Int(viewSize.height / (editor.grid.rowHeight * z)) - 1)
        switch e.keyCode {
        case 123: h.c = jump ? edge(h, -1, 0).c : h.c - 1
        case 124: h.c = jump ? edge(h, 1, 0).c : h.c + 1
        case 126: h.r = jump ? edge(h, 0, -1).r : h.r - 1
        case 125: h.r = jump ? edge(h, 0, 1).r : h.r + 1
        case 116: h.r -= page
        case 121: h.r += page
        case 115: h.c = 0; if jump { h.r = 0 }
        case 119: h = (max(0, editor.grid.cols.count - 2), max(0, editor.grid.rows.count - 2))
        case 36, 76: let d = Prefs.enterStep; h = (anchor.c + (shift ? -d.0 : d.0), anchor.r + (shift ? -d.1 : d.1)); return go(h, extend: false)
        case 48: h = (anchor.c + (shift ? -1 : 1), anchor.r); return go(h, extend: false)
        case 51, 117: editor.command("clear"); return true
        case 120: beginEdit(nil); return true   // F2
        case 53: return true
        default: return false
        }
        return go(h, extend: shift)
    }
    private func go(_ h: (c: Int, r: Int), extend: Bool) -> Bool {
        let t = (c: min(max(h.c, 0), GridLayout.maxCols - 1), r: min(max(h.r, 0), GridLayout.maxRows - 1))
        select(extend ? anchor : t, t); return true
    }
    /// Command-arrow: the end of the current run of filled cells, or the next filled cell.
    private func edge(_ from: (c: Int, r: Int), _ dc: Int, _ dr: Int) -> (c: Int, r: Int) {
        let r = editor.send("__qoEdge", from.c, from.r, dc, dr)?.value.toArray() as? [NSNumber]
        return r.map { ($0[0].intValue, $0[1].intValue) } ?? from
    }

    // MARK: editing in the cell
    private var takesReference: Bool {
        guard let t = field.currentEditor() else { return false }
        let s = t.string as NSString, at = t.selectedRange.location
        guard s.hasPrefix("="), at > 0 else { return false }
        if let r = reference, NSMaxRange(r) == at { return true }
        return "=+-*/(,;:&<>^ ".contains(s.substring(with: NSRange(location: at - 1, length: 1)))
    }
    private func insertReference(_ to: (c: Int, r: Int)) {
        guard let t = field.currentEditor() else { return }
        let a = referenceStart
        var name = columnName(min(a.c, to.c)) + "\(min(a.r, to.r) + 1)"
        if a != to { name += ":" + columnName(max(a.c, to.c)) + "\(max(a.r, to.r) + 1)" }
        let range = reference ?? t.selectedRange
        t.replaceCharacters(in: range, with: name)
        reference = NSRange(location: range.location, length: (name as NSString).length)
        t.selectedRange = NSRange(location: NSMaxRange(reference!), length: 0)
        placeField()
    }

    /// Starts a formula with this function, or adds it to the one being written.
    func insertFunction(_ name: String) {
        if !editing { beginEdit("=" + name + "()") } else if let t = field.currentEditor() { t.replaceCharacters(in: t.selectedRange, with: name + "()") }
        guard let t = field.currentEditor() else { return }
        t.selectedRange = NSRange(location: t.selectedRange.location - 1, length: 0); placeField()
    }
    func beginEdit(_ text: String?) {
        guard !editing else { return }
        editing = true; editor.mode = text == nil ? "Edit" : "Enter"; typedLength = 0; typed = text != nil; reference = nil
        field.stringValue = text ?? editor.cellText
        let f = editor.format
        field.font = NSFont(name: f.font ?? "Arial", size: (f.size ?? 11) * 96 / 72 * z) ?? .systemFont(ofSize: 14 * z)
        placeField(); field.isHidden = false
        window?.makeFirstResponder(field)
        let n = (field.stringValue as NSString).length
        field.currentEditor()?.selectedRange = NSRange(location: n, length: 0)
    }
    private func placeField() {
        let r = rect(anchor.c, anchor.r, anchor.c, anchor.r)
        let text = field.currentEditor()?.string ?? field.stringValue
        let need = (text as NSString).size(withAttributes: [.font: field.font ?? .systemFont(ofSize: 13)]).width + 14
        if editor.draft != text { editor.draft = text }
        field.frame = NSRect(x: r.minX + 1, y: r.minY + 1, width: max(r.width - 2, need), height: max(r.height - 2, 16))
    }
    func controlTextDidChange(_ n: Notification) {
        reference = nil
        // Text is corrected as in documents. Formulas and numbers are left alone.
        if let t = field.currentEditor(), !t.string.hasPrefix("="), t.selectedRange.length == 0, t.string.count > typedLength {
            let end = t.selectedRange.location, before = (t.string as NSString).substring(to: end)
            if let f = Writing.shared.fix(before) { t.replaceCharacters(in: NSRange(location: end - (f.old as NSString).length, length: (f.old as NSString).length), with: f.new) }
        }
        typedLength = field.currentEditor()?.string.count ?? 0
        placeField()
    }
    private var typedLength = 0
    override func pointed(_ e: NSEvent) {
        let at = cell(at: input.convert(e.locationInWindow, from: nil))
        if editor.context.object != nil || ranges.contains(where: { $0.count == 4 && at.c >= $0[0] && at.c <= $0[2] && at.r >= $0[1] && at.r <= $0[3] }) { return }
        select(at, at, reveal: false)
    }

    func commit() {
        guard editing else { return }
        let text = field.currentEditor()?.string ?? field.stringValue
        endEdit()
        if text != editor.cellText { editor.cells("__qoSetCell", anchor.c, anchor.r, text) }
    }
    func cancel() { if editing { endEdit() } }
    private func endEdit() { editing = false; editor.mode = "Ready"; editor.draft = nil; field.isHidden = true; reference = nil; window?.makeFirstResponder(input) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        let step: (Int, Int)
        switch s {
        case #selector(NSResponder.insertNewline(_:)): step = Prefs.enterStep
        case #selector(NSResponder.insertTab(_:)): step = (1, 0)
        case #selector(NSResponder.insertBacktab(_:)): step = (-1, 0)
        case #selector(NSResponder.cancelOperation(_:)): endEdit(); return true
        // After typing straight into a cell, the arrow keys finish the entry and move on.
        case #selector(NSResponder.moveUp(_:)) where typed: step = (0, -1)
        case #selector(NSResponder.moveDown(_:)) where typed: step = (0, 1)
        case #selector(NSResponder.moveLeft(_:)) where typed: step = (-1, 0)
        case #selector(NSResponder.moveRight(_:)) where typed: step = (1, 0)
        default: return false
        }
        commit(); _ = go((anchor.c + step.0, anchor.r + step.1), extend: false); return true
    }
}

/// The in-cell text field. Clicks on the sheet while it is open can add references.
private final class CellField: NSTextField {
    override var isFlipped: Bool { true }
}

/// Column letters or row numbers.
final class HeaderView: NSView {
    weak var grid: GridCanvas?
    private let vertical: Bool
    private var drag: (index: Int, start: CGFloat, size: CGFloat)?, anchor = 0

    init(vertical: Bool) { self.vertical = vertical; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    private func start(_ i: Int) -> CGFloat {
        guard let g = grid else { return 0 }
        let l = g.editor.grid, held = i < (vertical ? l.frozenRows : l.frozenCols)
        return (vertical ? l.y(i) : l.x(i)) * g.z - (held ? 0 : vertical ? g.offset.y : g.offset.x)
    }
    private func index(_ p: CGFloat) -> Int {
        guard let g = grid else { return 0 }
        let l = g.editor.grid, f = vertical ? g.frozen.height : g.frozen.width
        let v = (p < f ? p : p + (vertical ? g.offset.y : g.offset.x)) / g.z
        return vertical ? l.row(at: v) : l.col(at: v)
    }

    override func draw(_ dirty: NSRect) {
        guard let g = grid else { return }
        NSColor.windowBackgroundColor.setFill(); bounds.fill()
        let length = vertical ? bounds.height : bounds.width, l = g.editor.grid
        let accent = Style.selection(.spreadsheet), held = vertical ? l.frozenRows : l.frozenCols, edge = vertical ? g.frozen.height : g.frozen.width
        let style = NSMutableParagraphStyle(); style.alignment = .center
        func one(_ i: Int) {
            let a = start(i), b = a + (vertical ? l.y(i + 1) - l.y(i) : l.x(i + 1) - l.x(i)) * g.z
            guard b > a else { return }
            let r = vertical ? NSRect(x: 0, y: a, width: bounds.width, height: b - a) : NSRect(x: a, y: 0, width: b - a, height: bounds.height)
            let on = g.ranges.contains { $0.count == 4 && i >= $0[vertical ? 1 : 0] && i <= $0[vertical ? 3 : 2] }
            if on { accent.withAlphaComponent(0.18).setFill(); r.fill(using: .sourceOver) }
            NSColor.separatorColor.setFill()
            (vertical ? NSRect(x: 0, y: b - 1, width: bounds.width, height: 1) : NSRect(x: b - 1, y: 0, width: 1, height: bounds.height)).fill(using: .sourceOver)
            guard b - a > 9 else { return }
            let text = vertical ? "\(i + 1)" : columnName(i)
            let at: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: on ? .semibold : .regular),
                                                     .foregroundColor: on ? accent : NSColor.secondaryLabelColor, .paragraphStyle: style]
            (text as NSString).draw(in: NSRect(x: r.minX, y: r.midY - 7, width: r.width, height: 14), withAttributes: at)
        }
        NSGraphicsContext.saveGraphicsState()
        (vertical ? NSRect(x: 0, y: edge, width: bounds.width, height: length) : NSRect(x: edge, y: 0, width: length, height: bounds.height)).clip()
        for i in max(held, index(edge))...max(held, index(length)) { one(i) }
        NSGraphicsContext.restoreGraphicsState()
        for i in 0..<held { one(i) }
        NSColor.separatorColor.setFill()
        (vertical ? NSRect(x: bounds.width - 1, y: 0, width: 1, height: length) : NSRect(x: 0, y: bounds.height - 1, width: length, height: 1)).fill(using: .sourceOver)
    }

    /// The row or column whose far edge is under the pointer.
    private func edge(at p: CGFloat) -> Int? {
        let i = index(p)
        if abs(start(i + 1) - p) < 4 { return i }
        if i > 0, abs(start(i) - p) < 4 { return i - 1 }
        return nil
    }
    private func along(_ e: NSEvent) -> CGFloat { let p = convert(e.locationInWindow, from: nil); return vertical ? p.y : p.x }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with e: NSEvent) { (edge(at: along(e)) == nil ? NSCursor.arrow : vertical ? .resizeUpDown : .resizeLeftRight).set() }
    override func mouseExited(with e: NSEvent) { NSCursor.arrow.set() }

    override func mouseDown(with e: NSEvent) {
        guard let g = grid else { return }
        if g.editing { g.commit() }
        let p = along(e)
        if let i = edge(at: p) {
            if e.clickCount == 2, !vertical { choose(i, i); g.editor.command("autoFit"); return }
            drag = (i, start(i), 0); return
        }
        let i = index(p)
        if !e.modifierFlags.contains(.shift) { anchor = i }
        choose(anchor, i)
    }
    override func mouseDragged(with e: NSEvent) { if drag == nil { choose(anchor, index(along(e))) } }
    override func mouseUp(with e: NSEvent) {
        guard let d = drag, let g = grid else { return }
        drag = nil
        let px = max(0, (along(e) - d.start) / g.z)
        choose(d.index, d.index)
        // Column widths are in characters of the default font (7 px plus 5 px padding); row heights are in points.
        if vertical { g.editor.command("rowHeight", (px * 0.75 * 100).rounded() / 100) } else { g.editor.command("columnWidth", max(0, ((px - 5) / 7 * 100).rounded() / 100)) }
    }
    private func choose(_ a: Int, _ b: Int) {
        guard let g = grid else { return }
        if vertical { g.select((0, a), (GridLayout.maxCols - 1, b), reveal: false) } else { g.select((a, 0), (b, GridLayout.maxRows - 1), reveal: false) }
        window?.makeFirstResponder(g.input)
    }
}
