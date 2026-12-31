import AppKit
import FolderCore
import Observation

@MainActor @Observable
final class SweepModel {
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
    var sourceID: URL { didSet { search = ""; report = nil } }
    var search = ""
    var report: Report?
    private(set) var states: [URL: State] = [:]
    private(set) var choices: [URL: Choice] = [:]
    private(set) var batches: [Batch] = []
    private(set) var isMoving = false
    /// Set while PDFs are read.
    private(set) var reading: Progress?
    private var topics: [URL: Topic] = [:]
    var settings: Settings { didSet {
        saveSettings()
        if settings.readsPDFs != oldValue.readsPDFs { Task { await readPDFs() } }
    } }

    private let history: History
    private let defaults: UserDefaults?
    private var isRefreshing = false
    private var cache: TopicCache
    private var stopsReading = false

    init(sources: [Source], support: URL, defaults: UserDefaults? = nil) {
        self.sources = sources
        history = History(folder: support)
        cache = TopicCache(folder: support)
        self.defaults = defaults
        sourceID = sources[0].id
        settings = defaults?.data(forKey: "settings")
            .flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }

    var source: Source { sources.first { $0.id == sourceID }! }
    var state: State { states[sourceID] ?? .loading }

    func plan(for source: Source) -> Plan? {
        guard case .ready(let scan) = states[source.id] else { return nil }
        return Plan(items: scan.items, settings: settings, choices: choices, topics: topics)
    }

    /// The files by destination, narrowed by the search.
    func groups(of plan: Plan) -> [Group] {
        let shown = search.isEmpty ? plan.items : plan.items.filter {
            $0.item.name.localizedStandardContains(search) || $0.folder.localizedStandardContains(search)
        }
        return Dictionary(grouping: shown, by: \.folder)
            .map { Group(folder: $0.key, items: $0.value) }
            .sorted { $0.folder.localizedStandardCompare($1.folder) == .orderedAscending }
    }

    /// Folders to offer for a file: those of the rules and of all kinds.
    var destinations: [String] {
        var result: [String] = []
        for folder in settings.rules.compactMap(\.path)
            + Category.allCases.flatMap { $0 == .pdfs ? [$0.rawValue] + Topic.allCases.map(\.path) : [$0.rawValue] }
        where !result.contains(folder) {
            result.append(folder)
        }
        return result
    }

    func setMoves(_ moves: Bool, for items: [PlannedItem]) {
        for item in items { choices[item.id, default: Choice()].stays = !moves }
    }

    /// Nil goes back to the suggested folder.
    func setFolder(_ folder: String?, for item: PlannedItem) {
        choices[item.id, default: Choice()].folder = folder
        choices[item.id]?.stays = false
    }

    func hasOwnFolder(_ item: PlannedItem) -> Bool { choices[item.id]?.folder != nil }

    // MARK: Disk

    func refresh() async {
        guard !isMoving, !isRefreshing, reading == nil else { return }
        isRefreshing = true
        await reload()
        isRefreshing = false
        await readPDFs()
    }

    private func reload() async {
        for source in sources {
            states[source.id] = await Task.detached {
                do { return .ready(try Scanner.scan(source)) } catch { return .failed(error.localizedDescription) }
            }.value
        }
        let history = history
        batches = await Task.detached { (try? history.load()) ?? [] }.value
    }

    // MARK: PDFs

    func stopReading() { stopsReading = true }

    /// Finds the topics of new PDFs. They are shown all at once, so that the list does not keep jumping.
    private func readPDFs() async {
        guard settings.readsPDFs, reading == nil, !isMoving else { return }
        let pdfs = states.values.flatMap { state -> [Item] in
            guard case .ready(let scan) = state else { return [] }
            return scan.items.filter { Category(fileName: $0.name) == .pdfs }
        }
        let new = pdfs.filter { !cache.knows($0) && PDFAnalyzer.isOnThisMac($0.url) }
        if !new.isEmpty {
            stopsReading = false
            reading = Progress(done: 0, total: new.count)
            for (index, item) in new.enumerated() where !stopsReading && settings.readsPDFs {
                cache.set(await PDFAnalyzer.topic(of: item.url), for: item)
                reading?.done = index + 1
            }
            // Without the file everything still works, the PDFs are only read again next time.
            try? cache.save(keeping: pdfs)
            reading = nil
        }
        topics = pdfs.reduce(into: [:]) { $0[$1.id] = cache.topic(of: $1) }
    }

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
        await readPDFs()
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

extension SweepModel {
    /// Works on made-up files in a temporary folder.
    static func demo() throws -> SweepModel {
        let base = FileManager.default.temporaryDirectory.appending(path: "FolderSweepDemo-\(UUID().uuidString)")
        let names = [
            "Downloads": ["Rechnung 2026-11.pdf", "Boarding Pass.pdf", "Manual M1.pdf", "IMG_2041.heic",
                          "Screenshot 1.png", "Screenshot 2.png", "bracket.stl", "gridfinity-bin.3mf",
                          "Firefox.dmg", "photos-export.zip", "concert.mp4", "playlist.mp3", "notes", "budget.xlsx"],
            "Documents": ["Letter.docx", "Taxes 2025.pdf", "Household.numbers", "Talk.pptx", "Ideas.md",
                          "Trumpet Etudes.pdf", "novel.epub"],
        ]
        let texts = [
            "Rechnung 2026-11.pdf": "Rechnung\nRechnungsnummer 4711\nZwischensumme 100,00 €\nMwSt 19 %",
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
            sources.append(Source(name: name, url: folder, usesDateAdded: false))
        }
        return SweepModel(sources: sources, support: base.appending(path: "Support"))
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
