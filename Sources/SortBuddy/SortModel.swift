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

    private(set) var sources: [Source]
    /// Why the last folder could not be added.
    var folderProblem: String?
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
    /// Files that exist twice, each with the one that stays.
    private var duplicates: [URL: URL] = [:]
    private var finder = DuplicateFinder()
    /// Files that the user sent to another folder, also those that are sorted by now.
    private var corrections: CorrectionStore
    var settings: Settings { didSet {
        saveSettings()
        replan()
        Task {
            if settings.collectsDuplicates != oldValue.collectsDuplicates {
                await findDuplicates()
                replan()
            }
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
        let own = defaults?.stringArray(forKey: "folders") ?? []
        self.sources = sources + own.map { Self.ownSource(URL(filePath: $0, directoryHint: .isDirectory)) }
        history = History(folder: support)
        cache = DocumentCache(folder: support)
        corrections = CorrectionStore(folder: support)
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
                plans[source.id] = Plan(items: scan.items, settings: settings, choices: choices, documents: documents,
                                        ownFolders: ownFolders(in: source), duplicates: duplicates)
            } else {
                plans[source.id] = nil
            }
        }
    }

    /// The files by destination, narrowed by the search. Duplicates come first.
    func groups(of plan: Plan) -> [Group] {
        let shown = search.isEmpty ? plan.items : plan.items.filter {
            $0.item.name.localizedStandardContains(search) || $0.folder.localizedStandardContains(search)
        }
        return Dictionary(grouping: shown, by: \.folder)
            .map { Group(folder: $0.key, items: $0.value) }
            .sorted {
                let (first, second) = (rank($0.folder), rank($1.folder))
                if first != second { return first < second }
                return $0.folder.localizedStandardCompare($1.folder) == .orderedAscending
            }
    }

    /// Folders at the top that earlier sorts have created.
    private func ownFolders(in source: Source) -> Set<String> {
        let root = source.url.path + "/"
        return Set(batches.flatMap(\.createdFolders).map(\.path).filter { $0.hasPrefix(root) }
            .map { String($0.dropFirst(root.count)) })
    }

    /// Duplicates first, then topics and rules, then the plain kinds.
    private func rank(_ folder: String) -> Int {
        folder == DuplicateFinder.folder ? 0 : isKind(folder) ? 2 : 1
    }

    private func isKind(_ folder: String) -> Bool {
        Category(rawValue: String(folder.prefix { $0 != "/" })) != nil
    }

    /// Folders to offer for a file: those of the rules and of all kinds.
    var destinations: [String] {
        var result: [String] = []
        for folder in settings.rules.compactMap(\.path)
            + Topic.allCases.map(\.rawValue) + Category.allCases.map(\.rawValue) + [DuplicateFinder.folder]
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
        // Without the file everything still works, it is only forgotten when the app quits.
        try? corrections.set(folder, for: item.item, document: documents[item.id])
        replan()
        Task { await recommend() }
    }

    func hasOwnFolder(_ item: PlannedItem) -> Bool { choices[item.id]?.folder != nil }

    // MARK: Own folders

    private static func ownSource(_ url: URL) -> Source {
        Source(name: FileManager.default.displayName(atPath: url.path), url: url, usesDateAdded: true, isOwn: true)
    }

    func addFolders(_ urls: [URL]) {
        var problems: [String] = []
        for url in urls {
            // The same spelling as everywhere else, without a slash at the end.
            let folder = URL(filePath: url.path, directoryHint: .isDirectory)
            if let problem = OwnFolder.problem(with: folder, listed: sources.map(\.url), home: .homeDirectory) {
                problems.append("\(folder.lastPathComponent): \(problem.text)")
            } else {
                sources.append(Self.ownSource(folder))
                sourceID = folder
            }
        }
        if !problems.isEmpty { folderProblem = problems.joined(separator: "\n") }
        saveFolders()
        Task { await refreshWhenIdle() }
    }

    /// Only takes it out of the sidebar. Nothing in the folder changes.
    func removeFolder(_ source: Source) {
        guard source.isOwn, !isMoving else { return }
        if sourceID == source.id { sourceID = sources[0].id }
        sources.removeAll { $0.id == source.id }
        states[source.id] = nil
        plans[source.id] = nil
        saveFolders()
        Task { await refreshWhenIdle() }
    }

    private func saveFolders() { defaults?.set(sources.filter(\.isOwn).map(\.url.path), forKey: "folders") }

    private func refreshWhenIdle() async {
        while isMoving || isRefreshing || reading != nil { try? await Task.sleep(for: .milliseconds(200)) }
        await refresh()
    }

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
            let result = await scan(source)
            // It may have been removed in the meantime.
            if sources.contains(source) { states[source.id] = result }
        }
        let history = history
        batches = await Task.detached { (try? history.load()) ?? [] }.value
        replan()
        await findDuplicates()
        replan()
    }

    private func scan(_ source: Source) async -> State {
        let others = sources.map(\.url).filter { $0 != source.url }
        return await Task.detached {
            do { return .ready(try Scanner.scan(source, others: others)) } catch {
                return .failed(error.localizedDescription)
            }
        }.value
    }

    /// The name of the file that this one is a duplicate of.
    func original(of item: Item) -> URL? { settings.collectsDuplicates ? duplicates[item.id] : nil }

    private func findDuplicates() async {
        guard settings.collectsDuplicates else {
            duplicates = [:]
            return
        }
        let searches = sources.map { source -> (items: [Item], folders: [URL]) in
            guard case .ready(let scan) = states[source.id] else { return ([], []) }
            return (scan.items, Plan.sortedFolders(in: source.url, settings: settings,
                                                   ownFolders: ownFolders(in: source)))
        }
        let finder = finder
        let task = Task.detached { Self.duplicates(in: searches, finder) }
        (duplicates, self.finder) = await task.value
    }

    private nonisolated static func duplicates(in searches: [(items: [Item], folders: [URL])],
                                               _ finder: DuplicateFinder) -> ([URL: URL], DuplicateFinder) {
        var finder = finder
        var result: [URL: URL] = [:]
        for search in searches {
            let found = finder.find(among: search.items, sortedInto: search.folders,
                                    isReadable: TopicAnalyzer.isOnThisMac)
            result.merge(found) { first, _ in first }
        }
        return (result, finder)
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
        for await (item, result) in TopicAnalyzer.readings(of: new) {
            documents[item.id] = cache.set(result, for: item)
            reading?.done += 1
            if stopsReading || !settings.readsFiles { break }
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
            return scan.items.filter(\.isReadable)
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
        let root = sourceID.path + "/"
        let corrections = corrections.all.filter { $0.path.hasPrefix(root) }
        let result = await Task.detached {
            Recommender.recommend(for: scan.items, documents: documents, settings: settings, corrections: corrections)
        }.value
        // The user may have gone on in the meantime.
        if id == sourceID, settings == self.settings { recommendations = result }
    }

    func accept(_ recommendation: Recommendation) {
        if let index = settings.rules.firstIndex(where: { $0.id == recommendation.changes }) {
            settings.rules[index].folder = recommendation.rule.folder
        } else {
            settings.rules.append(recommendation.rule)
        }
    }

    func decline(_ recommendation: Recommendation) { settings.declined.append(recommendation.id) }

    // MARK: Moving

    /// Moves everything that is ticked, also what the search hides at the moment.
    func sort() async {
        let (source, colors) = (source, settings.colorsFolders)
        guard let items = plan(for: source)?.moving, !items.isEmpty else { return }
        await move { try $0.sort(items, in: source.url, colors: colors) } title: { String(localized: "Moved \(files($0))") }
    }

    func undo(_ batch: Batch) async {
        await move { try $0.undo(batch) } title: { String(localized: "Moved \(files($0)) back") }
    }

    /// Moves duplicates to the Trash. Their originals stay.
    func trash(_ items: [PlannedItem]) async {
        let chosen = duplicates.filter { duplicate, _ in items.contains { $0.id == duplicate } }
        guard !chosen.isEmpty else { return }
        await move { _ in DuplicateFinder.trash(chosen) } title: {
            String(localized: "Moved \(files($0)) to the Trash")
        }
    }

    /// Moves one file or folder to the Trash. A duplicate only goes if its original is still there.
    func trash(_ planned: PlannedItem) async {
        if original(of: planned.item) != nil { return await trash([planned]) }
        let url = planned.item.url
        await move { _ in
            var outcome = Outcome()
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                outcome.moved = 1
            } catch {
                outcome.failures = [Failure(name: url.lastPathComponent, reason: .system(error.localizedDescription))]
            }
            return outcome
        } title: { String(localized: "Moved \(files($0)) to the Trash") }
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

extension FolderProblem {
    var text: String {
        switch self {
        case .missing: String(localized: "This is not a folder.")
        case .notForSorting:
            String(localized: "This folder belongs to macOS, an app or a software project. Nothing is moved there.")
        case .alreadyListed: String(localized: "This folder is already in the sidebar.")
        }
    }
}

extension Failure.Reason {
    var text: String {
        switch self {
        case .gone: String(localized: "It is no longer where it was sorted to.")
        case .occupied: String(localized: "Another file is now at its old place.")
        case .noDuplicate: String(localized: "It was kept, because the original has changed or is gone.")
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
                          "Screenshot 1.png", "Screenshot 2.png", "bracket.stl", "bracket (1).stl", "gridfinity-bin.3mf",
                          "Firefox.dmg", "photos-export.zip", "concert.mp4", "playlist.mp3", "nordwind-app.pdf", "Meter.pdf", "notes", "budget.xlsx", "robot-arm.zip",
                          "robot-arm/base.stl", "robot-arm/gripper.stl", "robot-arm/README.txt",
                          "Barmer 2025/letter.txt", "Barmer 2025/scan.jpg"],
            "Documents": ["Letter.docx", "Contract.pdf", "Meter reading.txt", "Taxes 2025.pdf", "Household.numbers", "Talk.pptx", "Ideas.md",
                          "Trumpet Etudes.pdf", "novel.epub", "Holiday/beach.jpg", "Holiday/sunset.jpg"],
            "Desktop": ["Screenshot 3.png", "Shopping.txt", "Kita Elternbrief.pdf"],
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
        for (name, title, symbol) in [("Downloads", "Downloads", "arrow.down.circle"),
                                      ("Documents", String(localized: "Documents"), "doc"),
                                      ("Desktop", String(localized: "Desktop"), "menubar.dock.rectangle")] {
            let folder = base.appending(path: name)
            try FileManager.default.createDirectory(at: folder.appending(path: "My Project"),
                                                    withIntermediateDirectories: true)
            for (index, file) in names[name]!.enumerated() {
                let url = folder.appending(path: file)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                if let text = texts[file] {
                    try writePDF(text, to: url)
                } else if file == "bracket (1).stl" {
                    try Data(count: 40_000 * index).write(to: url)
                } else {
                    try Data(count: 40_000 * (index + 1)).write(to: url)
                }
                try FileManager.default.setAttributes(
                    [.modificationDate: Date.now.addingTimeInterval(-Double(index) * 40 * 86400)],
                    ofItemAtPath: url.path)
            }
            sources.append(Source(name: title, url: folder, usesDateAdded: false,
                                  ticksFolders: name == "Downloads", symbol: symbol))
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
