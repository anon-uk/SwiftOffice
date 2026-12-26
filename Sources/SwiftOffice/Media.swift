import AppKit
import AVFoundation
import AVKit
import EngineHost
import QuartzCore
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

/// Video or sound on a slide, as the engine describes it. Sizes are in slide millimetres.
struct Media: Decodable, Equatable {
    var id, name, file, start: String, video, loop, hide, mute, narration: Bool, x, y, w, h, rot, volume, from, trim: Double
    static func of(_ e: Editor, _ slide: Int) -> [Media] { guard let j = try? e.host.call("__qoMedia", slide).toString() else { return [] }; return (try? JSONDecoder().decode([Media].self, from: Data(j.utf8))) ?? [] }
    static func chosen(_ e: Editor) -> Media? { guard e.kind == .presentation, let j = try? e.host.call("__qoMediaChosen").toString(), !j.isEmpty else { return nil }; return try? JSONDecoder().decode(Media.self, from: Data(j.utf8)) }
    func url(_ e: Editor) -> URL { e.folder.appendingPathComponent("media").appendingPathComponent((file as NSString).lastPathComponent) }

    static let videos = ["mp4", "m4v", "mov"], sounds = ["m4a", "mp3", "wav", "aif", "aiff"]
    /// A loudspeaker, drawn here, that stands for a sound on the slide.
    static let speaker: Data = {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 192, pixelsHigh: 192, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSColor(white: 0.35, alpha: 1).set()
        let p = NSBezierPath(); for (i, q) in [(28, 72), (62, 72), (104, 34), (104, 158), (62, 120), (28, 120)].enumerated() { let c = NSPoint(x: q.0, y: q.1); if i == 0 { p.move(to: c) } else { p.line(to: c) } }; p.close(); p.lineJoinStyle = .round; p.lineWidth = 8; p.fill(); p.stroke()
        for (i, d) in [26.0, 48.0].enumerated() { let a = NSBezierPath(); a.appendArc(withCenter: NSPoint(x: 112, y: 96), radius: d, startAngle: -45, endAngle: 45); a.lineWidth = i == 0 ? 10 : 10; a.lineCapStyle = .round; a.stroke() }
        NSGraphicsContext.restoreGraphicsState(); return r.representation(using: .png, properties: [:])!
    }()
    /// Puts a file and the picture shown for it into the document's folder, under one name. The converter looks for a clip beside pictures called display8image.
    static func store(_ u: URL, _ e: Editor) -> [String: Any]? {
        let ext = u.pathExtension.lowercased(), video = videos.contains(ext); guard video || sounds.contains(ext) else { return nil }
        let a = AVURLAsset(url: u), d = a.duration.seconds; guard d.isFinite, d > 0, !a.tracks(withMediaType: video ? .video : .audio).isEmpty else { return nil }
        var poster = speaker, w = 192, h = 192
        if video { let g = AVAssetImageGenerator(asset: a); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 1920, height: 1920); guard let i = (try? g.copyCGImage(at: CMTime(seconds: min(0.1, d / 2), preferredTimescale: 600), actualTime: nil)) ?? (try? g.copyCGImage(at: .zero, actualTime: nil)), let p = NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) else { return nil }; poster = p; w = i.width; h = i.height }
        let folder = e.folder.appendingPathComponent("media"), base = "display8image\(Int.random(in: 100_000...99_999_999))"
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try FileManager.default.copyItem(at: u, to: folder.appendingPathComponent(base + "." + ext)); try poster.write(to: folder.appendingPathComponent(base + ".png")) } catch { return nil }
        return ["name": base + ".png", "width": w, "height": h, "ext": ext, "video": video, "seconds": d, "title": u.deletingPathExtension().lastPathComponent]
    }
}

/// One video or sound while a slide is shown.
final class Clip {
    let media: Media, layer = CALayer(), url: URL; private(set) var playing = false; var length = 0.0
    private var player: AVPlayer?, screen: AVPlayerLayer?, frames: AVAssetImageGenerator?, began = 0.0, at = 0.0, end: NSObjectProtocol?
    /// Where the sound goes when a show is filmed: file, start and end in the film, start in the file, volume.
    struct Cue { var url: URL, at: Double, end: Double?, from = 0.0, volume = 1.0, loop = false }
    var cue: Cue?
    private let film: Bool
    init(_ m: Media, _ e: Editor, film f: Bool) {
        media = m; url = m.url(e); film = f; let a = AVURLAsset(url: url); length = max(0, a.duration.seconds.isFinite ? a.duration.seconds - (m.from + m.trim) / 1000 : 0); layer.contentsGravity = .resize; layer.isHidden = true
        if film { if m.video { let g = AVAssetImageGenerator(asset: a); g.appliesPreferredTrackTransform = true; g.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30); g.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30); g.maximumSize = CGSize(width: 1920, height: 1920); frames = g }; return }
        let i = AVPlayerItem(asset: a); if m.trim > 0 { i.forwardPlaybackEndTime = CMTime(seconds: m.from / 1000 + length, preferredTimescale: 600) }
        let p = AVPlayer(playerItem: i); p.volume = Float(m.volume); p.isMuted = m.mute; p.actionAtItemEnd = .pause; player = p; if m.video { let s = AVPlayerLayer(player: p); s.videoGravity = .resize; layer.addSublayer(s); screen = s }
        end = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: i, queue: .main) { [weak self] _ in guard let self else { return }; if media.loop { seek(0); player?.play() } else { playing = false; if media.hide { layer.isHidden = true } } }
    }
    deinit { if let end { NotificationCenter.default.removeObserver(end) }; player?.pause() }
    var busy: Bool { playing && !media.loop }
    func fit() { screen?.frame = layer.bounds }
    private func seek(_ s: Double) { player?.seek(to: CMTime(seconds: media.from / 1000 + s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
    func play(from s: Double?, _ now: Double) {
        if let s { at = s; seek(s) } else if at >= length { at = 0; seek(0) }
        began = now - at; playing = true; layer.isHidden = !media.video; player?.play()
        if film { cue = Cue(url: url, at: now, end: media.loop ? nil : now + length - at, from: media.from / 1000 + at, volume: media.mute ? 0 : media.volume, loop: media.loop) }
    }
    func pause(_ now: Double) { guard playing else { return }; at = min(length, now - began); playing = false; player?.pause(); cue?.end = now }
    func stop(_ now: Double) { pause(now); at = 0; layer.isHidden = true }
    func toggle(_ now: Double) { if playing { pause(now) } else { if let p = player { at = max(0, p.currentTime().seconds - media.from / 1000) }; play(from: at >= length - 0.05 ? 0 : nil, now) } }
    /// For films: the picture for this moment.
    func step(_ now: Double) {
        guard film, playing else { return }; var t = now - began; if media.loop, length > 0 { t = t.truncatingRemainder(dividingBy: length) } else if t >= length { playing = false; at = length; if media.hide { layer.isHidden = true }; return }
        if let i = try? frames?.copyCGImage(at: CMTime(seconds: media.from / 1000 + t, preferredTimescale: 600), actualTime: nil) { layer.contents = i }
    }
    func order(_ c: String, _ now: Double) {
        if c.hasPrefix("playFrom") { play(from: Double(c.drop { $0 != "(" }.dropFirst().prefix { $0 != ")" }) ?? 0, now) }
        else { switch c { case "play": play(from: 0, now); case "resume": play(from: nil, now); case "pause": pause(now); case "stop": stop(now); case "togglePause": toggle(now); default: break } }
    }
}

extension EditorWindow {
    func insertMedia(video: Bool) {
        guard let window else { return }; let p = NSOpenPanel(); p.allowedContentTypes = (video ? Media.videos : Media.sounds).compactMap { UTType(filenameExtension: $0) }
        p.beginSheetModal(for: window) { [weak self] r in guard r == .OK, let u = p.url else { return }; self?.addMedia(u) }
    }
    func addMedia(_ u: URL) { guard let v = Media.store(u, editor) else { editor.message = "“\(u.lastPathComponent)” could not be added. It may be damaged, or in a format macOS cannot play."; return }; run("addMedia", v) }
    func playMedia() { guard let m = Media.chosen(editor) else { return }; let u = m.url(editor); guard FileManager.default.fileExists(atPath: u.path) else { editor.message = "The file for this clip is not in the presentation."; return }; Dialogs.show(m.video ? "Video" : "Audio", over: window) { PlayerDialog(url: u, video: m.video, volume: m.volume, done: $0) } }
    func recordScreen() { if #available(macOS 15, *) { ScreenTake.shared.begin(self) } else { editor.message = "Recording the screen needs macOS 15 or later." } }
}
private struct PlayerDialog: View {
    struct Holder: NSViewRepresentable { let player: AVPlayer; func makeNSView(context: Context) -> AVPlayerView { let v = AVPlayerView(); v.player = player; v.controlsStyle = .inline; return v }; func updateNSView(_ v: AVPlayerView, context: Context) {} }
    let player: AVPlayer, video: Bool, done: () -> Void
    init(url: URL, video v: Bool, volume: Double, done d: @escaping () -> Void) { player = AVPlayer(url: url); player.volume = Float(volume); video = v; done = d }
    private func close() { player.pause(); done() }
    var body: some View { Frame(width: video ? 640 : 420, ok: close, cancel: close) { Holder(player: player).frame(height: video ? 360 : 60).onAppear { player.play() } } }
}

/// Records what the person picks in the system's own picker, then puts the film on the slide.
@available(macOS 15, *)
final class ScreenTake: NSObject, SCContentSharingPickerObserver, SCStreamDelegate, SCRecordingOutputDelegate {
    static let shared = ScreenTake()
    private weak var window: EditorWindow?
    private var stream: SCStream?, file: URL?, item: NSStatusItem?, voice = false
    func begin(_ w: EditorWindow) {
        guard stream == nil else { stop(); return }; guard let over = w.window else { return }; window = w
        let a = NSAlert(); a.messageText = "Record the Screen"; a.informativeText = "macOS asks what to record. Choose Stop in the menu bar when you are done, and the recording is placed on this slide."; a.addButton(withTitle: "Choose What to Record"); a.addButton(withTitle: "Cancel")
        let mic = NSButton(checkboxWithTitle: "Record my voice too", target: nil, action: nil); a.accessoryView = mic; mic.sizeToFit()
        a.beginSheetModal(for: over) { [weak self] r in
            guard let self, r == .alertFirstButtonReturn else { return }; voice = mic.state == .on
            let go = { let p = SCContentSharingPicker.shared; p.add(self); p.isActive = true; p.present() }
            if voice { AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { if !ok { self.voice = false; self.window?.editor.message = "SwiftOffice may not use the microphone, so only the screen is recorded." }; go() } } } else { go() }
        }
    }
    func contentSharingPicker(_ p: SCContentSharingPicker, didCancelFor s: SCStream?) { DispatchQueue.main.async { self.leave() } }
    func contentSharingPickerStartDidFailWithError(_ e: any Error) { DispatchQueue.main.async { self.fail() } }
    func contentSharingPicker(_ p: SCContentSharingPicker, didUpdateWith f: SCContentFilter, for s: SCStream?) { DispatchQueue.main.async { self.start(f) } }
    private func start(_ f: SCContentFilter) {
        guard stream == nil else { return }; let c = SCStreamConfiguration(), k = min(CGFloat(f.pointPixelScale), 3840 / max(1, f.contentRect.width)); c.width = Int(f.contentRect.width * k / 2) * 2; c.height = Int(f.contentRect.height * k / 2) * 2; c.minimumFrameInterval = CMTime(value: 1, timescale: 30); c.capturesAudio = true; c.excludesCurrentProcessAudio = true; c.captureMicrophone = voice; c.showsCursor = true
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("Screen Recording \(UUID().uuidString.prefix(4)).mp4"), o = SCRecordingOutputConfiguration(); o.outputURL = u; o.outputFileType = .mp4; o.videoCodecType = .h264; file = u
        let s = SCStream(filter: f, configuration: c, delegate: self); do { try s.addRecordingOutput(SCRecordingOutput(configuration: o, delegate: self)) } catch { fail(); return }; stream = s
        s.startCapture { e in DispatchQueue.main.async { if e != nil { self.fail() } else { self.show() } } }
    }
    private func show() { let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); i.button?.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "Stop recording"); i.button?.title = " Stop"; i.button?.imagePosition = .imageLeading; i.button?.target = self; i.button?.action = #selector(stop); item = i }
    @objc func stop() { guard let s = stream else { return }; s.stopCapture { _ in } }
    func recordingOutputDidFinishRecording(_ o: SCRecordingOutput) { DispatchQueue.main.async { let u = self.file, w = self.window; self.leave(); if let u { w?.addMedia(u); w?.window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); try? FileManager.default.removeItem(at: u) } } }
    func recordingOutput(_ o: SCRecordingOutput, didFailWithError e: any Error) { DispatchQueue.main.async { self.fail() } }
    func stream(_ s: SCStream, didStopWithError e: any Error) { DispatchQueue.main.async { if (e as? SCStreamError)?.code != .userStopped { self.fail() } } }
    private func fail() { guard window != nil else { return }; let w = window; leave(); w?.editor.message = "The screen could not be recorded." }
    private func leave() { stream = nil; file = nil; window = nil; if let i = item { NSStatusBar.system.removeStatusItem(i) }; item = nil; let p = SCContentSharingPicker.shared; p.remove(self); p.isActive = false }
}
