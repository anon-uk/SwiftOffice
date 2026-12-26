import CoreText
import Foundation

/// Lists installed fonts in the shape the engine expects:
/// [family, regular, face, italic, face, bold, face, boldItalic, face], where each
/// style is an index into `files`, or -1.
public final class FontCatalog {
    public private(set) var files: [String] = []
    private(set) var infos: [[Any]] = []
    /// ONLYOFFICE's font selection list (version 2, base64). The engine scores these entries
    /// to replace a font that a document names but this Mac does not have.
    private(set) var selection = ""

    /// Fonts shipped with the app. Set before `shared` is first used.
    nonisolated(unsafe) public static var bundled: URL?
    /// Metric-compatible stand-ins, used only when the Microsoft font is not installed.
    /// The first two have the same letter widths as the originals. The rest are the nearest fonts every Mac has.
    static let standIns = ["Calibri": "Carlito", "Cambria": "Caladea", "Calibri Light": "Calibri", "Aptos": "Avenir Next", "Aptos Display": "Aptos", "Aptos Narrow": "Avenir Next Condensed", "Aptos Serif": "Charter", "Aptos Mono": "Menlo",
        "Segoe UI": "Helvetica Neue", "Segoe UI Light": "Helvetica Neue", "Segoe UI Semibold": "Helvetica Neue", "Segoe Print": "Noteworthy", "Segoe Script": "Bradley Hand", "Candara": "Optima", "Corbel": "Avenir", "Constantia": "Charter", "Consolas": "Menlo",
        "Cambria Math": "STIX Two Math", "Garamond": "Cochin", "Century Gothic": "Avenir", "Tw Cen MT": "Futura", "Gill Sans MT": "Gill Sans", "Gill Sans MT Condensed": "Gill Sans", "Book Antiqua": "Palatino", "Palatino Linotype": "Palatino", "Bookman Old Style": "Charter",
        "Century Schoolbook": "Charter", "Century": "Charter", "Franklin Gothic Book": "Helvetica Neue", "Franklin Gothic Medium": "Helvetica Neue", "Franklin Gothic Demi": "Helvetica Neue", "News Gothic MT": "Helvetica Neue", "Baskerville Old Face": "Baskerville", "Perpetua": "Baskerville",
        "Goudy Old Style": "Cochin", "Bell MT": "Bodoni 72", "Calisto MT": "Charter", "Rockwell Extra Bold": "Rockwell", "Rockwell Condensed": "Rockwell", "Lucida Console": "Monaco", "Lucida Sans Unicode": "Lucida Grande", "Lucida Sans": "Lucida Grande", "Lucida Sans Typewriter": "Monaco",
        "Monotype Corsiva": "Apple Chancery", "Lucida Handwriting": "Bradley Hand", "Lucida Calligraphy": "Apple Chancery", "Edwardian Script ITC": "Snell Roundhand", "Mistral": "Bradley Hand", "Copperplate Gothic Bold": "Copperplate", "Cooper Black": "Chalkboard SE", "Haettenschweiler": "Impact", "Stencil": "Impact",
        "MS Gothic": "Hiragino Sans", "MS PGothic": "Hiragino Sans", "Meiryo": "Hiragino Sans", "Yu Gothic": "Hiragino Sans", "MS Mincho": "Hiragino Mincho ProN", "MS PMincho": "Hiragino Mincho ProN", "Yu Mincho": "Hiragino Mincho ProN",
        "SimSun": "Songti SC", "NSimSun": "Songti SC", "SimHei": "Heiti SC", "KaiTi": "Kaiti SC", "FangSong": "STFangsong", "Microsoft YaHei": "PingFang SC", "DengXian": "PingFang SC", "Microsoft JhengHei": "PingFang TC", "MingLiU": "Songti TC", "PMingLiU": "Songti TC",
        "Malgun Gothic": "Apple SD Gothic Neo", "Gulim": "Apple SD Gothic Neo", "Dotum": "Apple SD Gothic Neo", "Batang": "AppleMyungjo"]
    /// Fonts inside an installed copy of Microsoft Office. They are used where they are, never copied.
    nonisolated(unsafe) public static var useOffice = true
    public static let office: String? = ["Word", "Excel", "PowerPoint"].map { "/Applications/Microsoft \($0).app/Contents/Resources/DFonts" }.first { FileManager.default.fileExists(atPath: $0) }
    /// Where the list of fonts is kept between launches. Without it every font is opened each time.
    nonisolated(unsafe) public static var cache: URL?
    /// Rendering aliases are not installed font families. Keep them for opening Office
    /// files with their original names, but never advertise them in the font picker.
    public private(set) var substitutions: [String: String] = [:]
    public var names: [String] { families.keys.filter { !$0.hasPrefix(".") && substitutions[$0] == nil }.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending } }

    public static let shared = FontCatalog()
    /// The glyph and how wide it is beside the usual one, for a digit in another style: OpenType's onum, lnum, pnum and tnum. Nil when the font has none.
    func figure(_ family: String, _ slot: Int, _ digit: String, _ features: [String]) -> [Double]? {
        guard let faces = families[family] ?? Self.standIns[family].flatMap({ families[$0] }), let f = (faces.indices.contains(slot) ? faces[slot] : nil) ?? faces.compactMap({ $0 }).first, files.indices.contains(f.file), let all = CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: files[f.file]) as CFURL) as? [CTFontDescriptor], all.indices.contains(f.index) else { return nil }
        func shape(_ tags: [String]) -> (CGGlyph, Double)? {
            let d = tags.isEmpty ? all[f.index] : CTFontDescriptorCreateCopyWithAttributes(all[f.index], [kCTFontFeatureSettingsAttribute: tags.map { [kCTFontOpenTypeFeatureTag: $0, kCTFontOpenTypeFeatureValue: 1] as [CFString: Any] }] as CFDictionary)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: digit, attributes: [kCTFontAttributeName as NSAttributedString.Key: CTFontCreateWithFontDescriptor(d, 1000, nil)])); guard let r = (CTLineGetGlyphRuns(line) as? [CTRun])?.first, CTRunGetGlyphCount(r) == 1 else { return nil }
            var g = CGGlyph(0); CTRunGetGlyphs(r, CFRange(location: 0, length: 1), &g); return (g, CTLineGetTypographicBounds(line, nil, nil, nil))
        }
        guard let a = shape([]), let b = shape(features), a.0 != b.0, a.1 > 0 else { return nil }; return [Double(b.0), b.1 / a.1]
    }

    private struct Face { var file: Int; var index: Int; var score: Double; var descriptor: CTFontDescriptor? }
    private var families: [String: [Face?]] = [:]

    /// The installed fonts plus the ones a document carries. Installed fonts win, as in Word.
    init(_ base: FontCatalog, _ embedded: EmbeddedFonts, in folder: URL) {
        files = base.files; substitutions = base.substitutions; families = base.families.mapValues { $0.map { f in f.map { Face(file: $0.file, index: $0.index, score: 0, descriptor: nil) } } }
        let taken = Set(base.families.keys)
        for f in embedded.fonts where !taken.contains(f.family) {
            let path = folder.appendingPathComponent(f.file).path
            guard let d = (CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: path) as CFURL) as? [CTFontDescriptor])?.first else { continue }
            var faces = families[f.family] ?? [nil, nil, nil, nil]
            faces[f.slot] = Face(file: files.count, index: 0, score: 0, descriptor: d)
            files.append(path); families[f.family] = faces
        }
        finish()
        // Join the installed fonts' records to this document's.
        if let a = Data(base64Encoded: base.selection), let b = Data(base64Encoded: selection), a.count >= 4, b.count >= 4 {
            func n(_ d: Data) -> Int32 { d.prefix(4).enumerated().reduce(0) { $0 | Int32($1.element) << (8 * $1.offset) } }
            selection = (withUnsafeBytes(of: (n(a) + n(b)).littleEndian) { Data($0) } + a.dropFirst(4) + b.dropFirst(4)).base64EncodedString()
        }
    }

    init() {
        if restore() { return }
        let fm = FileManager.default
        let roots = ["/System/Library/Fonts", "/Library/Fonts", NSHomeDirectory() + "/Library/Fonts"]
            + (Self.bundled.map { [$0.path] } ?? []) + (Self.useOffice ? [Self.office].compactMap { $0 } : [])
        for root in roots {
            guard let walk = fm.enumerator(atPath: root) else { continue }
            for case let rel as String in walk where ["ttf", "ttc", "otf"].contains((rel as NSString).pathExtension.lowercased()) {
                let path = root + "/" + rel
                guard let descs = CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: path) as CFURL) as? [CTFontDescriptor]
                else { continue }
                var fileIndex = -1
                for (i, d) in descs.enumerated() {
                    guard let family = CTFontDescriptorCopyAttribute(d, kCTFontFamilyNameAttribute) as? String,
                          !family.hasPrefix("."),
                          let traits = CTFontDescriptorCopyAttribute(d, kCTFontTraitsAttribute) as? [CFString: Any]
                    else { continue }
                    let weight = traits[kCTFontWeightTrait] as? Double ?? 0
                    let width = traits[kCTFontWidthTrait] as? Double ?? 0
                    let sym = CTFontSymbolicTraits(rawValue: (traits[kCTFontSymbolicTrait] as? NSNumber)?.uint32Value ?? 0)
                    let bold = weight >= 0.3, italic = sym.contains(.traitItalic)
                    if fileIndex < 0 { fileIndex = files.count; files.append(path) }
                    let slot = (italic ? 1 : 0) + (bold ? 2 : 0)
                    let score = abs(weight - (bold ? 0.4 : 0)) + abs(width) * 2
                    var f = families[family] ?? [nil, nil, nil, nil]
                    // Word's codes, such as F0B7 for a bullet, are only in Office's own Symbol font.
                    if f[slot] == nil || score < f[slot]!.score || (family == "Symbol" && root == Self.office) { f[slot] = Face(file: fileIndex, index: i, score: score, descriptor: d) }
                    families[family] = f
                    // Light, semibold and other weights are families of their own in Office: Calibri Light, Aptos SemiBold.
                    if let style = (CTFontDescriptorCopyAttribute(d, kCTFontStyleNameAttribute) as? String)?.replacingOccurrences(of: "Italic", with: "").replacingOccurrences(of: "Oblique", with: "").trimmingCharacters(in: .whitespaces),
                       !["", "Regular", "Bold", "Roman", "Book", "Plain", "Normal"].contains(style), !family.hasSuffix(style) {
                        let own = family + " " + style; var w = families[own] ?? [nil, nil, nil, nil]
                        if w[italic ? 1 : 0] == nil { w[italic ? 1 : 0] = Face(file: fileIndex, index: i, score: 0, descriptor: d); families[own] = w }
                    }
                }
            }
        }
        // Resolve chains against real families only, independent of dictionary traversal
        // order (e.g. Calibri Light -> Calibri -> Carlito). Guard against alias cycles.
        let installed = Set(families.keys)
        for (name, first) in Self.standIns where !installed.contains(name) {
            var other = first, seen: Set<String> = [name]
            while !installed.contains(other), seen.insert(other).inserted, let next = Self.standIns[other] { other = next }
            guard installed.contains(other), let faces = families[other] else { continue }
            substitutions[name] = other; families[name] = faces
        }
        finish(); keep()
    }

    // MARK: kept list
    private struct Kept: Codable { var stamp: String, files: [String], families: [String: [[Double]]], selection: String, substitutions: [String: String] }
    /// Changes whenever a font folder does, so a new font is noticed.
    private static var stamp: String {
        let fm = FileManager.default
        func date(_ p: String) -> Double { ((try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0 }
        let dirs = ["/System/Library/Fonts", "/System/Library/Fonts/Supplemental", "/Library/Fonts", NSHomeDirectory() + "/Library/Fonts"] + [bundled?.path, useOffice ? office : nil].compactMap { $0 }
        return "6 " + ProcessInfo.processInfo.operatingSystemVersionString + dirs.map { " \($0) \(date($0)) \((try? fm.contentsOfDirectory(atPath: $0).count) ?? 0)" }.joined()
    }
    private func restore() -> Bool {
        guard let u = Self.cache, let d = try? Data(contentsOf: u), let k = try? PropertyListDecoder().decode(Kept.self, from: d), k.stamp == Self.stamp else { return false }
        files = k.files; selection = k.selection; substitutions = k.substitutions
        families = k.families.mapValues { $0.map { $0.count == 2 ? Face(file: Int($0[0]), index: Int($0[1]), score: 0, descriptor: nil) : nil } }
        infos = Self.table(families); return true
    }
    private func keep() {
        guard let u = Self.cache else { return }
        let k = Kept(stamp: Self.stamp, files: files, families: families.mapValues { $0.map { f in f.map { [Double($0.file), Double($0.index)] } ?? [] } }, selection: selection, substitutions: substitutions)
        let e = PropertyListEncoder(); e.outputFormat = .binary
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try? e.encode(k).write(to: u, options: .atomic)
    }
    private static func table(_ f: [String: [Face?]]) -> [[Any]] { f.sorted { $0.key < $1.key }.map { name, f in [name] + f.flatMap { [$0?.file ?? -1, $0?.index ?? -1] as [Any] } } }
    private func finish() {
        infos = Self.table(families)
        var out = Data(), count: Int32 = 0
        for (name, f) in families.sorted(by: { $0.key < $1.key }) {
            for (slot, face) in f.enumerated() {
                guard let face, let d = face.descriptor else { continue }
                out.append(Self.record(name, path: files[face.file], index: face.index, italic: slot & 1 != 0, bold: slot & 2 != 0, d))
                count += 1
            }
        }
        selection = (withUnsafeBytes(of: count.littleEndian) { Data($0) } + out).base64EncodedString()
    }

    private static func record(_ name: String, path: String, index: Int, italic: Bool, bold: Bool, _ d: CTFontDescriptor) -> Data {
        let font = CTFontCreateWithFontDescriptor(d, 0, nil)
        let os2 = CTFontCopyTable(font, CTFontTableTag(kCTFontTableOS2), []) as Data? ?? Data()
        func u16(_ at: Int) -> UInt16 { at + 2 <= os2.count ? UInt16(os2[os2.startIndex + at]) << 8 | UInt16(os2[os2.startIndex + at + 1]) : 0 }
        func u32(_ at: Int) -> UInt32 { UInt32(u16(at)) << 16 | UInt32(u16(at + 2)) }
        let em = 1000 / Double(max(CTFontGetUnitsPerEm(font), 1))
        func metric(_ at: Int) -> Int16 { Int16(clamping: Int(Double(Int16(bitPattern: u16(at))) * em)) }
        var b = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { b.append(contentsOf: $0) } }
        func put(_ s: String) { let u = Data(s.utf8); put(Int32(u.count)); b.append(u) }
        let version = u16(0)
        put(name); put(Int32(0)); put(path); put(Int32(index))
        put(Int32(italic ? 1 : 0)); put(Int32(bold ? 1 : 0))
        put(Int32(CTFontGetSymbolicTraits(font).contains(.traitMonoSpace) ? 1 : 0))
        put(Int32(10)); b.append(contentsOf: (0..<10).map { 32 + $0 < os2.count ? os2[os2.startIndex + 32 + $0] : 0 })
        for at in [42, 46, 50, 54] { put(u32(at)) }                       // Unicode ranges
        put(version >= 1 ? u32(78) : 0); put(version >= 1 ? u32(82) : 0)  // code page ranges
        put(u16(4)); put(u16(6)); put(u16(30))                            // weight, width, family class
        put(Int16(1))                                                     // TrueType or OpenType outlines
        for at in [2, 68, 70, 72] { put(metric(at)) }                     // average width, ascent, descent, line gap
        put(version >= 2 ? metric(86) : 0); put(version >= 2 ? metric(88) : 0)   // x-height, cap height
        put(u16(8))                                                       // embedding rights
        return withUnsafeBytes(of: Int32(b.count + 4).littleEndian) { Data($0) } + b
    }
}
