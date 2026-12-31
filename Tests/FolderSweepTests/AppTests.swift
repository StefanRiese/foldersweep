import FolderCore
import Foundation
import Testing
@testable import FolderSweep

@MainActor @Test func demoSortsAndUndoes() async throws {
    let model = try SweepModel.demo()
    defer { try? FileManager.default.removeItem(at: model.sources[0].url.deletingLastPathComponent()) }
    await model.refresh()
    let plan = try #require(model.plan(for: model.source))
    #expect(plan.items.count == 14)
    model.setMoves(false, for: [plan.items[0]])
    model.setFolder("Code", for: plan.items[1])
    #expect(model.plan(for: model.source)?.items[1].folder == "Code")

    await model.sort()
    #expect(model.report?.failures.isEmpty == true)
    #expect(model.plan(for: model.source)?.items.count == 1)

    await model.undo(try #require(model.batches.first))
    #expect(model.plan(for: model.source)?.items.count == 14)
    #expect(model.batches.isEmpty)
}

/// Linux does not know packages and hidden flags, so this part of the scanner is only covered here.
@Test func macScan() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "foldersweep-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    for name in ["Tool.app", "Pictures.photoslibrary", "Folder"] {
        try FileManager.default.createDirectory(at: root.appending(path: name), withIntermediateDirectories: true)
    }
    try Data().write(to: root.appending(path: "a.pdf"))
    let scan = try Scanner.scan(Source(name: "", url: root, usesDateAdded: true))
    #expect(scan.items.map(\.name) == ["a.pdf", "Tool.app"])
    #expect(scan.folders == 1 && scan.ignored == 1)
    #expect(abs(scan.items[0].date.timeIntervalSinceNow) < 60)
}
