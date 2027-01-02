import Foundation

/// Finds the day a document was written. Only dates with a clear meaning count, not those of a birth or a deadline.
enum DocumentDate {
    private static let months = [
        ["januar", "january", "jan"], ["februar", "february", "feb"], ["marz", "march", "mar", "mrz"],
        ["april", "apr"], ["mai", "may"], ["juni", "june", "jun"], ["juli", "july", "jul"],
        ["august", "aug"], ["september", "sept", "sep"], ["oktober", "october", "okt", "oct"],
        ["november", "nov"], ["dezember", "december", "dez", "dec"],
    ]
    private static let month = "(?:" + months.joined().joined(separator: "|") + ")"
    private static let date = [
        #"\d{4}-\d{2}-\d{2}"#, #"\d{1,2}\. ?\d{1,2}\. ?(?:\d{4}|\d{2})"#, #"\d{1,2}/\d{1,2}/\d{4}"#,
        #"\d{1,2}\.? ?"# + month + #"\.? \d{4}"#, month + #"\.? \d{1,2},? \d{4}"#,
    ].joined(separator: "|")

    /// The clearest first. The text has no accents and is in lower case.
    private static let expressions = [
        // In a table the value can be below, after the names of other columns.
        #"(?:rechnungsdatum|ausstellungsdatum|belegdatum|briefdatum|invoice date|issue date|date of issue)\D{0,60}?"#,
        #"^[ \t]*(?:datum|date)\s*:?\s*"#,
        #"(?<![\p{L}-])datum\s*:?\s*"#,
        // "Musterstadt, den 1. März 2026"
        #"^[ \t]*(?!(?:mon|diens|donners|frei|sams|sonn)tag|mittwoch|\w+day)\p{L}[\p{L} .-]{1,40}, (?:den )?"#,
    ].map { try! NSRegularExpression(pattern: $0 + "(" + date + #")(?![\d/])"#, options: .anchorsMatchLines) }

    static func find(in text: String, now: Date = .now) -> DateComponents? {
        let text = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let range = NSRange(text.startIndex..., in: text)
        for expression in expressions {
            for match in expression.matches(in: text, range: range) {
                if let found = Range(match.range(at: 1), in: text), let date = parse(text[found], now: now) { return date }
            }
        }
        return nil
    }

    /// Nil for dates that do not exist, lie in the future, or could mean two days, such as 3/4/2026.
    private static func parse(_ text: Substring, now: Date) -> DateComponents? {
        let numbers = text.split { !$0.isNumber }.compactMap { Int($0) }
        var (year, month, day) = (0, 0, 0)
        if let word = text.split(whereSeparator: { !$0.isLetter }).first {
            guard numbers.count == 2, let index = months.firstIndex(where: { $0.contains(String(word)) }) else { return nil }
            (year, month, day) = (numbers[1], index + 1, numbers[0])
        } else {
            guard numbers.count == 3 else { return nil }
            if text.contains("-") {
                (year, month, day) = (numbers[0], numbers[1], numbers[2])
            } else {
                (year, month, day) = (numbers[2], numbers[1], numbers[0])
                if text.contains("/") {
                    if month > 12 { (month, day) = (day, month) } else if day <= 12 && day != month { return nil }
                }
            }
        }
        if year < 100 { year += 2000 }
        let calendar = Calendar(identifier: .gregorian)
        let parts = DateComponents(year: year, month: month, day: day)
        guard year >= 1980, let date = calendar.date(from: parts), date <= now,
              calendar.dateComponents([.year, .month, .day], from: date) == parts else { return nil }
        return parts
    }
}
