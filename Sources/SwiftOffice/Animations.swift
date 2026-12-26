import AppKit
import EngineHost
import SwiftUI

/// The effects and the transition of the slide being edited.
struct MotionState: Decodable, Equatable {
    struct Effect: Decodable, Equatable { var cls, preset, variation, start: Int, duration, delay: Double, name, object: String, trigger: String?, selected: Bool }
    var effects: [Effect] = [], transition = SlideTransition()
    var chosen: Effect? { effects.first(where: \.selected) }
}

/// PowerPoint's effects by its own numbers: name, preset, the variation it starts with, symbol.
enum Effects {
    typealias Entry = (name: String, id: Int, variation: Int, symbol: String)
    static let entrance: [Entry] = [("Appear", 1, 0, "star.fill"), ("Fade", 10, 0, "star.leadinghalf.filled"), ("Fly In", 2, 4, "arrow.up.square"), ("Float In", 42, 0, "arrow.up.to.line"), ("Wipe", 22, 4, "rectangle.bottomhalf.inset.filled"), ("Blinds", 3, 10, "line.3.horizontal"), ("Box", 4, 16, "square.inset.filled"), ("Checkerboard", 5, 10, "checkerboard.rectangle"), ("Circle", 6, 16, "circle.inset.filled"), ("Diamond", 8, 16, "diamond.inset.filled"), ("Dissolve In", 9, 0, "circle.dotted"), ("Peek In", 12, 4, "eye"), ("Plus", 13, 16, "plus.square"), ("Random Bars", 14, 10, "barcode"), ("Split", 16, 21, "rectangle.split.2x1"), ("Strips", 18, 12, "stairs"), ("Wedge", 20, 0, "chart.pie"), ("Wheel", 21, 1, "clock"), ("Zoom", 23, 16, "plus.magnifyingglass"), ("Grow & Turn", 31, 0, "arrow.up.left.and.arrow.down.right"), ("Rise Up", 37, 0, "arrow.up"), ("Spiral In", 15, 0, "tornado"), ("Bounce", 26, 0, "basketball"), ("Boomerang", 25, 0, "arrow.uturn.left"), ("Center Revolve", 43, 0, "arrow.triangle.2.circlepath")]
    static let emphasis: [Entry] = [("Pulse", 26, 0, "dot.radiowaves.left.and.right"), ("Grow/Shrink", 6, 0, "arrow.up.left.and.arrow.down.right"), ("Spin", 8, 0, "arrow.clockwise"), ("Teeter", 32, 0, "metronome"), ("Fill Color", 1, 2, "drop.halffull"), ("Font Color", 3, 2, "character"), ("Line Color", 7, 2, "pencil.line"), ("Transparency", 9, 0, "circle.lefthalf.striped.horizontal"), ("Color Pulse", 27, 0, "circle.hexagongrid"), ("Darken", 24, 0, "moon"), ("Lighten", 30, 0, "sun.max"), ("Desaturate", 25, 0, "circle.slash"), ("Complementary Color", 21, 0, "circle.righthalf.filled"), ("Blink", 35, 0, "lightbulb"), ("Wave", 34, 0, "water.waves")]
    static let exit: [Entry] = entrance.map { e in ([1: "Disappear", 2: "Fly Out", 42: "Float Out", 9: "Dissolve Out", 12: "Peek Out", 37: "Sink Down", 31: "Shrink & Turn", 15: "Spiral Out"][e.id] ?? e.name, e.id, e.variation, e.symbol) }
    static let paths: [Entry] = [("Down", 42, 0, "arrow.down"), ("Up", 64, 0, "arrow.up"), ("Left", 35, 0, "arrow.left"), ("Right", 63, 0, "arrow.right"), ("Circle", 1, 0, "circle"), ("Square", 7, 0, "square"), ("Diamond", 3, 0, "diamond"), ("Heart", 9, 0, "heart"), ("5-Point Star", 5, 0, "star"), ("Hexagon", 4, 0, "hexagon")]
    static func list(_ cls: Int) -> [Entry] { cls == 1 ? entrance : cls == 0 ? emphasis : cls == 2 ? exit : paths }
    static func name(_ e: MotionState.Effect) -> String { list(e.cls).first { $0.id == e.preset }?.name ?? "Other Effect" }
    static func color(_ cls: Int) -> Color { cls == 1 ? .green : cls == 0 ? .yellow : cls == 2 ? .red : .blue }

    private static let sides: [(String, Int)] = [("From Bottom", 4), ("From Left", 8), ("From Right", 2), ("From Top", 1)]
    /// What Effect Options offers for an effect.
    static func options(_ e: MotionState.Effect) -> [(String, Int)] {
        guard e.cls == 1 || e.cls == 2 else { return [] }
        let l: [(String, Int)] = switch e.preset {
        case 2: sides + [("From Bottom-Left", 12), ("From Bottom-Right", 6), ("From Top-Left", 9), ("From Top-Right", 3)]
        case 3, 14: [("Horizontal", 10), ("Vertical", 5)]; case 5: [("Across", 10), ("Down", 5)]; case 4, 6, 8, 13, 23: [("In", 16), ("Out", 32)]; case 12, 22: sides
        case 16: [("Horizontal In", 26), ("Horizontal Out", 42), ("Vertical In", 21), ("Vertical Out", 37)]; case 18: [("Left Down", 12), ("Left Up", 9), ("Right Down", 6), ("Right Up", 3)]
        case 21: [("1 Spoke", 1), ("2 Spokes", 2), ("3 Spokes", 3), ("4 Spokes", 4), ("8 Spokes", 8)]; default: [] }
        return e.cls == 2 ? l.map { ($0.0.replacingOccurrences(of: "From ", with: "To "), $0.1) } : l
    }
    static let transitions: [(String, String, Int)] = [("None", "rectangle", 0), ("Morph", "circle.dotted.and.circle", 9), ("Fade", "circle.lefthalf.filled", 1), ("Push", "arrow.up.square", 2), ("Wipe", "rectangle.trailinghalf.inset.filled", 3), ("Split", "rectangle.split.2x1", 4), ("Cut", "scissors", 11), ("Random Bars", "barcode", 19), ("Shape", "circle.inset.filled", 15), ("Uncover", "rectangle.on.rectangle", 5), ("Cover", "rectangle.fill.on.rectangle.fill", 6), ("Clock", "clock", 7), ("Zoom", "plus.magnifyingglass", 8), ("Blinds", "blinds.horizontal.closed", 12), ("Checkerboard", "checkerboard.rectangle", 13), ("Dissolve", "circle.dotted", 17), ("Diamond", "diamond", 16), ("Plus", "plus.square", 18), ("Reveal", "rectangle.lefthalf.inset.filled.arrow.left", 37), ("Flash", "bolt", 35), ("Comb", "line.3.horizontal", 14), ("Fall Over", "rectangle.portrait.and.arrow.forward", 38), ("Drape", "wind", 39), ("Curtains", "curtains.open", 40), ("Wind", "flag", 41), ("Prestige", "sparkles.rectangle.stack", 42), ("Fracture", "burst", 43), ("Crush", "arrow.down.right.and.arrow.up.left", 44), ("Peel Off", "doc.badge.arrow.up", 45), ("Page Curl", "book.pages", 46), ("Airplane", "paperplane", 48), ("Origami", "bird", 49), ("Honeycomb", "hexagon", 25), ("Glitter", "sparkles", 33), ("Vortex", "tornado", 21), ("Shred", "square.split.diagonal.2x2", 36), ("Switch", "rectangle.2.swap", 22), ("Flip", "arrow.left.and.right.righttriangle.left.righttriangle.right", 23), ("Gallery", "photo.on.rectangle", 30), ("Cube", "cube", 26), ("Doors", "door.left.hand.open", 27), ("Window", "window.vertical.open", 28), ("Ripple", "dot.radiowaves.left.and.right", 24), ("Ferris Wheel", "fanblades", 29), ("Conveyor", "arrow.right.square", 31), ("Pan", "arrow.up.and.down.and.arrow.left.and.right", 32), ("Fly Through", "airplane", 34)]
    static func transitionOptions(_ t: Int) -> [(String, Int)] {
        let four = [("From Right", 4), ("From Left", 2), ("From Top", 3), ("From Bottom", 5)], corners = [("From Top-Right", 7), ("From Bottom-Right", 9), ("From Top-Left", 6), ("From Bottom-Left", 8)]
        return switch t { case 9: [("Objects", 20), ("Words", 21), ("Characters", 22)]; case 1: [("Smoothly", 0), ("Through Black", 1)]; case 2: four; case 3, 5, 6: four + corners; case 4: [("Vertical In", 10), ("Vertical Out", 11), ("Horizontal In", 12), ("Horizontal Out", 13)]
        case 7: [("Clockwise", 14), ("Counterclockwise", 15), ("Wedge", 16)]; case 8: [("Zoom In", 17), ("Zoom Out", 18), ("Zoom and Rotate", 19)]; case 12: [("Horizontal", 25), ("Vertical", 26)]; case 13: [("Across", 27), ("Down", 28)]; case 19: [("Horizontal", 35), ("Vertical", 36)]
        case 14: [("Horizontal", 29), ("Vertical", 30)]; case 21: [("From Left", 39), ("From Right", 40), ("From Bottom", 41), ("From Top", 42)]; case 22: [("Left", 43), ("Right", 44)]; case 23: [("Left", 45), ("Right", 46)]; case 24: [("From Center", 51), ("From Top-Left", 47), ("From Top-Right", 48), ("From Bottom-Left", 49), ("From Bottom-Right", 50)]
        case 26: [("Cube, Left", 53), ("Cube, Right", 54), ("Cube, Up", 55), ("Cube, Down", 56), ("Box, Left", 57), ("Box, Right", 58), ("Box, Up", 59), ("Box, Down", 60), ("Rotate, Left", 61), ("Rotate, Right", 62), ("Rotate, Up", 63), ("Rotate, Down", 64), ("Orbit, Left", 65), ("Orbit, Right", 66), ("Orbit, Up", 67), ("Orbit, Down", 68)]
        case 27: [("Vertical", 70), ("Horizontal", 69)]; case 28: [("Vertical", 72), ("Horizontal", 71)]; case 29: [("Left", 73), ("Right", 74)]; case 30: [("Left", 75), ("Right", 76)]; case 31: [("Left", 77), ("Right", 78)]; case 32: [("Left", 79), ("Right", 80), ("Up", 81), ("Down", 82)]
        case 33: [("Diamonds, Left", 83), ("Diamonds, Right", 84), ("Diamonds, Up", 85), ("Diamonds, Down", 86), ("Squares, Left", 87), ("Squares, Right", 88), ("Squares, Up", 89), ("Squares, Down", 90)]; case 34: [("In", 91), ("In with Bounce", 92), ("Out", 93), ("Out with Bounce", 94)]
        case 36: [("Strips In", 96), ("Strips Out", 97), ("Pieces In", 98), ("Pieces Out", 99)]; case 37: [("Smoothly, Left", 100), ("Smoothly, Right", 101), ("Through Black, Left", 102), ("Through Black, Right", 103)]; case 38: [("Left", 104), ("Right", 105)]; case 41: [("Right", 116), ("Left", 117)]; default: [] }
    }
}

/// Start, duration and delay, at the right of the Animations and Transitions tabs.
struct TimingTools: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    let transition: Bool
    var stacked = false
    private func seconds(_ ms: Double, _ set: @escaping (Double) -> Void) -> Number { Number(v: Binding(get: { ms / 1000 }, set: { set(($0 * 1000).rounded()) }), step: 0.25, range: 0...600, width: 48) }
    var body: some View {
        (stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5)) : AnyLayout(HStackLayout(spacing: 14))) {
            if transition {
                let t = editor.motion.transition
                VStack(alignment: .leading, spacing: 6) { HStack { Image(systemName: "clock"); Text("Duration:"); seconds(t.duration) { window.run("transitionTiming", ["duration": $0]) } } }.disabled(t.type == 0)
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("On Mouse Click", isOn: Binding(get: { t.click }, set: { window.run("transitionTiming", ["click": $0]) }))
                    HStack { Toggle("After:", isOn: Binding(get: { t.after != nil }, set: { window.run("transitionTiming", ["after": $0 ? 0 as Any : NSNull()]) })); seconds(t.after ?? 0) { window.run("transitionTiming", ["after": $0]) }.disabled(t.after == nil) }
                }.toggleStyle(.checkbox)
            } else {
                let e = editor.motion.chosen
                VStack(alignment: .leading, spacing: 5) {
                    HStack { Image(systemName: "play").frame(width: 14); Text("Start:").frame(width: 56, alignment: .leading); Picker("Start", selection: Binding(get: { e?.start ?? 2 }, set: { window.run("effect", ["start": $0]) })) { Text("On Click").tag(2); Text("With Previous").tag(7); Text("After Previous").tag(0) }.labelsHidden().frame(width: 128) }
                    HStack { Image(systemName: "clock").frame(width: 14); Text("Duration:").frame(width: 56, alignment: .leading); seconds(e?.duration ?? 0) { window.run("effect", ["duration": $0]) } }
                }.disabled(e == nil)
                if stacked { VStack(alignment: .leading, spacing: 5) {
                    HStack { Image(systemName: "timer").frame(width: 14); Text("Delay:").frame(width: 56, alignment: .leading); seconds(e?.delay ?? 0) { window.run("effect", ["delay": $0]) } }
                }.disabled(e == nil) }
            }
        }.font(.system(size: 12)).controlSize(.small).padding(.horizontal, 8)
    }
}

/// Every effect on the slide in the order it plays.
struct AnimationPane: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    var body: some View {
        let list = editor.motion.effects
        VStack(alignment: .leading, spacing: 10) {
            HStack { Button { window.preview() } label: { HStack(spacing: 4) { Image(systemName: "play.fill"); Text("Play All") } }.disabled(list.isEmpty); Spacer()
                Button("Move Earlier", systemImage: "arrow.up") { window.run("moveEffect", true) }; Button("Move Later", systemImage: "arrow.down") { window.run("moveEffect", false) } }.controlSize(.small).labelStyle(.iconOnly)
            ScrollView { LazyVStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.offset) { i, e in
                    Button { window.run("selectEffect", i) } label: {
                        HStack(spacing: 7) {
                            Group { if e.start == 2 { Text("\(list[...i].filter { $0.start == 2 }.count)").monospacedDigit() } else { Image(systemName: e.start == 0 ? "clock" : "arrow.turn.down.right").font(.system(size: 10)) } }.foregroundStyle(.secondary).frame(width: 18)
                            Image(systemName: "star.fill").foregroundStyle(Effects.color(e.cls)); VStack(alignment: .leading, spacing: 1) { Text(e.name).lineLimit(1); Text(Effects.name(e) + ((e.trigger ?? "").isEmpty ? "" : " · when " + e.trigger! + " is clicked")).lineLimit(1).font(.system(size: 10.5)).foregroundStyle(.secondary) }
                            Spacer(); Text((e.duration / 1000).formatted(.number.precision(.fractionLength(0...2))) + " s").foregroundStyle(.secondary).monospacedDigit()
                        }.padding(.horizontal, 8).frame(height: 38).background(e.selected ? Color.accentColor.opacity(0.28) : .clear).contentShape(Rectangle())
                    }.buttonStyle(.plain).contextMenu {
                        ForEach([("Start On Click", 2), ("Start With Previous", 7), ("Start After Previous", 0)], id: \.1) { t, v in Button(t) { window.run("selectEffect", i); window.run("effect", ["start": v]) } }
                        Divider(); Button("Remove") { window.run("removeEffect", i) }
                    }
                }
            }.animation(Motion.on ? .easeOut(duration: 0.18) : nil, value: list) }.background(Color.primary.opacity(0.04)).border(.secondary.opacity(0.3))
            if list.isEmpty { Text("Select an object on the slide, then choose an effect in the Animations tab.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if list.contains(where: \.selected) { Divider(); TimingTools(editor: editor, window: window, transition: false, stacked: true); SmoothTools(editor: editor, window: window) }
        }.font(.system(size: 12)).padding(.horizontal, 14).padding(.bottom, 14)
    }
}

/// How gently an effect starts and stops.
private struct SmoothTools: View {
    @ObservedObject var editor: Editor
    unowned let window: EditorWindow
    private struct Now: Decodable { var start = 0.0, end = 0.0 }
    var body: some View {
        let now = Dialogs.read(Now.self, editor, "__qoSmooth") ?? Now(), ms = editor.motion.chosen?.duration ?? 0
        VStack(alignment: .leading, spacing: 5) {
            ForEach(["start", "end"], id: \.self) { n in let v = n == "start" ? now.start : now.end, most = 1 - (n == "start" ? now.end : now.start)
                HStack { Text(n == "start" ? "Smooth start:" : "Smooth end:").frame(width: 92, alignment: .leading); Slider(value: Binding(get: { v }, set: { window.editor.command("smooth", [n: ($0 * 20).rounded() / 20]) }), in: 0...max(0.05, most)).frame(width: 90); Text((v * ms / 1000).formatted(.number.precision(.fractionLength(0...2))) + " s").monospacedDigit().foregroundStyle(.secondary) } }
        }.font(.system(size: 12)).controlSize(.small).padding(.horizontal, 8)
    }
}
