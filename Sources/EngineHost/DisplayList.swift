/// One page of drawing commands recorded by host.js. Lengths are in millimetres.
/// This is the boundary between the portable engine and each platform's renderer.
public struct DisplayList: Sendable {
    public let width: Double, height: Double
    public let ops: [Float]
    public let strings: [String]
    public init(width: Double, height: Double, ops: [Float], strings: [String]) { self.width = width; self.height = height; self.ops = ops; self.strings = strings }

    /// Opcodes; keep in step with OP in host.js.
    public enum Op: Int {
        case transform = 1, move, line, curve, close, begin, fill, stroke, brush, pen, dash, font, glyph, unicode,
             text, image, clipRect, clipPath, clipPop, hline, vline, fillRect, texture, gradient, layerBegin, layerEnd, effect, effectEnd
    }
}
