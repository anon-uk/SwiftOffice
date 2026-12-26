import AppKit
import EngineHost
import SwiftUI

/// What the presenter sees: the slide being shown, the next one, the notes and the time.
final class PresenterModel: ObservableObject {
    @Published var index = 0
    @Published var next: CGImage?
    @Published var now: CGImage?
    @Published var notes = ""
    @Published var started = Date()
    @Published var paused: TimeInterval?
    @Published var size = 18.0
    @Published var over = false
}
struct PresenterView: View {
    @ObservedObject var model: PresenterModel
    let count: Int, stage: Stage?, move: (Int) -> Void, end: () -> Void, blank: () -> Void
    var body: some View {
        HStack(spacing: 18) {
            VStack(spacing: 12) {
                HStack {
                    TimelineView(.periodic(from: .now, by: 1)) { t in let s = Int(model.paused ?? t.date.timeIntervalSince(model.started)); Text(String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)).font(.system(size: 22, weight: .medium)).monospacedDigit() }
                    Button(model.paused == nil ? "Pause Timer" : "Resume Timer", systemImage: model.paused == nil ? "pause.fill" : "play.fill") { if let p = model.paused { model.started = Date().addingTimeInterval(-p); model.paused = nil } else { model.paused = Date().timeIntervalSince(model.started) } }
                    Button("Reset Timer", systemImage: "arrow.counterclockwise") { model.started = Date(); if model.paused != nil { model.paused = 0 } }
                    Spacer(); Text(Date(), style: .time).font(.system(size: 18)).monospacedDigit().foregroundStyle(.secondary)
                }.labelStyle(.iconOnly).buttonStyle(.borderless).font(.system(size: 16))
                ZStack { Color.black; if let stage { StageHost(stage: stage) } else if let i = model.now { Image(decorative: i, scale: 1).resizable().scaledToFit() }; if model.over { Color.black; Text("End of slide show") } }.frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 4))
                HStack(spacing: 24) {
                    Button("Black Screen", systemImage: "rectangle.fill", action: blank); Button("Previous", systemImage: "chevron.left.circle") { move(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                    Text("Slide \(model.index + 1) of \(count)").font(.system(size: 15)).monospacedDigit()
                    Button("Next", systemImage: "chevron.right.circle") { move(1) }.keyboardShortcut(.rightArrow, modifiers: []); Button("End Show", systemImage: "xmark.circle", action: end).keyboardShortcut(.cancelAction)
                }.labelStyle(.iconOnly).buttonStyle(.borderless).font(.system(size: 26, weight: .light))
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Next Slide").foregroundStyle(.secondary)
                ZStack { Color.black; if let i = model.next { Image(decorative: i, scale: 1).resizable().scaledToFit() } else { Text("End of show").foregroundStyle(.secondary) } }.aspectRatio(16 / 9, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 4))
                HStack { Text("Notes").foregroundStyle(.secondary); Spacer(); Button("Smaller Text", systemImage: "textformat.size.smaller") { model.size = max(10, model.size - 2) }; Button("Larger Text", systemImage: "textformat.size.larger") { model.size = min(48, model.size + 2) } }.labelStyle(.iconOnly).buttonStyle(.borderless)
                ScrollView { Text(model.notes.isEmpty ? "No notes" : model.notes).font(.system(size: model.size)).foregroundStyle(model.notes.isEmpty ? .secondary : .primary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            }.frame(width: 330)
        }.padding(20).background(Color(white: 0.11)).environment(\.colorScheme, .dark)
    }
}
private struct StageHost: NSViewRepresentable { let stage: Stage; func makeNSView(context: Context) -> Stage { stage }; func updateNSView(_ v: Stage, context: Context) {} }
