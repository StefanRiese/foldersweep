import Foundation

/// Why a folder cannot be added to the sidebar.
public enum FolderProblem: Error, Sendable {
    case missing
    /// It belongs to macOS, an app or a software project, where nothing may be moved.
    case notForSorting
    case alreadyListed
}

public enum OwnFolder {
    /// Nil if the folder can be sorted.
    public static func problem(with folder: URL, listed: [URL], home: URL) -> FolderProblem? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue
        else { return .missing }
        let path = clean(folder)
        let home = clean(home)
        if listed.contains(where: { clean($0) == path }) { return .alreadyListed }
        // The home folder and everything above it.
        if path == "/" || path == "/volumes" || (home + "/").hasPrefix(path + "/") { return .notForSorting }
        let clouds = ["mobile documents", "cloudstorage"].map { "\(home)/library/\($0)/" }
        let forbidden = ["/system", "/library", "/applications", "/usr", "/bin", "/sbin", "/opt", "/dev",
                         home + "/library", home + "/applications"]
        if forbidden.contains(where: { (path + "/").hasPrefix($0 + "/") }),
           !clouds.contains(where: { path.hasPrefix($0) }) { return .notForSorting }
        if path.split(separator: "/").contains(where: {
            $0.hasPrefix(".") || $0.hasSuffix(".app") || $0.hasSuffix(".photoslibrary")
        }) { return .notForSorting }
        return FolderContent(of: folder, isExtracted: false) == nil ? .notForSorting : nil
    }

    /// Mac volumes usually ignore case.
    private static func clean(_ url: URL) -> String {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    /// Whether this is the folder or lies in it.
    static func contains(_ folder: URL, _ other: URL) -> Bool {
        (clean(other) + "/").hasPrefix(clean(folder) + "/")
    }
}
