import Foundation
import Testing
@testable import FolderCore

/// A folder that is removed after the test.
final class Sandbox {
    let base = FileManager.default.temporaryDirectory.appending(path: "foldersweep-\(UUID().uuidString)")
    var root: URL { base.appending(path: "Downloads") }
    var source: Source { Source(name: "Downloads", url: root, usesDateAdded: false) }
    var history: History { History(folder: base.appending(path: "support")) }
    var mover: Mover { Mover(history: history) }

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: base) }

    func write(_ path: String, _ text: String = "x") throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
    func read(_ path: String) -> String? {
        (try? Data(contentsOf: root.appending(path: path))).map { String(decoding: $0, as: UTF8.self) }
    }
    func folder(_ path: String) throws {
        try FileManager.default.createDirectory(at: root.appending(path: path), withIntermediateDirectories: true)
    }
    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: root.appending(path: path).path) }
    func plan(_ settings: Settings = Settings(), _ choices: [URL: Choice] = [:]) throws -> Plan {
        Plan(items: try Scanner.scan(source).items, settings: settings, choices: choices)
    }
}

private func item(_ name: String, _ date: Date = .distantPast) -> Item {
    Item(url: URL(filePath: "/d/\(name)"), date: date, size: 1)
}

@Test func recognizesKinds() {
    #expect(Category(fileName: "Scan.PDF") == .pdfs)
    #expect(Category(fileName: "a.tar.gz") == .archives)
    #expect(Category(fileName: "README") == .other)
    #expect(Category(fileName: "x.unknown") == .other)
}

@Test func scanLeavesFoldersLinksAndUnfinishedDownloads() throws {
    let box = try Sandbox()
    try box.write("a.pdf"); try box.write(".hidden"); try box.write("b.zip.crdownload")
    try box.write("~$letter.docx"); try box.write("Project/inside.pdf")
    try box.folder("Tool.app"); try box.folder("Pictures.photoslibrary")
    try FileManager.default.createSymbolicLink(at: box.root.appending(path: "link.pdf"),
                                               withDestinationURL: box.root.appending(path: "a.pdf"))
    let scan = try Scanner.scan(box.source)
    #expect(scan.items.map(\.name) == ["a.pdf", "Tool.app"])
    #expect(scan.folders == 1)
    #expect(scan.ignored == 4)
}

@Test func scanReportsAMissingFolder() throws {
    let box = try Sandbox()
    #expect(throws: (any Error).self) {
        try Scanner.scan(Source(name: "", url: box.root.appending(path: "none"), usesDateAdded: false))
    }
}

@Test func rulesChoicesAndDates() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let date = Date(timeIntervalSince1970: 1_709_300_000) // 2024-03-01
    let items = ["RECHNUNG 1.pdf", "b.pdf", "c.png", "d.txt"].map { item($0, date) }
    var settings = Settings()
    settings.arrangement = .kindAndMonth
    settings.rules = [Rule(text: "", folder: "Empty"), Rule(text: "b", folder: "../.."),
                      Rule(text: "rechnung", folder: "Money/Invoices")]
    let plan = Plan(items: items, settings: settings,
                    choices: [items[2].id: Choice(folder: "Sonstiges"), items[3].id: Choice(stays: true)],
                    calendar: calendar)
    #expect(plan.items.map(\.folder) == ["Money/Invoices", "PDFs/2024-03", "Sonstiges/2024-03", "Texte/2024-03"])
    #expect(plan.moving.count == 3)
}

@Test func rulesCannotLeaveTheFolder() {
    #expect(Rule(text: "a", folder: "../../etc").path == "etc")
    #expect(Rule(text: "a", folder: "/ A: B //.hidden/").path == "A- B")
    #expect(Rule(text: "a", folder: " / ..").path == nil)
}

@Test func recognizesTopics() {
    let texts: [(String, String, Topic?)] = [
        ("scan1.pdf", "Stadtwerke\nIhre Stromrechnung\nRechnungsnummer: 88\nzahlbar bis 1.2.\nMwSt 19%", .invoices),
        ("a.pdf", "INVOICE\nInvoice number 12\nAmount due $5", .invoices),
        ("b.pdf", "Mietvertrag\nzwischen Vermieter und Mieter, Kündigungsfrist drei Monate", .contracts),
        ("c.pdf", "Finanzamt Musterstadt\nBescheid über Einkommensteuer\nSteuernummer 1", .taxes),
        ("Kontoauszug_12.pdf", "", .bank),
        ("d.pdf", "Versicherungsschein\nHaftpflicht, Versicherungsnummer 3", .insurance),
        ("e.pdf", "Entgeltabrechnung Dezember\nPersonalnummer 7, Sozialversicherung, Krankenkasse", .work),
        ("f.pdf", "Laborbefund\nPatient: M. Muster\nDiagnose", .health),
        ("g.pdf", "Bordkarte\nFlug LH 1, Sitzplatz 3A", .travel),
        ("h.pdf", "Bedienungsanleitung\nSicherheitshinweise", .manuals),
        ("i.pdf", "Abstract\nWe show, as Smith et al. did\nKeywords: x", .papers),
        ("document.pdf", "Hallo zusammen, anbei die Fotos vom Sommerfest.", nil),
        ("empty.pdf", "", nil),
    ]
    for (name, text, topic) in texts { #expect(Topic.suggest(name: name, text: text) == topic, "\(name)") }
}

@Test func termsAreNormalized() {
    #expect(Topic.normalize("Verträge,\n  NEU") == " vertrage neu ")
}

@Test func topicsDecideTheFolder() {
    let items = ["a.pdf", "rechnung.pdf"].map { item($0) }
    var settings = Settings()
    settings.rules = [Rule(text: "rechnung", folder: "Eigene")]
    let topics: [URL: Topic] = [items[0].id: .manuals, items[1].id: .invoices]
    #expect(Plan(items: items, settings: settings, topics: topics).items.map(\.folder) == ["PDFs/Anleitungen", "Eigene"])
    settings.readsPDFs = false
    #expect(Plan(items: items, settings: settings, topics: topics).items[0].folder == "PDFs")
    settings.readsPDFs = true
    settings.arrangement = .kindAndYear
    #expect(Plan(items: [item("a.pdf", Date(timeIntervalSince1970: 1_709_300_000))], settings: settings,
                 topics: topics).items[0].folder == "PDFs/Anleitungen/2024")
}

@Test func topicCacheKeepsOnlyCurrentFiles() throws {
    let box = try Sandbox()
    var cache = TopicCache(folder: box.base)
    let (a, b, c) = (item("a.pdf"), item("b.pdf"), item("c.pdf"))
    cache.set(.bank, for: a); cache.set(nil, for: b); cache.set(.bank, for: c)
    try cache.save(keeping: [a, b])
    let saved = TopicCache(folder: box.base)
    #expect(saved.topic(of: a) == .bank)
    #expect(saved.knows(b) && saved.topic(of: b) == nil)
    #expect(!saved.knows(c))
    #expect(!saved.knows(Item(url: a.url, date: .now, size: 1)))
}

@Test func newFilesStay() {
    let now = Date()
    var settings = Settings()
    settings.minAgeDays = 7
    let plan = Plan(items: [item("new.pdf", now), item("old.pdf", now - 8 * 86400)], settings: settings, now: now)
    #expect(plan.items.map(\.item.name) == ["old.pdf"])
    #expect(plan.tooNew == 1)
}

@Test func sortsAndUndoes() throws {
    let box = try Sandbox()
    try box.write("a.pdf"); try box.write("b.png"); try box.write("Bilder/old.png")
    var settings = Settings()
    settings.arrangement = .kindAndYear
    let plan = try box.plan(settings)
    #expect(try box.mover.sort(plan.moving, in: box.root).moved == 2)
    #expect(try Scanner.scan(box.source).items.isEmpty)
    try box.write("PDFs/.DS_Store")

    let batch = try #require(try box.history.load().first)
    let outcome = try box.mover.undo(batch)
    #expect(outcome.moved == 2 && outcome.failures.isEmpty)
    #expect(box.exists("a.pdf") && box.exists("b.png") && box.exists("Bilder/old.png"))
    // Folders that existed before stay, new ones go.
    #expect(!box.exists("PDFs"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: box.root.appending(path: "Bilder").path) == ["old.png"])
    #expect(try box.history.load().isEmpty)
}

@Test func neverOverwrites() throws {
    let box = try Sandbox()
    try box.write("a.pdf", "new"); try box.write("A.pdf", "upper"); try box.write("PDFs/a.pdf", "old")
    let count = try Scanner.scan(box.source).items.count // 1 where case is ignored
    #expect(try box.mover.sort(box.plan().moving, in: box.root).moved == count)
    #expect(box.read("PDFs/a.pdf") == "old")
    let names = try FileManager.default.contentsOfDirectory(atPath: box.root.appending(path: "PDFs").path)
    #expect(names.count == count + 1)
}

@Test func undoKeepsWhatIsInTheWay() throws {
    let box = try Sandbox()
    try box.write("a.pdf", "sorted"); try box.write("b.pdf")
    _ = try box.mover.sort(box.plan().moving, in: box.root)
    try box.write("a.pdf", "newer")
    try FileManager.default.removeItem(at: box.root.appending(path: "PDFs/b.pdf"))
    let outcome = try box.mover.undo(try #require(try box.history.load().first))
    #expect(outcome.moved == 0 && outcome.failures.count == 2)
    #expect(box.read("a.pdf") == "newer" && box.read("PDFs/a.pdf") == "sorted")
    // Can be tried again once the place is free.
    #expect(try box.history.load().first?.moves.count == 1)
}

@Test func reportsWhatCouldNotMove() throws {
    let box = try Sandbox()
    try box.write("a.pdf"); try box.write("b.png"); try box.write("c.zip")
    let plan = try box.plan()
    try FileManager.default.removeItem(at: box.root.appending(path: "a.pdf"))
    try box.write("Bilder", "a file with the name of the folder")
    let outcome = try box.mover.sort(plan.moving, in: box.root)
    #expect(outcome.moved == 1)
    #expect(Set(outcome.failures.map(\.name)) == ["a.pdf", "b.png"])
    #expect(!box.exists("PDFs") && box.exists("b.png"))
    #expect(try box.history.load().first?.moves.count == 1)
}

@Test func movesNothingWithoutHistory() throws {
    let box = try Sandbox()
    try box.write("a.pdf")
    try Data().write(to: box.base.appending(path: "support")) // a file where the folder should be
    #expect(throws: (any Error).self) { try box.mover.sort(box.plan().moving, in: box.root) }
    #expect(box.exists("a.pdf"))
}

@Test func damagedHistoryIsPutAside() throws {
    let box = try Sandbox()
    let support = box.base.appending(path: "support")
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    try Data("nonsense".utf8).write(to: support.appending(path: "history.json"))
    #expect(try box.history.load().isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: support.path).count == 1)
}
