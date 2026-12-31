import Foundation

public struct Failure: Identifiable, Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// It is no longer where it was sorted to.
        case gone
        /// Another file is now at its old place.
        case occupied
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
}

/// Moves files and moves them back. Never overwrites and never deletes a file.
public struct Mover: Sendable {
    private let history: History
    private var files: FileManager { .default }

    public init(history: History) { self.history = history }

    public func sort(_ items: [PlannedItem], in root: URL) throws -> Outcome {
        var taken: Set<String> = []
        var batch = Batch(root: root, moves: items.map {
            Move(from: $0.item.url, to: freeURL(for: $0.item.name, in: root.appending(path: $0.folder), &taken))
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
        if !outcome.failures.isEmpty {
            removeEmpty(batch.createdFolders)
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
        try history.save(rest)
        return outcome
    }

    /// Also true for a broken link, unlike FileManager.fileExists.
    private func exists(_ url: URL) -> Bool {
        (try? files.attributesOfItem(atPath: url.path)) != nil
    }

    /// Adds a number like Finder does when the name is taken, on disk or by another file of this sort.
    private func freeURL(for name: String, in folder: URL, _ taken: inout Set<String>) -> URL {
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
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
