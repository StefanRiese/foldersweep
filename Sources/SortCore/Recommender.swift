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

    public init(text: String, topic: Topic?, isScreenshot: Bool = false) {
        self.isScreenshot = isScreenshot
        self.topic = topic
        words = Self.words(in: text)
        names = Recommender.names(in: text)
    }

    /// Lower case without accents and punctuation, one space between words and around the text.
    static func words(in text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return " " + folded.split { !($0.isLetter || $0.isNumber) }.joined(separator: " ") + " "
    }
}

/// A folder worth having, because several files share a name.
public struct Recommendation: Identifiable, Hashable, Sendable {
    public var name: String
    public var count: Int
    public var id: String { name }
    public var rule: Rule { Rule(text: name, folder: name) }
}

public enum Recommender {
    static let minFiles = 3
    private static let limit = 4

    /// The names that most files share, without those that have a rule or were declined.
    public static func recommend(for items: [Item], documents: [URL: Document],
                                 settings: Settings) -> [Recommendation] {
        var spelling: [String: String] = [:]
        var tally: [String: Int] = [:]
        for item in items {
            var keys: Set<String> = []
            for name in (documents[item.id]?.names ?? []) + nameWords(of: item.name) {
                let key = Document.words(in: name)
                if spelling[key] == nil { spelling[key] = name }
                keys.insert(key)
            }
            for key in keys { tally[key, default: 0] += 1 }
        }
        let known = (settings.declined + settings.rules.map(\.text)).map { Document.words(in: $0) }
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
