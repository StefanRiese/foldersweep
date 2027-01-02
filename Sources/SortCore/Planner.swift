import Foundation

public struct Rule: Identifiable, Hashable, Codable, Sendable {
    public var id = UUID()
    /// Matches when the file name contains this, or a word in the file starts with it, ignoring case and accents.
    public var text: String
    public var folder: String

    public init(text: String, folder: String) {
        self.text = text
        self.folder = folder
    }

    /// The folder as a path below the sorted folder. Nil when nothing usable is left.
    public var path: String? {
        let parts = folder.split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ":", with: "-") }
            .filter { !$0.isEmpty && !$0.hasPrefix(".") }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }

    func matches(_ name: String, _ document: Document? = nil) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return false }
        if name.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil { return true }
        let words = Document.words(in: text)
        // Shorter texts would be found in nearly every document.
        return words.count >= 5 && document?.words.contains(words.dropLast()) == true
    }
}

public struct Settings: Codable, Equatable, Sendable {
    public enum Arrangement: String, Codable, CaseIterable, Sendable {
        case kind, kindAndYear, kindAndMonth
    }

    public var arrangement = Arrangement.kind
    /// Newer files stay. 0 sorts everything.
    public var minAgeDays = 0
    /// Read documents and pictures, to sort them by what they are about.
    public var readsFiles = true
    /// Color the folders in Finder that files are sorted into.
    public var colorsFolders = true
    /// Put files that exist twice into a folder of their own.
    public var collectsDuplicates = true
    /// Recommendations the user does not want to see again.
    public var declined: [String] = []
    /// The first match wins, before the kind of the file.
    public var rules: [Rule] = []

    public init() {}

    /// Settings of an older version do not have every value.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        arrangement = try values.decodeIfPresent(Arrangement.self, forKey: .arrangement) ?? arrangement
        minAgeDays = try values.decodeIfPresent(Int.self, forKey: .minAgeDays) ?? minAgeDays
        readsFiles = try values.decodeIfPresent(Bool.self, forKey: .readsFiles) ?? readsFiles
        colorsFolders = try values.decodeIfPresent(Bool.self, forKey: .colorsFolders) ?? colorsFolders
        collectsDuplicates = try values.decodeIfPresent(Bool.self, forKey: .collectsDuplicates) ?? collectsDuplicates
        declined = try values.decodeIfPresent([String].self, forKey: .declined) ?? declined
        rules = try values.decodeIfPresent([Rule].self, forKey: .rules) ?? rules
    }
}

/// What the user changed about one file.
public struct Choice: Equatable, Sendable {
    public var folder: String?
    /// Nil leaves it to the suggestion.
    public var stays: Bool?

    public init(folder: String? = nil, stays: Bool? = nil) {
        self.folder = folder
        self.stays = stays
    }
}

public struct PlannedItem: Identifiable, Hashable, Sendable {
    /// Why it goes to its folder.
    public enum Reason: Hashable, Sendable {
        case chosen, duplicate, kind
        case rule(String)
        case topic(Evidence?)
    }

    public var item: Item
    /// Below the sorted folder, such as "Bilder/2026".
    public var folder: String
    public var moves: Bool
    public var reason: Reason
    /// The day in the text of the document, if that decides about the folder.
    public var documentDate: Date?
    public var id: URL { item.id }
}

public struct Plan: Sendable {
    public var items: [PlannedItem] = []
    /// Files that are too new to be sorted.
    public var tooNew = 0
    /// Folders that files are sorted into, and folders without a clear subject.
    public var keptFolders = 0

    public var moving: [PlannedItem] { items.filter(\.moves) }

    public init(items: [Item], settings: Settings, choices: [URL: Choice] = [:], documents: [URL: Document] = [:],
                ownFolders: Set<String> = [], duplicates: [URL: URL] = [:],
                now: Date = .now, calendar: Calendar = .current) {
        let limit = calendar.date(byAdding: .day, value: -settings.minAgeDays, to: now) ?? now
        let own = Self.destinations(settings: settings, ownFolders: ownFolders)
        for item in items {
            if item.folder != nil && own.contains(Self.topFolder(item.name)) {
                keptFolders += 1
                continue
            }
            if settings.minAgeDays > 0 && item.date > limit {
                tooNew += 1
                continue
            }
            let choice = choices[item.id] ?? Choice()
            let document = settings.readsFiles ? documents[item.id] : nil
            let isDuplicate = settings.collectsDuplicates && duplicates[item.id] != nil
            let kind = document?.isScreenshot == true ? Category.screenshots : item.category
            let base: String
            let reason: PlannedItem.Reason
            if let folder = choice.folder {
                (base, reason) = (folder, .chosen)
            } else if isDuplicate {
                (base, reason) = (DuplicateFinder.folder, .duplicate)
            } else if let rule = settings.rules.first(where: { $0.path != nil && $0.matches(item.name, document) }) {
                (base, reason) = (rule.path!, .rule(rule.text))
            } else if let topic = document?.topic {
                (base, reason) = (topic.rawValue, .topic(document?.evidence))
            } else if let kind {
                (base, reason) = (kind.rawValue, .kind)
            } else if item.folder?.isExtracted == true {
                (base, reason) = (Category.archives.rawValue, .kind)
            } else {
                keptFolders += 1
                continue
            }
            // Photos count from the day of the file, and so does a folder with several documents.
            let isWritten = item.folder == nil && (document?.topic != nil || ![.images, .screenshots].contains(kind))
            let written = isWritten && settings.arrangement != .kind && Self.isDivided(base) ? document?.date : nil
            self.items.append(PlannedItem(
                item: item,
                folder: Self.path(base, date: written ?? calendar.dateComponents([.year, .month], from: item.date),
                                  settings.arrangement),
                moves: choice.stays.map { !$0 } ?? item.isTicked,
                reason: reason,
                documentDate: written.flatMap(Calendar(identifier: .gregorian).date)))
        }
    }

    /// The names of all folders at the top that files can be sorted into, in lower case.
    private static func destinations(settings: Settings, ownFolders: Set<String>) -> Set<String> {
        var names = Array(ownFolders) + settings.rules.compactMap(\.path)
        names += Category.allCases.map(\.rawValue)
        names += Topic.allCases.map(\.rawValue)
        names.append(DuplicateFinder.folder)
        return Set(names.map(topFolder))
    }

    /// The existing folders below the root that hold sorted files, without the one for duplicates.
    public static func sortedFolders(in root: URL, settings: Settings, ownFolders: Set<String>) -> [URL] {
        let names = destinations(settings: settings, ownFolders: ownFolders)
            .subtracting([topFolder(DuplicateFinder.folder)])
        return ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])
            .filter { names.contains(topFolder($0)) }
            .map { root.appending(path: $0) }
    }

    private static func topFolder(_ path: String) -> String {
        path.prefix { $0 != "/" }.lowercased().precomposedStringWithCanonicalMapping
    }

    /// Only the folders of kinds and topics are divided by date, a rule names its exact folder.
    private static func isDivided(_ base: String) -> Bool {
        Category(rawValue: base) != nil || Topic(rawValue: base) != nil
    }

    private static func path(_ base: String, date: DateComponents, _ arrangement: Settings.Arrangement) -> String {
        guard isDivided(base) else { return base }
        switch arrangement {
        case .kind: return base
        case .kindAndYear: return base + String(format: "/%04d", date.year!)
        case .kindAndMonth: return base + String(format: "/%04d-%02d", date.year!, date.month!)
        }
    }
}
