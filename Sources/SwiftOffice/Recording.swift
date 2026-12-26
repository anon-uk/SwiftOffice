import AppKit
import AVFoundation
import EngineHost
import Metal
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers

/// Slide sounds, made here by calculation so none has to be licensed.
enum Sounds {
    static let names = ["Applause", "Breeze", "Camera", "Chime", "Click", "Coin", "Drum Roll", "Explosion", "Hammer", "Laser", "Typewriter", "Whoosh"]
    private static let rate = 44100.0
    static func wav(_ name: String) -> Data {
        var seed: UInt64 = 88172645463325252, low = 0.0; func noise() -> Double { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Double(seed % 20001) / 10000 - 1 }
        func soft(_ k: Double) -> Double { low += (noise() - low) * k; return low }; func tone(_ f: Double, _ t: Double) -> Double { sin(2 * .pi * f * t) }
        let length: Double, f: (Double) -> Double
        switch name {
        case "Applause": length = 2.6; f = { t in let c = 0.35 + 0.65 * abs(noise()); return soft(0.5) * c * min(1, t * 5) * min(1, (2.6 - t) * 1.3) * 0.9 }
        case "Breeze": length = 2.2; f = { t in soft(0.02 + 0.05 * sin(.pi * t / 2.2)) * 3 * sin(.pi * t / 2.2) }
        case "Camera": length = 0.32; f = { t in (t < 0.03 ? noise() * (1 - t / 0.03) : 0) + (t > 0.16 && t < 0.21 ? noise() * 0.8 * (1 - (t - 0.16) / 0.05) : 0) }
        case "Chime": length = 1.8; f = { t in (tone(1046.5, t) * exp(-t * 2.6) + tone(1568, t) * exp(-t * 3.4) * 0.6 + tone(2637, t) * exp(-t * 5) * 0.3) * 0.5 }
        case "Click": length = 0.06; f = { t in tone(1800, t) * exp(-t * 130) }
        case "Coin": length = 0.7; f = { t in t < 0.08 ? tone(988, t) * 0.5 : tone(1319, t) * exp(-(t - 0.08) * 6) * 0.5 }
        case "Drum Roll": length = 2.0; f = { t in let p = t.truncatingRemainder(dividingBy: 0.045); return (noise() * 0.5 + tone(190, p)) * exp(-p * 60) * (0.35 + 0.5 * t / 2) }
        case "Explosion": length = 2.0; f = { t in (soft(0.12 * exp(-t * 1.6) + 0.01) * 4 + tone(48, t) * 0.5) * exp(-t * 2.2) }
        case "Hammer": length = 0.35; f = { t in (tone(420, t) * 0.6 + tone(1130, t) * 0.3 + noise() * 0.4 * exp(-t * 90)) * exp(-t * 22) }
        case "Laser": length = 0.4; f = { t in sin(2 * .pi * (1800 * t - 1900 * t * t)) * exp(-t * 6) * 0.6 }
        case "Typewriter": length = 0.9; f = { t in let p = t.truncatingRemainder(dividingBy: 0.15); return noise() * exp(-p * 150) * 0.8 }
        default: length = 0.8; f = { t in soft(0.04 + 0.3 * pow(sin(.pi * t / 0.8), 2)) * 1.8 * sin(.pi * t / 0.8) }
        }
        let n = Int(length * rate); var pcm = Data(capacity: n * 2)
        for i in 0..<n { withUnsafeBytes(of: Int16(max(-1, min(1, f(Double(i) / rate) * 0.8)) * 32000).littleEndian) { pcm.append(contentsOf: $0) } }
        func le(_ v: Int, _ c: Int) -> Data { Data((0..<c).map { UInt8(v >> (8 * $0) & 255) }) }
        var out = Data("RIFF".utf8); out.append(le(36 + pcm.count, 4)); out.append(Data("WAVEfmt ".utf8)); for (v, c) in [(16, 4), (1, 2), (1, 2), (44100, 4), (88200, 4), (2, 2), (16, 2)] { out.append(le(v, c)) }
        out.append(Data("data".utf8)); out.append(le(pcm.count, 4)); out.append(pcm); return out
    }
    static func file(_ name: String, _ e: Editor) -> URL { e.folder.appendingPathComponent("sounds").appendingPathComponent(SlideSounds.clean(name)) }
    private static var playing: NSSound?
    static func play(_ name: String, _ e: Editor) { guard !name.isEmpty, let s = NSSound(contentsOf: file(name, e), byReference: true) else { return }; playing?.stop(); playing = s; s.play() }
    static func stop() { playing?.stop(); playing = nil }
}
extension EditorWindow {
    func sound(_ name: String?, data: Data? = nil, all: Bool = false) {
        if let name {
            let f = Sounds.file(name, editor); try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard (try? (data ?? Sounds.wav(name)).write(to: f)) != nil else { editor.message = "The sound could not be added."; return }
            run("slideSound", ["name": f.lastPathComponent, "all": all] as [String: Any]); Sounds.play(f.lastPathComponent, editor)
        } else { run("slideSound", ["name": NSNull(), "all": all] as [String: Any]); Sounds.stop() }
    }
    func otherSound() {
        guard let window else { return }; let p = NSOpenPanel(); p.allowedContentTypes = [.wav]
        p.beginSheetModal(for: window) { [weak self] r in guard r == .OK, let u = p.url, let d = try? Data(contentsOf: u) else { return }; guard d.count < 50_000_000 else { self?.editor.message = "That sound is too large."; return }; self?.sound(u.lastPathComponent, data: d) }
    }

    // MARK: rehearsing and recording
    /// Plays the show and keeps how long each slide was up, with your voice if you like.
    func record(voice: Bool, here: Bool) {
        let go = { [weak self] in
            guard let self else { return }; let t = Take(self.editor, voice: voice)
            self.present(from: here ? self.editor.pageIndex : 0, take: t) { [weak self] in self?.keep(t) }
        }
        guard voice else { go(); return }
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { if ok { go() } else { self.editor.message = "SwiftOffice may not use the microphone. Allow it in System Settings > Privacy & Security > Microphone." } } }
    }
    private func keep(_ t: Take) {
        t.finish(); guard !t.times.isEmpty, let window else { return }
        let total = Int(t.times.values.reduce(0, +)), a = NSAlert(); a.messageText = "The slide show took \(total / 60):\(String(format: "%02d", total % 60)). Keep the slide timings\(t.voice ? " and narration" : "")?"; a.addButton(withTitle: "Keep"); a.addButton(withTitle: "Discard")
        a.beginSheetModal(for: window) { [weak self] r in
            guard let self, r == .alertFirstButtonReturn else { return }; let undefined = NSNull()
            let old = (try? self.editor.host.call("__qoTimings").toArray()) ?? []; self.run("slideTimings", (0..<self.editor.pageCount).map { i in t.times[i].map { $0 * 1000 as Any } ?? (old.indices.contains(i) ? old[i] : undefined) })
            self.run("narrate", t.files.compactMap { i, u -> [String: Any]? in guard var v = Media.store(u, self.editor) else { return nil }; v["slide"] = i; return v }); t.files.values.forEach { try? FileManager.default.removeItem(at: $0) }
        }
    }
    func clearTimings(narration: Bool) { if narration { run("stopNarration"); run("slideSounds", (0..<editor.pageCount).map { _ in "" }) } else { run("slideTimings", (0..<editor.pageCount).map { _ in NSNull() }) } }
    func exportVideo() {
        guard let window, editor.pageCount > 0 else { return }; let p = NSSavePanel(); p.allowedContentTypes = [.mpeg4Movie]; p.nameFieldStringValue = ((document as? NSDocument)?.displayName.map { ($0 as NSString).deletingPathExtension } ?? "Presentation") + ".mp4"
        p.beginSheetModal(for: window) { [weak self] r in guard r == .OK, let u = p.url, let self else { return }; DispatchQueue.main.async { Dialogs.video(self, to: u) } }
    }
}
/// One run through the slides: seconds and a recording for each.
final class Take {
    let voice: Bool; private let editor: Editor; private(set) var times: [Int: Double] = [:], files: [Int: URL] = [:]
    private var current: (slide: Int, since: Double)?, recorder: AVAudioRecorder?
    init(_ e: Editor, voice v: Bool) { editor = e; voice = v }
    func shows(_ i: Int) {
        guard current?.slide != i else { return }; finish(); current = (i, CACurrentMediaTime()); guard voice else { return }
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("Narration \(i + 1)-\(UUID().uuidString.prefix(4)).m4a")
        recorder = try? AVAudioRecorder(url: f, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96000]); if recorder?.record() == true { files[i] = f }
    }
    func finish() { recorder?.stop(); recorder = nil; if let c = current { times[c.slide, default: 0] += CACurrentMediaTime() - c.since }; current = nil }
}

// MARK: video
extension Dialogs { static func video(_ w: EditorWindow, to u: URL) { show("Export to Video", over: w.window) { VideoDialog(to: u, window: w, done: $0) } } }
private struct VideoDialog: View {
    let to: URL
    @State private var height = 1080
    @State private var seconds = 5.0
    @State private var progress: Double?
    @State private var maker: VideoMaker?
    let window: EditorWindow, done: () -> Void
    private func go() {
        guard maker == nil else { return }
        let m = VideoMaker(window.editor, to: to, height: height, seconds: seconds); maker = m; progress = 0
        m.run { progress = $0 } done: { e in if let e { window.editor.message = e }; done() }
    }
    var body: some View {
        Frame(width: 380, ok: go, cancel: { maker?.cancelled = true; if maker == nil { done() } }) {
            VStack(alignment: .leading, spacing: 12) {
                Line("Quality:", 170) { Picker("", selection: $height) { Text("1080p").tag(1080); Text("720p").tag(720); Text("4K").tag(2160) }.labelsHidden().frame(width: 100) }
                Line("Seconds on each slide:", 170) { Number(v: $seconds, step: 1, range: 1...600, width: 50) }
                Text("Slides with their own timing keep it. Transitions, animations and sounds are included.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let progress { ProgressView(value: progress) }
            }.disabled(maker != nil)
        }
    }
}
/// Plays the show against a clock of its own and films every moment of it.
final class VideoMaker {
    private let editor: Editor, to: URL, size: CGSize, seconds: Double, fps = 30; var cancelled = false
    init(_ e: Editor, to u: URL, height: Int, seconds s: Double) { editor = e; to = u; seconds = s; let p = e.pages.first ?? CGSize(width: 16, height: 9); size = CGSize(width: (Double(height) * p.width / p.height / 2).rounded() * 2, height: Double(height)) }
    func run(_ progress: @escaping (Double) -> Void, done: @escaping (String?) -> Void) {
        let film = FileManager.default.temporaryDirectory.appendingPathComponent("film-\(UUID().uuidString).mp4"); let failed = "The video could not be made."
        guard let writer = try? AVAssetWriter(outputURL: film, fileType: .mp4) else { done(failed); return }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)]), feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferMetalCompatibilityKey as String: true, kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height)])
        input.expectsMediaDataInRealTime = false; writer.add(input); guard writer.startWriting() else { done(failed); return }; writer.startSession(atSourceTime: .zero)
        let stage = Stage(editor: editor, frame: NSRect(origin: .zero, size: size)), sounds = (try? editor.host.call("__qoSounds").toArray() as? [String]) ?? [], slides = (0..<editor.pageCount).filter { (try? editor.host.call("__qoShowHidden", $0).toBool()) != true }
        var frame = 0, clock = 0.0, cues: [Clip.Cue] = [], n = -1, since = 0.0, calm = 0.0; stage.clock = { clock }; stage.silent = true
        func next() -> Bool { n += 1; guard slides.indices.contains(n) else { return false }; since = clock; calm = 0; if sounds.indices.contains(slides[n]), !sounds[slides[n]].isEmpty { if let i = cues.indices.last { cues[i].end = min(cues[i].end ?? clock, clock) }; cues.append(Clip.Cue(url: Sounds.file(sounds[slides[n]], editor), at: clock, end: nil)) }; stage.show(slides[n], animated: n > 0); return true }
        // Core Animation draws into the video's own memory on the graphics chip, with depth and masks as on screen.
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { done(failed); return }; var cache: CVMetalTextureCache?; CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        let stand = CALayer(); stand.frame = CGRect(origin: .zero, size: size); stand.backgroundColor = .black; let over = CALayer(); over.frame = stand.bounds; over.transform = CATransform3DMakeScale(1, -1, 1); stand.addSublayer(over); if let l = stage.layer { over.addSublayer(l) }; var camera: CARenderer?
        func shot() -> CVPixelBuffer? {
            var b: CVPixelBuffer?, t: CVMetalTexture?; guard let pool = feed.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &b) == kCVReturnSuccess, let b, let cache, CVMetalTextureCacheCreateTextureFromImage(nil, cache, b, nil, .bgra8Unorm, Int(size.width), Int(size.height), 0, &t) == kCVReturnSuccess, let t, let into = CVMetalTextureGetTexture(t) else { return nil }
            if camera == nil { camera = CARenderer(mtlTexture: into, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!]); camera?.layer = stand; camera?.bounds = stand.bounds } else { camera?.setDestination(into) }
            CATransaction.flush(); camera?.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil); camera?.addUpdate(stand.bounds); camera?.render(); camera?.endFrame(); if let c = queue.makeCommandBuffer() { c.commit(); c.waitUntilCompleted() }; return b
        }
        func close() {
            stage.stop(); input.markAsFinished()
            writer.finishWriting { DispatchQueue.main.async { [self] in if cancelled || writer.status != .completed { try? FileManager.default.removeItem(at: film); done(cancelled ? nil : failed); return }; mix(film, cues + stage.heard, done) } }
        }
        func work() {
            guard !cancelled, writer.status == .writing else { close(); return }; let until = CACurrentMediaTime() + 0.05
            while CACurrentMediaTime() < until {
                guard input.isReadyForMoreMediaData else { break }; stage.step(); guard let b = shot() else { cancelled = true; break }; feed.append(b, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps))); frame += 1; clock += 1 / Double(fps)
                // Effects that wait for a click follow each other half a second apart.
                if stage.settled { calm += 1 / Double(fps) } else { calm = 0 }
                if calm > 0.5, !stage.finished { _ = stage.next(); calm = 0 } else if stage.finished, calm > 0.1, !stage.busy, clock - since >= (stage.transition.after.map { $0 / 1000 } ?? seconds) { if !next() { close(); return }; progress(Double(n) / Double(slides.count)) }
            }
            DispatchQueue.main.async(execute: work)
        }
        guard next() else { done(failed); return }; work()
    }
    private func mix(_ film: URL, _ cues: [Clip.Cue], _ done: @escaping (String?) -> Void) {
        let finish = { [to] (f: URL) in do { if FileManager.default.fileExists(atPath: to.path) { _ = try FileManager.default.replaceItemAt(to, withItemAt: f) } else { try FileManager.default.moveItem(at: f, to: to) }; done(nil) } catch { done("The video could not be saved.") } }
        guard !cues.isEmpty else { finish(film); return }
        Task { @MainActor in
            let all = AVMutableComposition(), source = AVURLAsset(url: film)
            guard let v = try? await source.loadTracks(withMediaType: .video).first, let length = try? await source.load(.duration), let track = all.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid), (try? track.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: v, at: .zero)) != nil else { finish(film); return }
            // Sounds that overlap go on tracks of their own.
            var tracks: [(track: AVMutableCompositionTrack, free: Double, level: AVMutableAudioMixInputParameters)] = []
            for c in cues.sorted(by: { $0.at < $1.at }) where c.volume > 0 {
                let a = AVURLAsset(url: c.url); guard let t = try? await a.loadTracks(withMediaType: .audio).first, let d = try? await a.load(.duration).seconds, d > c.from else { continue }
                let end = min(c.end ?? length.seconds, length.seconds); var at = c.at
                if !tracks.contains(where: { $0.free <= c.at + 0.001 }) { guard let n = all.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }; tracks.append((n, 0, AVMutableAudioMixInputParameters(track: n))) }
                guard let i = tracks.firstIndex(where: { $0.free <= c.at + 0.001 }) else { continue }; tracks[i].level.setVolume(Float(c.volume), at: CMTime(seconds: at, preferredTimescale: 600))
                repeat { let n = min(d - c.from, end - at); guard n > 0.01 else { break }; try? tracks[i].track.insertTimeRange(CMTimeRange(start: CMTime(seconds: c.from, preferredTimescale: 600), duration: CMTime(seconds: n, preferredTimescale: 600)), of: t, at: CMTime(seconds: at, preferredTimescale: 600)); at += n } while c.loop
                tracks[i].free = at
            }
            for t in tracks where t.track.segments.isEmpty { all.removeTrack(t.track) }; let levels = AVMutableAudioMix(); levels.inputParameters = tracks.map(\.level)
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("mix-\(UUID().uuidString).mp4"); guard let e = AVAssetExportSession(asset: all, presetName: AVAssetExportPresetHighestQuality) else { finish(film); return }; e.outputURL = out; e.outputFileType = .mp4; e.audioMix = levels
            await withCheckedContinuation { k in e.exportAsynchronously { k.resume() } }; try? FileManager.default.removeItem(at: film); if e.status == .completed { finish(out) } else { done("The sounds could not be added to the video.") }
        }
    }
}

// MARK: passwords to open a file
enum Passwords {
    /// The file itself, or a readable copy of one that needs a password, and that password.
    static func open(_ u: URL, given: String? = nil) throws -> (URL, String?) {
        guard OfficeCrypto.isEncrypted(u) else { return (u, nil) }; let d = try Data(contentsOf: u); var wrong = false, given = given
        while true {
            guard let p = try given ?? ask(u.lastPathComponent, wrong) else { throw CocoaError(.userCancelled) }; given = nil
            do { let f = FileManager.default.temporaryDirectory.appendingPathComponent("open-\(UUID().uuidString)").appendingPathExtension(u.pathExtension); try OfficeCrypto.decrypt(d, p).write(to: f, options: [.atomic, .completeFileProtection]); return (f, p) }
            catch OfficeCrypto.Problem.wrongPassword { wrong = true } catch { throw EngineError(description: "This file is protected in a way SwiftOffice cannot open.") }
        }
    }
    private static func ask(_ name: String, _ wrong: Bool) throws -> String? {
        func show() -> String? {
            let a = NSAlert(); a.messageText = wrong ? "That password is not correct." : "“\(name)” is protected."; a.informativeText = "Enter the password to open the file."; a.addButton(withTitle: "Open"); a.addButton(withTitle: "Cancel")
            let f = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 230, height: 24)); f.setAccessibilityLabel("Password"); a.accessoryView = f; a.window.initialFirstResponder = f; NSApp.activate(ignoringOtherApps: true); return a.runModal() == .alertFirstButtonReturn ? f.stringValue : nil
        }
        return Thread.isMainThread ? show() : DispatchQueue.main.sync(execute: show)
    }
}
extension Dialogs { static func encrypt(_ w: EditorWindow) { guard let d = w.document as? OfficeDocument else { return }; show("Encrypt with Password", over: w.window) { EncryptDialog(had: d.password != nil, document: d, done: $0) } } }
private struct EncryptDialog: View {
    let had: Bool, document: OfficeDocument, done: () -> Void
    @State private var password = ""
    @State private var again = ""
    @State private var wrong = ""
    private func ok() { if password != again { wrong = "The two passwords are not the same."; return }; if password.isEmpty, !had { done(); return }; document.password = password.isEmpty ? nil : password; document.updateChangeCount(.changeDone); done() }
    var body: some View {
        Frame(width: 370, ok: ok, cancel: done) { VStack(alignment: .leading, spacing: 10) {
            Line("Password to open:", 130) { SecureField(had ? "Leave empty to remove it" : "", text: $password) }; Line("Verify:", 130) { SecureField("", text: $again) }
            Text(wrong.isEmpty ? "It takes effect when you save. A forgotten password cannot be recovered." : wrong).font(.callout).foregroundStyle(wrong.isEmpty ? Color.secondary : .red).fixedSize(horizontal: false, vertical: true)
        } }
    }
}
