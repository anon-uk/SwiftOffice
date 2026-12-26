#if DEBUG
import AppKit
import CoreGraphics
import EngineHost
import Metal
import QuartzCore

/// Exercise the actual Stage and Core Animation Metal renderer without opening a window.
enum StageRegression {
    static func run(_ file: URL) throws -> Bool {
        let (host, folder) = try OfficeDocument.load(file, .presentation)
        defer { try? FileManager.default.removeItem(at: folder) }
        let editor = Editor(host: host, folder: folder)
        guard editor.pageCount >= 2, let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return false }
        let size = CGSize(width: 960, height: 540), w = Int(size.width), h = Int(size.height)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]; desc.storageMode = .shared
        guard let target = device.makeTexture(descriptor: desc) else { return false }
        let stage = Stage(editor: editor, frame: CGRect(origin: .zero, size: size))
        var time = 0.0; stage.clock = { time }; stage.silent = true
        defer { stage.stop() }
        let stand = CALayer(); stand.frame = CGRect(origin: .zero, size: size); stand.backgroundColor = .black
        let over = CALayer(); over.frame = stand.bounds; over.transform = CATransform3DMakeScale(1, -1, 1); stand.addSublayer(over)
        guard let layer = stage.layer else { return false }; over.addSublayer(layer)
        let camera = CARenderer(mtlTexture: target, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        camera.layer = stand; camera.bounds = stand.bounds
        func shot() -> Data? {
            CATransaction.flush(); camera.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil); camera.addUpdate(stand.bounds); camera.render(); camera.endFrame()
            guard let fence = queue.makeCommandBuffer() else { return nil }; fence.commit(); fence.waitUntilCompleted()
            guard fence.status == .completed else { return nil }
            var bytes = Data(count: w * h * 4)
            bytes.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0) }
            return bytes
        }
        func visible(_ data: Data) -> Bool {
            data.withUnsafeBytes { raw in
                let p = raw.bindMemory(to: UInt8.self); var count = 0
                for i in stride(from: 0, to: p.count, by: 4) where max(p[i], p[i+1], p[i+2]) > 25 && min(p[i], p[i+1], p[i+2]) < 230 { count += 1 }
                return count > 100
            }
        }
        var pass = true
        for type in [1, 2, 3, 9, 20, 24, 37] {
            editor.send("__qoGoto", 1); editor.command("transition", type)
            time += 2; stage.show(0, animated: false, finished: true); guard let a = shot() else { return false }
            time += 1; stage.show(1, animated: true); let start = time, duration = max(0.05, stage.transition.duration / 1000)
            time = start + duration * 0.5; stage.step(); guard let mid = shot() else { return false }
            time = start + duration + 0.2; stage.step(); guard let b = shot() else { return false }
            let ok = stage.transition.type == type && visible(a) && visible(mid) && visible(b) && a != mid && b != mid && a != b
            print("\(ok ? "ok" : "FAILED") transition \(type): nonblank start/mid/end and distinct frames (\(stage.transition.duration) ms)")
            pass = pass && ok
        }
        // Sample entrance masks, transforms and repainting effects on the real Stage.
        for (name, cls, preset, variation) in [("Fly In", 1, 2, 4), ("Wipe", 1, 22, 4), ("Spin", 0, 8, 0), ("Font Color", 0, 3, 2)] {
            stage.stop(); editor.send("__qoGoto", 0); editor.send("__qoPick", 0, 0)
            editor.command("animate", [cls, preset, variation, false] as [Any])
            time += 2; stage.show(0, animated: false); guard let before = shot() else { return false }; let accepted = stage.next()
            let start = time; var changed = false
            for offset in [0.1, 0.2, 0.4, 0.8, 1.2] {
                time = start + offset; stage.step(); guard let frame = shot() else { return false }; changed = changed || (visible(frame) && frame != before)
            }
            let ok = accepted && changed; print("\(ok ? "ok" : "FAILED") \(name): Stage accepted effect and rendered a changed frame"); pass = pass && ok
            stage.stop(); editor.command("undo")
        }
        return pass
    }
}
#endif
