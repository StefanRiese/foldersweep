import AppKit
import SortCore
import Observation

@MainActor @Observable
final class SortModel {
    enum State {
        case loading
        case ready(Scan)
        case failed(String)
    }

    struct Group: Identifiable {
        var folder: String
        var items: [PlannedItem]
        var id: String { folder }
    }

    struct Progress {
        var done: Int
        var total: Int
    }

    struct Report {
        var title: String
        var failures: [Failure]
    }

    let sources: [Source]
    var sourceID: URL { didSet {
            search = ""
            report = nil
            recommendations = []
            Task { await recommend() }
        } }
    var search = ""
    var report: Report?
    private(set) var states: [URL: State] = [:]
    private(set) var choices: [URL: Choice] = [:]
    private(set) var batches: [Batch] = []
    private(set) var isMoving = false
    /// Set while files are read.
    private(set) var reading: Progress?
    private(set) var recommendations: [Recommendation] = []
    private var plans: [URL: Plan] = [:]
    private var documents: [URL: Document] = [:]
    var settings: Settings { didSet {
        saveSettings()
        replan()
        Task {
            if settings.readsFiles != oldValue.readsFiles { await readFiles() }
            await recommend()
        }
    } }

    private let history: History
    private let defaults: UserDefaults?
    private var isRefreshing = false
    private var cache: DocumentCache
    private var stopsReading = false

    init(sources: [Source], support: URL, defaults: UserDefaults? = nil) {
        self.sources = sources
        history = History(folder: support)
        cache = DocumentCache(folder: support)
        self.defaults = defaults
        sourceID = sources[0].id
        settings = defaults?.data(forKey: "settings")
            .flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }

    var source: Source { sources.first { $0.id == sourceID }! }
    var state: State { states[sourceID] ?? .loading }

    func plan(for source: Source) -> Plan? { plans[source.id] }

    private func replan() {
        for source in sources {
            if case .ready(let scan) = states[source.id] {
                plans[source.id] = Plan(items: scan.items, settings: settings, choices: choices, documents: documents)
            } else {
                plans[source.id] = nil
            }
        }
    }

    /// The files by destination, narrowed by the search. Topics and rules come before the plain kinds.
    func groups(of plan: Plan) -> [Group] {
        let shown = search.isEmpty ? plan.items : plan.items.filter {
            $0.item.name.localizedStandardContains(search) || $0.folder.localizedStandardContains(search)
        }
        return Dictionary(grouping: shown, by: \.folder)
            .map { Group(folder: $0.key, items: $0.value) }
            .sorted {
                let (first, second) = (isKind($0.folder), isKind($1.folder))
                if first != second { return second }
                return $0.folder.localizedStandardCompare($1.folder) == .orderedAscending
            }
    }

    private func isKind(_ folder: String) -> Bool {
        Category(rawValue: String(folder.prefix { $0 != "/" })) != nil
    }

    /// Folders to offer for a file: those of the rules and of all kinds.
    var destinations: [String] {
        var result: [String] = []
        for folder in settings.rules.compactMap(\.path)
            + Topic.allCases.map(\.rawValue) + Category.allCases.map(\.rawValue)
        where !result.contains(folder) {
            result.append(folder)
        }
        return result
    }

    func setMoves(_ moves: Bool, for items: [PlannedItem]) {
        for item in items { choices[item.id, default: Choice()].stays = !moves }
        replan()
    }

    /// Nil goes back to the suggested folder.
    func setFolder(_ folder: String?, for item: PlannedItem) {
        choices[item.id, default: Choice()].folder = folder
        choices[item.id]?.stays = false
        replan()
    }

    func hasOwnFolder(_ item: PlannedItem) -> Bool { choices[item.id]?.folder != nil }

    // MARK: Disk

    func refresh() async {
        guard !isMoving, !isRefreshing, reading == nil else { return }
        isRefreshing = true
        await reload()
        isRefreshing = false
        await readFiles()
    }

    private func reload() async {
        for source in sources {
            states[source.id] = await Task.detached {
                do { return .ready(try Scanner.scan(source)) } catch { return .failed(error.localizedDescription) }
            }.value
        }
        replan()
        let history = history
        batches = await Task.detached { (try? history.load()) ?? [] }.value
    }

    // MARK: Reading files

    func stopReading() { stopsReading = true }

    /// Reads new documents and pictures. Recommendations show up on the way, but the list only
    /// changes at the end, so that it does not keep jumping.
    private func readFiles() async {
        guard settings.readsFiles, reading == nil, !isMoving else { return }
        let (items, new, known) = filesToRead()
        reading = Progress(done: 0, total: new.count)
        let loaded = await load(known)
        for (id, document) in loaded { documents[id] = document }
        replan()
        await recommend()
        stopsReading = false
        var lastLook = Date.now
        for (index, item) in new.enumerated() {
            if stopsReading { break }
            if !settings.readsFiles { break }
            let (text, topic) = await TopicAnalyzer.analyze(item.url)
            documents[item.id] = cache.set(text, topic, for: item)
            reading?.done = index + 1
            if lastLook.timeIntervalSinceNow < -1 {
                await recommend()
                lastLook = .now
            }
        }
        // Without the file everything still works, the files are only read again next time.
        if !new.isEmpty { try? cache.save(keeping: items) }
        reading = nil
        replan()
        await recommend()
    }

    // These two are not part of readFiles because the compiler of Xcode 26.6 hangs
    // on closures that capture local values in an async function with a loop.

    /// All documents, those that were never read, and those that only have to be loaded from the cache.
    private func filesToRead() -> (all: [Item], new: [Item], known: [Item]) {
        let all = states.values.flatMap { state -> [Item] in
            guard case .ready(let scan) = state else { return [] }
            return scan.items.filter { Category(fileName: $0.name).isDocument }
        }
        // The folder that is shown comes first.
        let shown = sourceID.path + "/"
        let new = all.filter { !cache.knows($0) && TopicAnalyzer.isOnThisMac($0.url) }
            .sorted { $0.url.path.hasPrefix(shown) && !$1.url.path.hasPrefix(shown) }
        return (all, new, all.filter { cache.knows($0) && documents[$0.id] == nil })
    }

    private func load(_ items: [Item]) async -> [URL: Document] {
        let cache = cache
        return await Task.detached {
            var result: [URL: Document] = [:]
            for item in items { result[item.id] = cache.document(for: item) }
            return result
        }.value
    }

    // MARK: Recommendations

    private func recommend() async {
        guard case .ready(let scan) = state, settings.readsFiles else {
            recommendations = []
            return
        }
        let (id, documents, settings) = (sourceID, documents, settings)
        let result = await Task.detached {
            Recommender.recommend(for: scan.items, documents: documents, settings: settings)
        }.value
        // The user may have gone on in the meantime.
        if id == sourceID, settings == self.settings { recommendations = result }
    }

    func accept(_ recommendation: Recommendation) { settings.rules.append(recommendation.rule) }
    func decline(_ recommendation: Recommendation) { settings.declined.append(recommendation.name) }

    // MARK: Moving

    /// Moves everything that is ticked, also what the search hides at the moment.
    func sort() async {
        let source = source
        guard let items = plan(for: source)?.moving, !items.isEmpty else { return }
        await move { try $0.sort(items, in: source.url) } title: { String(localized: "Moved \(files($0))") }
    }

    func undo(_ batch: Batch) async {
        await move { try $0.undo(batch) } title: { String(localized: "Moved \(files($0)) back") }
    }

    private func move(_ work: @escaping @Sendable (Mover) throws -> Outcome, title: (Int) -> String) async {
        guard !isMoving, reading == nil else { return }
        isMoving = true
        let mover = Mover(history: history)
        let result = await Task.detached { Result { try work(mover) } }.value
        switch result {
        case .success(let outcome):
            report = Report(title: title(outcome.moved), failures: outcome.failures)
        case .failure(let error):
            report = Report(title: String(localized: "Nothing was moved"), failures: [
                Failure(name: String(localized: "History"), reason: .system(error.localizedDescription))])
        }
        await reload()
        isMoving = false
        await readFiles()
    }

    private func saveSettings() {
        defaults?.set(try? JSONEncoder().encode(settings), forKey: "settings")
    }
}

func files(_ count: Int) -> String { String(localized: "\(count) files") }

extension Failure.Reason {
    var text: String {
        switch self {
        case .gone: String(localized: "It is no longer where it was sorted to.")
        case .occupied: String(localized: "Another file is now at its old place.")
        case .system(let text): text
        }
    }
}

extension SortModel {
    /// Works on made-up files in a temporary folder.
    static func demo() throws -> SortModel {
        let base = FileManager.default.temporaryDirectory.appending(path: "SortBuddyDemo-\(UUID().uuidString)")
        let names = [
            "Downloads": ["Rechnung 2026-11.pdf", "Krankenkasse Bescheid.pdf", "Krankenkasse Karte.png",
                          "Boarding Pass.pdf", "Manual M1.pdf", "IMG_2041.heic",
                          "Screenshot 1.png", "Screenshot 2.png", "bracket.stl", "gridfinity-bin.3mf",
                          "Firefox.dmg", "photos-export.zip", "concert.mp4", "playlist.mp3", "nordwind-app.pdf", "Meter.pdf", "notes", "budget.xlsx"],
            "Documents": ["Letter.docx", "Contract.pdf", "Meter reading.txt", "Taxes 2025.pdf", "Household.numbers", "Talk.pptx", "Ideas.md",
                          "Trumpet Etudes.pdf", "novel.epub"],
        ]
        let texts = [
            "Rechnung 2026-11.pdf": "Rechnung\nRechnungsnummer 4711\nZwischensumme 100,00 €\nMwSt 19 %\nNordwind Energie GmbH",
            "Contract.pdf": "Mietvertrag\nzwischen Vermieter und Mieter, Kündigungsfrist drei Monate",
            "nordwind-app.pdf": "The app of Nordwind Energie GmbH\nwww.nordwind-energie.de",
            "Meter.pdf": "Hello, please send your meter reading to Nordwind Energie GmbH",
            "Boarding Pass.pdf": "Boarding Pass\nFlight LH 123\nSeat 12A\nDeparture 09:40",
            "Manual M1.pdf": "User Manual\nSafety instructions\nTechnical specifications and troubleshooting",
            "Taxes 2025.pdf": "Finanzamt\nBescheid für 2025 über Einkommensteuer\nSteuernummer 12/345/67890",
            "Trumpet Etudes.pdf": "Etudes for Trumpet in B flat\nAllegro moderato",
        ]
        var sources: [Source] = []
        for name in ["Downloads", "Documents"] {
            let folder = base.appending(path: name)
            try FileManager.default.createDirectory(at: folder.appending(path: "My Project"),
                                                    withIntermediateDirectories: true)
            for (index, file) in names[name]!.enumerated() {
                let url = folder.appending(path: file)
                if let text = texts[file] {
                    try writePDF(text, to: url)
                } else {
                    try Data(count: 40_000 * (index + 1)).write(to: url)
                }
                try FileManager.default.setAttributes(
                    [.modificationDate: Date.now.addingTimeInterval(-Double(index) * 40 * 86400)],
                    ofItemAtPath: url.path)
            }
            sources.append(Source(name: name == "Documents" ? String(localized: "Documents") : name, url: folder, usesDateAdded: false))
        }
        return SortModel(sources: sources, support: base.appending(path: "Support"))
    }

    private static func writePDF(_ text: String, to url: URL) throws {
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let context = CGContext(url as CFURL, mediaBox: &page, nil) else { throw CocoaError(.fileWriteUnknown) }
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 24)])
            .draw(in: page.insetBy(dx: 60, dy: 60))
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
    }
}
