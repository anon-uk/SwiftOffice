#if DEBUG
import AppKit
import CoreMedia
import EngineHost
import QuartzCore
import ScreenCaptureKit

/// Optional WindowServer validation. Keep the synthetic test in its own small
/// non-activating window; never take desktop screenshots or ask for permission.
@MainActor
enum StageLiveProfile {
    static func run(_ fixture: URL, capture: Bool) throws -> Bool {
        guard ProcessInfo.processInfo.environment["QO_PROFILE_VISIBLE_WINDOW"] == "1" else {
            print("FAILED live profile: explicitly opt in to the synthetic test window")
            return false
        }
        guard Motion.on else {
            print("FAILED live profile: animation is disabled; use the offscreen profile")
            return false
        }
        if capture, !CGPreflightScreenCaptureAccess() {
            print("FAILED live profile: capture requires existing screen recording permission; no permission requested")
            return false
        }
        let (host, folder) = try OfficeDocument.load(fixture, .presentation)
        defer { try? FileManager.default.removeItem(at: folder) }
        let editor = Editor(host: host, folder: folder)
        guard editor.pageCount >= 2, let screen = NSScreen.main else {
            print("FAILED live profile: two fixture slides and a display are required")
            return false
        }

        let size = NSSize(width: 640, height: 360)
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.title = "SwiftOffice Stage Test · Synthetic Slides"
        window.isReleasedWhenClosed = false
        window.isFloatingPanel = false
        window.hidesOnDeactivate = false
        let stage = Stage(editor: editor, frame: NSRect(origin: .zero, size: size))
        stage.silent = true
        window.contentView = stage
        window.center()
        window.orderFront(nil)
        defer { stage.stop(); window.close() }
        let eye = capture ? WindowSamples() : nil
        if let eye, !start(eye, for: window) { return false }
        defer {
            if let eye { finish(eye) }
        }
        print("live profile: synthetic window \(Int(size.width))×\(Int(size.height)) points; display maximum \(screen.maximumFramesPerSecond) Hz (not the measured frame rate)")
        func runFrames(_ seconds: Double) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }
        func begin() {
            Stage.parts = [:]; Stage.log = []; _ = eye?.take()
        }
        func report(_ label: String, _ setup: StageProfile.Samples) -> Bool {
            let ticks = Stage.log.filter(\.moving)
            var work = StageProfile.Samples(), gaps = StageProfile.Samples()
            work.values = ticks.map { $0.cost * 1000 }
            gaps.values = zip(ticks, ticks.dropFirst()).map { ($1.at - $0.at) * 1000 }
            StageProfile.report(label, setup, work)
            print("live profile:   app moving callback gaps \(gaps.summary)")
            if let eye {
                let samples = eye.take()
                let changed = zip(samples, samples.dropFirst()).filter { $0.fingerprint != $1.fingerprint }.map { $1 }
                var shown = StageProfile.Samples()
                shown.values = zip(changed, changed.dropFirst()).map { ($1.at - $0.at) * 1000 }
                print("live profile:   \(samples.count) complete captured samples, \(changed.count) changed fingerprints; changed-sample gaps \(shown.summary)")
                guard samples.count >= 3, !changed.isEmpty else {
                    print("FAILED live profile: insufficient captured motion for \(label)")
                    return false
                }
            }
            guard ticks.count >= 3 else {
                print("FAILED live profile: no measurable moving window callbacks for \(label)")
                return false
            }
            return true
        }

        var ok = true
        for (name, cls, preset, variation) in StageProfile.animations {
            stage.stop()
            editor.send("__qoGoto", 0); editor.send("__qoPick", 0, 0)
            editor.command("animate", [cls, preset, variation, false] as [Any])
            var setup = StageProfile.Samples()
            begin(); setup.measure { stage.show(0, animated: false) }
            runFrames(0.15)
            Stage.log = []; _ = eye?.take()
            guard stage.next() else { print("FAILED live profile: did not start \(name)"); return false }
            runFrames(1.1)
            ok = report(name, setup) && ok
            stage.stop(); editor.command("undo")
        }
        for (name, id) in StageProfile.transitions {
            editor.send("__qoGoto", 1); editor.command("transition", id)
            stage.show(0, animated: false, finished: true); runFrames(0.15)
            var setup = StageProfile.Samples()
            begin(); setup.measure { stage.show(1, animated: true) }
            guard stage.transition.type == id else { print("FAILED live profile: did not set \(name)"); return false }
            let duration = stage.transition.duration > 0 ? stage.transition.duration / 1000 : 0.7
            runFrames(duration + 0.2)
            ok = report(name, setup) && ok
        }
        return ok
    }

    private static func start(_ eye: WindowSamples, for window: NSWindow) -> Bool {
        var finished = false, ok = false
        let number = CGWindowID(window.windowNumber), pid = ProcessInfo.processInfo.processIdentifier
        let task = Task { @MainActor in
            defer { finished = true }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                guard !Task.isCancelled, let own = content.windows.first(where: { $0.windowID == number && $0.owningApplication?.processID == pid }) else {
                    print("FAILED live profile: synthetic window not available for capture"); return
                }
                let config = SCStreamConfiguration()
                config.width = 384; config.height = 216; config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
                config.showsCursor = false; config.queueDepth = 3; config.pixelFormat = kCVPixelFormatType_32BGRA
                let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: own), configuration: config, delegate: nil)
                try stream.addStreamOutput(eye, type: .screen, sampleHandlerQueue: eye.queue)
                try await stream.startCapture()
                if Task.isCancelled { try? await stream.stopCapture(); return }
                eye.stream = stream
                ok = true
            } catch { print("FAILED live profile: could not start window capture: \(error)") }
        }
        let end = Date().addingTimeInterval(5)
        while !finished && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        if !finished { task.cancel(); print("FAILED live profile: window capture timed out") }
        return ok
    }

    private static func finish(_ eye: WindowSamples) {
        guard let stream = eye.stream else { return }
        var finished = false
        Task { @MainActor in
            try? await stream.stopCapture()
            eye.stream = nil; finished = true
        }
        let end = Date().addingTimeInterval(1)
        while !finished && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
}

private final class WindowSamples: NSObject, SCStreamOutput {
    struct Seen { let at: Double, fingerprint: UInt64 }
    let queue = DispatchQueue(label: "org.swiftoffice.stage-profile.capture")
    var stream: SCStream?  // managed on the main actor
    private let lock = NSLock()
    private var samples: [Seen] = []

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let attributes = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              attributes[.status] as? Int == SCFrameStatus.complete.rawValue, let image = buffer.imageBuffer else { return }
        let at = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
        guard at.isFinite, CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(image) else { return }
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        let width = CVPixelBufferGetWidth(image), height = CVPixelBufferGetHeight(image), row = CVPixelBufferGetBytesPerRow(image)
        // A lightweight color fingerprint; store neither pixels nor screenshots.
        var fingerprint: UInt64 = 14695981039346656037
        for y in stride(from: 1, to: height, by: 8) {
            for x in stride(from: 1, to: width, by: 8) {
                let i = y * row + x * 4
                for j in 0..<3 { fingerprint = (fingerprint ^ UInt64(pixels[i + j])) &* 1099511628211 }
            }
        }
        lock.lock()
        if samples.count < 2000 { samples.append(Seen(at: at, fingerprint: fingerprint)) }
        lock.unlock()
    }

    func take() -> [Seen] {
        lock.lock(); defer { samples = []; lock.unlock() }
        return samples
    }
}
#endif
