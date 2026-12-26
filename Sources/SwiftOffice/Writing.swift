import AppKit
import NaturalLanguage

/// Corrects text while it is typed, and checks spelling. Everything runs on this Mac.
///
/// It uses the system's language engine, which looks at the sentence rather than a fixed list, and it knows
/// the words you have taught it and your text replacements. Undoing a correction, or retyping the word, stops it from being made again.
final class Writing: ObservableObject {
    static let shared = Writing()
    struct Fix: Equatable { var old: String, new: String }

    @Published var corrects: Bool { didSet { store.set(corrects, forKey: "correctWhileTyping") } }
    @Published var underlines: Bool { didSet { store.set(underlines, forKey: "checkSpelling"); NotificationCenter.default.post(name: Self.changed, object: nil) } }
    static let changed = Notification.Name("SwiftOfficeSpellingChanged")

    private let checker = NSSpellChecker.shared, tag = NSSpellChecker.uniqueSpellDocumentTag(), store: UserDefaults
    @Published private(set) var rejected: Set<String>
    /// Your own replacements, on top of the ones in System Settings.
    @Published var replacements: [String: String] { didSet { store.set(replacements, forKey: "replacements") } }
    private var last: (fix: Fix, word: String, time: Date)?
    private var language = "en"
    private var kept: [String: Int] = [:], known: [String: Bool] = [:]

    init(store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: ["correctWhileTyping": true, "checkSpelling": true, "smartQuotes": true, "smartSymbols": true, "capitals": true, "twoCapitals": true, "dayNames": true, "replaceText": true, "useSpelling": true, "repeats": true, "confused": true, "ignoreUpper": true, "ignoreNumbers": true])
        corrects = store.bool(forKey: "correctWhileTyping"); underlines = store.bool(forKey: "checkSpelling")
        replacements = store.dictionary(forKey: "replacements") as? [String: String] ?? [:]
        rejected = Set(store.stringArray(forKey: "rejectedCorrections") ?? [])
    }

    // MARK: correcting
    /// `text` is the paragraph up to the caret, ending with the character just typed. Returns what to replace at its end.
    func fix(_ text: String) -> Fix? {
        guard corrects, let end = text.last else { return nil }
        if let f = symbols(text, end) { return f }
        guard end.isWhitespace || ".,;:!?)]}\"”’…".contains(end) else { return nil }
        let body = String(text.dropLast())
        guard let word = body.split(whereSeparator: { $0.isWhitespace || "([{\"“‘—–/".contains($0) }).last.map(String.init), body.hasSuffix(word) else { return nil }
        let start = body.dropLast(word.count)
        func made(_ new: String) -> Fix? {
            guard new != word else { return nil }
            // Typing the same word again right after it was corrected means it was meant.
            if let l = last, l.word == word, Date().timeIntervalSince(l.time) < 60 { reject(word); return nil }
            last = (Fix(old: word + String(end), new: new + String(end)), word, Date())
            return last!.fix
        }
        if rejected.contains(word) { return nil }
        // Your own text replacements come first.
        if store.bool(forKey: "replaceText"), let r = replacements[word] ?? checker.userReplacementsDictionary[word], !r.isEmpty { return made(r) }
        guard Self.isPlain(word) else { return nil }
        if let f = phrase(body, word, end) { return f }

        guard settle(on: text, word) else { kept[word.lowercased(), default: 0] += 1; return nil }
        let english = language.hasPrefix("en")
        var new = word
        if english, let f = Self.short(word.replacingOccurrences(of: "’", with: "'").lowercased()) {
            let quote: Character = word.contains("'") || !store.bool(forKey: "smartQuotes") ? "'" : "’"
            new = Self.match(String(f.map { $0 == "'" ? quote : $0 }), to: word)
        }
        if store.bool(forKey: "twoCapitals") { new = fixedCase(new) ?? new }
        if new == word, store.bool(forKey: "useSpelling"), let s = spelled(word, in: body) { new = s }
        if store.bool(forKey: "capitals"), starts(start), let f = new.first, f.isLowercase, !new.dropFirst().contains(where: \.isUppercase) { new = f.uppercased() + new.dropFirst() }
        if new == word { kept[word.lowercased(), default: 0] += 1 }
        return made(new)
    }
    /// Call when the user undoes. If that took back a correction, it is not made again.
    func undone() { if let l = last, Date().timeIntervalSince(l.time) < 30 { reject(l.word) }; last = nil }
    /// Call when anything else is typed or clicked.
    func moved() { if let l = last, Date().timeIntervalSince(l.time) > 1 { last = (l.fix, l.word, l.time) } }
    private func reject(_ w: String) { rejected.insert(w); last = nil; store.set(Array(rejected), forKey: "rejectedCorrections") }
    func allow(_ w: String) { rejected.remove(w); store.set(Array(rejected), forKey: "rejectedCorrections") }
    func forgetRejections() { rejected = []; store.removeObject(forKey: "rejectedCorrections") }

    /// Contractions typed without their apostrophe, and a lone "i".
    private static func short(_ w: String) -> String? { contractions[w] }
    private static let contractions: [String: String] = {
        var d = ["i": "I", "im": "I'm", "ive": "I've", "wont": "won't", "cant": "can't"]
        for w in ["i'm", "i'll", "i've", "i'd"] { d[w] = "I" + w.dropFirst() }
        for w in ["don't", "didn't", "doesn't", "isn't", "wasn't", "aren't", "weren't", "couldn't", "wouldn't", "shouldn't", "haven't", "hasn't", "hadn't", "you're", "they're", "you've", "they've", "that's", "what's", "there's", "you'll", "they'll"] { d[w.replacingOccurrences(of: "'", with: "")] = w }
        return d
    }()
    /// Words that hold digits, or look like addresses, paths, tags or code, are left alone.
    private static func isPlain(_ w: String) -> Bool {
        !w.contains { $0.isNumber || "@/\\_#<>=+*&|~`$%^".contains($0) } && !w.dropLast().contains(".") && w.contains(where: \.isLetter)
    }

    /// Quotes, dashes, arrows and other marks, made as soon as they are complete.
    private func symbols(_ t: String, _ end: Character) -> Fix? {
        let before = t.dropLast().last
        if end == "\"" || end == "'" {
            guard store.bool(forKey: "smartQuotes") else { return nil }
            let opens = before == nil || before!.isWhitespace || "([{—–“‘".contains(before!)
            let digit = before?.isNumber == true
            if digit { return nil }   // 6'2" and 27" are measurements
            return Fix(old: String(end), new: end == "\"" ? (opens ? "“" : "”") : (opens ? "‘" : "’"))
        }
        guard store.bool(forKey: "smartSymbols") else { return nil }
        for (a, b) in [("...", "…"), ("(c)", "©"), ("(C)", "©"), ("(r)", "®"), ("(R)", "®"), ("(tm)", "™"), ("(TM)", "™"), ("<->", "↔"), ("-->", "→"), ("->", "→"), ("<--", "←"), ("=>", "⇒"), ("!=", "≠"), (">=", "≥"), ("+-", "±")] where t.hasSuffix(a) {
            if a == "...", t.hasSuffix("....") { continue }
            return Fix(old: a, new: b)
        }
        // word--word gives an em dash, word - word an en dash.
        if end.isLetter {
            if let d = t.dropLast().range(of: "--", options: [.backwards, .anchored]), d.lowerBound > t.startIndex, t[t.index(before: d.lowerBound)].isLetter { return Fix(old: "--" + String(end), new: "—" + String(end)) }
            if t.dropLast().hasSuffix(" - "), t.dropLast(4).last?.isLetter == true { return Fix(old: " - " + String(end), new: " – " + String(end)) }
        }
        if end.isWhitespace, let w = t.split(separator: " ").last, let f = ["1/2": "½", "1/4": "¼", "3/4": "¾", "1/3": "⅓", "2/3": "⅔"][String(w)] { return Fix(old: w + String(end), new: f + String(end)) }
        return nil
    }

    /// Slips that spelling cannot catch, because each word is a real one.
    private func phrase(_ body: String, _ word: String, _ end: Character) -> Fix? {
        let w = body.split(separator: " ").suffix(3).map(String.init)
        if store.bool(forKey: "confused"), w.count == 3, w[1].lowercased() == "of", w[2].lowercased() != "course", ["could", "should", "would", "might", "must", "couldn't", "shouldn't", "wouldn't", "couldn’t", "shouldn’t", "wouldn’t"].contains(w[0].lowercased()),
           !rejected.contains(w[0] + " of"), body.hasSuffix("of " + w[2]) {
            last = (Fix(old: "of \(w[2])\(end)", new: "have \(spelled(word, in: body) ?? word)\(end)"), w[0] + " of", Date()); return last!.fix
        }
        // "the the" is one slip too many. "had had" and "that that" can be right.
        if store.bool(forKey: "repeats"), w.count >= 2, let a = w.dropLast().last, a.lowercased() == word.lowercased(), ["the", "a", "an", "and", "of", "to", "in", "is", "for", "with", "on", "at", "it", "be"].contains(word.lowercased()), body.hasSuffix(a + " " + word), !rejected.contains(a + " " + word) {
            last = (Fix(old: "\(a) \(word)\(end)", new: "\(a)\(end)"), a + " " + word, Date()); return last!.fix
        }
        return nil
    }

    /// THe → The, and hELLO typed with Caps Lock on → Hello.
    private func fixedCase(_ w: String) -> String? {
        let l = Array(w); guard l.count > 2, l.allSatisfy(\.isLetter) else { return nil }
        let rest = l.dropFirst(2)
        if l[0].isUppercase, l[1].isUppercase, rest.allSatisfy(\.isLowercase) {
            let n = String(l[0]) + String(l[1...]).lowercased()
            // PCs and TVs are right as they are.
            return correct(n) && !(l.last == "s" && l.count == 3) ? n : nil
        }
        if l[0].isLowercase, l[1...].allSatisfy(\.isUppercase) { let n = w.capitalized; return correct(n) ? n : nil }
        return nil
    }

    private var usual: String { checker.language() == "Multilingual" ? checker.userPreferredLanguages.first ?? "en" : checker.language() }
    private let recognizer = NLLanguageRecognizer()
    private func dictionary(_ l: String) -> String? { checker.availableLanguages.first { $0 == l } ?? checker.availableLanguages.first { $0.hasPrefix(l) } }
    /// Works out the language of the sentence. False when the word belongs to another language and must be left alone.
    private func settle(on text: String, _ word: String) -> Bool {
        language = usual
        if correct(word) && text.count < 24 { return true }
        // A few letters fit many languages, so only consider yours and the most common ones.
        recognizer.reset(); recognizer.languageConstraints = text.count < 24 ? (checker.userPreferredLanguages + ["en", "de", "fr", "es", "it", "pt", "nl"]).map { NLLanguage(String($0.prefix(2))) } : []
        recognizer.processString(text)
        guard let (l, sure) = recognizer.languageHypotheses(withMaximum: 1).first, !usual.hasPrefix(l.rawValue), let other = dictionary(l.rawValue) else { return true }
        if text.count >= 24, sure > 0.85 { language = other; return true }
        guard sure > 0.8, !(usual.hasPrefix("en") && Self.contractions[word.lowercased()] != nil && text.split(separator: " ").count < 2) else { return true }
        // Too short to be certain: only trust the word itself.
        return checker.checkSpelling(of: word, startingAt: 0, language: other, wrap: false, inSpellDocumentWithTag: tag, wordCount: nil).location != NSNotFound
    }
    /// Loads the dictionaries before they are needed.
    func warmUp() { DispatchQueue.main.async { [self] in _ = fix("A teh "); last = nil } }
    private func correct(_ w: String) -> Bool { checker.checkSpelling(of: w, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: tag, wordCount: nil).location == NSNotFound }

    private func spelled(_ word: String, in body: String) -> String? {
        for end in ["'s", "’s"] where word.hasSuffix(end) && language.hasPrefix("en") && word.count > 4 {
            let stem = String(word.dropLast(2)); return correct(stem) ? nil : spelled(stem, in: String(body.dropLast(2))).map { $0 + end }
        }
        let mixed = word.dropFirst().contains(where: \.isUppercase)   // NASA, iPhone, JavaScript
        guard word.count > 1, !mixed, kept[word.lowercased(), default: 0] < 3, !checker.hasLearnedWord(word) else { return nil }
        let ns = body as NSString, range = NSRange(location: ns.length - (word as NSString).length, length: (word as NSString).length)
        guard checker.checkSpelling(of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: tag, wordCount: nil).location != NSNotFound else { return nil }
        let guesses = checker.guesses(forWordRange: range, in: body, language: language, inSpellDocumentWithTag: tag) ?? []
        // Only the case is wrong: monday, english, paris.
        if let g = guesses.first(where: { $0.lowercased() == word.lowercased() }) { return store.bool(forKey: "dayNames") ? g : nil }
        // A capital in the middle of a sentence is most likely a name.
        if word.first!.isUppercase, !starts(body.dropLast(word.count)) { return nil }
        if let c = checker.correction(forWordRange: range, in: body, language: language, inSpellDocumentWithTag: tag), Self.near(word, c) { return Self.match(c, to: word) }
        // The system had no firm answer. Take its first guess only for one clear slip in a longer word.
        if word.count >= 4, let g = guesses.first, Self.slip(word.lowercased(), g.lowercased()) { return Self.match(g, to: word) }
        return nil
    }
    private static func match(_ s: String, to w: String) -> String { w.first!.isUppercase && s.first?.isLowercase == true ? s.prefix(1).uppercased() + s.dropFirst() : s }

    /// Edits needed to turn one word into the other. Swapped neighbours count as one.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a.lowercased()), b = Array(b.lowercased()); if a.isEmpty || b.isEmpty { return max(a.count, b.count) }
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }; for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count { for j in 1...b.count {
            d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
        } }
        return d[a.count][b.count]
    }
    private static func near(_ a: String, _ b: String) -> Bool { distance(a, b) <= max(1, a.count / 3) }
    /// Two letters swapped, a letter doubled or not doubled, or a missing space.
    private static func slip(_ a: String, _ b: String) -> Bool {
        if b.replacingOccurrences(of: " ", with: "") == a { return true }
        guard distance(a, b) == 1, a.first == b.first else { return false }
        if a.count == b.count { return a.sorted() == b.sorted() }
        func squeezed(_ s: String) -> String { s.reduce(into: "") { if $0.last != $1 { $0.append($1) } } }
        return squeezed(a) == squeezed(b)
    }

    private static let abbreviations: Set<String> = ["e.g.", "i.e.", "etc.", "vs.", "mr.", "mrs.", "ms.", "dr.", "prof.", "st.", "no.", "fig.", "approx.", "dept.", "est.", "inc.", "ltd.", "jr.", "sr.", "cf.", "al.", "p.", "pp.", "vol.", "a.m.", "p.m.", "u.s.", "u.k."]
    /// Whether a word after this text begins a sentence.
    private func starts(_ before: Substring) -> Bool {
        let t = before.trimmingCharacters(in: .whitespaces)
        guard before.isEmpty || before.last!.isWhitespace || "“\"‘([".contains(before.last!) else { return false }
        let core = t.trimmingCharacters(in: CharacterSet(charactersIn: "“\"‘([")).trimmingCharacters(in: .whitespaces)
        if core.isEmpty { return before.count < 3 }
        guard let end = core.last(where: { !"”\"’)]".contains($0) }), ".!?".contains(end) else { return false }
        let last = core.split(separator: " ").last.map { $0.lowercased() } ?? ""
        // Not after an abbreviation, an initial ("J.") or a list number ("1.").
        if end == "." && (Self.abbreviations.contains(last) || last.count == 2 || last.dropLast().allSatisfy(\.isNumber)) { return false }
        return !core.hasSuffix("…") && !core.hasSuffix("..")
    }

    // MARK: spelling
    /// Checks many words at once and remembers the answers. `langs` are Windows language codes.
    func check(_ words: [String], _ langs: [Int]) -> [Bool] {
        guard underlines else { return words.map { _ in true } }
        return zip(words, langs + Array(repeating: 1033, count: max(0, words.count - langs.count))).map { w, l in
            if store.bool(forKey: "ignoreUpper") && w.count > 1 && w == w.uppercased() && w != w.lowercased() || store.bool(forKey: "ignoreNumbers") && w.contains(where: \.isNumber) { return true }
            if w.count < 2 || kept[w.lowercased(), default: 0] < 0 { return true }
            let key = "\(l) " + w
            if let k = known[key] { return k }
            let code = Locale.identifier(fromWindowsLocaleCode: l) ?? "en_US", language = checker.availableLanguages.first { $0 == code } ?? checker.availableLanguages.first { $0 == code.prefix(2) }
            // A language this Mac has no dictionary for is not marked wrong.
            let ok = language == nil || checker.checkSpelling(of: w, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: tag, wordCount: nil).location == NSNotFound
            known[key] = ok; return ok
        }
    }
    func suggestions(_ word: String) -> [String]? {
        guard underlines, !word.isEmpty, !correct(word) else { return nil }
        return Array((checker.guesses(forWordRange: NSRange(location: 0, length: (word as NSString).length), in: word, language: language, inSpellDocumentWithTag: tag) ?? []).prefix(6))
    }
    /// Checks everything again after a setting changed.
    func recheck() { known = [:]; NotificationCenter.default.post(name: Self.changed, object: nil) }
    func learn(_ w: String) { checker.learnWord(w); forgetKnown(w) }
    func ignore(_ w: String) { checker.ignoreWord(w, inSpellDocumentWithTag: tag); forgetKnown(w) }
    private func forgetKnown(_ w: String) { known = known.filter { !$0.key.hasSuffix(" " + w) }; NotificationCenter.default.post(name: Self.changed, object: nil) }
}
