import Foundation

/// Fonts a document carries inside it, so it looks the same on a Mac that does not have them.
/// They are unpacked when it is opened, used for that document only, and put back when it is saved.
public struct EmbeddedFonts: Codable {
    struct Font: Codable { var family: String, slot: Int, part: String, file: String, key: String }   // slot: 0 regular, 1 italic, 2 bold, 3 both
    var fonts: [Font] = []
    static let styles = ["embedRegular", "embedItalic", "embedBold", "embedBoldItalic"]
    private static let list = "embedded-fonts.json"

    static func load(_ folder: URL) -> EmbeddedFonts {
        (try? Data(contentsOf: folder.appendingPathComponent(list))).flatMap { try? JSONDecoder().decode(EmbeddedFonts.self, from: $0) } ?? EmbeddedFonts()
    }

    /// Copies the fonts of a Word or PowerPoint file into `folder`. A font that cannot be read is skipped.
    static func extract(_ file: URL, into folder: URL) {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe), let zip = try? ZipArchive(data: data) else { return }
        var out = EmbeddedFonts()
        func add(_ family: String, _ slot: Int, _ part: String, _ key: String, _ raw: Data) {
            guard isFont(raw), out.fonts.count < 200 else { return }
            let name = "font-\(out.fonts.count).\(raw.prefix(4) == Data("OTTO".utf8) ? "otf" : "ttf")"
            let dir = folder.appendingPathComponent("fonts")
            guard (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
                  (try? raw.write(to: dir.appendingPathComponent(name))) != nil else { return }
            out.fonts.append(Font(family: family, slot: slot, part: part, file: "fonts/" + name, key: key))
        }
        if let table = xml(zip.file("word/fontTable.xml")) {
            let rels = relations(zip.file("word/_rels/fontTable.xml.rels"))
            for f in table.rootElement()?.children?.compactMap({ $0 as? XMLElement }) ?? [] where f.localName == "font" {
                guard let family = f.attribute(forName: "w:name")?.stringValue else { continue }
                for case let e as XMLElement in f.children ?? [] {
                    guard let slot = styles.firstIndex(of: e.localName ?? ""), let id = e.attribute(forName: "r:id")?.stringValue, let target = rels[id] else { continue }
                    let part = "word/" + target, key = e.attribute(forName: "w:fontKey")?.stringValue ?? ""
                    if let d = zip.file(part) { add(family, slot, target, key, clear(d, key)) }
                }
            }
        }
        if let show = xml(zip.file("ppt/presentation.xml")), let list = try? show.nodes(forXPath: "//*[local-name()='embeddedFont']") {
            let rels = relations(zip.file("ppt/_rels/presentation.xml.rels"))
            for case let f as XMLElement in list {
                let parts = f.children?.compactMap { $0 as? XMLElement } ?? []
                guard let family = parts.first(where: { $0.localName == "font" })?.attribute(forName: "typeface")?.stringValue else { continue }
                for e in parts {
                    guard let slot = ["regular", "italic", "bold", "boldItalic"].firstIndex(of: e.localName ?? ""), let id = e.attribute(forName: "r:id")?.stringValue, let target = rels[id],
                          let d = zip.file("ppt/" + target), let raw = unwrap(d) else { continue }
                    add(family, slot, target, "", raw)
                }
            }
        }
        if !out.fonts.isEmpty { try? JSONEncoder().encode(out).write(to: folder.appendingPathComponent(list)) }
    }

    /// Puts the fonts back into a Word file that was just written.
    static func restore(from folder: URL, into file: URL) throws {
        let all = load(folder).fonts.filter { !$0.part.isEmpty }
        guard !all.isEmpty, file.pathExtension.lowercased() == "docx", let zip = try? ZipArchive(data: Data(contentsOf: file)),
              let table = xml(zip.file("word/fontTable.xml")), let root = table.rootElement(), let types = xml(zip.file("[Content_Types].xml")), let typeRoot = types.rootElement() else { return }
        let rels = xml(zip.file("word/_rels/fontTable.xml.rels")) ?? XMLDocument(rootElement: XMLElement(name: "Relationships", uri: nil))
        if rels.rootElement()?.attribute(forName: "xmlns") == nil, rels.rootElement()?.namespaces?.isEmpty ?? true { rels.rootElement()?.addNamespace(XMLNode.namespace(withName: "", stringValue: "http://schemas.openxmlformats.org/package/2006/relationships") as! XMLNode) }
        if root.resolveNamespace(forName: "r:id") == nil { root.addNamespace(XMLNode.namespace(withName: "r", stringValue: "http://schemas.openxmlformats.org/officeDocument/2006/relationships") as! XMLNode) }
        for (family, fonts) in Dictionary(grouping: all, by: \.family) {
            let old = root.children?.compactMap { $0 as? XMLElement }.first { $0.attribute(forName: "w:name")?.stringValue == family }
            let node = old ?? XMLElement(name: "w:font")
            if old == nil { node.addAttribute(XMLNode.attribute(withName: "w:name", stringValue: family) as! XMLNode); root.addChild(node) }
            if node.children?.contains(where: { $0.localName?.hasPrefix("embed") == true }) == true { continue }
            // The order the format asks for: regular, bold, italic, bold italic.
            for f in fonts.sorted(by: { [0, 2, 1, 3][$0.slot] < [0, 2, 1, 3][$1.slot] }) {
                guard let raw = try? Data(contentsOf: folder.appendingPathComponent(f.file)) else { continue }
                let id = "rIdFont\(f.file.filter(\.isNumber))", e = XMLElement(name: "w:" + styles[f.slot])
                e.addAttribute(XMLNode.attribute(withName: "r:id", stringValue: id) as! XMLNode)
                if !f.key.isEmpty { e.addAttribute(XMLNode.attribute(withName: "w:fontKey", stringValue: f.key) as! XMLNode) }
                node.addChild(e)
                let r = XMLElement(name: "Relationship")
                for (k, v) in [("Id", id), ("Type", "http://schemas.openxmlformats.org/officeDocument/2006/relationships/font"), ("Target", f.part)] { r.addAttribute(XMLNode.attribute(withName: k, stringValue: v) as! XMLNode) }
                rels.rootElement()?.addChild(r); zip.add("word/" + f.part, clear(raw, f.key))
                let ext = (f.part as NSString).pathExtension
                if typeRoot.children?.contains(where: { ($0 as? XMLElement)?.attribute(forName: "Extension")?.stringValue?.lowercased() == ext.lowercased() }) != true {
                    let t = XMLElement(name: "Default")
                    t.addAttribute(XMLNode.attribute(withName: "Extension", stringValue: ext) as! XMLNode)
                    t.addAttribute(XMLNode.attribute(withName: "ContentType", stringValue: ext == "odttf" ? "application/vnd.openxmlformats-officedocument.obfuscatedFont" : "application/x-font-ttf") as! XMLNode)
                    typeRoot.insertChild(t, at: 0)
                }
            }
        }
        zip.add("word/fontTable.xml", table.xmlData); zip.add("word/_rels/fontTable.xml.rels", rels.xmlData); zip.add("[Content_Types].xml", types.xmlData)
        try zip.serialized().write(to: file)
    }

    /// Word scrambles the first 32 bytes with a key it stores beside them. Doing it again undoes it.
    static func clear(_ d: Data, _ key: String) -> Data {
        let hex = Array(key.filter(\.isHexDigit)), bytes = stride(from: 0, to: hex.count - 1, by: 2).compactMap { UInt8(String(hex[$0...($0 + 1)]), radix: 16) }
        guard bytes.count == 16, d.count >= 32, bytes.contains(where: { $0 != 0 }) else { return d }
        var out = Data(d); for i in 0..<32 { out[i] ^= bytes[15 - i % 16] }
        return out
    }
    /// PowerPoint wraps fonts in an EOT header. Compressed ones are not supported.
    private static func unwrap(_ d: Data) -> Data? {
        let b = Data(d); if isFont(b) { return b }
        guard b.count > 36 else { return nil }
        func u32(_ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 | Int(b[o + 2]) << 16 | Int(b[o + 3]) << 24 }
        let size = u32(4), flags = u32(12)
        guard size > 0, size < b.count, flags & 4 == 0 else { return nil }
        var raw = b.subdata(in: (b.count - size)..<b.count)
        if flags & 0x1000_0000 != 0 { for i in raw.indices { raw[i] ^= 0x50 } }
        return raw
    }
    private static func isFont(_ d: Data) -> Bool { [Data([0, 1, 0, 0]), Data("OTTO".utf8), Data("true".utf8), Data("ttcf".utf8)].contains(Data(d.prefix(4))) }
    private static func xml(_ d: Data?) -> XMLDocument? { d.flatMap { try? XMLDocument(data: $0, options: [.nodePreserveAll, .nodeLoadExternalEntitiesNever]) } }
    private static func relations(_ d: Data?) -> [String: String] {
        var out: [String: String] = [:]
        for case let r as XMLElement in xml(d)?.rootElement()?.children ?? [] {
            guard let id = r.attribute(forName: "Id")?.stringValue, let t = r.attribute(forName: "Target")?.stringValue, r.attribute(forName: "TargetMode")?.stringValue != "External", !t.contains("..") else { continue }
            out[id] = t.hasPrefix("/word/") ? String(t.dropFirst(6)) : t.hasPrefix("/ppt/") ? String(t.dropFirst(5)) : t
        }
        return out
    }
}
