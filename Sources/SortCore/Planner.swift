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
    /// Recommendations the user does not want to see again.
    public var declined: [String] = []
    /// The first match wins, before the kind of the file.
    public var rules: [Rule] = []

    public init() {}
}

/// What the user changed about one file.
public struct Choice: Equatable, Sendable {
    public var folder: String?
    public var stays = false

    public init(folder: String? = nil, stays: Bool = false) {
        self.folder = folder
        self.stays = stays
    }
}

public struct PlannedItem: Identifiable, Hashable, Sendable {
    public var item: Item
    /// Below the sorted folder, such as "Bilder/2026".
    public var folder: String
    public var moves: Bool
    public var id: URL { item.id }
}

public struct Plan: Sendable {
    public var items: [PlannedItem] = []
    /// Files that are too new to be sorted.
    public var tooNew = 0

    public var moving: [PlannedItem] { items.filter(\.moves) }

    public init(items: [Item], settings: Settings, choices: [URL: Choice] = [:], documents: [URL: Document] = [:],
                now: Date = .now, calendar: Calendar = .current) {
        let limit = calendar.date(byAdding: .day, value: -settings.minAgeDays, to: now) ?? now
        for item in items {
            if settings.minAgeDays > 0 && item.date > limit {
                tooNew += 1
                continue
            }
            let choice = choices[item.id] ?? Choice()
            let document = settings.readsFiles ? documents[item.id] : nil
            let base = choice.folder
                ?? settings.rules.first { $0.path != nil && $0.matches(item.name, document) }?.path
                ?? document?.topic?.rawValue
                ?? Category(fileName: item.name).rawValue
            self.items.append(PlannedItem(
                item: item,
                folder: Self.path(base, date: item.date, settings.arrangement, calendar),
                moves: !choice.stays))
        }
    }

    /// Only the folders of kinds and topics are divided by date, a rule names its exact folder.
    private static func path(_ base: String, date: Date, _ arrangement: Settings.Arrangement,
                             _ calendar: Calendar) -> String {
        guard Category(rawValue: base) != nil || Topic(rawValue: base) != nil else { return base }
        let parts = calendar.dateComponents([.year, .month], from: date)
        switch arrangement {
        case .kind: return base
        case .kindAndYear: return base + String(format: "/%04d", parts.year!)
        case .kindAndMonth: return base + String(format: "/%04d-%02d", parts.year!, parts.month!)
        }
    }
}
