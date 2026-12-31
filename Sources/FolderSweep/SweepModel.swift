import FolderCore
import Foundation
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
    var settings: Settings { didSet { saveSettings() } }

    private let history: History
    private let defaults: UserDefaults?
    private var isRefreshing = false

    init(sources: [Source], history: History, defaults: UserDefaults? = nil) {
        self.sources = sources
        self.history = history
        self.defaults = defaults
        sourceID = sources[0].id
        settings = defaults?.data(forKey: "settings")
            .flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }

    var source: Source { sources.first { $0.id == sourceID }! }
    var state: State { states[sourceID] ?? .loading }

    func plan(for source: Source) -> Plan? {
        guard case .ready(let scan) = states[source.id] else { return nil }
        return Plan(items: scan.items, settings: settings, choices: choices)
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
        for folder in settings.rules.compactMap(\.path) + Category.allCases.map(\.rawValue)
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
        guard !isMoving, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        await reload()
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
        guard !isMoving else { return }
        isMoving = true
        defer { isMoving = false }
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
        var sources: [Source] = []
        for name in ["Downloads", "Documents"] {
            let folder = base.appending(path: name)
            try FileManager.default.createDirectory(at: folder.appending(path: "My Project"),
                                                    withIntermediateDirectories: true)
            for (index, file) in names[name]!.enumerated() {
                let url = folder.appending(path: file)
                try Data(count: 40_000 * (index + 1)).write(to: url)
                try FileManager.default.setAttributes(
                    [.modificationDate: Date.now.addingTimeInterval(-Double(index) * 40 * 86400)],
                    ofItemAtPath: url.path)
            }
            sources.append(Source(name: name, url: folder, usesDateAdded: false))
        }
        return SweepModel(sources: sources, history: History(folder: base.appending(path: "Support")))
    }
}
