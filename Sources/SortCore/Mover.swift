import Foundation

public struct Failure: Identifiable, Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// It is no longer where it was sorted to.
        case gone
        /// Another file is now at its old place.
        case occupied
        /// The original has changed or is gone.
        case noDuplicate
        case system(String)
    }

    public var id = UUID()
    public var name: String
    public var reason: Reason

    public init(name: String, reason: Reason) {
        self.name = name
        self.reason = reason
    }
}

public struct Outcome: Sendable {
    public var moved = 0
    public var failures: [Failure] = []

    public init() {}
}

/// Moves files and whole folders, and moves them back. Never overwrites and never deletes a file.
public struct Mover: Sendable {
    private let history: History
    private var files: FileManager { .default }

    public init(history: History) { self.history = history }

    public func sort(_ items: [PlannedItem], in root: URL, colors: Bool = false) throws -> Outcome {
        var taken: Set<String> = []
        var batch = Batch(root: root, moves: items.map {
            Move(from: $0.item.url, to: freeURL(for: $0.item, in: root.appending(path: $0.folder), &taken))
        })
        guard !batch.moves.isEmpty else { return Outcome() }
        batch.createdFolders = missingFolders(for: batch.moves, below: root)
        // Written before anything moves: after a crash the sort can still be undone.
        try history.save(batch)

        var outcome = Outcome()
        var done: [Move] = []
        for move in batch.moves {
            do {
                try files.createDirectory(at: move.to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try files.moveItem(at: move.from, to: move.to)
                done.append(move)
            } catch {
                outcome.failures.append(Failure(name: move.from.lastPathComponent, reason: .system(error.localizedDescription)))
            }
        }
        if !outcome.failures.isEmpty { removeEmpty(batch.createdFolders) }
        if colors { batch.coloredFolders = color(done, below: root) }
        if !outcome.failures.isEmpty || batch.coloredFolders?.isEmpty == false {
            batch.moves = done
            try history.save(batch)
        }
        outcome.moved = done.count
        return outcome
    }

    /// Files that cannot go back now stay in the history, files that are gone do not.
    public func undo(_ batch: Batch) throws -> Outcome {
        var outcome = Outcome()
        var left: [Move] = []
        for move in batch.moves {
            let name = move.to.lastPathComponent
            guard exists(move.to) else {
                // Without a file at either place it was renamed, moved or deleted since.
                if !exists(move.from) {
                    outcome.failures.append(Failure(name: name, reason: .gone))
                }
                continue
            }
            do {
                if exists(move.from) {
                    outcome.failures.append(Failure(name: name, reason: .occupied))
                    left.append(move)
                } else {
                    try files.moveItem(at: move.to, to: move.from)
                    outcome.moved += 1
                }
            } catch {
                outcome.failures.append(Failure(name: name, reason: .system(error.localizedDescription)))
                left.append(move)
            }
        }
        removeEmpty(batch.createdFolders)
        var rest = batch
        rest.moves = left
        if left.isEmpty { try removeColors(of: batch) }
        try history.save(rest)
        return outcome
    }

    /// Colors every folder on the way to a moved file. Returns those that had no color before.
    private func color(_ moves: [Move], below root: URL) -> [URL] {
        var seen: Set<URL> = []
        var colored: [URL] = []
        for move in moves {
            var folder = move.to.deletingLastPathComponent()
            while folder.path.count > root.path.count, seen.insert(folder).inserted {
                if color(of: folder, below: root).paint(folder) { colored.append(folder) }
                folder = folder.deletingLastPathComponent()
            }
        }
        return colored
    }

    private func color(of folder: URL, below root: URL) -> FolderColor {
        FolderColor(folder: String(folder.path.dropFirst(root.path.count).drop { $0 == "/" }))
    }

    /// Folders that another sort still uses keep their color.
    private func removeColors(of batch: Batch) throws {
        let others = try history.load().filter { $0.id != batch.id }.flatMap(\.moves)
        for folder in batch.coloredFolders ?? [] where exists(folder) {
            if !others.contains(where: { $0.to.path.hasPrefix(folder.path + "/") }) {
                color(of: folder, below: batch.root).remove(from: folder)
            }
        }
    }

    /// Also true for a broken link, unlike FileManager.fileExists.
    private func exists(_ url: URL) -> Bool {
        (try? files.attributesOfItem(atPath: url.path)) != nil
    }

    /// Adds a number like Finder does when the name is taken, on disk or by another file of this sort.
    private func freeURL(for item: Item, in folder: URL, _ taken: inout Set<String>) -> URL {
        let name = item.name
        // The end of a folder name such as "Tool v1.2" is no extension.
        let ext = item.folder == nil ? (name as NSString).pathExtension : ""
        let stem = item.folder == nil ? (name as NSString).deletingPathExtension : name
        var url = folder.appending(path: name)
        var number = 2
        // Mac volumes usually ignore case.
        while exists(url) || taken.contains(url.path.lowercased()) {
            url = folder.appending(path: ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)")
            number += 1
        }
        taken.insert(url.path.lowercased())
        return url
    }

    private func missingFolders(for moves: [Move], below root: URL) -> [URL] {
        var missing: Set<URL> = []
        for move in moves {
            var folder = move.to.deletingLastPathComponent()
            while folder.path.count > root.path.count, !exists(folder), missing.insert(folder).inserted {
                folder = folder.deletingLastPathComponent()
            }
        }
        return Array(missing)
    }

    /// Removes folders this app created, if nothing but Finder's own file is in them.
    private func removeEmpty(_ folders: [URL]) {
        for folder in folders.sorted(by: { $0.path.count > $1.path.count }) {
            guard let content = try? files.contentsOfDirectory(atPath: folder.path),
                  content.allSatisfy({ $0 == ".DS_Store" }) else { continue }
            if !content.isEmpty { try? files.removeItem(at: folder.appending(path: ".DS_Store")) }
            // Unlike removeItem, rmdir fails if a file arrived in the meantime.
            rmdir(folder.path)
        }
    }
}
