// Draws the app icon: a quill writing on a sheet of paper.
import AppKit
let out = CommandLine.arguments[1]
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a) }
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

func draw(_ c: CGContext, small: Bool) {
    func fade(_ colors: [CGColor], _ a: CGPoint, _ b: CGPoint) { c.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]) }
    func shadow(_ y: CGFloat, _ blur: CGFloat, _ a: CGFloat) { c.setShadow(offset: CGSize(width: 0, height: y), blur: blur, color: CGColor(gray: 0, alpha: a)) }

    // Background tile
    c.saveGState(); c.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 190, cornerHeight: 190, transform: nil)); c.clip()
    fade([rgb(0x3E8BFF), rgb(0x1B3FA8)], P(512, 924), P(512, 100))

    // Paper
    c.saveGState(); c.translateBy(x: 470, y: 480); c.rotate(by: 0.07)
    let sheet = CGPath(roundedRect: CGRect(x: -225, y: -285, width: 450, height: 570), cornerWidth: 34, cornerHeight: 34, transform: nil)
    c.saveGState(); shadow(-14, 40, 0.35); c.addPath(sheet); c.setFillColor(rgb(0xFFFFFF)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(sheet); c.clip(); fade([rgb(0xFFFFFF), rgb(0xE9EEF8)], P(0, 285), P(0, -285)); c.restoreGState()
    c.setFillColor(rgb(0xB9C6DE))
    for (y, w) in small ? [(170, 300), (50, 230)] : [(185, 310), (115, 310), (45, 230), (-25, 150)] {
        c.addPath(CGPath(roundedRect: CGRect(x: -165, y: y, width: w, height: small ? 46 : 26), cornerWidth: small ? 23 : 13, cornerHeight: small ? 23 : 13, transform: nil))
    }
    c.fillPath(); c.restoreGState()

    // Ink line the quill has just written
    let ink = CGMutablePath(); ink.move(to: P(318, 318)); ink.addCurve(to: P(455, 322), control1: P(352, 372), control2: P(395, 268))
    c.addPath(ink); c.setStrokeColor(rgb(0x17275C)); c.setLineWidth(small ? 30 : 17); c.setLineCap(.round); c.strokePath()

    // Feather
    let vane = CGMutablePath(); vane.move(to: P(560, 440))
    vane.addCurve(to: P(560, 660), control1: P(505, 500), control2: P(510, 590))
    if !small { vane.addLine(to: P(588, 655)); vane.addLine(to: P(572, 700)) }
    vane.addCurve(to: P(872, 872), control1: P(630, 800), control2: P(740, 868))
    vane.addCurve(to: P(790, 640), control1: P(880, 790), control2: P(850, 700))
    if !small { vane.addLine(to: P(752, 640)); vane.addLine(to: P(762, 606)) }
    vane.addCurve(to: P(560, 440), control1: P(705, 535), control2: P(640, 480)); vane.closeSubpath()
    c.saveGState(); shadow(-12, 30, 0.35); c.addPath(vane); c.setFillColor(rgb(0xFF9A3D)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(vane); c.clip(); fade([rgb(0xFFD166), rgb(0xF2613F)], P(850, 880), P(540, 440))
    if !small {   // barbs
        c.setStrokeColor(rgb(0xFFFFFF, 0.28)); c.setLineWidth(5)
        for i in 0..<9 { let t = CGFloat(i) / 9, x = 575 + 250 * t, y = 480 + 330 * t
            c.move(to: P(x, y)); c.addQuadCurve(to: P(x - 90, y + 110), control: P(x - 20, y + 75)); c.move(to: P(x, y)); c.addQuadCurve(to: P(x + 130, y + 65), control: P(x + 75, y + 20)) }
        c.strokePath()
    }
    c.restoreGState()

    // Shaft and nib
    let shaft = CGMutablePath(); shaft.move(to: P(500, 372)); shaft.addCurve(to: P(838, 838), control1: P(580, 480), control2: P(720, 640))
    c.addPath(shaft); c.setStrokeColor(rgb(0xFFF4DC)); c.setLineWidth(small ? 30 : 17); c.strokePath()
    let nib = CGMutablePath(); nib.move(to: P(452, 318)); nib.addCurve(to: P(484, 398), control1: P(456, 350), control2: P(466, 380)); nib.addLine(to: P(524, 368)); nib.addCurve(to: P(452, 318), control1: P(506, 346), control2: P(482, 328)); nib.closeSubpath()
    c.addPath(nib); c.setFillColor(rgb(0x17275C)); c.fillPath()
    c.restoreGState()
}
func icon(_ px: Int) -> Data {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high; c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024); draw(c, small: px <= 32)
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] { for k in [1, 2] { try! icon(s * k).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s)\(k == 2 ? "@2x" : "").png")) } }
