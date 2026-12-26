import CoreGraphics
import CoreText
import EngineHost
import Foundation
import ImageIO

public struct RGBA: Equatable {
    public var r, g, b, a: Float   // 0...1, not premultiplied
}

public struct Gradient {
    public var radial: Bool
    public var start: CGPoint, end: CGPoint   // brush space
    public var r0: CGFloat, r1: CGFloat
    public var stops: [(position: CGFloat, color: RGBA)]
    public var transform: CGAffineTransform   // brush space to page
}

public enum Paint {
    case color(RGBA)
    case gradient(Gradient)
    case image(String, alpha: Float, tiled: Bool)
}

public final class PageFont {
    public let font: CTFont            // size is in millimetres
    public let id: Int
    public let bold: Bool
    static var nextID = 0
    init(font: CTFont, bold: Bool) { self.font = font; self.bold = bold; id = Self.nextID; Self.nextID += 1 }
}

/// What a renderer implements. Coordinates are page millimetres with y pointing down.
public protocol PageCanvas: AnyObject {
    func fill(_ path: CGPath, _ paint: Paint)
    /// A table or cell border. Renderers keep it at least one device pixel thick and pixel aligned.
    func line(_ rect: CGRect, vertical: Bool, _ color: RGBA)
    func glyph(_ font: PageFont, _ glyph: CGGlyph, _ transform: CGAffineTransform, _ color: RGBA)
    func image(_ name: String, _ unitTransform: CGAffineTransform, crop: CGRect, alpha: Float)
    func pushClip(_ path: CGPath)
    func popClip(_ count: Int)
}

/// Finds the fonts and pictures that a display list names.
public final class PageResources {
    let id = UUID()
    public var images: [String: Data] = [:]
    public var fontBlobs: [String: Data] = [:]
    /// Folder holding the open document's media. Only files inside it are ever read.
    public var mediaDirectory: URL?
    private var fonts: [String: PageFont] = [:]
    private var decoded: [String: CGImage] = [:]

    public init() {}

    func font(file: String, face: Int, size: Double, bold: Bool, italic: Bool) -> PageFont {
        let key = "\(file)|\(face)|\(size)|\(bold)|\(italic)"
        if let f = fonts[key] { return f }
        var descriptor: CTFontDescriptor?
        if let blob = fontBlobs[file] { descriptor = CTFontManagerCreateFontDescriptorFromData(blob as CFData) }
        else if let all = CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: file) as CFURL) as? [CTFontDescriptor] {
            descriptor = all.indices.contains(face) ? all[face] : all.first
        }
        let mm = CGFloat(size * 25.4 / 72)
        var skew = CGAffineTransform(a: 1, b: 0, c: italic ? 0.2126 : 0, d: 1, tx: 0, ty: 0)
        let ct = descriptor.map { CTFontCreateWithFontDescriptor($0, mm, &skew) } ?? CTFontCreateWithName("Arial" as CFString, mm, &skew)
        let f = PageFont(font: ct, bold: bold)
        fonts[key] = f
        return f
    }

    /// The 48 pattern fills: the engine sends 8 by 8 dots as RGBA bytes. Drawn larger here, so they stay crisp when zoomed.
    private static let hatch = "data:onlyoffice_hatch,", dot = 8
    private static func pattern(_ name: String) -> CGImage? {
        guard let d = Data(base64Encoded: String(name.dropFirst(hatch.count))), d.count == 256 else { return nil }
        let b = [UInt8](d), n = 8 * dot; var out = [UInt8](repeating: 0, count: n * n * 4)
        for y in 0..<n { for x in 0..<n { let s = ((y / dot) * 8 + x / dot) * 4, t = (y * n + x) * 4, a = Int(b[s + 3]); for k in 0..<3 { out[t + k] = UInt8(Int(b[s + k]) * a / 255) }; out[t + 3] = b[s + 3] } }
        return CGDataProvider(data: Data(out) as CFData).flatMap { CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent) }
    }
    public static func patternImage(_ name: String) -> CGImage? { pattern(name) }
    /// How large one tile of a picture is on the page.
    func tile(_ name: String, _ i: CGImage) -> CGSize { let k = 25.4 / 96 / (name.hasPrefix(Self.hatch) ? CGFloat(Self.dot) : 1); return CGSize(width: CGFloat(i.width) * k, height: CGFloat(i.height) * k) }
    /// Pictures made here, such as shadows. The oldest go first when there are many.
    private var made: [String] = []
    func has(_ name: String) -> Bool { decoded[name] != nil }
    func put(_ name: String, _ i: CGImage) { decoded[name] = i; made.append(name); if made.count > 160 { decoded[made.removeFirst()] = nil } }

    public func image(_ name: String) -> CGImage? {
        if let i = decoded[name] { return i }
        if name.hasPrefix(Self.hatch) { let i = Self.pattern(name); decoded[name] = i; return i }
        var data = images[name]
        if data == nil, let dir = mediaDirectory {
            let root = dir.standardizedFileURL.resolvingSymlinksInPath().path + "/"
            for candidate in [name, "media/" + (name as NSString).lastPathComponent] {
                let url = dir.appendingPathComponent(candidate).standardizedFileURL.resolvingSymlinksInPath()
                if url.path.hasPrefix(root), let d = try? Data(contentsOf: url) { data = d; break }
            }
        }
        guard let data, let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        decoded[name] = img
        return img
    }
}
