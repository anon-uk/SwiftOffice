import Foundation

/// The sound each slide starts with. They are unpacked when a presentation is opened and put back when it is saved.
public enum SlideSounds {
    static let list = "sounds.json"
    /// The slide parts of a presentation, in the order they are shown.
    static func slides(_ zip: ZipArchive) -> [String] {
        guard let d = zip.file("ppt/presentation.xml"), let x = try? XMLDocument(data: d), let r = zip.file("ppt/_rels/presentation.xml.rels"), let ids = try? x.nodes(forXPath: "//*[local-name()='sldId']") else { return [] }
        let to = relations(r); return ids.compactMap { n in (n as? XMLElement)?.attribute(forLocalName: "id", uri: "http://schemas.openxmlformats.org/officeDocument/2006/relationships")?.stringValue.flatMap { to[$0] }.map { $0.hasPrefix("/") ? String($0.dropFirst()) : "ppt/" + $0 } }
    }
    private static func relations(_ d: Data?) -> [String: String] {
        guard let d, let x = try? XMLDocument(data: d) else { return [:] }
        return (x.rootElement()?.children ?? []).reduce(into: [:]) { o, n in if let e = n as? XMLElement, let i = e.attribute(forName: "Id")?.stringValue, let t = e.attribute(forName: "Target")?.stringValue { o[i] = t } }
    }
    private static func rels(_ part: String) -> String { let i = part.lastIndex(of: "/")!; return part[..<i] + "/_rels" + part[i...] + ".rels" }
    static func extract(_ file: URL, into folder: URL) {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe), let zip = try? ZipArchive(data: data) else { return }
        let dir = folder.appendingPathComponent("sounds"); var names: [String] = [], any = false
        for part in slides(zip) {
            var name = ""
            if let d = zip.file(part), d.range(of: Data("sndAc".utf8)) != nil, let x = try? XMLDocument(data: d), let s = (try? x.nodes(forXPath: "//*[local-name()='sndAc']//*[local-name()='snd']"))?.first as? XMLElement,
               let id = s.attribute(forLocalName: "embed", uri: "http://schemas.openxmlformats.org/officeDocument/2006/relationships")?.stringValue, let target = relations(zip.file(rels(part)))[id], !target.contains("://"),
               let sound = zip.file("ppt/" + target.replacingOccurrences(of: "../", with: "")), (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil {
                name = clean(s.attribute(forName: "name")?.stringValue ?? "sound.wav"); if (try? sound.write(to: dir.appendingPathComponent(name))) == nil { name = "" } else { any = true }
            }
            names.append(name)
        }
        if any { write(names, folder) }
    }
    /// A name that stays inside the folder.
    public static func clean(_ n: String) -> String { let s = n.map { $0.isLetter || $0.isNumber || " -_.()".contains($0) ? $0 : "-" }; let t = String(String(s).drop { $0 == "." }.suffix(80)); return t.lowercased().hasSuffix(".wav") ? t : t + ".wav" }
    public static func read(_ folder: URL) -> [String] { (try? Data(contentsOf: folder.appendingPathComponent(list))).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [] }
    public static func write(_ names: [String], _ folder: URL) { try? JSONEncoder().encode(names).write(to: folder.appendingPathComponent(list)) }

    static func restore(from folder: URL, into file: URL) throws {
        let names = read(folder); guard names.contains(where: { !$0.isEmpty }) else { return }
        let zip = try ZipArchive(data: Data(contentsOf: file)), parts = slides(zip); var added = Set<String>()
        for (i, part) in parts.enumerated() where names.indices.contains(i) && !names[i].isEmpty {
            let name = clean(names[i]); guard let sound = try? Data(contentsOf: folder.appendingPathComponent("sounds/" + name)), let d = zip.file(part), var x = String(data: d, encoding: .utf8) else { continue }
            let media = "sound-\(name.unicodeScalars.reduce(5381) { ($0 &* 33 &+ Int($1.value)) & 0xffffff }).wav"; if added.insert(media).inserted { zip.add("ppt/media/" + media, sound) }
            let safe = name.replacingOccurrences(of: "&", with: "&amp;"), snd = "<p:sndAc><p:stSnd><p:snd xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" r:embed=\"rIdSlideSound\" name=\"\(safe)\"/></p:stSnd></p:sndAc>"
            if x.contains("<p:transition") {
                x = x.replacingOccurrences(of: "(<p:transition\\b[^>]*?)/>", with: "$1></p:transition>", options: .regularExpression).replacingOccurrences(of: "</p:transition>", with: snd + "</p:transition>")
            } else if let r = x.range(of: "(<p:clrMapOvr\\b[^>]*/>|</p:clrMapOvr>)", options: .regularExpression) ?? x.range(of: "</p:cSld>") { x.insert(contentsOf: "<p:transition>" + snd + "</p:transition>", at: r.upperBound) } else { continue }
            zip.add(part, Data(x.utf8))
            let link = "<Relationship Id=\"rIdSlideSound\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/audio\" Target=\"../media/\(media)\"/>"
            var r = zip.file(rels(part)).flatMap { String(data: $0, encoding: .utf8) } ?? "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"></Relationships>"
            if let e = r.range(of: "</Relationships>") { r.insert(contentsOf: link, at: e.lowerBound) } else { r = r.replacingOccurrences(of: "/>", with: ">" + link + "</Relationships>") }
            zip.add(rels(part), Data(r.utf8))
        }
        guard !added.isEmpty else { return }
        if var t = zip.file("[Content_Types].xml").flatMap({ String(data: $0, encoding: .utf8) }), t.range(of: "Extension=\"wav\"", options: .caseInsensitive) == nil, let r = t.range(of: "<Types[^>]*>", options: .regularExpression) { t.insert(contentsOf: "<Default Extension=\"wav\" ContentType=\"audio/x-wav\"/>", at: r.upperBound); zip.add("[Content_Types].xml", Data(t.utf8)) }
        try zip.serialized().write(to: file)
    }
}
