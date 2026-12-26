import CryptoKit
import Foundation

/// 3-D models. The engine only knows the picture that stands for a model, so the model itself is kept beside the document
/// and put back next to that picture, found by its contents, when the file is saved.
public enum Models3D {
    public struct Kept: Codable { var picture, xml, model: String, raster: String?; var width: Double }
    static let uri = "http://schemas.microsoft.com/office/drawing/2017/model3d", relation = "http://schemas.microsoft.com/office/2017/06/relationships/model3d"
    private static let officeR = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", drawing = "http://schemas.openxmlformats.org/drawingml/2006/main", image = officeR + "/image"
    static func mark(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
    static func matches(_ p: String, _ s: String) -> [NSTextCheckingResult] { (try! NSRegularExpression(pattern: p, options: [.dotMatchesLineSeparators])).matches(in: s, range: NSRange(s.startIndex..., in: s)) }
    static func first(_ p: String, _ s: String, _ group: Int = 1) -> String? { matches(p, s).first.flatMap { Range($0.range(at: group), in: s) }.map { String(s[$0]) } }
    static func text(_ z: ZipArchive, _ p: String) -> String? { z.file(p).flatMap { String(data: $0, encoding: .utf8) } }
    static func rels(_ part: String) -> String { let i = part.lastIndex(of: "/") ?? part.startIndex; return part[..<i] + "/_rels" + part[i...] + ".rels" }
    /// Where each relationship of a part leads, as paths inside the package.
    static func targets(_ z: ZipArchive, _ part: String) -> [String: String] {
        guard let r = text(z, rels(part)) else { return [:] }; let base = part.split(separator: "/").dropLast().map(String.init)
        return matches("<Relationship\\b[^>]*>", r).reduce(into: [:]) { o, m in
            let t = String(r[Range(m.range, in: r)!]); guard let id = first("\\bId=\"([^\"]*)\"", t), let to = first("\\bTarget=\"([^\"]*)\"", t), !t.contains("External") else { return }
            if to.hasPrefix("/") { o[id] = String(to.dropFirst()); return }; var p = base; for c in to.split(separator: "/") { if c == ".." { _ = p.popLast() } else if c != "." { p.append(String(c)) } }; o[id] = p.joined(separator: "/")
        }
    }
    static func link(_ z: ZipArchive, _ part: String, _ id: String, _ type: String, _ target: String) {
        let l = "<Relationship Id=\"\(id)\" Type=\"\(type)\" Target=\"\(target)\"/>"; var r = text(z, rels(part)) ?? "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"></Relationships>"
        if let e = r.range(of: "</Relationships>") { r.insert(contentsOf: l, at: e.lowerBound) }; z.add(rels(part), Data(r.utf8))
    }
    static func content(_ z: ZipArchive, _ ext: String, _ type: String) {
        guard var t = text(z, "[Content_Types].xml") else { return }
        if let m = matches("<Default\\b[^>]*Extension=\"\(ext)\"[^>]*>", t).first, let r = Range(m.range, in: t) { t.replaceSubrange(r, with: "<Default Extension=\"\(ext)\" ContentType=\"\(type)\"/>") } else if let r = t.range(of: "<Types[^>]*>", options: .regularExpression) { t.insert(contentsOf: "<Default Extension=\"\(ext)\" ContentType=\"\(type)\"/>", at: r.upperBound) }
        z.add("[Content_Types].xml", Data(t.utf8))
    }
    public static func read(_ folder: URL) -> [Kept] { (try? Data(contentsOf: folder.appendingPathComponent("models/list.json"))).flatMap { try? JSONDecoder().decode([Kept].self, from: $0) } ?? [] }
    /// Remembers a model for a picture. `xml` is an am3d:model3d element whose r:embed are "MODEL" and "RASTER".
    public static func keep(_ folder: URL, picture: Data, xml: String, model: Data, raster: Data? = nil, width: Double) {
        let dir = folder.appendingPathComponent("models"), m = mark(model); var l = read(folder), k = Kept(picture: mark(picture), xml: xml, model: m, raster: nil, width: width); guard !l.contains(where: { $0.picture == k.picture }) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? model.write(to: dir.appendingPathComponent(m + ".glb")); if let raster, mark(raster) != k.picture { let r = mark(raster); k.raster = r; try? raster.write(to: dir.appendingPathComponent(r + ".png")) }
        l.append(k); try? JSONEncoder().encode(l).write(to: dir.appendingPathComponent("list.json"))
    }

    private static func parts(_ z: ZipArchive) -> [String] { z.paths.filter { $0.hasSuffix(".xml") && ($0.hasPrefix("ppt/slide") || $0.hasPrefix("xl/drawings/drawing") || ($0.hasPrefix("word/") && !$0.hasPrefix("word/theme"))) } }
    static func extract(_ file: URL, into folder: URL) {
        guard let d = try? Data(contentsOf: file, options: .mappedIfSafe), let z = try? ZipArchive(data: d), z.paths.contains(where: { $0.lowercased().hasSuffix(".glb") }) else { return }
        for part in parts(z) {
            guard let x = text(z, part), x.contains("model3d") else { continue }; let to = targets(z, part)
            for m in matches("<mc:AlternateContent\\b(?:(?!<mc:AlternateContent).)*?<am3d:model3d\\b.*?</mc:AlternateContent>", x) {
                let all = String(x[Range(m.range, in: x)!]); guard var model = first("(<am3d:model3d\\b.*?</am3d:model3d>)", all), let after = all.range(of: "<mc:Fallback"), let pic = first("<a:blip\\b[^>]*r:embed=\"([^\"]*)\"", String(all[after.lowerBound...])).flatMap({ to[$0] }).flatMap(z.file),
                    let id = first("<am3d:model3d\\b[^>]*r:embed=\"([^\"]*)\"", model), let glb = to[id].flatMap(z.file) else { continue }
                let r = first("<am3d:blip\\b[^>]*r:embed=\"([^\"]*)\"", model), w = first("<a:ext cx=\"(\\d+)\"", model).flatMap(Double.init) ?? 0
                model = model.replacingOccurrences(of: "r:embed=\"\(id)\"", with: "r:embed=\"MODEL\""); if let r { model = model.replacingOccurrences(of: "r:embed=\"\(r)\"", with: "r:embed=\"RASTER\"") }
                // Names from outside the element have to travel with it.
                let used = Set(matches("[<\\s](\\w+):\\w+", model).map { String(model[Range($0.range(at: 1), in: model)!]) }); var names = ""
                for u in used.sorted() where !["xmlns", "xml", "a", "r", "am3d"].contains(u) && !model.contains("xmlns:\(u)=") { if let n = first("xmlns:\(u)=\"([^\"]*)\"", x) { names += " xmlns:\(u)=\"\(n)\"" } }
                if !names.isEmpty { model = model.replacingOccurrences(of: "<am3d:model3d", with: "<am3d:model3d" + names, range: model.range(of: "<am3d:model3d")) }
                keep(folder, picture: pic, xml: model, model: glb, raster: r.flatMap { to[$0] }.flatMap(z.file), width: w)
            }
        }
    }

    /// The element without the names that are declared again around it.
    private static func plain(_ m: String) -> String {
        guard let e = m.firstIndex(of: ">") else { return m }; return m[..<e].replacingOccurrences(of: "\\s+xmlns:(am3d|r)=\"[^\"]*\"", with: "", options: .regularExpression) + m[e...]
    }
    /// True when something was put back.
    static func restore(from folder: URL, into z: ZipArchive) -> Bool {
        let kept = Dictionary(read(folder).map { ($0.picture, $0) }, uniquingKeysWith: { a, _ in a }); guard !kept.isEmpty else { return false }; var any = false, added: [String: String] = [:], n = 0
        for part in parts(z) {
            guard var x = text(z, part), x.contains("embed=") else { continue }; let to = targets(z, part), top = part.split(separator: "/")[0], word = top == "word", tag = top == "ppt" ? "p:pic" : "xdr:pic", p = top == "ppt" ? "p" : "xdr"
            var changed = false
            for m in matches(word ? "<w:drawing\\b.*?</w:drawing>" : "<\(tag)\\b.*?</\(tag)>", x).reversed() {
                let range = Range(m.range, in: x)!, pic = String(x[range]); guard let blip = first("<a:blip\\b[^>]*r:embed=\"([^\"]*)\"", pic), let data = to[blip].flatMap(z.file), let k = kept[mark(data)], let glb = try? Data(contentsOf: folder.appendingPathComponent("models/\(k.model).glb")) else { continue }
                n += 1; let id = "rIdModel\(n)"
                func put(_ name: String, _ d: Data) -> String { if let a = added[name] { return a }; let a = "\(name.hasSuffix("glb") ? "model3d" : "modelimage")\(added.count + 1).\((name as NSString).pathExtension)"; z.add("\(top)/media/\(a)", d); added[name] = a; return a }
                let up = word ? "media/" : "../media/"; link(z, part, id, relation, up + put(k.model + ".glb", glb)); var raster = blip
                if let r = k.raster, let d = try? Data(contentsOf: folder.appendingPathComponent("models/\(r).png")) { raster = id + "r"; link(z, part, raster, image, up + put(r + ".png", d)) }
                var model = k.xml.replacingOccurrences(of: "r:embed=\"MODEL\"", with: "r:embed=\"\(id)\"").replacingOccurrences(of: "r:embed=\"RASTER\"", with: "r:embed=\"\(raster)\"")
                let size = first("<a:ext\\b([^>]*\\bcx=\"[^>]*?)/?>", pic) ?? "", w = first("cx=\"(\\d+)\"", size).flatMap(Double.init) ?? 0
                if w > 0, k.width > 0, let e = model.range(of: "<a:ext cx=\"\\d+\" cy=\"\\d+\"", options: .regularExpression), let h = first("cy=\"(\\d+)\"", size) { // it may have been made larger or smaller
                    model.replaceSubrange(e, with: "<a:ext cx=\"\(Int(w))\" cy=\"\(h)\""); if let v = first("viewportSz=\"(\\d+)\"", model).flatMap(Double.init) { model = model.replacingOccurrences(of: "viewportSz=\"\(Int(v))\"", with: "viewportSz=\"\(Int(v * w / k.width))\"") }
                }
                let graphic = "<a:graphic xmlns:a=\"\(drawing)\"><a:graphicData uri=\"\(uri)\">\(plain(model).replacingOccurrences(of: "<am3d:model3d", with: "<am3d:model3d xmlns:am3d=\"\(uri)\" xmlns:r=\"\(officeR)\"", range: plain(model).range(of: "<am3d:model3d")))</a:graphicData></a:graphic>", choice: String
                if word { guard let g = pic.range(of: "<a:graphic\\b.*</a:graphic>", options: .regularExpression) else { continue }; choice = pic.replacingCharacters(in: g, with: graphic) }
                else {
                    let name = first("(<\(p):cNvPr\\b[^>]*/>|<\(p):cNvPr\\b.*?</\(p):cNvPr>)", pic) ?? "<\(p):cNvPr id=\"\(1000 + n)\" name=\"3D Model \(n)\"/>", place = first("<a:xfrm\\b[^>]*>(.*?)</a:xfrm>", pic) ?? "<a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/>", turn = first("<a:xfrm\\b([^>]*)>", pic) ?? ""
                    choice = "<\(p):graphicFrame\(p == "xdr" ? " macro=\"\"" : "")><\(p):nvGraphicFramePr>\(name)<\(p):cNvGraphicFramePr><a:graphicFrameLocks xmlns:a=\"\(drawing)\" noChangeAspect=\"1\"/></\(p):cNvGraphicFramePr>\(p == "p" ? "<p:nvPr/>" : "")</\(p):nvGraphicFramePr><\(p):xfrm\(turn)>\(place)</\(p):xfrm>\(graphic)</\(p):graphicFrame>"
                }
                x.replaceSubrange(range, with: "<mc:AlternateContent xmlns:mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\"><mc:Choice xmlns:am3d=\"\(uri)\" Requires=\"am3d\">\(choice)</mc:Choice><mc:Fallback>\(pic)</mc:Fallback></mc:AlternateContent>"); changed = true
            }
            if changed { z.add(part, Data(x.utf8)); any = true }
        }
        if any { content(z, "glb", "model/gltf.binary") }; return any
    }
}

/// What is put back after the converter has written a file: models, and the proper names of film and sound formats.
enum Extras {
    static func restore(from folder: URL, into file: URL) throws {
        let z = try ZipArchive(data: Data(contentsOf: file)); var changed = Models3D.restore(from: folder, into: z)
        for (e, t) in ["mp4": "video/mp4", "m4v": "video/x-m4v", "mov": "video/quicktime", "m4a": "audio/mp4", "mp3": "audio/mpeg"] where z.paths.contains(where: { $0.hasSuffix("." + e) }) { Models3D.content(z, e, t); changed = true }
        if changed { try z.serialized().write(to: file) }
    }
}
