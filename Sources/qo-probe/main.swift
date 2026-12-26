import EngineHost
import Foundation
import CoreGraphics
import ImageIO
import PageRender

setvbuf(stdout, nil, _IONBF, 0)
let args = CommandLine.arguments.dropFirst()
guard let sdkPath = ProcessInfo.processInfo.environment["QO_SDK"], !args.isEmpty else {
    print("usage: QO_SDK=<sdkjs dir> qo-probe boot-word|boot-cell|boot-slide|<file>...")
    exit(2)
}
let sdk = URL(fileURLWithPath: sdkPath)
let env = ProcessInfo.processInfo.environment
let converter = Converter(tool: URL(fileURLWithPath: env["QO_CONVERT"] ?? "qo-convert"))
FontCatalog.cache = env["QO_FONT_CACHE"].map { URL(fileURLWithPath: $0) }
FontCatalog.bundled = env["QO_FONTS"].map { URL(fileURLWithPath: $0) }
FontCatalog.useOffice = env["QO_NO_OFFICE"] == nil // to see documents as on a Mac without Microsoft Office
let out = env["QO_OUT"].map { URL(fileURLWithPath: $0) }
func ms(_ f: () throws -> Void) rethrows -> Int {
    let t = DispatchTime.now().uptimeNanoseconds
    try f()
    return Int((DispatchTime.now().uptimeNanoseconds - t) / 1_000_000)
}
var failed = false
for a in args {
    let boots = ["boot-word": DocumentKind.document, "boot-cell": .spreadsheet, "boot-slide": .presentation]
    guard let kind = boots[a] ?? DocumentKind(pathExtension: (a as NSString).pathExtension) else {
        print("\(a): not an Office file this build opens"); failed = true; continue
    }
    do {
            var host: EngineHost!
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("qo-probe-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            var data = Data(), pages = 0, conv = 0
            if boots[a] == nil { conv = try ms { data = try converter.open(URL(fileURLWithPath: a), into: folder) } }
            let boot = try ms { host = try EngineHost(kind: kind, sdk: sdk, folder: folder) }
            host.log = { print("  js:", $0.prefix(600)) }
            print("\(kind.rawValue): engine ready in \(boot) ms")
            if boots[a] != nil { continue }
            let file = URL(fileURLWithPath: a), name = file.lastPathComponent
            let open = try ms { pages = try host.open(data) }
            print("  \(name): converted in \(conv) ms, laid out in \(open) ms, \(pages) pages, \(Int(EngineHost.footprint)) MB")
            if let script = env["QO_EVAL"] {
                // Run a test script against the open document, then save it next to the page images.
                print("  eval:", try host.run(String(contentsOfFile: script, encoding: .utf8), "test").toString() ?? "")
                RunLoop.main.run(until: Date() + 0.3)
                pages = Int(try host.run("__qoApi.asc_nativePrintPagesCount()", "count").toInt32())
                if let out {
                    let target = out.appendingPathComponent("saved-" + name)
                    let t = try ms { try converter.save(try host.save(), from: folder, to: target) }
                    print("  saved \(target.lastPathComponent) in \(t) ms")
                }
            }
            let res = PageResources(); res.mediaDirectory = folder
            let gpu = try GPU()
            let atlas = gpu.makeAtlas()
            for i in 0..<min(pages, 3) {
                var list: DisplayList!
                let t = try ms { list = try host.page(i) }
                if let dump = env["QO_DUMP"] {
                    let text = "[" + list.ops.map { $0.isFinite ? "\($0)" : "null" }.joined(separator: ",") + "]"
                    try text.write(toFile: "\(dump)/\(name).\(i + 1).json", atomically: true, encoding: .utf8)
                }
                res.images = host.images; res.fontBlobs = host.fontBlobs
                let scale = 6.0   // pixels per millimetre, about 150 dpi
                var scene: PageScene!
                let build = ms { scene = PageScene(list, gpu: gpu, atlas: atlas, resources: res, scale: scale) }
                var metal: CGImage?
                let draw = ms { metal = scene.snapshot(gpu) }
                let reference = CGPageCanvas.snapshot(list, res, scale: scale)
                print("  page \(i + 1): \(Int(list.width))x\(Int(list.height)) mm, \(list.ops.count) values; record \(t) ms, GPU build \(build) ms, GPU draw \(draw) ms")
                if let out {
                    for (kind, img) in [("gpu", metal), ("cg", reference)] {
                        guard let img else { print("  \(kind): no image"); failed = true; continue }
                        let url = out.appendingPathComponent("\(name).\(i + 1).\(kind).png")
                        let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
                        CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
                    }
                }
            }
        } catch {
            failed = true
            print("\(kind.rawValue): FAILED \(String(describing: error).prefix(1500))")
    }
}
exit(failed ? 1 : 0)
