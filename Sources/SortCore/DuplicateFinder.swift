import Foundation

/// Finds files with exactly the same content.
public struct DuplicateFinder: Sendable {
    /// The folder for duplicates. For those that the user does not move to the Trash.
    public static let folder = "Duplikate"

    private struct Candidate {
        var url: URL
        var date: Date
        var isSorted: Bool
        /// Changes when the file does.
        var key: String
    }

    /// Results of earlier comparisons, so that big files are not read again and again.
    private var known: [String: Bool] = [:]

    public init() {}

    /// The duplicates among the loose files, each with the file it equals. Files that are sorted already count
    /// as the original, then those not named as a copy, then the oldest one. `isReadable` is asked before a file is opened.
    public mutating func find(among items: [Item], sortedInto folders: [URL],
                              isReadable: (URL) -> Bool = { _ in true }) -> [URL: URL] {
        var bySize: [Int: [Candidate]] = [:]
        for item in items where item.folder == nil {
            guard let size = item.size, size > 0 else { continue }
            bySize[size, default: []].append(candidate(item.url, size, item.date, isSorted: false))
        }
        if bySize.isEmpty { return [:] }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        for folder in folders {
            guard let content = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in content {
                guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                      let size = values.fileSize, bySize[size] != nil else { continue }
                let date = values.contentModificationDate ?? .distantPast
                bySize[size]!.append(candidate(url, size, date, isSorted: true))
            }
        }

        var result: [URL: URL] = [:]
        for candidates in bySize.values where candidates.count > 1 {
            var originals: [Candidate] = []
            for one in candidates.filter({ isReadable($0.url) }).sorted(by: Self.isRatherOriginal) {
                if !one.isSorted, let original = originals.first(where: { isSame($0, one) }) {
                    result[one.url] = original.url
                } else {
                    originals.append(one)
                }
            }
        }
        return result
    }

    #if os(macOS)
    public static func trash(_ duplicates: [URL: URL]) -> Outcome {
        trash(duplicates) { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    }
    #endif

    /// Moves duplicates to the Trash, but only those whose original is still there with the same content.
    static func trash(_ duplicates: [URL: URL], using remove: (URL) throws -> Void) -> Outcome {
        var outcome = Outcome()
        for (url, original) in duplicates.sorted(by: { $0.key.path < $1.key.path }) {
            // An original that goes itself would leave nothing.
            guard url != original, duplicates[original] == nil,
                  FileManager.default.contentsEqual(atPath: url.path, andPath: original.path) else {
                outcome.failures.append(Failure(name: url.lastPathComponent, reason: .noDuplicate))
                continue
            }
            do {
                try remove(url)
                outcome.moved += 1
            } catch {
                outcome.failures.append(Failure(name: url.lastPathComponent, reason: .system(error.localizedDescription)))
            }
        }
        return outcome
    }

    private func candidate(_ url: URL, _ size: Int, _ date: Date, isSorted: Bool) -> Candidate {
        Candidate(url: url, date: date, isSorted: isSorted,
                  key: "\(url.path)|\(size)|\(date.timeIntervalSince1970)")
    }

    private static func isRatherOriginal(_ a: Candidate, _ b: Candidate) -> Bool {
        if a.isSorted != b.isSorted { return a.isSorted }
        let (first, second) = (a.url.lastPathComponent, b.url.lastPathComponent)
        if isNamedAsCopy(first) != isNamedAsCopy(second) { return isNamedAsCopy(second) }
        if a.date != b.date { return a.date < b.date }
        return first.count != second.count ? first.count < second.count : first < second
    }

    /// Such as "a (1).pdf", "a copy.pdf" or "a Kopie 2.pdf".
    static func isNamedAsCopy(_ name: String) -> Bool {
        (name as NSString).deletingPathExtension
            .range(of: #"( ?\(\d+\)|[ -](copy|kopie)( \d+)?)$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private mutating func isSame(_ a: Candidate, _ b: Candidate) -> Bool {
        let key = a.key + "\n" + b.key
        if let result = known[key] { return result }
        let result = FileManager.default.contentsEqual(atPath: a.url.path, andPath: b.url.path)
        known[key] = result
        return result
    }
}
