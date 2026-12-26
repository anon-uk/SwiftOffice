import SwiftUI

/// Simple pictures drawn for SwiftOffice, on a grid of 24 by 24. Each is made of a few outlines; one inside another cuts a hole.
enum Icons {
    static let groups: [(String, [(String, String)])] = [
        ("People", [("Person", "o12,7,4 M4,21C4,15 8,13 12,13C16,13 20,15 20,21Z"), ("Team", "o7,9,3 o17,9,3 M1,20C1,15 4,13.5 7,13.5C10,13.5 13,15 13,20Z M14.2,20L23,20C23,15 20,13.5 17,13.5C15.6,13.5 14.4,13.8 13.4,14.5C14.3,16 14.6,17.8 14.2,20Z"), ("Heart", "M12,21C5,15.5 2,12 2,8C2,5 4.2,3 7,3C9,3 11,4 12,6C13,4 15,3 17,3C19.8,3 22,5 22,8C22,12 19,15.5 12,21Z"), ("Smile", "o12,12,10 -o8.5,9.5,1.4 -o15.5,9.5,1.4 M6.5,14L8,14C9,17 15,17 16,14L17.5,14C16.5,19.5 7.5,19.5 6.5,14Z!"), ("Speech", "M3,4L21,4L21,16L11,16L6,21L6,16L3,16Z"), ("Handshake", "M1,7L6,5L12,8L18,5L23,7L23,15L19,16L13,21L11,21L5,16L1,15Z -M8,10.5L12,9.2L17,13.5L15.8,15L11.5,11.8L9,12.8Z")]),
        ("Arrows", [("Right", "M2,9L13,9L13,4L22,12L13,20L13,15L2,15Z"), ("Left", "M22,9L11,9L11,4L2,12L11,20L11,15L22,15Z"), ("Up", "M9,22L9,11L4,11L12,2L20,11L15,11L15,22Z"), ("Down", "M9,2L9,13L4,13L12,22L20,13L15,13L15,2Z"), ("Return", "M20,4L20,14L9,14L9,19L2,12L9,5L9,10L16,10L16,4Z"), ("Chevron", "M7,2L17,12L7,22L4,19L11,12L4,5Z"), ("Expand", "M3,3L10,3L7.5,5.5L11,9L9,11L5.5,7.5L3,10Z M21,21L14,21L16.5,18.5L13,15L15,13L18.5,16.5L21,14Z"), ("Swap", "M2,8L15,8L15,4L22,9.5L2,9.5Z M22,16L9,16L9,20L2,14.5L22,14.5Z")]),
        ("Business", [("Briefcase", "M2,7L22,7L22,20L2,20Z M8,7L8,3L16,3L16,7L14,7L14,5L10,5L10,7Z -r10,12,4,3"), ("Chart", "r3,13,4,8 r10,8,4,13 r17,3,4,18"), ("Trend", "M2,18L9,11L13,15L19,8L16,5L23,5L23,12L20.5,9.5L13,18L9,14L4,20Z"), ("Target", "o12,12,10 -o12,12,7 o12,12,4.5 -o12,12,1.7"), ("Coin", "o12,12,10 -o12,12,8 o12,12,6 -M11,7.5L13,7.5L13,16.5L11,16.5Z"), ("Building", "r4,2,11,20 r15,9,6,13 -r6.5,5,2,2 -r10.5,5,2,2 -r6.5,9,2,2 -r10.5,9,2,2 -r6.5,13,2,2 -r10.5,13,2,2 -r17,12,2,2 -r17,16,2,2"), ("Calendar", "M2,5L22,5L22,21L2,21Z -r4,10,16,9 r6,2,2.5,5 r15.5,2,2.5,5 r6,12,3,3 r11,12,3,3"), ("Trophy", "M7,2L17,2L17,9C17,13 14.5,14.5 12,14.5C9.5,14.5 7,13 7,9Z r11,14,2,5 r7,19,10,3 M2,4L7,4L7,6L4,6C4,8 5,9.5 7,10L7,12C4,11.5 2,9 2,4Z M22,4L17,4L17,6L20,6C20,8 19,9.5 17,10L17,12C20,11.5 22,9 22,4Z")]),
        ("Tools", [("Check", "M9,20L2,13L5,10L9,14L19,3L22,6Z"), ("Cross", "M5,2L12,9L19,2L22,5L15,12L22,19L19,22L12,15L5,22L2,19L9,12L2,5Z"), ("Plus", "M9.5,2L14.5,2L14.5,9.5L22,9.5L22,14.5L14.5,14.5L14.5,22L9.5,22L9.5,14.5L2,14.5L2,9.5L9.5,9.5Z"), ("Gear", "M10,1L14,1L14.7,4.3L17,5.3L19.8,3.4L22,6.5L19.7,9L20.2,11.5L23,13L21.8,16.6L18.5,16.4L16.8,18.3L17.4,21.6L13.9,23L12,20.2L10,20.2L8,23L4.6,21.5L5.2,18.2L3.8,16.3L0.8,16L0.8,12.2L4,11.3L4.6,9L2.4,6.4L4.8,3.4L7.8,5L9.6,4.2Z -o12,12,4"), ("Magnifier", "o10,10,8 -o10,10,5.3 M15,17L17,15L23,21L21,23Z"), ("Lock", "r4,10,16,12 M7,10L7,7C7,0.5 17,0.5 17,7L17,10L14.5,10L14.5,7C14.5,4 9.5,4 9.5,7L9.5,10Z -o12,15,1.8 -r11.2,15.5,1.6,3.5"), ("Key", "o7,12,6 -o6.5,12,2.4 M12.5,10.5L23,10.5L23,16L20.5,16L20.5,13.5L18.5,13.5L18.5,16L16,16L16,13.5L12.5,13.5Z"), ("Pencil", "M3,21L4.5,15L16,3.5L20.5,8L9,19.5Z M17,2.5L18.5,1L23,5.5L21.5,7Z"), ("Bulb", "M12,1.5C7,1.5 4,5 4,9C4,12.5 7,14.5 8,17L16,17C17,14.5 20,12.5 20,9C20,5 17,1.5 12,1.5Z r8.5,18,7,1.8 r9.5,20.6,5,1.8"), ("Clock", "o12,12,10 -o12,12,7.6 M11,6.5L13,6.5L13,11.4L16.6,14L15.4,15.8L11,12.6Z"), ("Trash", "M4,7L20,7L18.5,22L5.5,22Z r3,4,18,2 r9,2,6,2.5 -r8.5,10,1.6,9 -r13.9,10,1.6,9")]),
        ("Places", [("Home", "M12,2L23,12L20,12L20,21L14.5,21L14.5,14L9.5,14L9.5,21L4,21L4,12L1,12Z"), ("Pin", "M12,1.5C7.5,1.5 4.5,5 4.5,9C4.5,14 12,22.5 12,22.5C12,22.5 19.5,14 19.5,9C19.5,5 16.5,1.5 12,1.5Z -o12,9,3"), ("Globe", "o12,12,10 -M11,4.2C9,5.5 8,8 7.8,11L4.1,11C4.5,7.5 7.3,4.7 11,4.2Z -M13,4.2C15,5.5 16,8 16.2,11L19.9,11C19.5,7.5 16.7,4.7 13,4.2Z! -M11,19.8C9,18.5 8,16 7.8,13L4.1,13C4.5,16.5 7.3,19.3 11,19.8Z! -M13,19.8C15,18.5 16,16 16.2,13L19.9,13C19.5,16.5 16.7,19.3 13,19.8Z"), ("Car", "M2,12L5,6L19,6L22,12L22,18L2,18Z -M6.3,8L17.7,8L19.5,12L4.5,12Z! o6.5,18.5,2.6 o17.5,18.5,2.6"), ("Plane", "M12,1C13.3,1 13.8,3 13.8,5L13.8,9L23,14.5L23,17L13.8,14L13.8,19L17,21.2L17,23L12,21.7L7,23L7,21.2L10.2,19L10.2,14L1,17L1,14.5L10.2,9L10.2,5C10.2,3 10.7,1 12,1Z"), ("Flag", "r4,2,2,20 M7,3L20,3L16.5,8L20,13L7,13Z")]),
        ("Technology", [("Laptop", "M4,4L20,4L20,16L4,16Z -r6,6,12,8 M1,17.5L23,17.5L21.5,20.5L2.5,20.5Z"), ("Phone", "M6,1.5L18,1.5L18,22.5L6,22.5Z -r7.8,4,8.4,14 -o12,20.2,1.1"), ("Cloud", "M7,19C3.5,19 1.5,17 1.5,14.2C1.5,11.5 3.5,9.8 5.8,9.6C6.4,6.5 9,4.5 12,4.5C15.3,4.5 17.7,6.7 18.2,9.7C20.8,9.9 22.5,11.8 22.5,14.3C22.5,17 20.4,19 17.5,19Z"), ("Envelope", "M2,5L22,5L12,13Z M2,7.3L12,15.3L22,7.3L22,19L2,19Z"), ("Camera", "M2,7L7,7L9,4L15,4L17,7L22,7L22,20L2,20Z -o12,13,4.4 o12,13,2.6"), ("Database", "M3,5C3,1.5 21,1.5 21,5L21,8C21,11.5 3,11.5 3,8Z M3,10.8C6,13.6 18,13.6 21,10.8L21,13.6C21,17 3,17 3,13.6Z M3,16.5C6,19.3 18,19.3 21,16.5L21,19.2C21,22.6 3,22.6 3,19.2Z"), ("Bolt", "M14,1L4,14L11,14L9,23L20,9L13,9Z"), ("Signal", "r2,16,4,6 r8,11,4,11 r14,6,4,16 r20,2,2.6,20")]),
        ("Nature", [("Sun", "o12,12,5.2 r11,0.8,2,4 r11,19.2,2,4 r0.8,11,4,2 r19.2,11,4,2 M3.4,4.8L4.8,3.4L7.6,6.2L6.2,7.6Z M16.4,17.8L17.8,16.4L20.6,19.2L19.2,20.6Z M19.2,3.4L20.6,4.8L17.8,7.6L16.4,6.2Z M6.2,16.4L7.6,17.8L4.8,20.6L3.4,19.2Z"), ("Moon", "M15,2C9,2.5 5,7 5,12.5C5,18.5 9.5,22.5 15,22.5C17.5,22.5 19.6,21.7 21,20.2C15,20 11,16.5 11,11.5C11,7.5 12.5,4 15,2Z"), ("Leaf", "M21,3C10,3 4,8 4,15C4,16.5 4.4,18 5,19L2.5,22L4.2,23.2L6.8,20.4C8,21 9.4,21.3 11,21.3C18,21.3 21,13 21,3Z"), ("Tree", "M12,1L19,9L16,9L21,16L13.5,16L13.5,22L10.5,22L10.5,16L3,16L8,9L5,9Z"), ("Drop", "M12,1.5C12,1.5 4.5,10.5 4.5,15.5C4.5,19.7 7.8,22.5 12,22.5C16.2,22.5 19.5,19.7 19.5,15.5C19.5,10.5 12,1.5 12,1.5Z"), ("Star", "M12,1.5L15,9L23,9.5L16.8,14.6L18.9,22.4L12,18L5.1,22.4L7.2,14.6L1,9.5L9,9Z"), ("Mountain", "M1,20L9,5L13,12.5L15.5,8.5L23,20Z")])]

    /// The outlines as M, L, C and Z with plain numbers. `o` is a circle, `r` a rectangle, a minus sign turns an outline round so that it cuts out.
    static func path(_ s: String) -> String {
        func n(_ v: Double) -> String { String((v * 1000).rounded() / 1000) }
        return s.split(separator: " ").reduce(into: [String]()) { out, w in // outlines are written without spaces except between points of curves
            out.append(String(w)) }.joined(separator: " ").replacingOccurrences(of: "!", with: "").components(separatedBy: " ").reduce(into: "") { out, w in
            let cut = w.hasPrefix("-") && w.count > 1 && !w.dropFirst().first!.isNumber, t = cut ? String(w.dropFirst()) : w, k = t.first ?? " ", v = t.dropFirst().split(separator: ",").compactMap { Double($0) }
            if k == "o", v.count == 3 {
                let (x, y, r) = (v[0], v[1], v[2]), c = r * 0.5523, a = [(x + r, y, x + r, y + c, x + c, y + r, x, y + r), (0, 0, x - c, y + r, x - r, y + c, x - r, y), (0, 0, x - r, y - c, x - c, y - r, x, y - r), (0, 0, x + c, y - r, x + r, y - c, x + r, y)]
                if !cut { out += "M\(n(x + r)) \(n(y))" + a.map { "C\(n($0.2)) \(n($0.3)) \(n($0.4)) \(n($0.5)) \(n($0.6)) \(n($0.7))" }.joined() + "Z " }
                else { out += "M\(n(x + r)) \(n(y))C\(n(x + r)) \(n(y - c)) \(n(x + c)) \(n(y - r)) \(n(x)) \(n(y - r))C\(n(x - c)) \(n(y - r)) \(n(x - r)) \(n(y - c)) \(n(x - r)) \(n(y))C\(n(x - r)) \(n(y + c)) \(n(x - c)) \(n(y + r)) \(n(x)) \(n(y + r))C\(n(x + c)) \(n(y + r)) \(n(x + r)) \(n(y + c)) \(n(x + r)) \(n(y))Z " }
            } else if k == "r", v.count == 4 {
                let (x, y, w, h) = (v[0], v[1], v[2], v[3]), p = [(x, y), (x + w, y), (x + w, y + h), (x, y + h)], q = cut ? [p[0], p[3], p[2], p[1]] : p
                out += "M\(n(q[0].0)) \(n(q[0].1))" + q.dropFirst().map { "L\(n($0.0)) \(n($0.1))" }.joined() + "Z "
            } else { out += t.replacingOccurrences(of: ",", with: " ") + " " }
        }
    }
    static func shape(_ s: String) -> Path {
        var p = Path(), i = path(s).replacingOccurrences(of: "([MLCZ])", with: " $1 ", options: .regularExpression).split(separator: " ")[...]
        func pt() -> CGPoint { let a = i.popFirst().flatMap { Double($0) } ?? 0, b = i.popFirst().flatMap { Double($0) } ?? 0; return CGPoint(x: a, y: b) }
        while let c = i.popFirst() { switch c { case "M": p.move(to: pt()); case "L": p.addLine(to: pt()); case "C": let a = pt(), b = pt(); p.addCurve(to: pt(), control1: a, control2: b); case "Z": p.closeSubpath(); default: break } }
        return p
    }
}
extension Dialogs { static func icons(_ w: EditorWindow) { show("Insert Icons", over: w.window) { IconDialog(window: w, done: $0) } } }
private struct IconDialog: View {
    @State private var picked: String?
    @State private var search = ""
    let window: EditorWindow, done: () -> Void
    private func ok() { if let p = picked, let i = Icons.groups.flatMap(\.1).first(where: { $0.0 == p }) { window.run("icon", ["name": i.0, "path": Icons.path(i.1), "color": [68, 114, 196]] as [String: Any]) }; done() }
    var body: some View {
        Frame(width: 560, ok: ok, cancel: done) { VStack(alignment: .leading, spacing: 10) {
            TextField("Search icons", text: $search)
            ScrollView { LazyVStack(alignment: .leading, spacing: 10) { ForEach(Icons.groups, id: \.0) { g, l in let l = l.filter { search.isEmpty || $0.0.localizedCaseInsensitiveContains(search) || g.localizedCaseInsensitiveContains(search) }
                if !l.isEmpty { Heading(g); LazyVGrid(columns: Array(repeating: GridItem(.fixed(54)), count: 8), spacing: 8) { ForEach(l, id: \.0) { n, s in
                    Button { picked = n } label: { Icons.shape(s).fill(.primary, style: FillStyle(eoFill: true)).frame(width: 24, height: 24).scaleEffect(1.25).frame(width: 46, height: 46).background { RoundedRectangle(cornerRadius: 6).fill(picked == n ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.05)) } }.buttonStyle(.plain).help(n).accessibilityLabel(n).accessibilityAddTraits(picked == n ? .isSelected : []) } } } } }.padding(4) }.frame(height: 330)
        } }
    }
}
