import AppKit
import EngineHost

/// Everything the interface offers, described once. The toolbar tabs and the menu bar are both built from it.
struct Item {
    let title: String, symbol: String, run: (EditorWindow) -> Void
    var on: ((Editor) -> Bool)?, enabled: ((Editor) -> Bool)?
}
indirect enum Tool {
    case item(Item)
    case menu(String, String, [Tool])
    case color(String, String, String, Bool)   // title, symbol, command, may be "none"
    case font, size, style, styleGallery, numberFormat, tableSize, gap
    /// A short divider inside a group, a small heading above a column, and an option shown as a checkbox.
    case bar, caption(String), check(Item)
    /// A few choices as pictures with the rest behind an arrow, and the timing fields of a slide's transition (true) or effects.
    case gallery(String, [Tool], Int, Bool), timing(Bool)
    /// A number with a stepper: title, symbol, command, current value, step.
    case measure(String, String, String, (Editor) -> Double?, Double)
    /// A button that acts at once, with a menu of variations beside it.
    case split(Tool, [Tool])
    /// One main action: a large symbol above its name.
    case big(Tool)
    /// Smaller tools stacked in rows.
    case rows([[Tool]])
}
struct Tab {
    let title: String, groups: [String], tools: [Tool]
    /// Groups that become one button when space runs short, with its symbol.
    let folds: [String: String]
    init(title: String, groups: [String] = [], folds: [String: String] = [:], tools: [Tool]) { self.title = title; self.groups = groups; self.folds = folds; self.tools = tools }
}

private func c(_ title: String, _ symbol: String, _ command: String, _ value: Any = NSNull(), on: ((Editor) -> Bool)? = nil, enabled: ((Editor) -> Bool)? = nil) -> Tool {
    .item(Item(title: title, symbol: symbol, run: { $0.run(command, value) }, on: on, enabled: { Usable.command(command, $0) && enabled?($0) ?? true }))
}
private func f(_ title: String, _ symbol: String, on: ((Editor) -> Bool)? = nil, enabled: ((Editor) -> Bool)? = nil, _ run: @escaping (EditorWindow) -> Void) -> Tool {
    .item(Item(title: title, symbol: symbol, run: run, on: on, enabled: enabled))
}
/// Switches a format on and off.
private func t(_ title: String, _ symbol: String, _ command: String, _ on: @escaping (Editor) -> Bool) -> Tool {
    .item(Item(title: title, symbol: symbol, run: { w in w.run(command, !on(w.editor)) }, on: on, enabled: { Usable.command(command, $0) }))
}

enum Tools {
    /// Every fixed tab of a kind of document, for choosing which ones to show.
    static func names(_ k: DocumentKind) -> [String] { (k == .document ? document : k == .spreadsheet ? spreadsheet : presentation).map(\.title) }
    static func tabs(_ e: Editor) -> [Tab] {
        var tabs: [Tab] = switch e.kind { case .document: document; case .spreadsheet: spreadsheet; case .presentation: presentation }
        let hidden = Prefs.hiddenTabs
        if !hidden.isEmpty { tabs = tabs.filter { $0.title == "Home" || !hidden.contains(e.kind.rawValue + "." + $0.title) } }
        if Prefs.store.bool(forKey: "assistant"), let i = tabs.firstIndex(where: { $0.title == "Home" }) {
            let h = tabs[i]; tabs[i] = Tab(title: h.title, groups: h.groups + ["Assistant"], folds: h.folds, tools: h.tools + [.gap, big(f("Assistant", "sparkles", on: { $0.panel == .assistant }) { $0.show(.assistant) })])
        }
        if e.kind != .spreadsheet, e.context.table == true { tabs.append(table(e.kind)) }
        if let o = e.context.object, o != "table" { tabs.append(shape(e.kind, o)) }
        if e.context.master == true { tabs.insert(master, at: 0) }
        if e.layoutMode == "outline" { tabs.insert(outlining, at: 0) }
        if e.context.view == "handoutMaster" { tabs.insert(handouts, at: 0) }; if e.context.view == "notesMaster" { tabs.insert(notes, at: 0) }
        if e.context.media != nil { tabs.append(playback) }
        if e.context.smartArt == true { tabs.append(artTab) }
        if e.context.pivot == true { tabs.append(pivotTab) }
        return tabs
    }

    private static func mediaCheck(_ t: String, _ s: String, _ key: String, _ on: @escaping (Editor) -> Bool) -> Tool { .check(Item(title: t, symbol: s, run: { $0.run("mediaSet", [key: !on($0.editor)]) }, on: on)) }
    private static let playback = Tab(title: "Playback", groups: ["Preview", "Start", "Options", "Volume"], tools: [big(f("Play", "play.fill") { $0.playMedia() }), .gap,
        big(.menu("Start", "cursorarrow.click", [("In Click Sequence", "click"), ("Automatically", "auto"), ("When Clicked On", "object")].map { t, v in .item(Item(title: t, symbol: "play", run: { $0.run("mediaSet", ["start": v]) }, on: { $0.context.mediaStart == v })) })), .gap,
        .rows([[mediaCheck("Loop until Stopped", "repeat", "loop") { $0.context.mediaLoop == true }], [mediaCheck("Hide While Not Playing", "eye.slash", "hide") { $0.context.mediaHide == true }]]), .gap,
        big(.menu("Volume", "speaker.wave.2", [("Low", 0.3), ("Medium", 0.5), ("High", 0.8), ("Full", 1.0)].map { c($0.0, "speaker.wave.2", "mediaSet", ["volume": $0.1, "mute": false] as [String: Any]) } + [.gap, c("Mute", "speaker.slash", "mediaSet", ["mute": true])]))])
    private static let master = Tab(title: "Slide Master", groups: ["Edit Master", "Theme", "Close"], tools: [big(c("Insert Slide Master", "rectangle.stack.badge.plus", "addMaster")), big(c("Insert Layout", "rectangle.badge.plus", "addLayout")), big(c("Delete", "trash", "deleteSlide", enabled: { $0.pageCount > 2 })), .gap,
        big(.menu("Theme Colors", "paintpalette", [])), big(.color("Background", "drop.halffull", "background", true)), .gap, big(textBox), big(shapeMenu), big(picture), .gap, big(f("Close Master", "xmark.circle") { $0.masterView(false) })])
    private static let closeMaster = big(f("Close Master", "xmark.circle") { $0.masterView(false) })
    private static let handouts = Tab(title: "Handout Master", groups: ["Page Setup", "Close"], tools: [big(.menu("Slides Per Page", "square.grid.2x2", [1, 2, 3, 4, 6, 9].map { c("\($0) Slides", "square.grid.2x2", "handoutCount", $0) })), .gap, closeMaster])
    private static let notes = Tab(title: "Notes Master", groups: ["Insert", "Close"], tools: [big(textBox), big(shapeMenu), big(picture), .gap, closeMaster])
    private static func layout(_ t: String, _ s: String, _ m: String) -> Tool { big(.item(Item(title: t, symbol: s, run: { $0.layout(m) }, on: { $0.layoutMode == m }))) }
    private static let picked: (Editor) -> Bool = { $0.outlinePick != nil }
    private static let outlining = Tab(title: "Outlining", groups: ["Outline Level", "Move", "Show", "Close"], tools: [.rows([[f("Promote to Heading 1", "arrow.left.to.line", enabled: picked) { $0.outline("to", 0) }, f("Promote", "arrow.left", enabled: picked) { $0.outline("by", -1) }], [f("Demote", "arrow.right", enabled: picked) { $0.outline("by", 1) }, f("Demote to Body Text", "arrow.right.to.line", enabled: picked) { $0.outline("to", 9) }]]), .gap,
        .rows([[f("Move Up", "arrow.up", enabled: picked) { $0.outline("move", -1) }], [f("Move Down", "arrow.down", enabled: picked) { $0.outline("move", 1) }]]), .gap,
        big(.menu("Show Level", "list.number", (0..<6).map { n in f("Level \(n + 1)", "\(n + 1).circle", on: { $0.outlineDepth == n }) { $0.editor.outlineDepth = n } } + [f("All Levels", "text.alignleft", on: { $0.outlineDepth == 9 }) { $0.editor.outlineDepth = 9 }])), .gap, big(f("Close Outline View", "xmark.circle") { $0.layout("print") })])
    private static let macros: Tool = .split(f("Macros", "curlybraces") { Dialogs.macros($0) }, [f("View Macros…", "curlybraces") { Dialogs.macros($0) }, f("Record Macro…", "record.circle", on: { $0.recording }) { Dialogs.recordMacro($0) }, f("Stop Recording", "stop.circle", enabled: { $0.recording }) { $0.editor.record(nil) }])
    private static let hasList: (Editor) -> Bool = { $0.merge.count > 0 }
    private static let mailings = Tab(title: "Mailings", groups: ["Create", "Start Mail Merge", "Write & Insert Fields", "Preview Results", "Finish"], tools: [big(f("Envelopes", "envelope") { Dialogs.envelope($0) }), big(f("Labels", "tag") { Dialogs.labels($0) }), .gap, big(f("Select Recipients", "person.2") { $0.chooseRecipients() }), .gap,
        big(.item(Item(title: "Highlight Merge Fields", symbol: "highlighter", run: { $0.run("mergeHighlight", !$0.editor.merge.highlight) }, on: { $0.merge.highlight }, enabled: hasList))), big(f("Address Block", "envelope.badge.person.crop", enabled: hasList) { $0.addressBlock() }), big(f("Greeting Line", "hand.wave", enabled: hasList) { $0.greeting() }), big(.menu("Insert Merge Field", "text.badge.plus", [])), .gap,
        big(.item(Item(title: "Preview Results", symbol: "doc.text.magnifyingglass", run: { $0.run("mergePreview", $0.editor.merge.shown < 0 ? 0 : -1) }, on: { $0.merge.shown >= 0 }, enabled: hasList))),
        .rows([[f("First Record", "backward.end", enabled: { $0.merge.shown > 0 }) { $0.mergeStep(.min) }, f("Previous Record", "chevron.left", enabled: { $0.merge.shown > 0 }) { $0.mergeStep(-1) }], [f("Next Record", "chevron.right", enabled: { $0.merge.shown >= 0 && $0.merge.shown < $0.merge.count - 1 }) { $0.mergeStep(1) }, f("Last Record", "forward.end", enabled: { $0.merge.shown >= 0 && $0.merge.shown < $0.merge.count - 1 }) { $0.mergeStep(.max) }]]), .gap,
        big(.menu("Finish & Merge", "checkmark.rectangle.stack", [f("Edit Individual Documents…", "doc.on.doc", enabled: hasList) { Dialogs.finishMerge($0, print: false) }, f("Print Documents…", "printer", enabled: hasList) { Dialogs.finishMerge($0, print: true) }, f("Send Email Messages…", "envelope", enabled: hasList) { Dialogs.mergeMail($0) }]))])
    private static let pivotTab = Tab(title: "PivotTable Analyze", groups: ["Group", "Filter", "Data", "Show"], tools: [.rows([[f("Group Selection", "plus.square") { Dialogs.pivotGroup($0) }], [c("Ungroup", "minus.square", "pivotUngroup")]]), .gap, big(f("Insert Slicer", "line.3.horizontal.decrease.circle") { Dialogs.slicers($0) }), .gap, big(f("Calculated Field", "function") { Dialogs.calculated($0) }), big(c("Refresh", "arrow.clockwise", "refreshPivots")), .gap, big(f("Field List", "list.bullet.rectangle", on: { $0.panel == .pivot }) { $0.show(.pivot) })])
    /// Office's Draw tab: pens, a highlighter and the eraser.
    private static func pen(_ t: String, _ s: String, _ color: [Int], _ width: Double, _ clear: Int = 0) -> Tool { f(t, s, on: { $0.context.ink == "draw" && $0.pen == t }) { $0.editor.pen = t; $0.run("ink", ["color": color, "width": width, "clear": clear] as [String: Any]); $0.crosshair() } }
    private static let draw = Tab(title: "Draw", groups: ["Tools", "Pens"], tools: [big(.item(Item(title: "Select", symbol: "cursorarrow", run: { $0.run("ink") }, on: { ($0.context.ink ?? "").isEmpty }))), big(.item(Item(title: "Eraser", symbol: "eraser", run: { $0.run("ink", "erase") }, on: { $0.context.ink == "erase" }))), .gap,
        big(pen("Black Pen", "pencil.tip#8E8E93", [0, 0, 0], 1)), big(pen("Red Pen", "pencil.tip#D70000", [192, 0, 0], 1)), big(pen("Blue Pen", "pencil.tip#0A84FF", [0, 112, 192], 2)), big(pen("Green Pen", "pencil.tip#28A745", [0, 150, 70], 2)), big(pen("Thick Pen", "paintbrush.pointed#8E8E93", [0, 0, 0], 4)), big(pen("Yellow Highlighter", "highlighter#FFE600", [255, 235, 0], 14, 50)), big(pen("Pink Highlighter", "highlighter#FF5AB4", [255, 90, 180], 14, 50))])
    /// The most used of PowerPoint's SmartArt layouts, in its groups.
    private static let smartArt: Tool = .menu("SmartArt", "point.3.connected.trianglepath.dotted", artGroups.map { g, l in .menu(g, "square.grid.2x2", l.map { k in c(spaced(k), "square.grid.2x2", "smartArt", k) }) })
    private static func spaced(_ k: String) -> String { k.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression) }
    private static let artTab = Tab(title: "SmartArt Design", groups: ["Create Graphic", "Layouts"], tools: [big(f("Text Pane", "list.bullet.rectangle", on: { $0.panel == .smartArt }) { $0.show(.smartArt) }), .gap] + artGroups.map { g, l in big(.menu(g, "square.grid.2x2", l.map { k in f(spaced(k), "square.grid.2x2") { $0.smartArtLayout(k) } })) })
    private static let artGroups: [(String, [String])] = [("List", ["BasicBlockList", "VerticalBulletList", "HorizontalBulletList", "VerticalBlockList"]), ("Process", ["BasicProcess", "AccentProcess", "BasicTimeline", "BasicChevronProcess", "StepDownProcess"]), ("Cycle", ["BasicCycle", "TextCycle", "BlockCycle", "RadialCycle"]), ("Hierarchy", ["OrganizationChart", "Hierarchy", "HorizontalHierarchy"]), ("Relationship", ["BasicVenn", "Balance", "BasicTarget", "Funnel"]), ("Matrix", ["BasicMatrix", "TitledMatrix"]), ("Pyramid", ["BasicPyramid", "InvertedPyramid", "SegmentedPyramid"])]
    // MARK: shared
    private static func big(_ t: Tool) -> Tool { .big(t) }
    private static func bigs(_ t: [Tool]) -> [Tool] { t.map { if case .gap = $0 { return $0 } else { return .big($0) } } }
    private static let paste: Tool = .big(.split(f("Paste", "doc.on.clipboard") { $0.paste(nil) }, [f("Paste", "doc.on.clipboard") { $0.paste(nil) }, f("Paste and Match Formatting", "doc.plaintext") { $0.pasteAsPlainText(nil) }, .gap, f("Paste Special…", "doc.on.clipboard") { Dialogs.pasteSpecial($0) }]))
    private static let painter: Tool = .split(.item(Item(title: "Format", symbol: "paintbrush.pointed", run: { $0.run("painter", $0.editor.context.painter == true ? 0 : 1) }, on: { $0.context.painter == true })),
        [c("Use Once", "1.circle", "painter", 1), c("Use Until Turned Off", "infinity", "painter", 2), c("Turn Off", "xmark", "painter", 0)])
    private static let clipboard: [Tool] = [paste, .rows([[f("Cut", "scissors") { $0.cut(nil) }], [f("Copy", "document.on.document") { $0.copy(nil) }], [painter]]), .gap]

    private static let bold = t("Bold", "bold", "bold") { $0.format.bold == true }
    // One declaration per line: with two on a line the compiler gave both the first one's check, so Italic lit up with Bold.
    private static let italic = t("Italic", "italic", "italic") { $0.format.italic == true }
    private static let under: Tool = t("Underline", "underline", "underline") { $0.format.underline == true }
    private static let strike = t("Strikethrough", "strikethrough", "strike") { $0.format.strike == true }
    private static let sup = t("Superscript", "textformat.superscript", "superscript") { $0.format.superscript == true }
    private static let sub = t("Subscript", "textformat.subscript", "subscript") { $0.format.`subscript` == true }
    private static let highlight: Tool = .color("Text Highlight Color", "highlighter", "highlight", true), ink: Tool = .color("Font Color", "character", "color", false)
    private static let effects: Tool = .menu("Text Effects", "a.square", (0..<8).map { c("WordArt Style \($0 + 1)", "a.square", "wordArt", $0) })
    private static func options(_ title: String, _ symbol: String, _ list: [Tool]) -> Tool { .menu(title, symbol, list) }
    private static let sortText: Tool = .menu("Sort", "arrow.up.arrow.down", [c("Sort Paragraphs A to Z", "arrow.up", "sortParagraphs", true), c("Sort Paragraphs Z to A", "arrow.down", "sortParagraphs", false)])
    private static let textBorders: Tool = .menu("Borders", "square.split.2x2", [("No Border", "square.dashed", "none"), ("Outside Borders", "square", "box"), ("Top Border", "square.tophalf.filled", "top"), ("Bottom Border", "square.bottomhalf.filled", "bottom"), ("Left Border", "square.lefthalf.filled", "left"), ("Right Border", "square.righthalf.filled", "right")].map { c($0.0, $0.1, "textBorders", $0.2) } + [.gap, f("Borders and Shading…", "square.split.2x2") { Dialogs.borders($0) }])
    private static let sizes: [Tool] = [f("Bigger Text", "textformat.size.larger") { $0.biggerText(nil) }, f("Smaller Text", "textformat.size.smaller") { $0.smallerText(nil) }]
    private static let alignment: [Tool] = [c("Align Left", "text.alignleft", "align", 1, on: { $0.format.align == 1 }), c("Center", "text.aligncenter", "align", 2, on: { $0.format.align == 2 }),
                                            c("Align Right", "text.alignright", "align", 0, on: { $0.format.align == 0 })]
    private static let justify = c("Justify", "text.justify", "align", 3, on: { $0.format.align == 3 })
    private static let bullets: Tool = .split(c("Bullets", "list.bullet", "bullets", 1), [("Filled Circle", "circle.fill", 1), ("Hollow Circle", "circle", 2), ("Filled Square", "square.fill", 3), ("Diamonds", "diamond.fill", 4), ("Star Bullet", "sparkle", 5), ("Arrow", "arrowtriangle.right", 6), ("Checkmark", "checkmark", 7), ("Dash", "minus", 8)].map { c($0.0, $0.1, "bullets", $0.2) } + [.gap, c("None", "xmark", "bullets", -1)])
    private static let numbers1: Tool = .split(c("Numbering", "list.number", "numbering", 1), [("1.  2.  3.", 1), ("1)  2)  3)", 2), ("I.  II.  III.", 3), ("A.  B.  C.", 4), ("a)  b)  c)", 5), ("a.  b.  c.", 6), ("i.  ii.  iii.", 7)].map { c($0.0, "list.number", "numbering", $0.1) } + [.gap, c("None", "xmark", "numbering", -1)])
    private static let multilevel: Tool = .menu("Multilevel List", "list.bullet.indent", [("1)  a)  i)", 1), ("1.  1.1.  1.1.1.", 2), ("Bullets", 3), ("Article I.  Section 1.01", 4), ("Chapter 1", 5), ("I.  A.  1.", 6), ("1  1.1  1.1.1", 7)].map { c($0.0, "list.bullet.indent", "multilevel", $0.1) })
    private static let indents: [Tool] = [c("Decrease Indent", "decrease.indent", "outdent"), c("Increase Indent", "increase.indent", "indent")]
    private static let lists: [Tool] = [bullets, numbers1] + indents

    private static let caseMenu = Tool.menu("Change Case", "textformat", [c("Sentence case", "textformat.abc", "textCase", 0), c("lowercase", "textformat.abc", "textCase", 1), c("UPPERCASE", "textformat.abc", "textCase", 2),
                                                                         c("Capitalize Each Word", "textformat.abc", "textCase", 3), c("tOGGLE cASE", "textformat.abc", "textCase", 4)])
    private static let spacing = Tool.menu("Line Spacing", "arrow.up.and.down.text.horizontal",
        [1.0, 1.15, 1.5, 2, 2.5, 3].map { v in c(v.formatted(), "line.3.horizontal", "lineSpacing", v, on: { abs(($0.format.lineSpacing ?? 0) - v) < 0.01 }) }
        + [.gap, c("Add Space Before Paragraph", "arrow.up.to.line", "spaceBefore", 12), c("Remove Space Before", "arrow.up.to.line", "spaceBefore", 0), c("Add Space After Paragraph", "arrow.down.to.line", "spaceAfter", 10), c("Remove Space After", "arrow.down.to.line", "spaceAfter", 0)])
    private static let shapes: [(String, String, String)] = [
        ("Rectangle", "rectangle", "rect"), ("Rounded Rectangle", "app", "roundRect"), ("Oval", "circle", "ellipse"), ("Triangle", "triangle", "triangle"), ("Diamond", "diamond", "diamond"),
        ("Pentagon", "pentagon", "pentagon"), ("Hexagon", "hexagon", "hexagon"), ("Star", "star", "star5"), ("Heart", "heart", "heart"), ("Cloud", "cloud", "cloud"), ("Cylinder", "cylinder", "can"),
        ("Right Arrow", "arrow.right", "rightArrow"), ("Left Arrow", "arrow.left", "leftArrow"), ("Up Arrow", "arrow.up", "upArrow"), ("Down Arrow", "arrow.down", "downArrow"), ("Double Arrow", "arrow.left.and.right", "leftRightArrow"),
        ("Speech Bubble", "bubble.left", "wedgeRoundRectCallout"), ("Line", "line.diagonal", "line"), ("Line with Arrow", "line.diagonal.arrow", "straightConnector1")]
    private static let icons = f("Icons", "star.square.on.square") { Dialogs.icons($0) }
    private static let models = f("3-D Models", "cube") { $0.insertModel() }
    private static let shapeMenu = Tool.menu("Shapes", "square.on.circle", shapes.map { c($0.0, $0.1, "shape", $0.2) })
    private static let textBox = c("Text Box", "character.textbox", "shape", "textRect")
    private static let charts: [(String, String, Int)] = [
        ("Column", "chart.bar", 0), ("Stacked Column", "chart.bar.fill", 1), ("Bar", "chart.bar.xaxis", 16), ("Line", "chart.xyaxis.line", 7), ("Line with Markers", "point.topleft.down.to.point.bottomright.curvepath", 10), ("Area", "chart.line.uptrend.xyaxis", 22),
        ("Pie", "chart.pie", 14), ("Doughnut", "circle.circle", 25), ("Scatter", "chart.dots.scatter", 30), ("Radar", "hexagon", 42), ("Column and Line", "chart.bar.xaxis.ascending", 39)]
    private static let chartMenu = Tool.menu("Chart", "chart.pie", charts.map { c($0.0, $0.1, "chart", $0.2) })
    private static let picture = f("Pictures", "photo") { $0.insertPicture(nil) }
    private static let link = f("Links", "link") { $0.insertLink(nil) }
    private static let comment = f("New Comment", "plus.bubble") { $0.insertComment(nil) }
    private static let symbol = f("Advanced Symbol", "character.magnify") { $0.focus(); NSApp.orderFrontCharacterPalette(nil) }
    private static let wordArt = Tool.menu("WordArt", "a.square", (0..<8).map { c("Style \($0 + 1)", "a.square", "wordArt", $0) })
    private static let equation = c("Equation", "x.squareroot", "equation", 0)
    private static let date = f("Date", "calendar") { $0.editor.send("__qoText", Date().formatted(date: .long, time: .omitted)); $0.focus() }
    private static let comments = f("Show Comments", "text.bubble", on: { $0.panel == .comments }) { $0.show(.comments) }
    private static let clear = c("Clear Formatting", "eraser", "clearFormat")
    private static let spelling = f("Spelling & Grammar", "textformat.abc.dottedunderline", on: { _ in Writing.shared.underlines }) { _ in Writing.shared.underlines.toggle() }
    private static let correcting = f("AutoCorrect", "wand.and.stars", on: { _ in Writing.shared.corrects }) { _ in Writing.shared.corrects.toggle() }

    // MARK: Word documents
    private static let mm = 25.4
    private static let margins: [Tool] = [("Normal", [1.0, 1, 1, 1]), ("Narrow", [0.5, 0.5, 0.5, 0.5]), ("Moderate", [1, 0.75, 1, 0.75]), ("Wide", [1, 2, 1, 2])].map { c($0.0, "rectangle.inset.filled", "margins", $0.1.map { $0 * mm }) }
    private static let papers: [Tool] = [("Letter", 215.9, 279.4), ("Legal", 215.9, 355.6), ("Tabloid", 279.4, 431.8), ("A3", 297, 420), ("A4", 210, 297), ("A5", 148, 210), ("Executive", 184.15, 266.7)].map { c($0.0, "doc", "pageSize", [$0.1, $0.2]) }
    private static let breaks = Tool.menu("Breaks", "arrow.down.to.line.compact", [c("Page Break", "arrow.down.doc", "pageBreak"), c("Column Break", "rectangle.split.2x1", "columnBreak"), c("Blank Page", "doc", "blankPage"), .gap,
        c("Section: Next Page", "doc.on.doc", "sectionBreak", 0), c("Section: Continuous", "doc.plaintext", "sectionBreak", 3), c("Section: Even Page", "doc.on.doc", "sectionBreak", 2), c("Section: Odd Page", "doc.on.doc", "sectionBreak", 1)])
    private static let fontRows: Tool = .rows([[.font, .size] + sizes + [.bar, caseMenu, .bar, clear], [bold, italic, under, strike, sub, sup, .bar, effects, highlight, ink]])
    private static let dictate = f("Dictate", "mic") { $0.focus(); NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil) }
    private static let marks = Tool.item(Item(title: "Formatting Marks", symbol: "paragraphsign", run: { $0.run("marks", $0.editor.context.marks != true) }, on: { $0.context.marks == true }))
    private static let document: [Tab] = [
        Tab(title: "Home", groups: ["Clipboard", "Font", "Paragraph", "Styles", "Voice"], tools: clipboard + [fontRows, .gap, .rows([[bullets, numbers1, multilevel, .bar] + indents + [.bar, sortText, .bar, marks], alignment + [justify, .bar, spacing, .bar, .color("Shading", "drop.halffull", "paragraphFill", true), textBorders]]), .gap, .styleGallery, big(f("Styles Pane", "paintbrush", on: { $0.panel == .styles }) { $0.show(.styles) }), .gap, big(dictate)]),
        Tab(title: "Insert", groups: ["Pages", "Tables", "Illustrations", "Links", "Comments", "Header & Footer", "Text", "Symbols"], tools: [big(.menu("Pages", "doc.badge.plus", [c("Page Break", "arrow.down.doc", "pageBreak"), c("Blank Page", "doc", "blankPage")])), .gap, big(.tableSize), .gap, big(picture), big(shapeMenu), .rows([[icons], [smartArt], [chartMenu]]), .rows([[models]]), .gap, big(link), .gap, big(comment), .gap,
            big(c("Header", "rectangle.topthird.inset.filled", "header")), big(c("Footer", "rectangle.bottomthird.inset.filled", "footer")),
            big(.menu("Page Number", "number", [("Top Left", 0, 1), ("Top Center", 0, 2), ("Top Right", 0, 0), ("Bottom Left", 1, 1), ("Bottom Center", 1, 2), ("Bottom Right", 1, 0)].map { c($0.0, "number", "pageNumber", [$0.1, $0.2]) } + [.gap, c("At Current Position", "text.cursor", "pageNumberHere")])),
            .gap,
            big(textBox), big(wordArt), .rows([[date]]), big(.menu("Drop Cap", "textformat.size", [c("Dropped", "textformat.size", "dropCap", true), c("None", "xmark", "dropCap", false)])), .gap, big(equation), big(symbol)]),
        draw,
        Tab(title: "Design", groups: ["Document Formatting", "Page Background"], tools: [big(.menu("Theme Colors", "paintpalette", [])), big(.menu("Paragraph Spacing", "arrow.up.and.down.text.horizontal", [("No Space", 0.0, 1.0), ("Compact", 4, 1), ("Tight", 6, 1.15), ("Open", 10, 1.15), ("Relaxed", 6, 1.5), ("Double", 8, 2)].map { x in
            f(x.0, "text.alignleft") { $0.run("spaceAfter", x.1); $0.run("lineSpacing", x.2) } })), .gap,
            big(.menu("Watermark", "drop", ["CONFIDENTIAL", "DO NOT COPY", "DRAFT", "SAMPLE", "URGENT"].map { c($0.capitalized, "drop", "watermark", $0) } + [f("Custom…", "pencil") { w in w.ask("Text watermark", "Text", "") { w.run("watermark", $0) } }, .gap, c("Remove Watermark", "xmark", "watermark", "")])),
            big(.color("Page Color", "drop.halffull", "pageColor", true)), big(f("Page Borders", "square.dashed.inset.filled") { Dialogs.borders($0, page: 1) })]),
        Tab(title: "Layout", groups: ["Page Setup", "Paragraph", "Arrange"], tools: bigs([.menu("Margins", "rectangle.inset.filled", margins + [.gap, f("Custom Margins…", "rectangle.inset.filled") { Dialogs.document($0) }]), .menu("Orientation", "rectangle.portrait.rotate", [c("Portrait", "rectangle.portrait", "orientation", true, on: { $0.context.portrait == true }), c("Landscape", "rectangle", "orientation", false, on: { $0.context.portrait == false })]),
            .menu("Size", "doc", papers + [.gap, f("More Paper Sizes…", "doc") { Dialogs.document($0, page: 1) }]), .menu("Columns", "rectangle.split.2x1", [("One", 1), ("Two", 2), ("Three", 3), ("Four", 4)].map { c($0.0, "rectangle.split.\(min(3, max(2, $0.1)))x1", "columns", $0.1) } + [.gap, f("More Columns…", "rectangle.split.3x1") { Dialogs.columns($0) }]), breaks]) + [.rows([[.menu("Line Numbers", "list.number", [c("None", "xmark", "lineNumbers"), c("Continuous", "list.number", "lineNumbers", 0), c("Restart Each Page", "doc", "lineNumbers", 1), c("Restart Each Section", "doc.on.doc", "lineNumbers", 2)])],
                [.menu("Hyphenation", "textformat.abc", [c("None", "xmark", "hyphenation", false, on: { $0.context.hyphens != true }), c("Automatic", "textformat.abc", "hyphenation", true, on: { $0.context.hyphens == true })])]]), .gap,
            .rows([[.caption("Indent")], [.measure("Left", "increase.indent", "indentLeft", { $0.format.left }, 0.1)], [.measure("Right", "decrease.indent", "indentRight", { $0.format.right }, 0.1)]]), .rows([[.caption("Spacing")], [.measure("Before", "arrow.up.to.line", "spaceBefore", { $0.format.before }, 6)], [.measure("After", "arrow.down.to.line", "spaceAfter", { $0.format.after }, 6)]]), .gap] + bigs([
            wrapMenu, c("Bring Forward", "square.2.layers.3d.top.filled", "shapeOrder", 1, enabled: { $0.context.object != nil }), c("Send Backward", "square.2.layers.3d.bottom.filled", "shapeOrder", 3, enabled: { $0.context.object != nil })])),
        Tab(title: "References", groups: ["Table of Contents", "Footnotes", "Captions"], tools: [big(c("Table of Contents", "list.bullet.indent", "contents")), .rows([[c("Update Table", "arrow.clockwise", "updateContents")]]), .gap, big(c("Insert Footnote", "text.append", "footnote")), big(c("Insert Endnote", "text.insert", "endnote")), .gap,
            big(.menu("Insert Caption", "text.below.photo", ["Figure", "Table", "Equation"].map { c($0, "text.below.photo", "caption", $0) })), big(.menu("Insert Table of Figures", "list.bullet.rectangle", ["Figure", "Table", "Equation"].map { c($0, "list.bullet.rectangle", "tableOfFigures", $0) }))]),
        mailings,
        Tab(title: "Review", groups: ["Proofing", "Comments", "Tracking", "Changes"], tools: [big(spelling), .rows([[correcting], [f("Word Count", "textformat.123") { $0.wordCount(nil) }]]), .gap, big(comment), big(comments), .gap,
            big(.item(Item(title: "Track Changes", symbol: "pencil.line", run: { $0.run("track", $0.editor.context.track != true) }, on: { $0.context.track == true }))), .gap,
            big(.menu("Accept", "checkmark.circle", [c("Accept Change", "checkmark", "accept"), c("Accept All Changes", "checkmark.circle", "acceptAll")])), big(.menu("Reject", "xmark.circle", [c("Reject Change", "xmark", "reject"), c("Reject All Changes", "xmark.circle", "rejectAll")])),
            .rows([[c("Previous Change", "chevron.up", "previousChange")], [c("Next Change", "chevron.down", "nextChange")]])]),
        Tab(title: "View", groups: ["Views", "Show", "Zoom", "Panes", "Macros"], tools: [layout("Print Layout", "doc.plaintext", "print"), layout("Web Layout", "globe", "web"), layout("Outline", "list.bullet.indent", "outline"), layout("Draft", "text.alignleft", "draft"), .gap, .rows([[.check(Item(title: "Navigation Pane", symbol: "sidebar.left", run: { $0.toggleSidebar(nil) }, on: { $0.sidebarOpen }))], [.check(Item(title: "Ruler", symbol: "ruler", run: { $0.toggleRuler(nil) }, on: { _ in Prefs.store.bool(forKey: "ruler") }))], [.check(Item(title: "Formatting Marks", symbol: "paragraphsign", run: { $0.run("marks", $0.editor.context.marks != true) }, on: { $0.context.marks == true }))]]), .gap] + view + [.gap, big(macros)])]
    private static let wrapMenu = Tool.menu("Wrap Text", "text.word.spacing", [("In Line with Text", 0), ("Square", 1), ("Tight", 2), ("Through", 3), ("Top and Bottom", 4), ("Behind Text", 5), ("In Front of Text", 6)].map { c($0.0, "text.justify", "wrapText", $0.1, enabled: { $0.context.object != nil }) })
    private static let view: [Tool] = [big(f("Zoom to 100%", "1.magnifyingglass") { $0.actualSize(nil) }), big(f("Page Width", "arrow.left.and.right.square") { $0.zoomToFit(nil) }), .gap,
        big(f("Format Pane", "sidebar.right", on: { $0.panel == .format }) { $0.show(.format) }), big(comments)]

    // MARK: spreadsheets
    private static let valign: [Tool] = [c("Align Top", "align.vertical.top", "valign", 4, on: { $0.format.valign == 4 }), c("Align Middle", "align.vertical.center", "valign", 1, on: { $0.format.valign == 1 }), c("Align Bottom", "align.vertical.bottom", "valign", 0, on: { $0.format.valign == 0 })]
    private static let borders = Tool.menu("Borders", "square.grid.2x2", [("All Borders", "square.grid.2x2", "all"), ("Outside Borders", "square", "outside"), ("Thick Outside Borders", "square.fill", "thick"), ("Inside Borders", "plus", "inside"), ("Top Border", "square.tophalf.filled", "top"),
        ("Bottom Border", "square.bottomhalf.filled", "bottom"), ("Left Border", "square.lefthalf.filled", "left"), ("Right Border", "square.righthalf.filled", "right"), ("No Border", "square.dashed", "none")].map { c($0.0, $0.1, "borders", $0.2) })
    private static let cellStyles = Tool.menu("Cell Styles", "swatchpalette", ["Normal", "Good", "Bad", "Neutral", "Input", "Output", "Calculation", "Note", "Title", "Heading 1", "Heading 2", "Heading 3", "Total"].map { c($0, "swatchpalette", "cellStyle", $0) })
    private static let rules = Tool.menu("Conditional Formatting", "square.stack.3d.up", [("Greater Than…", "greaterthan", "greater"), ("Less Than…", "lessthan", "less"), ("Equal To…", "equal", "equal")].map { r in
        f(r.0, r.1) { w in w.ask("Highlight cells that are \(r.0.dropLast().lowercased())", "Value", "10") { w.run("highlightRule", ["kind": r.2, "value": $0]) } } }
        + [c("Duplicate Values", "doc.on.doc", "highlightRule", ["kind": "duplicate"]), .gap, c("Color Scale", "rainbow", "highlightRule", ["kind": "scale"]), c("Data Bars", "chart.bar.fill", "highlightRule", ["kind": "bar"]), .gap, c("Clear Rules", "eraser", "clearRules")])
    private static let tableStyles = Tool.menu("Format as Table", "tablecells.badge.ellipsis", [("Blue", 2), ("Orange", 3), ("Gray", 4), ("Gold", 5), ("Light Blue", 6), ("Green", 7)].map { c($0.0, "tablecells", "formatTable", "TableStyleMedium\($0.1)") })
    private static let rowsAndColumns = Tool.menu("Cells", "rectangle.split.3x3", [c("Insert Rows", "rectangle.split.1x2", "insertRows"), c("Insert Columns", "rectangle.split.2x1", "insertColumns"), c("Insert Cells, Shift Down", "arrow.down", "insertCells", true), c("Insert Cells, Shift Right", "arrow.right", "insertCells", false), .gap,
        c("Delete Rows", "minus.rectangle", "deleteRows"), c("Delete Columns", "minus.rectangle.portrait", "deleteColumns"), c("Delete Cells, Shift Up", "arrow.up", "deleteCells", true), c("Delete Cells, Shift Left", "arrow.left", "deleteCells", false), .gap,
        c("Hide Rows", "eye.slash", "hideRows"), c("Unhide Rows", "eye", "showRows"), c("Hide Columns", "eye.slash", "hideColumns"), c("Unhide Columns", "eye", "showColumns"), .gap, c("Fit Column Width", "arrow.left.and.right", "autoFit")])
    private static let sums = Tool.menu("AutoSum", "sum", [("Sum", "SUM"), ("Average", "AVERAGE"), ("Count Numbers", "COUNT"), ("Max", "MAX"), ("Min", "MIN")].map { c($0.0, "sum", "sum", $0.1) })
    private static let find = f("Find & Select", "magnifyingglass") { $0.showFind(nil) }
    private static let sort: [Tool] = [c("Sort Ascending", "arrow.up.arrow.down", "sort", true), c("Sort Descending", "arrow.down", "sort", false)]
    private static let filter: [Tool] = [.item(Item(title: "Filter", symbol: "line.3.horizontal.decrease", run: { $0.run("filter") }, on: { $0.context.filter == true })), c("Clear Filter", "xmark.circle", "clearFilter", enabled: { $0.context.filter == true })]
    private static let gridLines = Tool.check(Item(title: "Gridlines", symbol: "grid", run: { $0.run("gridLines", $0.editor.context.gridLines == false) }, on: { $0.context.gridLines != false }))
    private static let headings = Tool.check(Item(title: "Headings", symbol: "tablecells", run: { $0.run("headings", $0.editor.context.headings == false) }, on: { $0.context.headings != false }))
    private static func functions(_ title: String, _ symbol: String) -> Tool { .menu(title, symbol, []) }
    private static let spreadsheet: [Tab] = [
        Tab(title: "Home", groups: ["Clipboard", "Font", "Alignment", "Number", "Styles", "Cells", "Editing"], folds: ["Number": "percent", "Cells": "tablecells", "Editing": "magnifyingglass"], tools: clipboard + [
            .rows([[.font, .size] + sizes, [bold, italic, under, .bar, borders, .bar, .color("Fill Color", "drop.halffull", "fill", true), ink]]), .gap,
            .rows([valign + [.bar, t("Wrap Text", "text.word.spacing", "wrap") { $0.format.wrap == true }], alignment + [.bar, .menu("Merge & Center", "arrow.left.and.right.square", [c("Merge & Center", "arrow.left.and.right.square", "merge"), c("Unmerge Cells", "square.split.2x1", "unmerge")])],
                   [c("Decrease Indent", "decrease.indent", "cellIndent", -1), c("Increase Indent", "increase.indent", "cellIndent", 1), .bar, .menu("Orientation", "angle", [("Horizontal", 0), ("Angle Counterclockwise", 45), ("Angle Clockwise", -45), ("Rotate Text Up", 90), ("Rotate Text Down", -90)].map { c($0.0, "angle", "angle", $0.1) })]]), .gap,
            .rows([[.numberFormat], [c("Currency", "dollarsign", "format", "$#,##0.00"), c("Percent Style", "percent", "format", "0%"), c("Comma Style", "comma", "format", "#,##0.00"), .bar, c("Increase Decimal", "increase.quotelevel", "moreDecimals"), c("Decrease Decimal", "decrease.quotelevel", "fewerDecimals")]]), .gap,
            .rows([[rules], [tableStyles], [cellStyles]]), .gap,
            .rows([[.menu("Insert", "plus.rectangle", [c("Insert Rows", "rectangle.split.1x2", "insertRows"), c("Insert Columns", "rectangle.split.2x1", "insertColumns"), c("Insert Cells, Shift Down", "arrow.down", "insertCells", true), c("Insert Cells, Shift Right", "arrow.right", "insertCells", false)])],
                   [.menu("Delete", "minus.rectangle", [c("Delete Rows", "minus.rectangle", "deleteRows"), c("Delete Columns", "minus.rectangle.portrait", "deleteColumns"), c("Delete Cells, Shift Up", "arrow.up", "deleteCells", true), c("Delete Cells, Shift Left", "arrow.left", "deleteCells", false)])],
                   [.menu("Format", "tablecells", [f("Row Height…", "arrow.up.and.down") { w in w.ask("Row height in points", "Height", "15") { if let n = Double($0) { w.run("rowHeight", n) } } }, f("Column Width…", "arrow.left.and.right") { w in w.ask("Column width in characters", "Width", "10") { if let n = Double($0) { w.run("columnWidth", n) } } }, c("AutoFit Column Width", "arrow.left.and.right.square", "autoFit"), .gap,
                       c("Hide Rows", "eye.slash", "hideRows"), c("Unhide Rows", "eye", "showRows"), c("Hide Columns", "eye.slash", "hideColumns"), c("Unhide Columns", "eye", "showColumns"), .gap, f("Format Cells…", "tablecells") { Dialogs.cells($0) }])]]), .gap,
            .rows([[sums], [.menu("Fill", "arrow.down.square", [c("Fill Down", "arrow.down", "fillDown"), c("Fill Right", "arrow.right", "fillRight")])], [.menu("Clear", "eraser", [c("Clear All", "eraser", "clearAll"), c("Clear Formats", "paintbrush", "clearFormat"), c("Clear Contents", "delete.left", "clear")])]]),
            big(.menu("Sort & Filter", "arrow.up.arrow.down", sort + [f("Custom Sort…", "arrow.up.arrow.down.square") { Dialogs.sort($0) }, .gap] + filter)), big(find)]),
        Tab(title: "Insert", groups: ["Tables", "Illustrations", "Charts", "Filters", "Links", "Comments", "Text", "Symbols"], tools: [big(f("PivotTable", "tablecells.badge.ellipsis") { $0.newPivot() }), big(tableStyles), .gap, big(picture), big(shapeMenu), .rows([[icons], [models], [smartArt]]), .gap, big(chartMenu), big(.menu("Sparklines", "chart.line.uptrend.xyaxis", [f("Line", "chart.line.uptrend.xyaxis") { $0.sparkline(0) }, f("Column", "chart.bar") { $0.sparkline(1) }, f("Win/Loss", "plusminus") { $0.sparkline(2) }])), .rows([[c("Column Chart", "chart.bar", "chart", 0), c("Line Chart", "chart.xyaxis.line", "chart", 7)], [c("Pie Chart", "chart.pie", "chart", 14), c("Scatter Chart", "chart.dots.scatter", "chart", 30)]]), .gap, big(f("Slicer", "line.3.horizontal.decrease.circle") { Dialogs.slicers($0) }), .gap, big(link), .gap, big(comment), .gap, big(textBox), big(wordArt), .gap, big(equation)]),
        draw,
        Tab(title: "Page Layout", groups: ["Themes", "Page Setup", "Sheet Options"], tools: [big(.menu("Theme Colors", "paintpalette", [])), .gap] + bigs([.menu("Margins", "rectangle.inset.filled", margins), .menu("Orientation", "rectangle.portrait.rotate", [c("Portrait", "rectangle.portrait", "orientation", true), c("Landscape", "rectangle", "orientation", false)]), .menu("Size", "doc", papers),
            .menu("Print Area", "printer", [c("Set Print Area", "printer", "printArea", true), c("Clear Print Area", "eraser", "printArea", false)])]) + [big(.menu("Breaks", "arrow.down.to.line.compact", [c("Insert Page Break", "arrow.down.doc", "pageBreak", 1), c("Remove Page Break", "minus", "pageBreak", 0), c("Reset All Page Breaks", "arrow.counterclockwise", "pageBreak", 2)])),
            big(f("Header & Footer", "rectangle.topthird.inset.filled") { Dialogs.headerFooter($0) }), big(.menu("Print Titles", "tablecells", [c("Repeat Selected Rows on Every Page", "tablecells", "printTitles", true), c("Do Not Repeat Rows", "xmark", "printTitles", false)]))] + [.gap, .rows([[.caption("Gridlines")], [.check(Item(title: "View", symbol: "grid", run: { $0.run("gridLines", $0.editor.context.gridLines == false) }, on: { $0.context.gridLines != false }))], [.check(Item(title: "Print", symbol: "printer", run: { $0.run("printGrid", $0.editor.context.printGrid != true) }, on: { $0.context.printGrid == true }))]]),
            .rows([[.caption("Headings")], [.check(Item(title: "View", symbol: "tablecells", run: { $0.run("headings", $0.editor.context.headings == false) }, on: { $0.context.headings != false }))], [.check(Item(title: "Print", symbol: "printer", run: { $0.run("printHeadings", $0.editor.context.printHeadings != true) }, on: { $0.context.printHeadings == true }))]])]),
        Tab(title: "Formulas", groups: ["Function Library", "", "Names & Auditing", "Calculation"], tools: [big(functions("Insert Function", "function")), big(sums), .gap, .rows([[functions("Financial", "dollarsign.circle"), functions("Logical", "questionmark.diamond"), functions("Text", "textformat")], [functions("Date & Time", "calendar"), functions("Lookup & Reference", "magnifyingglass"), functions("Math & Trig", "x.squareroot")]]), .gap, big(f("Define Name", "tag") { Dialogs.names($0) }), big(.item(Item(title: "Show Formulas", symbol: "function", run: { $0.run("showFormulas", $0.editor.context.formulas != true) }, on: { $0.context.formulas == true }))), .gap, big(c("Calculate Now", "equal.circle", "recalculate"))]),
        Tab(title: "Data", groups: ["Sort & Filter", "Data Tools", "Forecast", "Outline"], tools: [.rows([[sort[0]], [sort[1]]]), big(f("Sort", "arrow.up.arrow.down.square") { Dialogs.sort($0) })] + bigs(filter) + [.gap, big(.menu("Text to Columns", "rectangle.split.3x1", [("Comma", ","), ("Tab", "\t"), ("Semicolon", ";"), ("Space", " ")].map { c($0.0, "rectangle.split.3x1", "textToColumns", $0.1) })), big(c("Remove Duplicates", "rectangle.on.rectangle.slash", "removeDuplicates")),
            big(f("Data Validation", "checkmark.rectangle") { Dialogs.validation($0) }), .gap, big(.menu("What-If Analysis", "questionmark.square.dashed", [f("Goal Seek…", "target") { Dialogs.goalSeek($0) }])), .gap, big(.menu("Group", "plus.square", [c("Group Rows", "rectangle.split.1x2", "group", true), c("Group Columns", "rectangle.split.2x1", "group", false)])), big(.menu("Ungroup", "minus.square", [c("Ungroup Rows", "rectangle.split.1x2", "ungroup", true), c("Ungroup Columns", "rectangle.split.2x1", "ungroup", false)]))]),
        Tab(title: "Review", groups: ["Proofing", "Comments", "Protect"], tools: [big(correcting), .gap, big(comment), big(comments), .gap, big(.item(Item(title: "Protect Sheet", symbol: "lock", run: { $0.protectSheet() }, on: { $0.context.locked == true })))]),
        Tab(title: "View", groups: ["Sheet Views", "Zoom", "Panes", "Window", "Show", "Macros"], tools: [big(.item(Item(title: "Normal", symbol: "tablecells", run: { $0.run("sheetView", 0) }, on: { $0.context.breaks != true && $0.context.paged != true }))), big(.item(Item(title: "Page Layout", symbol: "doc.text", run: { $0.run("sheetView", 2) }, on: { $0.context.paged == true }))), big(.item(Item(title: "Page Break Preview", symbol: "rectangle.split.2x2", run: { $0.run("sheetView", 1) }, on: { $0.context.breaks == true }))), .gap] + view + [.gap, big(c("Freeze Panes", "snowflake", "freeze", on: { $0.context.frozen == true })), big(c("Freeze Top Row", "rectangle.topthird.inset.filled", "freezeRow")), big(c("Freeze First Column", "rectangle.leftthird.inset.filled", "freezeColumn")), .gap, .rows([[gridLines], [headings]]), .gap, big(macros)])]

    // MARK: presentations
    private static let newSlide = f("New Slide", "plus.rectangle") { $0.run("addSlide") }
    private static let numbers = Tool.menu("Slide Number", "number", [c("Show Slide Numbers", "number", "slideNumbers", true), c("Hide Slide Numbers", "number", "slideNumbers", false)])
    private static let footer = Tool.menu("Footer", "rectangle.bottomthird.inset.filled", [f("Set Footer…", "rectangle.bottomthird.inset.filled") { w in w.ask("Footer on all slides", "Footer", "") { w.run("slideFooter", $0) } }, c("Remove Footer", "xmark", "slideFooter", "")])
    private static let onShape: (Editor) -> Bool = { $0.context.object != nil }
    private static let presentation: [Tab] = [
        Tab(title: "Home", groups: ["Clipboard", "Slides", "Font", "Paragraph", "Insert", "Drawing"], tools: clipboard + [big(.split(newSlide, [newSlide, c("Duplicate Slide", "plus.square.on.square", "duplicateSlide"), c("Delete Slide", "trash", "deleteSlide", enabled: { $0.pageCount > 1 })])), .rows([[.menu("Layout", "rectangle.3.group", [])], [c("Reset", "arrow.counterclockwise", "resetSlide")], [.menu("Section", "rectangle.stack", [f("Add Section", "plus") { w in w.ask("Section Name", "Name", "Untitled Section") { w.run("addSection", ["at": w.editor.pageIndex, "name": $0] as [String: Any]) } }, c("Remove All Sections", "xmark", "removeSections", enabled: { !$0.sections.isEmpty })])]]), .gap,
            .rows([[.font, .size] + sizes + [.bar, clear], [bold, italic, under, strike, sup, sub, caseMenu, .bar, highlight, ink]]), .gap,
            .rows([[bullets, numbers1, .bar] + indents + [.bar, spacing], alignment + [justify, .bar, .menu("Align Text", "align.vertical.center", [("Top", "align.vertical.top", 4), ("Middle", "align.vertical.center", 1), ("Bottom", "align.vertical.bottom", 0)].map { c($0.0, $0.1, "valign", $0.2) })]]), .gap,
            big(picture), big(shapeMenu), big(textBox), .gap, big(arrange), .rows([[.color("Shape Fill", "drop.halffull", "shapeFill", true)], [.color("Shape Outline", "pencil.line", "shapeLine", true)]])]),
        Tab(title: "Insert", groups: ["Slides", "Tables", "Images", "Illustrations", "Links", "Comments", "Text", "Symbols", "Media"], tools: [big(newSlide), .gap, big(.tableSize), .gap, big(picture), .gap, big(shapeMenu), .rows([[icons], [models], [smartArt]]), big(chartMenu), .gap, big(link), .gap, big(comment), .gap, big(textBox), big(footer), big(wordArt), big(date), big(numbers), .gap, big(equation), big(symbol), .gap, big(f("Video", "film") { $0.insertMedia(video: true) }), big(f("Audio", "speaker.wave.2") { $0.insertMedia(video: false) }), big(f("Screen Recording", "record.circle") { $0.recordScreen() })]),
        draw,
        Tab(title: "Design", groups: ["Themes", "Customize"], tools: [big(.menu("Theme Colors", "paintpalette", [])), .gap, big(.menu("Slide Size", "rectangle", [c("Widescreen (16:9)", "rectangle.ratio.16.to.9", "slideSize", [338.667, 190.5, 16]), c("Standard (4:3)", "rectangle.ratio.4.to.3", "slideSize", [254, 190.5, 15])])), big(.color("Background", "drop.halffull", "background", true)), big(c("Apply to All", "rectangle.stack", "backgroundAll"))]),
        Tab(title: "Transitions", groups: ["Preview", "Transition to This Slide", "Timing"], tools: [big(f("Preview", "play.rectangle", enabled: { $0.motion.transition.type != 0 }) { $0.preview(transition: true) }), .gap,
            .gallery("Transitions", Effects.transitions.map { x in .item(Item(title: x.0, symbol: x.1, run: { w in w.run("transition", x.2); if x.2 != 0 { w.preview(transition: true) } }, on: { $0.motion.transition.type == x.2 })) }, 9, true), big(.menu("Transition Options", "slider.horizontal.3", [])), .gap, big(.menu("Sound", "speaker.wave.2", [])), .timing(true), .gap, big(c("Apply to All", "rectangle.stack", "transitionAll"))]),
        Tab(title: "Animations", groups: ["Preview", "Entrance", "Emphasis", "Exit", "Path", "Advanced Animation", "Timing"], tools: [big(.split(f("Preview", "play.rectangle", enabled: { !$0.motion.effects.isEmpty }) { $0.preview() }, [f("Preview Effects", "play") { $0.preview() }, .item(Item(title: "AutoPreview", symbol: "sparkles", run: { _ in Prefs.store.set(!Prefs.store.bool(forKey: "autoPreview"), forKey: "autoPreview") }, on: { _ in Prefs.store.bool(forKey: "autoPreview") }))])), .gap,
            .gallery("Entrance Effects", effects(1), 4, false), .gap, .gallery("Emphasis Effects", effects(0), 3, false), .gap, big(.menu("Exit Effects", "star.slash", effects(2))), big(.menu("Path Animation", "point.topleft.down.to.point.bottomright.curvepath", effects(4) + [.gap] + [("Draw Lines", 0), ("Draw a Curve", 1), ("Draw Freehand", 2)].map { t, k in f(t, "pencil.and.outline", enabled: { $0.context.object != nil }) { $0.run("drawPath", k); $0.crosshair() } })), .gap,
            big(.menu("Effect Options", "slider.horizontal.3", [])), .rows([[.item(Item(title: "Animation Painter", symbol: "paintbrush", run: { $0.run($0.editor.context.effects == true ? "stopEffects" : "copyEffects") }, on: { $0.context.effects == true }, enabled: { $0.motion.chosen != nil || $0.context.effects == true }))], [.menu("Trigger", "bolt", [])], [c("Remove", "trash", "animate", enabled: { $0.motion.chosen != nil })]]), big(f("Animation Pane", "list.star", on: { $0.panel == .motion }) { $0.show(.motion) }), .gap, .timing(false)]),
        Tab(title: "Slide Show", groups: ["Start Slide Show", "Set Up"], tools: [big(f("Play from Start", "play.rectangle") { $0.startShow(nil) }), big(f("Play from Current Slide", "play") { $0.startShowHere(nil) }), big(f("Presenter View", "person.wave.2") { $0.presenterView(nil) }), .gap, big(.item(Item(title: "Hide Slide", symbol: "eye.slash", run: { $0.run("hideSlide", $0.editor.context.hidden != true) }, on: { $0.context.hidden == true })))]),
        Tab(title: "Record", groups: ["Record", "Clear", "Export"], tools: [big(f("Record from Beginning", "record.circle#D70000") { $0.record(voice: true, here: false) }), big(f("Record from Current Slide", "record.circle") { $0.record(voice: true, here: true) }), big(f("Rehearse Timings", "stopwatch") { $0.record(voice: false, here: false) }), .gap,
            .rows([[f("Clear Timings", "stopwatch") { $0.clearTimings(narration: false) }], [f("Clear Sounds and Narration", "speaker.slash") { $0.clearTimings(narration: true) }]]), .gap, big(f("Export to Video", "film") { $0.exportVideo() })]),
        Tab(title: "Review", groups: ["Proofing", "Comments"], tools: [big(spelling), .rows([[correcting]]), .gap, big(comment), big(comments)]),
        Tab(title: "View", groups: ["Master Views", "Show", "Zoom", "Panes", "Macros"], tools: [.rows([[f("Handout Master", "square.grid.2x2") { $0.master("handoutMaster") }], [f("Notes Master", "note.text") { $0.master("notesMaster") }]]), .gap, .rows([[.check(Item(title: "Slide Master", symbol: "rectangle.stack", run: { $0.masterView($0.editor.context.master != true) }, on: { $0.context.master == true }))], [.check(Item(title: "Slides Pane", symbol: "sidebar.left", run: { $0.toggleSidebar(nil) }, on: { $0.sidebarOpen }))], [.check(Item(title: "Outline View", symbol: "list.bullet.indent", run: { $0.editor.outlining.toggle(); $0.editor.sidebarOpen = true }, on: { $0.outlining }))]]), big(.item(Item(title: "Notes", symbol: "note.text", run: { $0.editor.notesOpen.toggle() }, on: { $0.notesOpen }))), .gap] + view + [.gap, big(macros)])]
    private static let arrange = Tool.menu("Arrange", "square.3.layers.3d", [c("Bring to Front", "square.3.layers.3d.top.filled", "shapeOrder", 0, enabled: onShape), c("Bring Forward", "arrow.up", "shapeOrder", 1, enabled: onShape), c("Send to Back", "square.3.layers.3d.bottom.filled", "shapeOrder", 2, enabled: onShape), c("Send Backward", "arrow.down", "shapeOrder", 3, enabled: onShape)])

    // MARK: tabs that appear with the selection
    private static func table(_ k: DocumentKind) -> Tab {
        Tab(title: "Table", tools: bigs([.menu("Insert", "plus.rectangle", [c("Row Above", "arrow.up", "rowAbove"), c("Row Below", "arrow.down", "rowBelow"), c("Column Left", "arrow.left", "columnLeft"), c("Column Right", "arrow.right", "columnRight")]),
            .menu("Delete", "trash", [c("Delete Row", "minus.rectangle", "removeRow"), c("Delete Column", "minus.rectangle.portrait", "removeColumn"), c("Delete Table", "trash", "removeTable")]), .gap,
            c("Merge Cells", "arrow.left.and.right.square", "mergeCells"), .menu("Split Cell", "square.split.2x1", [c("Into 2 Columns", "square.split.2x1", "splitCell", [2, 1]), c("Into 2 Rows", "square.split.1x2", "splitCell", [1, 2]), c("Into 2 by 2", "square.split.2x2", "splitCell", [2, 2])]), .gap,
            .color("Shading", "drop.halffull", "tableFill", true), .menu("Table Style", "swatchpalette", []), .menu("Align Text", "align.vertical.center", [c("Top", "align.vertical.top", "cellAlign", 0), c("Middle", "align.vertical.center", "cellAlign", 1), c("Bottom", "align.vertical.bottom", "cellAlign", 2)])]
            + (k == .document ? [.gap, c("Distribute Rows", "distribute.vertical", "distributeRows"), c("Distribute Columns", "distribute.horizontal", "distributeColumns")] : [])))
    }
    private static func shape(_ k: DocumentKind, _ kind: String) -> Tab {
        var tools: [Tool] = [.color("Fill", "drop.halffull", "shapeFill", true), .color("Border", "pencil.line", "shapeLine", true), .menu("Border Width", "lineweight", [0.5, 1, 1.5, 2.25, 3, 4.5, 6].map { c($0.formatted() + " pt", "lineweight", "shapeLineWidth", $0) }), .gap,
            arrange]
        if k == .document { tools.append(wrapMenu) }
        if k == .presentation {
            tools.append(.menu("Align", "align.horizontal.center", [("Left", "align.horizontal.left", 0), ("Center", "align.horizontal.center", 4), ("Right", "align.horizontal.right", 1), ("Top", "align.vertical.top", 2), ("Middle", "align.vertical.center", 5), ("Bottom", "align.vertical.bottom", 3)].map { c($0.0, $0.1, "alignShapes", $0.2) }
                + [.gap, c("Distribute Horizontally", "distribute.horizontal", "distributeShapes", true), c("Distribute Vertically", "distribute.vertical", "distributeShapes", false)]))
        }
        if k != .spreadsheet { tools += [c("Group", "square.on.square.squareshape.controlhandles", "group", enabled: { ($0.context.objects ?? 0) > 1 }), c("Ungroup", "square.on.square.dashed", "ungroup")] }
        return Tab(title: kind == "picture" ? "Picture" : kind == "chart" ? "Chart" : "Shape", tools: bigs(tools))
    }

    private static func title(_ t: Tool) -> String { if case .item(let i) = t { i.title } else { "" } }
    /// The same tools without their arrangement, for menus.
    static func flat(_ t: [Tool]) -> [Tool] { t.flatMap { x -> [Tool] in switch x { case .big(let i): flat([i]); case .split(let a, let l): flat([a]) + (l.count > 3 ? [.menu(title(a) + " Style", "ellipsis", l)] : []); case .rows(let r): r.flatMap(flat); case .bar, .caption, .timing: []; case .gallery(let n, let l, _, _): [.menu(n, "star", l)]; case .check(let i): [.item(i)]; default: [x] } } }

    /// Menus whose contents come from the document.
    private static func effects(_ cls: Int) -> [Tool] {
        Effects.list(cls).map { e in .item(Item(title: e.name, symbol: e.symbol, run: { w in w.run("animate", [cls, e.id, e.variation, NSEvent.modifierFlags.contains(.option)] as [Any]); if Prefs.store.bool(forKey: "autoPreview") { w.preview() } },
            on: { ed in ed.motion.chosen.map { $0.cls == cls && $0.preset == e.id } ?? false }, enabled: { $0.context.object != nil })) }
    }
    /// Submenus of the menu bar that hold tools the ribbon also has, by name.
    static func submenu(_ title: String, _ e: Editor) -> [Tool] {
        func pick(_ tab: String, _ name: String) -> [Tool] { for t in tabs(e).first(where: { $0.title == tab }).map({ flat($0.tools) }) ?? [] { if case .menu(let n, _, let l) = t, n == name { return l } }; return [] }
        switch title {
        case "Borders": return pick("Home", "Borders")
        case "Columns": return pick("Layout", "Columns")
        case "Drop Cap": return pick("Insert", "Drop Cap")
        case "Change Case": if case .menu(_, _, let l) = caseMenu { return l }; return []
        case "Alignment": return alignment + [justify]
        case "Conditional Formatting": if case .menu(_, _, let l) = rules { return l }; return []
        case "Cell Style": if case .menu(_, _, let l) = cellStyles { return l }; return []
        case "Row": return [f("Height…", "arrow.up.and.down") { w in w.ask("Row height in points", "Height", "15") { if let n = Double($0) { w.run("rowHeight", n) } } }, c("AutoFit", "arrow.up.and.down.square", "autoFitRows"), c("Hide", "eye.slash", "hideRows"), c("Unhide", "eye", "showRows")]
        case "Column": return [f("Width…", "arrow.left.and.right") { w in w.ask("Column width in characters", "Width", "10") { if let n = Double($0) { w.run("columnWidth", n) } } }, c("AutoFit Selection", "arrow.left.and.right.square", "autoFit"), c("Hide", "eye.slash", "hideColumns"), c("Unhide", "eye", "showColumns")]
        case "Sheet": return [f("Rename…", "pencil") { w in w.ask("Rename Sheet", "Name", w.editor.sheets[w.editor.sheet].name) { w.run("renameSheet", $0) } }, c("Hide", "eye.slash", "hideSheet", enabled: { $0.sheets.filter { !$0.hidden }.count > 1 }),
            .menu("Unhide", "eye", e.sheets.enumerated().filter { $0.element.hidden }.map { c($0.element.name, "eye", "showSheet", $0.offset) })]
        case "Clear": return e.kind == .spreadsheet ? [c("All", "eraser", "clearAll"), c("Formats", "paintbrush", "clearFormat"), f("Contents", "delete.left") { $0.delete(nil) }, c("Comments and Notes", "text.bubble", "clearComments"), c("Hyperlinks", "link", "clearLinks")] : [c("Clear Formatting", "eraser", "clearFormat"), f("Contents", "delete.left") { $0.delete(nil) }]
        case "Fill": return [c("Down", "arrow.down", "fillDown"), c("Right", "arrow.right", "fillRight"), c("Up", "arrow.up", "fillUp"), c("Left", "arrow.left", "fillLeft")]
        default: return []
        }
    }
    static func fill(_ title: String, _ list: [Tool], _ e: Editor) -> [Tool] {
        if title == "Effect Options" {
            guard let x = e.motion.chosen else { return [f("Select an effect first", "star", enabled: { _ in false }) { _ in }] }; let l = Effects.options(x)
            return l.isEmpty ? [f("No options for this effect", "star", enabled: { _ in false }) { _ in }] : l.map { n, v in .item(Item(title: n, symbol: "star", run: { w in w.run("effect", ["variation": v]); if Prefs.store.bool(forKey: "autoPreview") { w.preview() } }, on: { $0.motion.chosen?.variation == v })) }
        }
        if title == "Transition Options" {
            let l = Effects.transitionOptions(e.motion.transition.type)
            return l.isEmpty ? [f("No options for this transition", "rectangle", enabled: { _ in false }) { _ in }] : l.map { n, v in .item(Item(title: n, symbol: "rectangle", run: { w in w.run("transitionTiming", ["option": v]); w.preview(transition: true) }, on: { $0.motion.transition.option == v })) }
        }
        guard list.isEmpty else { return list }
        switch title {
        case "Insert Merge Field": return e.merge.fields.isEmpty ? [f("Select recipients first", "person.2") { $0.chooseRecipients() }] : e.merge.fields.map { c($0, "text.badge.plus", "mergeField", $0) }
        case "Sound":
            let now = (try? e.host.call("__qoSound").toString()) ?? ""
            return [f("No Sound", "speaker.slash", on: { _ in now.isEmpty }) { $0.sound(nil) }, .gap] + Sounds.names.map { n in f(n, "speaker.wave.2", on: { _ in now == n + ".wav" }) { $0.sound(n) } } + [.gap, f("Other Sound…", "folder") { $0.otherSound() }] + (now.isEmpty ? [] : [f("Use on All Slides", "rectangle.stack") { w in if let d = try? Data(contentsOf: Sounds.file(now, w.editor)) { w.sound(now, data: d, all: true) } }])
        case "Trigger":
            guard let x = e.motion.chosen else { return [f("Select an effect first", "star", enabled: { _ in false }) { _ in }] }
            return [c("On Click Sequence", "cursorarrow.click", "effect", ["trigger": ""], on: { ($0.motion.chosen?.trigger ?? "").isEmpty }), .gap] + e.lists("__qoObjects").compactMap { $0 as? String }.map { n in c("On Click of " + n, "bolt", "effect", ["trigger": n], on: { _ in x.trigger == n }) }
        case "Theme Colors": return e.lists("__qoColorSchemes").enumerated().compactMap { i, v in ((v as? [Any])?.first as? String).map { c($0, "paintpalette", "colorScheme", i) } }
        case "Layout": return e.lists("__qoLayouts").enumerated().compactMap { i, v in (v as? String).map { c($0, "rectangle.3.group", "layout", i) } }
        case "Table Style": return e.lists("__qoTableStyles").compactMap { v in (v as? [Any]).flatMap { a in (a.last as? String).map { c($0, "tablecells", "tableStyle", a[0]) } } }
        case "Financial", "Logical", "Text", "Date & Time", "Lookup & Reference", "Math & Trig":
            let group = ["Financial": "Financial", "Logical": "Logical", "Text": "TextAndData", "Date & Time": "DateAndTime", "Lookup & Reference": "LookupAndReference", "Math & Trig": "Mathematic"][title]
            return e.lists("__qoFunctions").compactMap { $0 as? [Any] }.first { $0.first as? String == group }.flatMap { $0.last as? [String] }?.sorted().map { x in f(x, "function") { $0.insertFunction(x) } } ?? []
        case "Insert Function": return e.lists("__qoFunctions").compactMap { v in
            guard let a = v as? [Any], let n = a.first as? String, let names = a.last as? [String], !names.isEmpty else { return nil }
            let title = n.reduce(into: "") { s, ch in if ch.isUppercase, !s.isEmpty { s += " " }; s.append(ch) }.replacingOccurrences(of: " And ", with: " and ")
            return .menu(title, "function", names.sorted().map { x in f(x, "function") { $0.insertFunction(x) } })
        }
        default: return list
        }
    }
}
