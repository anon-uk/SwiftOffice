import AppKit
import EngineHost
import SwiftUI

/// Preferences. Each is read where it takes effect, so a change applies at once.
enum Prefs {
    static let store = UserDefaults.standard
    enum Unit: String, CaseIterable {
        case inches = "Inches", centimeters = "Centimeters", millimeters = "Millimeters", points = "Points"
        var perInch: Double { switch self { case .inches: 1; case .centimeters: 2.54; case .millimeters: 25.4; case .points: 72 } }
        var step: Double { switch self { case .inches: 0.1; case .centimeters: 0.25; case .millimeters: 2.5; case .points: 6 } }
    }
    static func register() {
        store.register(defaults: ["launch": "start", "unit": Locale.current.measurementSystem == .us ? "Inches" : "Centimeters", "look": "office", "appearance": "system", "appColors": true, "colorIcons": true,
                                  "autosave": true, "autosaveMinutes": 10.0, "backup": false, "keepFonts": true, "zoom": 100.0, "statusBar": true, "groupTitles": false, "hiddenTabs": "",
                                  "officeFonts": true, "animate": true, "ruler": false, "autoPreview": true, "defaultFont": "", "defaultSize": 11.0, "marks": false, "notes": true, "pictureWrap": 0, "enterMoves": "Down", "trackNew": false, "openFolder": "", "saveFolder": "",
                                  "assistant": false, "agents": false, "agentsAsk": true])
        apply()
    }
    static func apply() {
        NSDocumentController.shared.autosavingDelay = store.bool(forKey: "autosave") ? max(1, store.double(forKey: "autosaveMinutes")) * 60 : 0
        NSApp.appearance = ["light": .aqua, "dark": .darkAqua][store.string(forKey: "appearance") ?? ""].flatMap { NSAppearance(named: $0) }
    }
    static var author: String { let a = store.string(forKey: "author") ?? ""; return a.isEmpty ? NSFullUserName() : a }
    static var zoom: Double { min(max(store.double(forKey: "zoom") / 100, 0.25), 4) }
    static var unit: Unit { Unit(rawValue: store.string(forKey: "unit") ?? "") ?? .inches }
    static var hiddenTabs: Set<String> { Set((store.string(forKey: "hiddenTabs") ?? "").split(separator: "|").map(String.init)) }
    /// Where Return goes on a sheet: columns, rows.
    static var enterStep: (Int, Int) { switch store.string(forKey: "enterMoves") { case "Right": (1, 0); case "Up": (0, -1); case "Left": (-1, 0); case "Stay": (0, 0); default: (0, 1) } }
    static func folder(_ key: String) -> URL? { let p = store.string(forKey: key) ?? ""; return p.isEmpty ? nil : URL(fileURLWithPath: p) }
}

/// One page of Settings. Arranged like Microsoft Office's, so options are where people expect them.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General", view = "View", ribbon = "Ribbon & Toolbar", edit = "Edit", spelling = "Spelling & Grammar", autocorrect = "AutoCorrect", save = "Save", track = "Track Changes", user = "User Information", files = "File Locations", assistant = "Assistant"
    var id: String { rawValue }
    static let groups: [(String, [SettingsPage])] = [("Authoring and Proofing Tools", [.general, .view, .ribbon, .edit, .spelling, .autocorrect]), ("Output and Sharing", [.save, .track]), ("Personal Settings", [.user, .files, .assistant])]
    var symbol: String {
        switch self { case .general: "switch.2"; case .view: "macwindow"; case .ribbon: "menubar.rectangle"; case .edit: "square.and.pencil"; case .spelling: "textformat.abc.dottedunderline"; case .autocorrect: "wand.and.stars"; case .save: "square.and.arrow.down"; case .track: "pencil.line"; case .user: "person.text.rectangle"; case .files: "folder"; case .assistant: "sparkles" }
    }
    var tint: Color { switch self { case .general: .gray; case .view: .blue; case .ribbon: .indigo; case .edit: .orange; case .spelling: .green; case .autocorrect: .purple; case .save: .teal; case .track: .red; case .user: .brown; case .files: .cyan; case .assistant: .pink } }
    /// Words that find this page in the search field.
    var words: String {
        switch self {
        case .general: "start window opening units inches centimeters theme dark mode light appearance color recent files"
        case .view: "zoom formatting marks nonprinting characters status bar notes group titles ribbon"
        case .ribbon: "tabs customize toolbar hide show"
        case .edit: "font default size office calibri aptos pictures wrap insert paste enter return moves selection cells"
        case .spelling: "check spelling grammar underline uppercase numbers repeated words confused ignore dictionary"
        case .autocorrect: "correct capitals replace text as you type smart quotes symbols fractions days sentences exceptions"
        case .save: "autorecover backup copy minutes fonts embed"
        case .track: "changes author revisions"
        case .user: "name author comments"
        case .files: "folder location documents open save default"
        case .assistant: "ai agent model mcp claude apple intelligence"
        }
    }
}

final class SettingsController: NSWindowController {
    convenience init() {
        let c = NSHostingController(rootView: SettingsView()); c.sizingOptions = .preferredContentSize; c.sceneBridgingOptions = [.toolbars, .title]
        let w = NSWindow(contentViewController: c); w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]; w.toolbarStyle = .unified; w.title = "SwiftOffice Settings"
        self.init(window: w); w.center()
    }
}

private struct SettingsView: View {
    @State private var trail: [SettingsPage?] = [nil]
    @State private var at = 0
    @State private var search = ""
    private var page: SettingsPage? { trail[at] }
    private func go(_ p: SettingsPage?) { guard p != page else { return }; trail = Array(trail.prefix(at + 1)) + [p]; at = trail.count - 1; search = "" }
    private func fits(_ p: SettingsPage) -> Bool { let q = search.lowercased().trimmingCharacters(in: .whitespaces); return q.isEmpty || (p.rawValue + " " + p.words).lowercased().contains(q) }

    var body: some View {
        Group { if let page, search.isEmpty { PageView(page: page) } else { grid } }
            .frame(width: 620).fixedSize(horizontal: false, vertical: true)
            .navigationTitle(search.isEmpty ? page?.rawValue ?? "SwiftOffice Settings" : "SwiftOffice Settings")
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    Button("Back", systemImage: "chevron.left") { at -= 1 }.disabled(at == 0); Button("Forward", systemImage: "chevron.right") { at += 1 }.disabled(at + 1 >= trail.count)
                }
                ToolbarItem(placement: .navigation) { Button("Show All", systemImage: "square.grid.3x3") { go(nil) } }
            }
            .searchable(text: $search, placement: .toolbar, prompt: "Search")
    }
    private var grid: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(SettingsPage.groups.enumerated()), id: \.offset) { i, g in
                if i > 0 { Divider().padding(.vertical, 12) }
                Text(g.0).fontWeight(.semibold).padding(.bottom, 8)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(92), spacing: 4), count: 6), alignment: .leading, spacing: 10) {
                    ForEach(g.1) { p in
                        Button { go(p) } label: {
                            VStack(spacing: 6) {
                                Image(systemName: p.symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(.white).frame(width: 36, height: 36).background(RoundedRectangle(cornerRadius: 9).fill(p.tint.gradient))
                                Text(p.rawValue).font(.system(size: 11)).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
                            }.frame(width: 90).contentShape(Rectangle())
                        }.buttonStyle(.plain).opacity(fits(p) ? 1 : 0.25).disabled(!fits(p))
                    }
                }
            }
        }.padding(20)
    }
}

/// A bold heading with its options, as in Office.
private struct Part<Content: View>: View {
    let title: String; @ViewBuilder let content: Content
    init(_ t: String, @ViewBuilder content: () -> Content) { title = t; self.content = content() }
    var body: some View { VStack(alignment: .leading, spacing: 8) { Text(title).fontWeight(.semibold); VStack(alignment: .leading, spacing: 7) { content }.padding(.leading, 12) } }
}
private struct Row<Content: View>: View {
    let title: String; @ViewBuilder let content: Content
    init(_ t: String, @ViewBuilder content: () -> Content) { title = t; self.content = content() }
    var body: some View { HStack { Text(title); content } }
}

private struct PageView: View {
    let page: SettingsPage
    @ObservedObject private var writing = Writing.shared
    @AppStorage("launch") private var launch = "start"
    @AppStorage("unit") private var unit = "Inches"
    @AppStorage("look") private var look = "office"
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("appColors") private var appColors = true
    @AppStorage("colorIcons") private var colorIcons = true
    @AppStorage("zoom") private var zoom = 100.0
    @AppStorage("marks") private var marks = false
    @AppStorage("notes") private var notes = false
    @AppStorage("statusBar") private var statusBar = true
    @AppStorage("groupTitles") private var groupTitles = false
    @AppStorage("hiddenTabs") private var hiddenTabs = ""
    @AppStorage("officeFonts") private var officeFonts = true
    @AppStorage("defaultFont") private var font = ""
    @AppStorage("defaultSize") private var size = 11.0
    @AppStorage("pictureWrap") private var wrap = 0
    @AppStorage("enterMoves") private var enter = "Down"
    @AppStorage("animate") private var animate = true
    @AppStorage("autoPreview") private var autoPreview = true
    @AppStorage("twoCapitals") private var twoCapitals = true
    @AppStorage("capitals") private var capitals = true
    @AppStorage("dayNames") private var dayNames = true
    @AppStorage("replaceText") private var replaceText = true
    @AppStorage("useSpelling") private var useSpelling = true
    @AppStorage("smartQuotes") private var quotes = true
    @AppStorage("smartSymbols") private var symbols = true
    @AppStorage("repeats") private var repeats = true
    @AppStorage("confused") private var confused = true
    @AppStorage("ignoreUpper") private var ignoreUpper = true
    @AppStorage("ignoreNumbers") private var ignoreNumbers = true
    @AppStorage("autosave") private var autosave = true
    @AppStorage("autosaveMinutes") private var minutes = 10.0
    @AppStorage("backup") private var backup = false
    @AppStorage("keepFonts") private var keepFonts = true
    @AppStorage("trackNew") private var trackNew = false
    @AppStorage("author") private var author = ""
    @AppStorage("openFolder") private var openFolder = ""
    @AppStorage("saveFolder") private var saveFolder = ""
    @State private var short = ""
    @State private var long = ""
    @State private var chosen: String?
    @State private var kind = DocumentKind.document

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }.toggleStyle(.checkbox).padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: appearance) { Prefs.apply() }.onChange(of: autosave) { Prefs.apply() }.onChange(of: minutes) { Prefs.apply() }
            .onChange(of: ignoreUpper) { writing.recheck() }.onChange(of: ignoreNumbers) { writing.recheck() }
    }
    @ViewBuilder private var content: some View {
        switch page {
        case .general:
            Part("Settings") {
                Row("When SwiftOffice opens:") { Picker("", selection: $launch) { Text("Show the start window").tag("start"); Text("New document").tag("document"); Text("New spreadsheet").tag("spreadsheet"); Text("New presentation").tag("presentation"); Text("Do nothing").tag("none") }.labelsHidden().fixedSize() }
                Row("Show measurement in units of:") { Picker("", selection: $unit) { ForEach(Prefs.Unit.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) } }.labelsHidden().fixedSize() }
                Row("Recent files:") { Button("Clear List") { NSDocumentController.shared.clearRecentDocuments(nil) } }
            }
            Divider()
            Part("Personalize") {
                Row("Window theme:") { Picker("", selection: $look) { Text("Office").tag("office"); Text("Liquid Glass").tag("glass") }.labelsHidden().fixedSize(); Text("Applies to windows opened from now on.").font(.callout).foregroundStyle(.secondary) }
                Picker("", selection: $appearance) { Text("Match the system").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark") }.pickerStyle(.radioGroup).labelsHidden()
                Toggle("Use blue, green and orange for documents, spreadsheets and presentations", isOn: $appColors)
                Toggle("Use color in the ribbon's icons", isOn: $colorIcons)
            }
        case .view:
            Part("Show in New Windows") {
                Row("Zoom:") { Picker("", selection: $zoom) { ForEach([50.0, 75, 90, 100, 110, 125, 150, 200], id: \.self) { Text("\(Int($0))%").tag($0) } }.labelsHidden().fixedSize() }
                Toggle("Formatting marks", isOn: $marks); Toggle("Speaker notes", isOn: $notes)
            }
            Divider()
            Part("Show Window Elements") { Toggle("Status bar", isOn: $statusBar) }
            Divider()
            Part("Ribbon") { Toggle("Show group titles", isOn: $groupTitles) }
        case .ribbon:
            Part("Tabs") {
                Picker("", selection: $kind) { ForEach(DocumentKind.allCases, id: \.self) { Text($0.title + "s").tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
                ForEach(Tools.names(kind), id: \.self) { n in
                    let key = kind.rawValue + "." + n
                    Toggle(n, isOn: Binding(get: { !hiddenTabs.split(separator: "|").contains(Substring(key)) }, set: { on in var s = Prefs.hiddenTabs; if on { s.remove(key) } else { s.insert(key) }; hiddenTabs = s.sorted().joined(separator: "|") })).disabled(n == "Home")
                }
                Button("Reset") { hiddenTabs = "" }.disabled(hiddenTabs.isEmpty)
            }
            Divider()
            Part("Toolbar") { Text("To change the buttons at the top of a window, choose View > Customize Toolbar.").foregroundStyle(.secondary) }
        case .edit:
            Part("New Documents") {
                Row("Font:") { Picker("", selection: $font) { Text("Standard").tag(""); Divider(); ForEach(Fonts.families, id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(width: 220)
                    Picker("", selection: $size) { ForEach([9.0, 10, 10.5, 11, 12, 14], id: \.self) { Text($0.formatted()).tag($0) } }.labelsHidden().fixedSize() }
            }
            Divider()
            Part("Fonts") {
                Toggle("Use the fonts of Microsoft Office on this Mac", isOn: $officeFonts).disabled(FontCatalog.office == nil)
                Text(FontCatalog.office == nil ? "Microsoft Office is not installed. Missing fonts are hidden from the font list; existing documents use a substitute without changing the original font name." : "Takes effect the next time SwiftOffice opens. When off, Office-only fonts are hidden and existing documents use substitutes.").font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            Part("Editing Options") {
                Row("Insert pictures as:") { Picker("", selection: $wrap) { Text("In line with text").tag(0); Text("Square").tag(1); Text("Tight").tag(2); Text("Top and bottom").tag(4); Text("Behind text").tag(5); Text("In front of text").tag(6) }.labelsHidden().fixedSize() }
                Row("In spreadsheets, after pressing Return move the selection:") { Picker("", selection: $enter) { ForEach(["Down", "Right", "Up", "Left", "Stay"], id: \.self) { Text($0).tag($0) } }.labelsHidden().fixedSize() }
            }
            Part("Animation") {
                Toggle("Provide feedback with animation", isOn: $animate)
                Toggle("Preview slide effects when they are added", isOn: $autoPreview)
            }
        case .spelling:
            Part("Spelling") {
                HStack(alignment: .top, spacing: 30) {
                    VStack(alignment: .leading, spacing: 7) { Toggle("Check spelling as you type", isOn: $writing.underlines); Toggle("Correct repeated words", isOn: $repeats); Toggle("Frequently confused words", isOn: $confused) }
                    VStack(alignment: .leading, spacing: 7) { Toggle("Ignore words in UPPERCASE", isOn: $ignoreUpper); Toggle("Ignore words with numbers", isOn: $ignoreNumbers) }
                }
                Text("Spelling uses this Mac's dictionaries, in the language of each sentence. Internet addresses and file paths are never corrected.").font(.callout).foregroundStyle(.secondary)
            }
        case .autocorrect:
            Toggle("Automatically correct spelling and formatting as you type", isOn: $writing.corrects)
            Group {
                Part("AutoCorrect") {
                    Toggle("Correct TWo INitial CApitals", isOn: $twoCapitals); Toggle("Capitalize first letter of sentences", isOn: $capitals); Toggle("Capitalize names of days and other names", isOn: $dayNames); Toggle("Automatically use suggestions from the spelling checker", isOn: $useSpelling)
                }
                Part("AutoFormat As You Type") { Toggle("\"Straight quotes\" with “smart quotes”", isOn: $quotes); Toggle("Dashes, arrows, fractions and symbols", isOn: $symbols) }
                Part("Replacements") {
                    Toggle("Replace text as you type", isOn: $replaceText)
                    HStack { TextField("Replace", text: $short); TextField("With", text: $long)
                        Button(writing.replacements[short] == nil ? "Add" : "Replace") { writing.replacements[short] = long; short = ""; long = ""; chosen = nil }.disabled(short.isEmpty || long.isEmpty || short.contains(" "))
                        Button("Delete") { if let c = chosen { writing.replacements[c] = nil }; chosen = nil; short = ""; long = "" }.disabled(chosen == nil) }
                    List(writing.replacements.keys.sorted(), id: \.self, selection: $chosen) { k in HStack { Text(k).frame(width: 200, alignment: .leading); Text(writing.replacements[k] ?? "") } }
                        .frame(height: 110).clipShape(RoundedRectangle(cornerRadius: 8)).onChange(of: chosen) { _, k in if let k { short = k; long = writing.replacements[k] ?? "" } }
                }
                Part("Exceptions") {
                    if writing.rejected.isEmpty { Text("Undo a correction, and that word is listed here and left alone.").foregroundStyle(.secondary) } else {
                        ForEach(writing.rejected.sorted().prefix(6), id: \.self) { w in HStack { Text(w); Button("Correct Again") { writing.allow(w) }.buttonStyle(.link) } }
                        Button("Clear All") { writing.forgetRejections() }
                    }
                }
            }.disabled(!writing.corrects)
        case .save:
            Part("Save Options") {
                Toggle("Always create backup copy", isOn: $backup)
                HStack { Toggle("Save AutoRecover info", isOn: $autosave); Text("every"); TextField("", value: $minutes, format: .number).labelsHidden().frame(width: 44).multilineTextAlignment(.trailing); Stepper("", value: $minutes, in: 1...120).labelsHidden(); Text("minutes") }
                Text("AutoRecover keeps a copy in case the app or Mac stops unexpectedly. Your own file changes only when you save.").font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            Part("Font Embedding") { Toggle("Keep fonts that are embedded in a file", isOn: $keepFonts) }
        case .track:
            Part("Track Changes") { Toggle("Turn on Track Changes when a document opens", isOn: $trackNew); Text("Changes are marked with the name in User Information.").font(.callout).foregroundStyle(.secondary) }
        case .user:
            Part("Name") { TextField("Name", text: $author, prompt: Text(NSFullUserName())).labelsHidden().frame(width: 300); Text("Shown on your comments and tracked changes, and saved in files you share.").font(.callout).foregroundStyle(.secondary) }
        case .files:
            Part("File Locations") { place("Open files from:", $openFolder); place("Save new files in:", $saveFolder) }
        case .assistant: AssistantSettings()
        }
    }
    private func place(_ title: String, _ path: Binding<String>) -> some View {
        HStack {
            Text(title).frame(width: 130, alignment: .leading)
            Text(path.wrappedValue.isEmpty ? "Last used folder" : (path.wrappedValue as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).frame(width: 260, alignment: .leading).foregroundStyle(path.wrappedValue.isEmpty ? .secondary : .primary)
            Button("Choose…") { let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; if p.runModal() == .OK, let u = p.url { path.wrappedValue = u.path } }
            if !path.wrappedValue.isEmpty { Button("Reset") { path.wrappedValue = "" } }
        }
    }
}
