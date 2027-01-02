import Foundation

/// A file that the user sent to another folder than the suggested one.
public struct Correction: Codable, Sendable {
    public var path: String
    public var folder: String
    /// Companies and web addresses in the file, to compare it when it is sorted and gone from the list.
    var names: [String]

    public init(_ item: Item, document: Document?, folder: String) {
        path = item.url.path
        names = document?.names ?? []
        self.folder = folder
    }

    var url: URL { URL(filePath: path) }
    var name: String { url.lastPathComponent }
}

/// Keeps the last corrections, so that the app also learns from single ones over time.
public struct CorrectionStore: Sendable {
    private static let limit = 200
    private let file: URL
    public private(set) var all: [Correction]

    public init(folder: URL) {
        file = folder.appending(path: "corrections.json")
        all = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Correction].self, from: $0) } ?? []
    }

    /// Nil for the folder forgets the file.
    public mutating func set(_ folder: String?, for item: Item, document: Document?) throws {
        all.removeAll { $0.path == item.url.path }
        if let folder { all.append(Correction(item, document: document, folder: folder)) }
        all = all.suffix(Self.limit)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(all).write(to: file, options: .atomic)
        // It holds names from documents, so nobody else on this Mac may read it.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
