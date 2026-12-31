import Foundation

/// What is in a subfolder. It is only ever moved as a whole.
public struct FolderContent: Hashable, Sendable {
    /// The kind of most files, nil if they are mixed.
    public var category: Category?
    /// An archive with the same name is next to it.
    public var isExtracted = false
    /// Some documents that tell what the folder is about.
    public var documents: [URL] = []
    /// The size of all files. Nil if there are too many to look at.
    var size: Int?

    private static let maxFiles = 500
    private static let maxDocuments = 5
    /// Files that only software projects have. Other programs know where those are.
    private static let projectFiles: Set = [
        ".git", ".svn", ".hg", ".venv", "node_modules", "package.json", "Package.swift", "Cargo.toml", "go.mod",
        "CMakeLists.txt", "Makefile", "platformio.ini", "pyproject.toml", "pom.xml", "build.gradle",
    ]

    /// Nil for software projects and folders that cannot be read. They have to stay.
    init?(of folder: URL, isExtracted: Bool) {
        let files = FileManager.default
        guard let top = try? files.contentsOfDirectory(atPath: folder.path) else { return nil }
        if top.contains(where: { $0 == ".git" || $0.hasSuffix(".photoslibrary") }) { return nil }
        if !isExtracted, top.contains(where: {
            Self.projectFiles.contains($0) || $0.hasSuffix(".xcodeproj") || $0.hasSuffix(".xcworkspace")
        }) { return nil }
        self.isExtracted = isExtracted

        guard let content = files.enumerator(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return nil }
        var counts: [Category: Int] = [:]
        var total = 0
        var bytes = 0
        for case let url as URL in content where !url.path.contains("/__MACOSX") {
            let kind = Category(fileName: url.lastPathComponent)
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            // Of the folders only packages count, such as an app.
            let isFolder = values?.isDirectory ?? false
            if isFolder && ![.installers, .texts, .spreadsheets, .presentations].contains(kind) { continue }
            total += 1
            if total > Self.maxFiles { break }
            bytes += values?.fileSize ?? 0
            counts[kind, default: 0] += 1
            if kind.isDocument && !isFolder && documents.count < Self.maxDocuments { documents.append(url) }
        }
        size = total > Self.maxFiles ? nil : bytes
        if let most = counts.max(by: { ($0.value, $1.key.rawValue) < ($1.value, $0.key.rawValue) }),
           most.key != .other, most.value * 10 >= min(total, Self.maxFiles) * 6 {
            category = most.key
        }
    }
}
