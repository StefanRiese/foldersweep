import Foundation

public struct Move: Codable, Hashable, Sendable {
    public var from: URL
    public var to: URL
}

/// Everything one click on Sort did, so that it can be undone.
public struct Batch: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var date = Date()
    public var root: URL
    public var moves: [Move]
    public var createdFolders: [URL] = []
    /// Folders that got a color. Missing in the history of version 0.1.
    public var coloredFolders: [URL]?
}

public struct History: Sendable {
    private let file: URL
    private static let limit = 50

    public init(folder: URL) { file = folder.appending(path: "history.json") }

    /// Newest first.
    public func load() throws -> [Batch] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let data = try Data(contentsOf: file)
        do {
            return try JSONDecoder().decode([Batch].self, from: data)
        } catch {
            // Put a damaged file aside instead of overwriting it.
            let aside = file.deletingLastPathComponent()
                .appending(path: "history-damaged-\(UUID().uuidString).json")
            try FileManager.default.moveItem(at: file, to: aside)
            return []
        }
    }

    /// Adds the batch or replaces its earlier version. A batch without moves is removed.
    func save(_ batch: Batch) throws {
        var batches = try load()
        let index = batches.firstIndex { $0.id == batch.id }
        if let index { batches.remove(at: index) }
        if !batch.moves.isEmpty { batches.insert(batch, at: index ?? 0) }
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Array(batches.prefix(Self.limit))).write(to: file, options: .atomic)
    }
}
