import EngineHost
import Foundation
import CoreGraphics
import ImageIO
import IOSurface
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
func samePixels(_ a: IOSurface, _ b: IOSurface) -> Bool {
    guard a.width == b.width, a.height == b.height else { return false }
    let left = unsafeBitCast(a, to: IOSurfaceRef.self), right = unsafeBitCast(b, to: IOSurfaceRef.self)
    guard IOSurfaceLock(left, .readOnly, nil) == 0 else { return false }
    defer { IOSurfaceUnlock(left, .readOnly, nil) }
    guard IOSurfaceLock(right, .readOnly, nil) == 0 else { return false }
    defer { IOSurfaceUnlock(right, .readOnly, nil) }
    let aBase = IOSurfaceGetBaseAddress(left), bBase = IOSurfaceGetBaseAddress(right)
    let aRow = IOSurfaceGetBytesPerRow(left), bRow = IOSurfaceGetBytesPerRow(right)
    return (0..<a.height).allSatisfy { y in
        memcmp(aBase.advanced(by: y * aRow), bBase.advanced(by: y * bRow), a.width * 4) == 0
    }
}
func ms(_ f: () throws -> Void) rethrows -> Int {
    let t = DispatchTime.now().uptimeNanoseconds
    try f()
    return Int((DispatchTime.now().uptimeNanoseconds - t) / 1_000_000)
}
var failed = false
if env["QO_FONT_CATALOG_TEST"] != nil {
    let catalog = FontCatalog.shared, offered = Set(catalog.names)
    let aliases = catalog.substitutions
    let hidden = aliases.keys.allSatisfy { !offered.contains($0) }
    let actual = aliases.values.allSatisfy { offered.contains($0) }
    let substitutes = offered.contains("Carlito") && offered.contains("Caladea")
    func pair(_ requested: String, _ fallback: String) -> Bool {
        offered.contains(requested) ? aliases[requested] == nil : aliases[requested] == fallback
    }
    let correct = hidden && actual && substitutes && pair("Calibri", "Carlito") && pair("Cambria", "Caladea")
    print("\(correct ? "ok" : "FAILED") font picker: \(offered.count) real families; \(aliases.count) hidden aliases; Calibri -> \(aliases["Calibri"] ?? "installed"), Cambria -> \(aliases["Cambria"] ?? "installed")")
    if !correct { failed = true }
}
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
            for i in 0..<max(0, min(pages, env["QO_PAGES"].flatMap(Int.init) ?? 3)) {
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
                if env["QO_SURFACE_TEST"] != nil {
                    // Verify that the actual IOSurface render target contains the same BGRA pixels
                    // as the established Metal snapshot path, including row-padding handling.
                    let box = CGRect(x: 0, y: 0, width: list.width, height: list.height)
                    guard let metal, let pixels = metal.dataProvider?.data as Data?,
                          let surface = scene.render(gpu, box: box),
                          surface.width == metal.width, surface.height == metal.height else {
                        print("  FAILED IOSurface render or dimensions"); failed = true; continue
                    }
                    let ref = unsafeBitCast(surface, to: IOSurfaceRef.self)
                    guard IOSurfaceLock(ref, .readOnly, nil) == 0 else { print("  FAILED IOSurface lock"); failed = true; continue }
                    let base = IOSurfaceGetBaseAddress(ref), stride = IOSurfaceGetBytesPerRow(ref), row = metal.width * 4
                    var different = 0, nonWhite = 0
                    pixels.withUnsafeBytes { source in
                        guard let src = source.baseAddress else { different = 1; return }
                        for y in 0..<metal.height {
                            if memcmp(src.advanced(by: y * metal.bytesPerRow), base.advanced(by: y * stride), row) != 0 { different += 1 }
                            let p = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
                            for x in 0..<metal.width where p[x * 4] < 250 || p[x * 4 + 1] < 250 || p[x * 4 + 2] < 250 { nonWhite += 1 }
                        }
                    }
                    IOSurfaceUnlock(ref, .readOnly, nil)
                    let valid = different == 0 && nonWhite > 0
                    print("  \(valid ? "ok" : "FAILED") IOSurface parity, \(different) different rows, \(nonWhite) nonwhite pixels")
                    if !valid { failed = true }
                    if scene.render(gpu, box: CGRect(x: 0, y: 0, width: 0, height: 10)) != nil { print("  FAILED invalid surface size"); failed = true }
                    let crop = CGRect(x: box.width * 0.12, y: box.height * 0.12, width: box.width * 0.6, height: box.height * 0.6)
                    let transparent = PageScene(list, gpu: gpu, atlas: atlas, resources: res, scale: scale, paper: false)
                    guard let priorCrop = transparent.render(gpu, box: crop),
                          let command = gpu.queue.makeCommandBuffer(),
                          let newFull = scene.encodeSurface(box: box, on: command),
                          let newCrop = transparent.encodeSurface(box: crop, on: command) else {
                        print("  FAILED batched IOSurface preparation"); failed = true; continue
                    }
                    command.commit(); command.waitUntilCompleted()
                    let parity = command.status == .completed && samePixels(surface, newFull) && samePixels(priorCrop, newCrop)
                    print("  \(parity ? "ok" : "FAILED") batched IOSurface parity (full and cropped)")
                    if !parity { failed = true }
                }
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
