import AppKit
import EngineHost
import SceneKit
import SwiftUI
import UniformTypeIdentifiers

/// 3-D models are turned by hand and shown as a picture from that side. The model itself can be kept in the file as well.
extension EditorWindow {
    func insertModel() {
        guard let window else { return }; let p = NSOpenPanel(); p.allowedContentTypes = ["usdz", "usd", "usda", "usdc", "obj", "stl", "ply", "dae", "scn", "abc"].compactMap { UTType(filenameExtension: $0) }; p.message = "Choose a 3-D model."
        p.beginSheetModal(for: window) { [weak self] r in guard r == .OK, let u = p.url, let self else { return }; DispatchQueue.main.async { guard let s = try? SCNScene(url: u) else { self.editor.message = "This 3-D model could not be opened."; return }; Dialogs.model(self, s) } }
    }
    func placeModel(_ v: SCNView, keep: Bool) {
        guard let d = Model.picture(v) else { editor.message = "The model could not be drawn."; return }
        if keep { if let g = Model.glb(v.scene!), let x = Model.markup(v) { Models3D.keep(editor.folder, picture: d, xml: x, model: g, width: 4_572_000) } else { editor.message = "This model can only be kept as a picture." } }
        editor.insertImage(d, ext: "png")
    }
}
extension Dialogs { static func model(_ w: EditorWindow, _ s: SCNScene) { show("Insert 3-D Model", over: w.window) { ModelDialog(scene: s, window: w, done: $0) } } }
enum Model {
    static func view(_ s: SCNScene) -> SCNView { let v = SCNView(frame: NSRect(x: 0, y: 0, width: 480, height: 360)); v.scene = s; v.allowsCameraControl = true; v.autoenablesDefaultLighting = true; v.backgroundColor = .clear; v.antialiasingMode = .multisampling4X; return v }
    static func picture(_ v: SCNView) -> Data? {
        let r = SCNRenderer(device: v.device, options: nil); r.scene = v.scene; r.pointOfView = v.pointOfView; r.autoenablesDefaultLighting = true
        let i = r.snapshot(atTime: 0, with: CGSize(width: 1600, height: 1200), antialiasingMode: .multisampling4X); return i.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }?.representation(using: .png, properties: [:])
    }
    private static func solids(_ s: SCNScene) -> [(SCNGeometry, simd_float4x4)] { var l: [(SCNGeometry, simd_float4x4)] = []; s.rootNode.enumerateHierarchy { n, _ in if let g = n.geometry, !n.isHidden { l.append((g, n.simdWorldTransform)) } }; return l }
    private static func floats(_ s: SCNGeometrySource) -> [[Float]] {
        guard s.usesFloatComponents, [4, 8].contains(s.bytesPerComponent) else { return [] }
        return s.data.withUnsafeBytes { b in (0..<s.vectorCount).map { i in (0..<s.componentsPerVector).map { c in let o = s.dataOffset + i * s.dataStride + c * s.bytesPerComponent; guard o + s.bytesPerComponent <= b.count else { return 0 }; return s.bytesPerComponent == 4 ? b.loadUnaligned(fromByteOffset: o, as: Float.self) : Float(b.loadUnaligned(fromByteOffset: o, as: Double.self)) } } }
    }
    private static func triangles(_ e: SCNGeometryElement) -> [UInt32]? {
        let size = e.bytesPerIndex, d = e.data; let n = d.count / max(1, size); func at(_ i: Int) -> UInt32 { guard i < n else { return 0 }; return d.withUnsafeBytes { b in size == 1 ? UInt32(b[i]) : size == 2 ? UInt32(b.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self)) : b.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self) } }
        guard e.indicesChannelCount == 1 else { return nil }
        switch e.primitiveType {
        case .triangles: return (0..<min(n, e.primitiveCount * 3)).map(at)
        case .triangleStrip: return (0..<e.primitiveCount).flatMap { i in i % 2 == 0 ? [at(i), at(i + 1), at(i + 2)] : [at(i + 1), at(i), at(i + 2)] }
        case .polygon: var out: [UInt32] = [], p = e.primitiveCount; for i in 0..<e.primitiveCount { let c = Int(at(i)); if c > 2 { for k in 1..<(c - 1) { out += [at(p), at(p + k), at(p + k + 1)] } }; p += c }; return out
        default: return nil
        }
    }
    /// The scene as one glTF file, the form Office keeps models in. Every solid is placed where it stands.
    static func glb(_ s: SCNScene) -> Data? {
        var bin = Data(), views: [[String: Any]] = [], access: [[String: Any]] = [], materials: [[String: Any]] = [], images: [[String: Any]] = [], prims: [[String: Any]] = [], known: [ObjectIdentifier: Int] = [:]
        func view(_ d: Data, _ target: Int?) -> Int { while bin.count % 4 != 0 { bin.append(0) }; var v: [String: Any] = ["buffer": 0, "byteOffset": bin.count, "byteLength": d.count]; if let target { v["target"] = target }; bin.append(d); views.append(v); return views.count - 1 }
        func add(_ v: [[Float]], _ type: String, bounds: Bool = false) -> Int { var a: [String: Any] = ["bufferView": view(v.flatMap { $0 }.withUnsafeBufferPointer { Data(buffer: $0) }, 34962), "componentType": 5126, "count": v.count, "type": type]; if bounds { a["min"] = (0..<3).map { c in v.map { $0[c] }.min()! }; a["max"] = (0..<3).map { c in v.map { $0[c] }.max()! } }; access.append(a); return access.count - 1 }
        func material(_ m: SCNMaterial) -> Int {
            if let k = known[ObjectIdentifier(m)] { return k }; var p: [String: Any] = ["metallicFactor": 0, "roughnessFactor": 0.6]; let c = m.diffuse.contents; var img: NSImage?
            if let q = c as? NSColor, let r = q.usingColorSpace(.sRGB) { func lin(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }; p["baseColorFactor"] = [lin(r.redComponent), lin(r.greenComponent), lin(r.blueComponent), Double(r.alphaComponent) * Double(m.transparency)] } else { img = c as? NSImage ?? (c as? URL).flatMap(NSImage.init(contentsOf:)) ?? (c as? String).flatMap(NSImage.init(contentsOfFile:)) }
            if let png = img?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]) { images.append(["bufferView": view(png, nil), "mimeType": "image/png"]); p["baseColorTexture"] = ["index": images.count - 1] }
            materials.append(["pbrMetallicRoughness": p, "doubleSided": true]); known[ObjectIdentifier(m)] = materials.count - 1; return materials.count - 1
        }
        for (g, t) in solids(s) {
            guard let v = g.sources(for: .vertex).first.map(floats), !v.isEmpty, v[0].count >= 3 else { continue }; let turn = simd_float3x3(SIMD3(t[0].x, t[0].y, t[0].z), SIMD3(t[1].x, t[1].y, t[1].z), SIMD3(t[2].x, t[2].y, t[2].z)).inverse.transpose
            let pos = v.map { p -> [Float] in let q = t * SIMD4(p[0], p[1], p[2], 1); return [q.x, q.y, q.z] }; var at: [String: Any] = ["POSITION": add(pos, "VEC3", bounds: true)]
            if let n = g.sources(for: .normal).first.map(floats), n.count == v.count, n[0].count >= 3 { at["NORMAL"] = add(n.map { p in let q = turn * SIMD3(p[0], p[1], p[2]), l = simd_length(q); return l > 0 ? [q.x / l, q.y / l, q.z / l] : [0, 0, 1] }, "VEC3") }
            if let u = g.sources(for: .texcoord).first.map(floats), u.count == v.count, u[0].count >= 2 { at["TEXCOORD_0"] = add(u.map { [$0[0], $0[1]] }, "VEC2") }
            for (i, e) in g.elements.enumerated() { guard let f = triangles(e), !f.isEmpty, f.allSatisfy({ $0 < v.count }) else { continue }; access.append(["bufferView": view(f.withUnsafeBufferPointer { Data(buffer: $0) }, 34963), "componentType": 5125, "count": f.count, "type": "SCALAR"]); var p: [String: Any] = ["attributes": at, "indices": access.count - 1, "mode": 4]; if !g.materials.isEmpty { p["material"] = material(g.materials[i % g.materials.count]) }; prims.append(p) }
        }
        guard !prims.isEmpty else { return nil }; while bin.count % 4 != 0 { bin.append(0) }
        var j: [String: Any] = ["asset": ["version": "2.0", "generator": "SwiftOffice"], "scene": 0, "scenes": [["nodes": [0]]], "nodes": [["mesh": 0]], "meshes": [["primitives": prims]], "accessors": access, "bufferViews": views, "buffers": [["byteLength": bin.count]]]
        if !materials.isEmpty { j["materials"] = materials }; if !images.isEmpty { j["images"] = images; j["samplers"] = [["wrapS": 10497, "wrapT": 10497]]; j["textures"] = images.indices.map { ["source": $0, "sampler": 0] } }
        guard var text = try? JSONSerialization.data(withJSONObject: j, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }; while text.count % 4 != 0 { text.append(0x20) }
        func le(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }; var out = Data("glTF".utf8); out.append(le(2)); out.append(le(28 + text.count + bin.count)); out.append(le(text.count)); out.append(Data("JSON".utf8)); out.append(text); out.append(le(bin.count)); out.append(Data([0x42, 0x49, 0x4E, 0])); out.append(bin); return out
    }
    /// How Office is told to look at the model: from where the person turned it to, through a window as large as the picture. After [MS-ODRAWXML] 2.31.
    static func markup(_ v: SCNView) -> String? {
        guard let s = v.scene, let eye = v.pointOfView else { return nil }; var lo = SIMD3<Float>(repeating: .infinity), hi = -lo
        for (g, t) in solids(s) { for p in g.sources(for: .vertex).first.map(floats) ?? [] where p.count >= 3 { let q = t * SIMD4(p[0], p[1], p[2], 1), w = SIMD3(q.x, q.y, q.z); lo = simd_min(lo, w); hi = simd_max(hi, w) } }
        let size = (hi - lo).max(), mid = (hi + lo) / 2; guard size > 0, size.isFinite else { return nil }; let k = 36_000_000 / size
        // One metre is 36,000,000 units; the model is made one metre large with its middle at zero.
        let at = (eye.simdWorldPosition - mid) * k, up = eye.simdWorldUp * 36_000_000, ahead = eye.simdWorldFront, look = at + ahead * max(1000, simd_dot(-at, ahead)), shift = -mid * k; func i(_ f: Float) -> Int { Int(f.rounded()) }
        let fov = Int(min(170, max(1, Double(eye.camera?.fieldOfView ?? 60))) * 60000), one = "n=\"1000000\" d=\"1000000\""
        return "<am3d:model3d r:embed=\"MODEL\"><am3d:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"4572000\" cy=\"3429000\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></am3d:spPr>"
            + "<am3d:camera><am3d:pos x=\"\(i(at.x))\" y=\"\(i(at.y))\" z=\"\(i(at.z))\"/><am3d:up dx=\"\(i(up.x))\" dy=\"\(i(up.y))\" dz=\"\(i(up.z))\"/><am3d:lookAt x=\"\(i(look.x))\" y=\"\(i(look.y))\" z=\"\(i(look.z))\"/><am3d:perspective fov=\"\(fov)\"/></am3d:camera>"
            + "<am3d:trans><am3d:meterPerModelUnit n=\"\(max(1, Int(1_000_000 / Double(size))))\" d=\"1000000\"/><am3d:preTrans dx=\"\(i(shift.x))\" dy=\"\(i(shift.y))\" dz=\"\(i(shift.z))\"/><am3d:scale><am3d:sx \(one)/><am3d:sy \(one)/><am3d:sz \(one)/></am3d:scale><am3d:rot/><am3d:postTrans dx=\"0\" dy=\"0\" dz=\"0\"/></am3d:trans>"
            + "<am3d:raster rName=\"SwiftOffice\" rVer=\"1.0\"><am3d:blip r:embed=\"RASTER\"/></am3d:raster><am3d:winViewport/><am3d:ambientLight><am3d:clr><a:scrgbClr r=\"50000\" g=\"50000\" b=\"50000\"/></am3d:clr><am3d:illuminance n=\"500000\" d=\"1000000\"/></am3d:ambientLight>"
            + "<am3d:ptLight rad=\"0\"><am3d:clr><a:scrgbClr r=\"100000\" g=\"100000\" b=\"100000\"/></am3d:clr><am3d:intensity n=\"9765625\" d=\"1000000\"/><am3d:pos x=\"21959998\" y=\"70920001\" z=\"16344003\"/></am3d:ptLight></am3d:model3d>"
    }
}
private struct ModelDialog: View {
    final class Box { var view: SCNView? }
    struct Holder: NSViewRepresentable { let scene: SCNScene, box: Box; func makeNSView(context: Context) -> SCNView { let v = Model.view(scene); box.view = v; return v }; func updateNSView(_ v: SCNView, context: Context) {} }
    let scene: SCNScene, window: EditorWindow, done: () -> Void
    @State private var box = Box()
    @State private var keep = false
    var body: some View { Frame(width: 520, ok: { if let v = box.view { window.placeModel(v, keep: keep) }; done() }, cancel: done) { VStack(alignment: .leading, spacing: 8) { Holder(scene: scene, box: box).frame(height: 360).background(Color.primary.opacity(0.05)).border(.secondary.opacity(0.3)).accessibilityLabel("3-D Model"); Text("Drag to turn the model, and pinch or scroll to make it larger.").font(.callout).foregroundStyle(.secondary); Toggle("Keep the 3-D model in the file", isOn: $keep); Text("Office 2019 and later can then turn it. Other apps show the picture.").font(.callout).foregroundStyle(.secondary) } } }
}
