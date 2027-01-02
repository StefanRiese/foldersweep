import Foundation

/// A folder the app can sort.
public struct Source: Identifiable, Hashable, Sendable {
    public var name: String
    public var url: URL
    /// Downloads often carry the date of the server, so there the day they arrived counts.
    public var usesDateAdded: Bool
    /// Tick folders with clear content. Elsewhere only extracted archives are ticked, because the user
    /// probably made the other folders on purpose.
    public var ticksFolders: Bool
    /// Name of the SF Symbol in the sidebar.
    public var symbol: String
    /// Added by the user.
    public var isOwn: Bool
    public var id: URL { url }

    public init(name: String, url: URL, usesDateAdded: Bool, ticksFolders: Bool = false,
                symbol: String = "folder", isOwn: Bool = false) {
        self.name = name
        self.url = url
        self.usesDateAdded = usesDateAdded
        self.ticksFolders = ticksFolders
        self.symbol = symbol
        self.isOwn = isOwn
    }
}

/// A loose file, a package such as an app that looks like one, or a subfolder as a whole.
public struct Item: Identifiable, Hashable, Sendable {
    public var url: URL
    public var date: Date
    /// Unknown for packages.
    public var size: Int?
    /// Set for subfolders.
    public var folder: FolderContent?
    /// An archive whose content is in a folder next to it.
    public var wasExtracted = false
    /// Whether it moves if the user does not decide otherwise.
    public var isTicked = true
    public var isScreenshot = false
    public var id: URL { url }
    public var name: String { url.lastPathComponent }

    /// Nil for a folder with mixed content.
    public var category: Category? {
        if let folder { return folder.category }
        return isScreenshot ? .screenshots : Category(fileName: name)
    }
    /// Whether its content can tell what it is about.
    public var isReadable: Bool { folder.map { !$0.documents.isEmpty } ?? Category(fileName: name).isDocument }

    public init(url: URL, date: Date, size: Int?) {
        self.url = url
        self.date = date
        self.size = size
    }
}

public struct Scan: Sendable {
    public var items: [Item] = []
    /// Folders that cannot be moved, such as software projects.
    public var folders = 0
    /// Unfinished downloads, links and packages of an unknown kind stay too.
    public var ignored = 0
}

public enum Scanner {
    private static let unfinished: Set = ["crdownload", "download", "part", "partial", "opdownload", "icloud"]

    /// Lists what lies directly in the folder. Subfolders are looked at, but never taken apart.
    /// Folders that hold one of `others` stay, because those are sorted on their own.
    public static func scan(_ source: Source, others: [URL] = []) throws -> Scan {
        var scan = Scan()
        let names = try FileManager.default.contentsOfDirectory(atPath: source.url.path)
        let archives = Set(names.compactMap(archiveStem))
        var extracted: Set<String> = []
        for name in names {
            if name.hasPrefix(".") { continue }
            let url = source.url.appending(path: name)
            // A file can disappear while the folder is read.
            guard let traits = try? traits(of: url) else { continue }
            if traits.isHidden { continue }
            if traits.isLink || name.hasPrefix("~$") || unfinished.contains(url.pathExtension.lowercased()) {
                scan.ignored += 1
            } else if traits.isDirectory && !traits.isPackage {
                let isExtracted = archives.contains(name.lowercased())
                if others.contains(where: { OwnFolder.contains(url, $0) }) {
                    scan.folders += 1
                    continue
                }
                guard let content = FolderContent(of: url, isExtracted: isExtracted) else {
                    scan.folders += 1
                    continue
                }
                if isExtracted { extracted.insert(name.lowercased()) }
                let date = (source.usesDateAdded ? traits.added : nil) ?? traits.modified
                var item = Item(url: url, date: date, size: content.size)
                item.folder = content
                item.isTicked = isExtracted || source.ticksFolders
                scan.items.append(item)
            } else if traits.isDirectory && Category(fileName: name) == .other {
                // Photo libraries, virtual machines and the like belong to an app that expects them here.
                scan.ignored += 1
            } else {
                let date = (source.usesDateAdded ? traits.added : nil) ?? traits.modified
                var item = Item(url: url, date: date, size: traits.size)
                item.isScreenshot = Category.isScreenshot(url)
                scan.items.append(item)
            }
        }
        for index in scan.items.indices where scan.items[index].folder == nil {
            if let stem = archiveStem(scan.items[index].name) {
                scan.items[index].wasExtracted = extracted.contains(stem)
            }
        }
        scan.items.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return scan
    }

    /// The name of the folder that an archive is extracted to, in lower case.
    private static func archiveStem(_ name: String) -> String? {
        guard Category(fileName: name) == .archives else { return nil }
        let stem = (name as NSString).deletingPathExtension.lowercased()
        return stem.hasSuffix(".tar") ? String(stem.dropLast(4)) : stem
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
