import Foundation

/// What was found out about the content of one file.
public struct Document: Sendable {
    public var topic: Topic?
    /// The details of the picture say so.
    public var isScreenshot: Bool
    /// The text for the search, see `words(in:)`.
    var words: String
    /// Companies and web addresses in the text, as they are written there.
    var names: [String]

    /// What speaks for the topic.
    public var evidence: Evidence?
    /// The day it was written, if the text tells.
    var date: DateComponents?

    public init(_ reading: Reading) {
        topic = reading.topic
        isScreenshot = reading.isScreenshot
        evidence = reading.evidence
        words = Self.words(in: reading.text)
        names = Recommender.names(in: reading.text)
        date = DocumentDate.find(in: reading.text)
    }

    init(text: String, topic: Topic?, isScreenshot: Bool = false) {
        self.init(Reading(text: text, topic: topic, isScreenshot: isScreenshot))
    }

    /// Lower case without accents and punctuation, one space between words and around the text.
    static func words(in text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return " " + folded.split { !($0.isLetter || $0.isNumber) }.joined(separator: " ") + " "
    }
}

/// A rule worth having: a folder for a name that several files share, or a folder the user chose for such files.
public struct Recommendation: Identifiable, Hashable, Sendable {
    public var name: String
    public var count: Int
    /// The folder that the user chose. Nil for a new one with that name.
    public var chosen: String?
    /// An existing rule that gets the chosen folder, instead of a new one.
    public var changes: UUID?
    public var id: String { chosen.map { name + Self.arrow + $0 } ?? name }
    public var rule: Rule { Rule(text: name, folder: chosen ?? name) }
    static let arrow = " → "
}

public enum Recommender {
    static let minFiles = 3
    /// So many files have to go to the same folder before a rule is offered.
    static let minCorrections = 2
    private static let limit = 4

    /// The names that most files share, without those that have a rule or were declined.
    public static func recommend(for items: [Item], documents: [URL: Document],
                                 settings: Settings) -> [Recommendation] {
        var spelling: [String: String] = [:]
        var tally: [String: Int] = [:]
        for item in items {
            var keys: Set<String> = []
            for (key, name) in names(of: item.name, documents[item.id]) {
                if spelling[key] == nil { spelling[key] = name }
                keys.insert(key)
            }
            for key in keys { tally[key, default: 0] += 1 }
        }
        let declined = settings.declined.filter { !$0.contains(Recommendation.arrow) }
        let known = (declined + settings.rules.map(\.text)).map { Document.words(in: $0) }
        let candidates = tally
            .filter { key, count in count >= minFiles && !known.contains { overlaps($0, key) } }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(12)
        let found = candidates.compactMap { key, _ -> Recommendation? in
            let rule = Rule(text: spelling[key]!, folder: spelling[key]!)
            guard rule.path != nil else { return nil }
            let count = items.count { rule.matches($0.name, documents[$0.id]) }
            // A name in nearly every file is probably the user's own.
            guard count >= minFiles, items.count < 10 || count * 10 <= items.count * 6 else { return nil }
            return Recommendation(name: rule.text, count: count)
        }
        var result: [Recommendation] = []
        for one in found.sorted(by: { ($0.count, $1.name) > ($1.count, $0.name) }) where result.count < limit {
            let key = Document.words(in: one.name)
            if !result.contains(where: { overlaps(Document.words(in: $0.name), key) }) { result.append(one) }
        }
        return result
    }

    /// Rules for files that the user moved to another folder than the suggested one, one for each folder. If a rule
    /// has sent them to the wrong folder, that one should change, because a new one would come too late.
    public static func learn(from corrections: [Correction], items: [Item],
                             documents: [URL: Document], settings: Settings) -> [Recommendation] {
        struct Moved {
            var name: String
            var folder: String
            var document: Document
            var rule: Rule?
        }
        let all = corrections.filter { $0.folder != DuplicateFinder.folder }.map { one -> Moved in
            let document = documents[one.url] ?? Document(text: one.names.joined(separator: "\n"), topic: nil)
            // The text only repeats the names, and those of companies lack their ending there.
            var known = document
            known.names = Array(Set(document.names + one.names)).sorted()
            let rule = settings.rules.first { $0.path != nil && $0.matches(one.name, document) }
            return Moved(name: one.name, folder: one.folder, document: known, rule: rule)
        }
        func count(_ rule: Rule) -> Int { items.count { rule.matches($0.name, documents[$0.id]) } }
        func isDeclined(_ one: Recommendation) -> Bool { settings.declined.contains(one.id) }

        var result: [Recommendation] = []
        for rule in settings.rules {
            let moved = all.filter { $0.rule?.id == rule.id }
            guard moved.count >= minCorrections, let folder = moved.first?.folder, folder != rule.path,
                  moved.allSatisfy({ $0.folder == folder }) else { continue }
            let one = Recommendation(name: rule.text, count: max(count(rule), moved.count), chosen: folder,
                                     changes: rule.id)
            if !isDeclined(one) { result.append(one) }
        }

        let known = settings.rules.map { Document.words(in: $0.text) }
        let free = all.filter { $0.rule == nil }
        for (folder, moved) in Dictionary(grouping: free, by: \.folder).sorted(by: { $0.key < $1.key })
        where moved.count >= minCorrections {
            var spelling: [String: String] = [:]
            var tally: [String: Int] = [:]
            for one in moved {
                let found = names(of: one.name, one.document)
                spelling.merge(found) { first, _ in first }
                for key in found.keys { tally[key, default: 0] += 1 }
            }
            // What most of them share comes first, then the longest name.
            let sorted = tally.sorted { ($0.value, $0.key.count, $1.key) > ($1.value, $1.key.count, $0.key) }
            for (key, shared) in sorted where shared >= minCorrections {
                if known.contains(where: { overlaps($0, key) }) { continue }
                let name = spelling[key]!
                let rule = Rule(text: name, folder: folder)
                // The user wants some files with this name elsewhere.
                if all.contains(where: { $0.folder != folder && rule.matches($0.name, $0.document) }) { continue }
                let count = count(rule)
                if items.count >= 10 && count * 10 > items.count * 6 { continue }
                let one = Recommendation(name: name, count: max(count, shared), chosen: folder)
                if isDeclined(one) { continue }
                result.append(one)
                break
            }
        }
        return result
    }

    /// New folders and what was learned, without offering the same name twice.
    public static func recommend(for items: [Item], documents: [URL: Document], settings: Settings,
                                 corrections: [Correction]) -> [Recommendation] {
        let learned = learn(from: corrections, items: items, documents: documents, settings: settings)
        let others = recommend(for: items, documents: documents, settings: settings).filter { one in
            !learned.contains { overlaps(Document.words(in: $0.name), Document.words(in: one.name)) }
        }
        return Array((learned + others).prefix(limit))
    }

    /// What could connect a file with others, by its form for comparing.
    private static func names(of name: String, _ document: Document?) -> [String: String] {
        Dictionary(((document?.names ?? []) + nameWords(of: name)).map { (Document.words(in: $0), $0) },
                   uniquingKeysWith: { first, _ in first })
    }

    /// "Telekom" and "Deutsche Telekom" mean the same.
    private static func overlaps(_ a: String, _ b: String) -> Bool {
        a.count > 2 && b.count > 2 && (a.contains(b) || b.contains(a))
    }

    // MARK: Finding names

    private static let company = try! NSRegularExpression(pattern:
        #"((?:\p{Lu}[\p{L}\d&-]+ ){1,3})(?:GmbH|gGmbH|AG|SE|KG|KGaA|OHG|e\. ?V\.|Inc|Ltd|LLC|Corp)(?![\p{L}\d])"#)
    private static let address = try! NSRegularExpression(pattern:
        #"(?:www\.|@|https?://)(?:[\w-]+\.)*([\w-]{3,})\.(?:de|com|at|ch|eu|org|net|info|io|app)(?![\w])"#,
        options: .caseInsensitive)
    private static let fillers: Set = [
        "die", "der", "das", "den", "dem", "ihre", "ihr", "ihrer", "bei", "von", "firma", "the", "by", "from",
        "an", "herr", "frau", "copyright", "mit", "und", "fur", "im", "in", "zur", "zum",
    ]
    /// Mail providers and sites that say nothing about the sender.
    private static let everyday: Set = [
        "gmail", "googlemail", "gmx", "web", "icloud", "outlook", "hotmail", "yahoo", "t-online", "google",
        "apple", "facebook", "instagram", "twitter", "youtube", "linkedin", "example", "adobe", "w3", "mail",
    ]
    private static let plainNames: Set = [
        "image", "images", "photo", "foto", "bild", "screenshot", "screen", "bildschirmfoto", "scan", "scanned",
        "dokument", "document", "datei", "file", "download", "unbenannt", "untitled", "kopie", "copy", "neue",
        "final", "version", "test", "whatsapp", "signal", "video", "audio", "export", "backup", "print", "page",
        "januar", "februar", "marz", "april", "juni", "juli", "august", "september", "oktober", "november",
        "dezember", "january", "february", "march", "june", "july", "october", "december", "with", "from",
        "eine", "oder", "nach", "rechnung", "rechnungen", "invoice", "vertrag", "anleitung", "manual", "setup",
    ]

    static func names(in text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        func matches(_ expression: NSRegularExpression) -> [String] {
            expression.matches(in: text, range: range)
                .compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } }
        }
        var result = matches(company).compactMap { match -> String? in
            let words = match.split(separator: " ")
                .drop { fillers.contains(Document.words(in: String($0)).trimmingCharacters(in: .whitespaces)) }
            let name = words.joined(separator: " ")
            return name.count >= 3 ? name : nil
        }
        for site in matches(address).map({ $0.lowercased() }) where !everyday.contains(site) {
            result.append(site.prefix(1).uppercased() + site.dropFirst())
        }
        return Array(Set(result)).sorted()
    }

    /// Words of a file name that could connect it with others.
    private static func nameWords(of name: String) -> [String] {
        (name as NSString).deletingPathExtension
            .split { !$0.isLetter }
            .filter { $0.count >= 4 && !plainNames.contains(Document.words(in: String($0)).trimmingCharacters(in: .whitespaces)) }
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
    }
}
