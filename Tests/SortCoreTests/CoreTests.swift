import Foundation
import Testing
@testable import SortCore

/// A folder that is removed after the test.
final class Sandbox {
    let base = FileManager.default.temporaryDirectory.appending(path: "sortbuddy-\(UUID().uuidString)")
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
    #expect(scan.items.map(\.name) == ["a.pdf", "Project", "Tool.app"])
    #expect(scan.folders == 0)
    #expect(scan.ignored == 4)
}

@Test func looksIntoFolders() throws {
    let box = try Sandbox()
    try box.write("arm.zip"); try box.write("arm/a.stl"); try box.write("arm/parts/b.stl"); try box.write("arm/readme.md")
    try box.write("mix.tar.gz"); try box.write("mix/a.stl"); try box.write("mix/b.mp3"); try box.write("mix/__MACOSX/c.mp3")
    try box.write("Trip/a.jpg"); try box.write("Trip/b.jpg")
    try box.write("Stuff/a.jpg"); try box.write("Stuff/b.mp3")
    try box.write("app/package.json"); try box.write("app/a.jpg")
    try box.write("cloned.zip"); try box.write("cloned/.git/config")
    try box.write("Archive.zip"); try box.write("Archive/old.zip")
    let scan = try Scanner.scan(box.source)
    #expect(scan.folders == 2) // the software projects
    #expect(scan.items.filter(\.wasExtracted).map(\.name) == ["Archive.zip", "arm.zip", "mix.tar.gz"])

    let plan = try box.plan()
    let folders = Dictionary(uniqueKeysWithValues: plan.items.filter { $0.item.folder != nil }.map { ($0.item.name, $0) })
    #expect(folders.mapValues(\.folder) == ["arm": "3D-Modelle", "mix": "Archive", "Trip": "Bilder"])
    // Outside of Downloads only extracted archives are ticked.
    #expect(folders.mapValues(\.moves) == ["arm": true, "mix": true, "Trip": false])
    #expect(plan.keptFolders == 2) // Stuff is mixed, Archive is a destination
    let ticked = Source(name: "", url: box.root, usesDateAdded: false, ticksFolders: true)
    #expect(try Scanner.scan(ticked).items.first { $0.name == "Trip" }?.isTicked == true)

    #expect(try box.mover.sort(plan.moving, in: box.root).failures.isEmpty)
    #expect(box.exists("3D-Modelle/arm/parts/b.stl") && box.exists("Archive/arm.zip") && box.exists("Trip/a.jpg"))
    _ = try box.mover.undo(try #require(try box.history.load().first))
    #expect(box.exists("arm/parts/b.stl") && box.exists("arm.zip") && box.exists("Archive/old.zip"))
    #expect(!box.exists("3D-Modelle"))
}

@Test func foldersWithTheSameNameAreNotMerged() throws {
    let box = try Sandbox()
    try box.write("v1.2.zip"); try box.write("v1.2/new.stl"); try box.write("3D-Modelle/v1.2/old.stl")
    _ = try box.mover.sort(box.plan().moving, in: box.root)
    #expect(box.exists("3D-Modelle/v1.2/old.stl") && box.exists("3D-Modelle/v1.2 2/new.stl"))
}

@Test func foldersOfEarlierSortsStay() throws {
    let box = try Sandbox()
    try box.write("Eigene/a.jpg")
    let items = try Scanner.scan(box.source).items
    #expect(Plan(items: items, settings: Settings()).items.count == 1)
    #expect(Plan(items: items, settings: Settings(), ownFolders: ["eigene/2026"]).items.isEmpty)
    var settings = Settings()
    settings.rules = [Rule(text: "x", folder: "eigene/Sub")]
    #expect(Plan(items: items, settings: settings).items.isEmpty)
}

@Test func topicOfAFolder() {
    #expect(Topic.common(folder: "Steuererklärung 2024", topics: []) == .taxes)
    #expect(Topic.common(folder: "Post", topics: [.bank, .bank, nil]) == .bank)
    #expect(Topic.common(folder: "Post", topics: [.bank, .health]) == nil)
    #expect(Topic.common(folder: "Post", topics: [nil, nil, .bank]) == nil)
}

@Test func colorsOfFolders() {
    #expect(FolderColor(folder: "Rechnungen") == .green)
    #expect(FolderColor(folder: "Bilder/2026") == .blue)
    #expect(FolderColor(folder: "Finanzen/Rechnungen") == .purple)
}

@Test func readsSettingsAndHistoryOfVersion01() throws {
    let settings = try JSONDecoder().decode(Settings.self, from: Data(#"""
        {"arrangement":"kindAndYear","minAgeDays":7,"readsFiles":false,"declined":["A"],
         "rules":[{"id":"8A7A5F0C-6A0E-4B62-9D7E-0D9B1C3B2F11","text":"x","folder":"Y"}]}
        """#.utf8))
    #expect(settings.arrangement == .kindAndYear && settings.rules.count == 1 && settings.colorsFolders)
    let box = try Sandbox()
    let support = box.base.appending(path: "support")
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    try Data(#"""
        [{"id":"8A7A5F0C-6A0E-4B62-9D7E-0D9B1C3B2F11","date":1,"root":"file:///d/","moves":[
          {"from":"file:///d/a","to":"file:///d/b/a"}],"createdFolders":[]}]
        """#.utf8).write(to: support.appending(path: "history.json"))
    #expect(try box.history.load().count == 1)
}

@Test func findsDuplicates() throws {
    let box = try Sandbox()
    try box.write("a.pdf", "same"); try box.write("a (1).pdf", "same"); try box.write("b.pdf", "diff")
    try box.write("new.jpg", "photo"); try box.write("Bilder/2026/old.jpg", "photo")
    try box.write("empty 1.txt", ""); try box.write("empty 2.txt", "")
    let day = Date(timeIntervalSince1970: 1_700_000_000)
    for name in ["a.pdf", "a (1).pdf"] {
        try FileManager.default.setAttributes([.modificationDate: day], ofItemAtPath: box.root.appending(path: name).path)
    }
    let items = try Scanner.scan(box.source).items
    let folders = Plan.sortedFolders(in: box.root, settings: Settings(), ownFolders: [])
    #expect(folders.map(\.lastPathComponent) == ["Bilder"])
    var finder = DuplicateFinder()
    let duplicates = finder.find(among: items, sortedInto: folders)
    #expect(Dictionary(uniqueKeysWithValues: duplicates.map { ($0.key.lastPathComponent, $0.value.lastPathComponent) })
            == ["a (1).pdf": "a.pdf", "new.jpg": "old.jpg"])
    #expect(finder.find(among: items, sortedInto: folders) == duplicates)
    #expect(finder.find(among: items, sortedInto: folders, isReadable: { _ in false }).isEmpty)

    var settings = Settings()
    let plan = Plan(items: items, settings: settings, duplicates: duplicates)
    #expect(plan.items.filter { $0.folder == "Duplikate" }.map(\.item.name) == ["a (1).pdf", "new.jpg"])
    settings.collectsDuplicates = false
    #expect(!Plan(items: items, settings: settings, duplicates: duplicates).items.contains { $0.folder == "Duplikate" })

    // A file that changed is compared again.
    try box.write("a (1).pdf", "sam3")
    #expect(finder.find(among: try Scanner.scan(box.source).items, sortedInto: []).isEmpty)

    _ = try box.mover.sort(plan.moving, in: box.root)
    #expect(box.exists("Duplikate/new.jpg"))
    #expect(!Plan.sortedFolders(in: box.root, settings: Settings(), ownFolders: ["Duplikate"])
        .contains { $0.lastPathComponent == "Duplikate" })
}

@Test func theCopyIsTheDuplicate() throws {
    for name in ["a (1).pdf", "a(2).pdf", "a copy.pdf", "a Kopie 2.pdf"] { #expect(DuplicateFinder.isNamedAsCopy(name)) }
    for name in ["a.pdf", "Photocopy.pdf", "Report 2024.pdf", "a (final).pdf"] {
        #expect(!DuplicateFinder.isNamedAsCopy(name))
    }
    let box = try Sandbox()
    try box.write("a.pdf"); try box.write("a (1).pdf")
    // Also if the copy is older.
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)],
                                          ofItemAtPath: box.root.appending(path: "a (1).pdf").path)
    var finder = DuplicateFinder()
    let found = finder.find(among: try Scanner.scan(box.source).items, sortedInto: [])
    #expect(found.keys.map(\.lastPathComponent) == ["a (1).pdf"])
}

@Test func trashesOnlyRealDuplicates() throws {
    let box = try Sandbox()
    try box.write("a.pdf", "same"); try box.write("a 2.pdf", "same")
    try box.write("b.pdf", "old"); try box.write("b 2.pdf", "new"); try box.write("c 2.pdf", "x")
    func url(_ name: String) -> URL { box.root.appending(path: name) }
    var trashed: [String] = []
    let outcome = DuplicateFinder.trash([url("a 2.pdf"): url("a.pdf"), url("b 2.pdf"): url("b.pdf"),
                                         url("c 2.pdf"): url("c.pdf")]) { trashed.append($0.lastPathComponent) }
    #expect(trashed == ["a 2.pdf"] && outcome.moved == 1)
    #expect(outcome.failures.map(\.reason) == [.noDuplicate, .noDuplicate])
    // Two files that name each other as the original both stay.
    let loop = DuplicateFinder.trash([url("a 2.pdf"): url("a.pdf"), url("a.pdf"): url("a 2.pdf")]) { _ in }
    #expect(loop.moved == 0)
}

@Test func checksOwnFolders() throws {
    let box = try Sandbox()
    for path in ["Good", "Project/.git", "Tool.app/Contents", ".hidden/in", "Library/Caches",
                 "Library/Mobile Documents/com~apple~CloudDocs/Scans"] { try box.folder(path) }
    try box.write("file.pdf")
    func problem(_ path: String, listed: [String] = []) -> FolderProblem? {
        OwnFolder.problem(with: box.root.appending(path: path), listed: listed.map { box.root.appending(path: $0) },
                          home: box.root)
    }
    #expect(problem("Good") == nil)
    #expect(problem("Library/Mobile Documents/com~apple~CloudDocs/Scans") == nil)
    #expect(problem("Good", listed: ["Good"]) == .alreadyListed)
    #expect(problem("none") == .missing && problem("file.pdf") == .missing)
    for path in ["Project", "Tool.app", "Tool.app/Contents", ".hidden/in", "Library", "Library/Caches", ""] {
        #expect(problem(path) == .notForSorting, "\(path)")
    }
    for path in ["/", "/usr", "/usr/lib", box.base.path] {
        #expect(OwnFolder.problem(with: URL(filePath: path), listed: [], home: box.root) == .notForSorting, "\(path)")
    }
}

@Test func foldersInTheSidebarStay() throws {
    let box = try Sandbox()
    try box.write("Scans/a.jpg"); try box.write("Work/In/b.jpg"); try box.write("Trip/c.jpg"); try box.write("Scans 2/d.jpg")
    let others = [box.root.appending(path: "Scans"), box.root.appending(path: "Work/In"), box.base]
    let scan = try Scanner.scan(box.source, others: others)
    #expect(scan.items.map(\.name) == ["Scans 2", "Trip"] && scan.folders == 2)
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
        ("k.jpg", "Ihre Krankenkasse\nVersichertennummer A1", .healthInsurance),
        ("l.pdf", "Renteninformation 2026\nDeutsche Rentenversicherung", .pension),
        ("m.pdf", "Nebenkostenabrechnung 2025 für Mieter", .housing),
        ("Rechnungen 2025.xlsx", "", .invoices),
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

@Test func findsTheDateOfADocument() {
    let now = Date(timeIntervalSince1970: 1_798_800_000) // 2027-01-01
    func date(_ text: String) -> [Int]? {
        DocumentDate.find(in: text, now: now).map { [$0.year!, $0.month!, $0.day!] }
    }
    for text in ["Rechnungsdatum: 12.03.2024", "Rechnungsdatum Kundennummer\n12.03.24 4711", "Invoice date March 12, 2024",
                 "Datum 2024-03-12", "Musterstadt, den 12. März 2024", "Berlin, 12.3.2024", "Date: 12 Mar 2024",
                 "Date: 3/12/2024\nInvoice date 12/3/2024\nDatum: 12.03.2024",
                 "Köln, 1.1.2023\nRechnungsdatum 12.03.2024"] {
        #expect(date(text) == [2024, 3, 12], "\(text)")
    }
    #expect(date("Date: 3/13/2024") == [2024, 3, 13])
    for text in ["Geburtsdatum: 12.03.1984", "Date of birth: 12.03.1984", "Due date: 12.03.2024", "zahlbar bis 12.03.2024",
                 "Datum: 31.02.2024", "Datum: 12.03.2031", "Date: 3/4/2024", "Montag, 12.03.2024", "Datum: 12.03.20245", ""] {
        #expect(date(text) == nil, "\(text)")
    }
}

@Test func dateOfTheDocumentDecidesAboutTheYear() {
    let file = Date(timeIntervalSince1970: 1_767_225_600 + 86400 * 40) // 2026-02
    let items = ["a.pdf", "b.pdf", "c.jpg"].map { item($0, file) }
    let text = "Rechnungsdatum 12.03.2024"
    let documents = [items[0].id: Document(text: text, topic: .invoices), items[1].id: Document(text: "", topic: .invoices),
                     items[2].id: Document(text: text, topic: nil)]
    var settings = Settings()
    settings.arrangement = .kindAndMonth
    let plan = Plan(items: items, settings: settings, documents: documents)
    #expect(plan.items.map(\.folder) == ["Rechnungen/2024-03", "Rechnungen/2026-02", "Bilder/2026-02"])
    #expect(plan.items.map { $0.documentDate != nil } == [true, false, false])
    settings.arrangement = .kind
    #expect(Plan(items: items, settings: settings, documents: documents).items[0].documentDate == nil)
}

@Test func tellsWhy() {
    func evidence(_ name: String, _ text: String, _ clues: Clues = Clues()) -> Evidence? {
        Topic.find(name: name, text: text, clues: clues)?.evidence
    }
    #expect(evidence("Kontoauszug_12.pdf", "") == Evidence(.name, "Kontoauszug"))
    #expect(evidence("a.pdf", "Ihre Stromrechnung\nRechnungsnummer: 88") == Evidence(.text, "Rechnungsnummer"))
    #expect(evidence("a.pdf", "Überweisungsschein vom Arzt") == Evidence(.text, "Überweisungsschein"))
    var clues = Clues()
    clues.heading = "Ihre Stromrechnung"
    #expect(evidence("a.pdf", "", clues) == Evidence(.heading, "Stromrechnung"))
    clues = Clues()
    clues.program = "MuseScore 4"
    #expect(evidence("a.pdf", "", clues) == Evidence(.program, "MuseScore"))
    #expect(Topic.find(folder: "Post", topics: [.bank])?.evidence == Evidence(.documents))

    let items = ["Telekom.pdf", "b.pdf", "c.pdf", "d.pdf"].map { item($0) }
    var settings = Settings()
    settings.rules = [Rule(text: "Telekom", folder: "T")]
    let bank = Document(Reading(text: "", topic: .bank, evidence: Evidence(.model)))
    let plan = Plan(items: items, settings: settings, choices: [items[1].id: Choice(folder: "Code")],
                    documents: [items[2].id: bank])
    #expect(plan.items.map(\.reason) == [.rule("Telekom"), .chosen, .topic(Evidence(.model)), .kind])
}

@Test func learnsFromCorrections() {
    let items = ["a.pdf", "b.pdf", "c.pdf", "Meter x.pdf"].map { item($0) }
    var documents = Dictionary(uniqueKeysWithValues: items.prefix(3).map {
        ($0.id, Document(text: "Nordwind Energie GmbH", topic: .invoices))
    })
    documents[items[3].id] = Document(text: "Other Works GmbH", topic: nil)
    var settings = Settings()
    func learn(_ corrections: [Correction]) -> [Recommendation] {
        Recommender.learn(from: corrections, items: items, documents: documents, settings: settings)
    }
    func moved(_ index: Int, _ folder: String) -> Correction {
        Correction(items[index], document: documents[items[index].id], folder: folder)
    }
    let two = [moved(0, "Wohnen"), moved(1, "Wohnen")]
    #expect(learn([two[0]]).isEmpty)
    #expect(learn(two) == [Recommendation(name: "Nordwind Energie", count: 3, chosen: "Wohnen")])
    #expect(learn(two)[0].rule.folder == "Wohnen")
    // Nothing in common, or the same name in another folder.
    #expect(learn([two[0], moved(3, "Wohnen")]).isEmpty)
    #expect(learn(two + [moved(2, "Bank")]).isEmpty)
    // It replaces the new folder that would be recommended for the same name.
    #expect(Recommender.recommend(for: items, documents: documents, settings: settings, corrections: []).map(\.chosen) == [nil])
    #expect(Recommender.recommend(for: items, documents: documents, settings: settings, corrections: two).map(\.chosen)
            == ["Wohnen"])
    settings.declined = [learn(two)[0].id]
    #expect(learn(two).isEmpty)
    #expect(Recommender.recommend(for: items, documents: documents, settings: settings).count == 1)
    settings = Settings()
    // A rule that sends them elsewhere has to change, and then there is nothing more to offer.
    settings.rules = [Rule(text: "Nordwind", folder: "N")]
    let change = learn(two)
    #expect(change == [Recommendation(name: "Nordwind", count: 3, chosen: "Wohnen", changes: settings.rules[0].id)])
    #expect(learn([two[0]]).isEmpty && learn(two + [moved(2, "Bank")]).isEmpty)
    settings.declined = change.map(\.id)
    #expect(learn(two).isEmpty)
    settings.declined = []
    settings.rules[0].folder = "Wohnen"
    #expect(learn(two).isEmpty)
}

@Test func correctionsAreKept() throws {
    let box = try Sandbox()
    let items = ["a.pdf", "b.pdf"].map { item($0) }
    let document = Document(text: "Nordwind Energie GmbH", topic: nil)
    for one in items {
        // Each time as if the app was started again.
        var store = CorrectionStore(folder: box.base)
        try store.set("Bank", for: one, document: document)
        try store.set("Wohnen", for: one, document: document)
    }
    var store = CorrectionStore(folder: box.base)
    #expect(store.all.map(\.folder) == ["Wohnen", "Wohnen"])
    // The files are sorted and gone by now.
    func learn(_ rules: [Rule] = []) -> [Recommendation] {
        var settings = Settings()
        settings.rules = rules
        return Recommender.learn(from: store.all, items: [], documents: [:], settings: settings)
    }
    #expect(learn().map(\.id) == ["Nordwind Energie → Wohnen"])
    let rule = Rule(text: "Nordwind", folder: "N")
    #expect(learn([rule]).map(\.changes) == [rule.id])
    try store.set(nil, for: items[0], document: nil)
    #expect(CorrectionStore(folder: box.base).all.count == 1)
}


/// A zip archive whose files are not compressed.
private func zip(_ files: [(name: String, text: String)]) -> Data {
    func bytes(_ value: Int, _ count: Int) -> [UInt8] { (0..<count).map { UInt8(value >> ($0 * 8) & 255) } }
    var (body, directory) = (Data(), Data())
    for (name, text) in files {
        let sizes = bytes(text.utf8.count, 4) + bytes(text.utf8.count, 4) + bytes(name.utf8.count, 2)
        for part in [[0x50, 0x4b, 1, 2], bytes(20, 2), bytes(20, 2), bytes(0, 12), sizes, bytes(0, 12),
                     bytes(body.count, 4), Array(name.utf8)] as [[UInt8]] { directory.append(contentsOf: part) }
        for part in [[0x50, 0x4b, 3, 4], bytes(20, 2), bytes(0, 12), sizes, bytes(0, 2),
                     Array(name.utf8), Array(text.utf8)] as [[UInt8]] { body.append(contentsOf: part) }
    }
    var result = body + directory
    for part in [[0x50, 0x4b, 5, 6], bytes(0, 4), bytes(files.count, 2), bytes(files.count, 2),
                 bytes(directory.count, 4), bytes(body.count, 4), bytes(0, 2)] as [[UInt8]] {
        result.append(contentsOf: part)
    }
    return result
}

@Test func readsOfficeFiles() throws {
    let box = try Sandbox()
    let url = box.root.appending(path: "a.xlsx")
    let data = zip([("xl/sharedStrings.xml", #"<sst><si><t xml:space="preserve">Konto</t><t>auszug</t></si><si><t/></si><si><t>A &amp; B</t></si></sst>"#),
                    ("docProps/core.xml", "<cp:coreProperties><dc:title>Depot</dc:title></cp:coreProperties>")])
    try data.write(to: url)
    let (text, clues) = try #require(OfficeFile.read(url))
    #expect(text == "Kontoauszug\n\nA & B\n" && clues.title == "Depot\n")

    let slides = box.root.appending(path: "a.pptx")
    try zip([("ppt/slides/slide1.xml", "<p:sld><a:p><a:r><a:t>One</a:t></a:r></a:p><a:tab/></p:sld>"),
             ("ppt/slides/slide2.xml", "<p:sld><a:p><a:t>Two</a:t></a:p>")]).write(to: slides)
    #expect(OfficeFile.read(slides)?.text == "One\nTwo\n")

    // Damaged files must not crash it.
    for length in 0..<data.count {
        try data.prefix(length).write(to: url)
        #expect(OfficeFile.read(url) == nil)
    }
    for index in data.indices {
        var damaged = data
        damaged[index] = 255
        _ = ZipArchive(damaged)?.content(of: "xl/sharedStrings.xml")
    }
}

@Test func separatesScreenshots() throws {
    let box = try Sandbox()
    for name in ["Bildschirmfoto 2026-12-01 um 10.00.00.png", "Screen Shot 1.png", "Screenshot_20261201.jpg",
                 "IMG_1.png", "screenshot tool.pdf"] { try box.write(name) }
    let items = try Scanner.scan(box.source).items
    func folders(_ documents: [URL: Document] = [:]) -> [String: String] {
        let plan = Plan(items: items, settings: Settings(), documents: documents)
        return Dictionary(uniqueKeysWithValues: plan.items.map { ($0.item.name, $0.folder) })
    }
    #expect(folders() == ["Bildschirmfoto 2026-12-01 um 10.00.00.png": "Screenshots", "Screen Shot 1.png": "Screenshots",
                          "Screenshot_20261201.jpg": "Screenshots", "IMG_1.png": "Bilder",
                          "screenshot tool.pdf": "PDFs"])
    // A screenshot from a phone is only known by its details. A topic still wins.
    let phone = try #require(items.first { $0.name == "IMG_1.png" })
    #expect(folders([phone.id: Document(text: "", topic: nil, isScreenshot: true)])["IMG_1.png"] == "Screenshots")
    #expect(folders([phone.id: Document(text: "", topic: .bank, isScreenshot: true)])["IMG_1.png"] == "Bank")
    var cache = DocumentCache(folder: box.base)
    _ = cache.set(Reading(text: "", isScreenshot: true), for: phone)
    #expect(cache.document(for: phone)?.isScreenshot == true)
}

@Test func settlementsAreNoInvoices() {
    #expect(Topic.suggest(name: "Gehaltsabrechnung.pdf", text: "") == .work)
    #expect(Topic.suggest(name: "Stromrechnung.pdf", text: "") == .invoices)
}

@Test func headingsDecide() {
    let letter = "Ihre Krankenkasse, Versichertennummer A1\nRechnung\nRechnungsdatum 1.2."
    #expect(Topic.suggest(name: "a.pdf", text: letter) == nil)
    let clues = Clues(runs: [.init(text: "Rechnung", size: 18), .init(text: letter, size: 11)])
    #expect(Topic.suggest(name: "a.pdf", text: letter, clues: clues) == .invoices)
}

@Test func findsHeadings() {
    let body = String(repeating: "normal text ", count: 20)
    let clues = Clues(runs: [.init(text: "Big", size: 20), .init(text: body, size: 11),
                             .init(text: "Subject", size: 11, isBold: true), .init(text: "small", size: 7)])
    #expect(clues.heading == "Big" && clues.title == "Subject")
    let allBold = Clues(runs: [.init(text: body, size: 11, isBold: true)])
    #expect(allBold.heading.isEmpty && allBold.title.isEmpty)
    #expect(Clues(runs: []).heading.isEmpty)
}

@Test func detailsOfFilesCount() {
    var clues = Clues()
    clues.title = "Microsoft Word - Kontoauszug.docx"
    #expect(Topic.suggest(name: "1.pdf", text: "", clues: clues) == .bank)
    clues = Clues()
    clues.program = "MuseScore Version: 4.2"
    #expect(Topic.suggest(name: "1.pdf", text: "Blue Moon", clues: clues) == .music)
    clues = Clues()
    clues.attachments = ["ZUGFeRD-invoice.xml"]
    #expect(Topic.suggest(name: "1.pdf", text: "Ihre Krankenkasse", clues: clues) == .invoices)
}

@Test func numbersWithAFixedFormCount() {
    #expect(Topic.suggest(name: "1.pdf", text: "Introduction\nKeywords: x\n10.1000/xyz123") == .papers)
    #expect(Topic.suggest(name: "1.pdf", text: "Ihr Depot\nDE0007164600") == .bank)
    #expect(Topic.suggest(name: "1.pdf", text: "Ihr Depot\nDE02120300000000202051") == nil)
}

@Test func textWithoutMeaningIsNotUsable() {
    let text = String(repeating: "readable ", count: 10)
    #expect(Clues.isUsable(text))
    #expect(!Clues.isUsable("short"))
    #expect(!Clues.isUsable(text + String(repeating: "\u{F041}", count: 30)))
}

@Test func termsAreNormalized() {
    #expect(Topic.normalize("Verträge,\n  NEU") == " vertrage neu ")
}

@Test func topicsAreSharedByAllKindsOfFiles() {
    let names = ["Krankenkasse 1.pdf", "krankenkasse_karte.jpg", "Krankenkasse Brief.docx", "Beach.jpg"]
    let items = names.map { item($0) }
    let documents = Dictionary(uniqueKeysWithValues: items.map {
        ($0.id, Document(text: "", topic: Topic.suggest(name: $0.name, text: "")))
    })
    var settings = Settings()
    #expect(Plan(items: items, settings: settings, documents: documents).items.map(\.folder)
            == ["Krankenkasse", "Krankenkasse", "Krankenkasse", "Bilder"])
    settings.readsFiles = false
    #expect(Plan(items: items, settings: settings, documents: documents).items[0].folder == "PDFs")
}

@Test func rulesLookIntoFiles() {
    let items = ["a.pdf", "b.jpg", "c.pdf"].map { item($0) }
    let documents = [items[0].id: Document(text: "Ihre Rechnung der\nDeutschen Telekom", topic: .invoices),
                     items[1].id: Document(text: "www.telekom.de", topic: nil),
                     items[2].id: Document(text: "Antitelekom", topic: nil)]
    var settings = Settings()
    settings.rules = [Rule(text: "an", folder: "Short"), Rule(text: "Telekom", folder: "Telekom")]
    #expect(Plan(items: items, settings: settings, documents: documents).items.map(\.folder)
            == ["Telekom", "Telekom", "PDFs"])
}

@Test func findsNamesInText() {
    #expect(Recommender.names(in: "Ihre Stadtwerke Musterstadt GmbH, info@stadtwerke-muster.de, me@gmail.com")
            == ["Stadtwerke Musterstadt", "Stadtwerke-muster"])
    #expect(Recommender.names(in: "Turnverein Eiche e. V. und AG").contains("Turnverein Eiche"))
    #expect(Recommender.names(in: "nothing to see, 12:30 AG").isEmpty)
}

@Test func recommendsSharedNames() {
    let items = (1...12).map { item("scan\($0).pdf") } + ["Gridfinity a.stl", "gridfinity-b.stl", "box gridfinity.3mf"].map { item($0) }
    var documents: [URL: Document] = [:]
    for (index, one) in items.prefix(12).enumerated() {
        var text = "Erika Muster, Meine Firma GmbH\n"
        if index < 4 { text += "Deutsche Telekom AG www.telekom.de" }
        if index == 5 || index == 6 { text += "Seltene Werke AG" }
        documents[one.id] = Document(text: text, topic: nil)
    }
    func names(_ settings: Settings) -> [String] {
        Recommender.recommend(for: items, documents: documents, settings: settings).map(\.name)
    }
    var settings = Settings()
    let first = Recommender.recommend(for: items, documents: documents, settings: settings)
    // Not the name in nearly every file, and nothing that only two share.
    #expect(first.map(\.count) == [4, 3])
    #expect(first[0].name.contains("Telekom") && first[1].name == "Gridfinity")
    settings.rules = [first[0].rule]
    #expect(names(settings) == ["Gridfinity"])
    #expect(Plan(items: items, settings: settings, documents: documents).items.count { $0.folder == first[0].name } == 4)
    settings.declined = ["Gridfinity"]
    #expect(names(settings).isEmpty)
}

@Test func cacheKeepsOnlyCurrentFiles() throws {
    let box = try Sandbox()
    var cache = DocumentCache(folder: box.base)
    let (a, b, c) = (item("a.pdf"), item("b.pdf"), item("c.pdf"))
    let evidence = Evidence(.heading, "Konto")
    _ = cache.set(Reading(text: "Konto", topic: .bank, evidence: evidence), for: a)
    _ = cache.set(Reading(text: ""), for: b); _ = cache.set(Reading(text: "", topic: .bank), for: c)
    try cache.save(keeping: [a, b])
    let saved = DocumentCache(folder: box.base)
    #expect(saved.document(for: a)?.topic == .bank && saved.document(for: a)?.words == " konto ")
    #expect(saved.document(for: a)?.evidence == evidence)
    #expect(saved.knows(b) && saved.document(for: b)?.topic == nil)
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
    #expect(try box.plan().items.isEmpty)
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
    let count = try box.plan().moving.count // 1 where case is ignored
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
