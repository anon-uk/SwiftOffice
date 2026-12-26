#if DEBUG
import AppKit
import EngineHost
import QuartzCore

/// Run the show player on synthetic slides at known sample times, without entering
/// fullscreen, altering preferences, recording the display, or saving a document.
enum StageProfile {
    static let animations: [(name: String, cls: Int, preset: Int, variation: Int)] = [
        ("Fly In", 1, 2, 4), ("Right Path", 4, 63, 0), ("Wipe", 1, 22, 4),
        ("Spin", 0, 8, 0), ("Font Color", 0, 3, 2), ("Dissolve In", 1, 9, 0),
    ]
    static let transitions: [(name: String, id: Int)] = [
        ("Push", 2), ("Dissolve", 17), ("Ripple", 24), ("Cube", 26), ("Morph", 9),
    ]

    struct Samples {
        var values: [Double] = []
        mutating func measure(_ work: () -> Void) {
            let start = CACurrentMediaTime(); work()
            values.append((CACurrentMediaTime() - start) * 1000)
        }
        var summary: String {
            let sorted = values.sorted()
            guard !sorted.isEmpty else { return "no samples" }
            func percentile(_ q: Double) -> Double { sorted[max(0, Int(ceil(Double(sorted.count) * q)) - 1)] }
            return String(format: "n=%d p50=%.2f p95=%.2f max=%.2f ms", sorted.count, percentile(0.5), percentile(0.95), sorted.last!)
        }
    }

    static func report(_ name: String, _ setup: Samples, _ frames: Samples) {
        print("profile: \(name): setup \(setup.summary); Stage work \(frames.summary)")
        if !Stage.parts.isEmpty {
            print("profile:   accumulated instrumented work (ms): " + Stage.parts.sorted { $0.value > $1.value }.map {
                String(format: "%@=%.1f", $0.key, $0.value)
            }.joined(separator: ", "))
        }
    }

    static func run(_ file: URL) throws -> Bool {
        let (host, folder) = try OfficeDocument.load(file, .presentation)
        defer { try? FileManager.default.removeItem(at: folder) }
        let editor = Editor(host: host, folder: folder)
        guard editor.pageCount >= 2 else { print("FAILED profile: two slides are required"); return false }
        let stage = Stage(editor: editor, frame: NSRect(x: 0, y: 0, width: 1280, height: 720))
        var now = 0.0
        stage.clock = { now }; stage.silent = true
        defer { stage.stop() }
        print("profile: offscreen, 1280x720 points, fixed time steps (not observed display FPS)")
        for (name, id) in transitions {
            editor.send("__qoGoto", 1); editor.command("transition", id)
            var setup = Samples(), frames = Samples()
            Stage.parts = [:]
            for _ in 0..<5 {
                now += 2; stage.show(0, animated: false, finished: true)
                now += 2; setup.measure { stage.show(1, animated: true) }
                guard stage.transition.type == id else { print("FAILED profile: did not set \(name)"); return false }
                let period = stage.transition.duration > 0 ? stage.transition.duration / 1000 : 0.7, start = now
                for i in 1...48 { now = start + period * Double(i) / 50; frames.measure { stage.step() } }
                now = start + period + 0.1; stage.step()
            }
            report(name, setup, frames)
        }

        editor.send("__qoGoto", 0)
        guard let objects = try host.call("__qoObjects").toArray(), !objects.isEmpty else {
            print("FAILED profile: the first slide has no objects"); return false
        }
        // Slot zero is sufficient to drive each chosen effect with one click.
        for (name, cls, preset, variation) in animations {
            stage.stop(); editor.send("__qoPick", 0, 0)
            editor.command("animate", [cls, preset, variation, false] as [Any])
            guard editor.motion.effects.contains(where: { $0.cls == cls && $0.preset == preset }) else {
                print("FAILED profile: did not add \(name)"); return false
            }
            Stage.parts = [:]
            var setup = Samples(), frames = Samples()
            for _ in 0..<5 {
                now += 3; setup.measure { stage.show(0, animated: false) }
                guard stage.next() else { print("FAILED profile: did not start \(name)"); return false }
                let start = now
                for i in 1...120 { now = start + Double(i) / 120; frames.measure { stage.step() } }
            }
            report(name, setup, frames)
            stage.stop(); editor.command("undo")
        }

        // A dense animation slide magnifies per-object rendering overhead at
        // slide entry. A slide remains usable regardless of the machine's speed.
        for i in objects.indices {
            editor.send("__qoPick", 0, i); editor.command("animate", [1, 2, 4, false] as [Any])
        }
        guard editor.motion.effects.count == objects.count else {
            print("FAILED profile: did not animate all \(objects.count) objects (\(editor.motion.effects.count) effects)"); return false
        }
        var setup = Samples(), frames = Samples()
        Stage.parts = [:]
        for _ in 0..<15 {
            now += 3; setup.measure { stage.show(0, animated: false) }
            guard stage.next() else { print("FAILED profile: dense slide did not play"); return false }
            let start = now
            for i in 1...60 { now = start + Double(i) / 120; frames.measure { stage.step() } }
        }
        report("Dense slide (\(objects.count) individually animated objects)", setup, frames)
        return true
    }
}
#endif
