import Foundation

/// A folder the app can sort.
public struct Source: Identifiable, Hashable, Sendable {
    public var name: String
    public var url: URL
    /// Downloads often carry the date of the server, so there the day they arrived counts.
    public var usesDateAdded: Bool
    public var id: URL { url }

    public init(name: String, url: URL, usesDateAdded: Bool) {
        self.name = name
        self.url = url
        self.usesDateAdded = usesDateAdded
    }
}

/// A loose file, or a package such as an app that looks like one.
public struct Item: Identifiable, Hashable, Sendable {
    public var url: URL
    public var date: Date
    /// Unknown for packages.
    public var size: Int?
    public var id: URL { url }
    public var name: String { url.lastPathComponent }

    public init(url: URL, date: Date, size: Int?) {
        self.url = url
        self.date = date
        self.size = size
    }
}

public struct Scan: Sendable {
    public var items: [Item] = []
    /// Folders stay where they are.
    public var folders = 0
    /// Unfinished downloads, links and packages of an unknown kind stay too.
    public var ignored = 0
}

public enum Scanner {
    private static let unfinished: Set = ["crdownload", "download", "part", "partial", "opdownload", "icloud"]

    /// Looks only at what lies directly in the folder, never into subfolders.
    public static func scan(_ source: Source) throws -> Scan {
        var scan = Scan()
        for name in try FileManager.default.contentsOfDirectory(atPath: source.url.path) {
            if name.hasPrefix(".") { continue }
            let url = source.url.appending(path: name)
            // A file can disappear while the folder is read.
            guard let traits = try? traits(of: url) else { continue }
            if traits.isHidden { continue }
            if traits.isLink || name.hasPrefix("~$") || unfinished.contains(url.pathExtension.lowercased()) {
                scan.ignored += 1
            } else if traits.isDirectory && !traits.isPackage {
                scan.folders += 1
            } else if traits.isDirectory && Category(fileName: name) == .other {
                // Photo libraries, virtual machines and the like belong to an app that expects them here.
                scan.ignored += 1
            } else {
                let date = (source.usesDateAdded ? traits.added : nil) ?? traits.modified
                scan.items.append(Item(url: url, date: date, size: traits.size))
            }
        }
        scan.items.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return scan
    }

    private struct Traits {
        var isHidden = false, isLink = false, isDirectory = false, isPackage = false
        var size: Int?
        var added: Date?
        var modified = Date.distantPast
    }

    private static func traits(of url: URL) throws -> Traits {
        var traits = Traits()
        #if os(macOS)
        let values = try url.resourceValues(forKeys: [
            .isHiddenKey, .isSymbolicLinkKey, .isAliasFileKey, .isDirectoryKey, .isPackageKey,
            .fileSizeKey, .addedToDirectoryDateKey, .contentModificationDateKey,
        ])
        traits.isHidden = values.isHidden ?? false
        traits.isLink = values.isSymbolicLink == true || values.isAliasFile == true
        traits.isDirectory = values.isDirectory ?? false
        traits.isPackage = values.isPackage ?? false
        traits.size = traits.isDirectory ? nil : values.fileSize
        traits.added = values.addedToDirectoryDate
        traits.modified = values.contentModificationDate ?? .distantPast
        #else
        let values = try FileManager.default.attributesOfItem(atPath: url.path)
        let type = values[.type] as? FileAttributeType
        traits.isLink = type == .typeSymbolicLink
        traits.isDirectory = type == .typeDirectory
        traits.isPackage = traits.isDirectory && ["app", "photoslibrary"].contains(url.pathExtension)
        traits.size = traits.isDirectory ? nil : (values[.size] as? NSNumber)?.intValue
        traits.modified = values[.modificationDate] as? Date ?? .distantPast
        #endif
        return traits
    }
}
