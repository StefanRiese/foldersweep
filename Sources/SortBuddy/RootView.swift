import AppKit
import SortCore
import QuickLook
import SwiftUI

struct RootView: View {
    @Bindable var model: SortModel
    @Bindable var updater: Updater
    @State private var choosesFolder = false
    @State private var selection: URL?
    @State private var preview: URL?
    @State private var showsOptions = false
    @State private var showsHistory = false
    /// Duplicates that wait for a confirmation.
    @State private var doomed: [PlannedItem] = []
    /// A folder that waits for a confirmation.
    @State private var doomedFolder: PlannedItem?

    private var isBusy: Bool { model.isMoving || model.reading != nil }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { model.sourceID }, set: { if let id = $0 { model.sourceID = id } })) {
                ForEach(model.sources.filter { !$0.isOwn }) { sidebarRow($0) }
                if model.sources.contains(where: \.isOwn) {
                    Section("My Folders") {
                        ForEach(model.sources.filter(\.isOwn)) { source in
                            sidebarRow(source)
                                .help(source.url.path)
                                .contextMenu {
                                    Button("Show in Finder") {
                                        NSWorkspace.shared.activateFileViewerSelecting([source.url])
                                    }
                                    Button("Remove from Sidebar") { model.removeFolder(source) }
                                }
                        }
                    }
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                model.addFolders(urls)
                return true
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button("Add Folder…", systemImage: "plus") { choosesFolder = true }
                    .buttonStyle(.borderless)
                    .help("Choose a folder to sort, or drag it here")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 280)
            .disabled(model.isMoving)
        } detail: {
            detail
                .navigationTitle(model.source.name)
                .toolbar { toolbar }
        }
        .searchable(text: $model.search, prompt: "Name or folder")
        .quickLookPreview($preview)
        .fileImporter(isPresented: $choosesFolder, allowedContentTypes: [.folder],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.addFolders(urls) }
        }
        .alert("The folder was not added", isPresented: Binding(
            get: { model.folderProblem != nil }, set: { if !$0 { model.folderProblem = nil } })) {
            Button("OK") {}
        } message: {
            Text(verbatim: model.folderProblem ?? "")
        }
        .sheet(isPresented: $updater.showsWindow) { UpdateView(updater: updater, isBlocked: model.isMoving) }
        .confirmationDialog("Move \(files(doomed.count)) to the Trash?", isPresented: Binding(
            get: { !doomed.isEmpty }, set: { if !$0 { doomed = [] } })) {
            Button("Move to Trash", role: .destructive) {
                let items = doomed
                doomed = []
                Task { await model.trash(items) }
            }
        } message: {
            Text("The originals stay. You can get the duplicates back from the Trash.")
        }
        .confirmationDialog("Move the folder \(doomedFolder?.item.name ?? "") to the Trash?", isPresented: Binding(
            get: { doomedFolder != nil }, set: { if !$0 { doomedFolder = nil } }), presenting: doomedFolder) { folder in
            Button("Move to Trash", role: .destructive) { Task { await model.trash(folder) } }
        } message: { _ in
            Text("Everything in it goes with it. You can get it back from the Trash.")
        }
    }

    private func sidebarRow(_ source: Source) -> some View {
        Label(source.name, systemImage: source.symbol)
            .badge(model.plan(for: source)?.moving.count ?? 0)
            .tag(source.id)
    }

    @ViewBuilder private var detail: some View {
        switch model.state {
        case .loading:
            ProgressView("Reading \(model.source.name)…")
        case .failed(let reason):
            ContentUnavailableView {
                Label("Cannot read \(model.source.name)", systemImage: "lock")
            } description: {
                Text("\(reason)\nAllow Sort Buddy under System Settings › Privacy & Security › Files and Folders.")
            } actions: {
                Button("Open System Settings") {
                    NSWorkspace.shared.open(
                        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
                }
                Button("Try Again") { Task { await model.refresh() } }
            }
        case .ready(let scan):
            if let plan = model.plan(for: model.source) { content(scan, plan) }
        }
    }

    private func content(_ scan: Scan, _ plan: Plan) -> some View {
        let groups = model.groups(of: plan)
        return Group {
            if plan.items.isEmpty {
                ContentUnavailableView("Everything is sorted", systemImage: "checkmark.circle",
                                       description: Text(staying(scan, plan)))
            } else if groups.isEmpty {
                ContentUnavailableView.search(text: model.search)
            } else {
                List(selection: $selection) {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.items) { row($0) }
                        } header: {
                            header(group)
                        }
                    }
                }
                .onKeyPress(.space) {
                    guard let selection else { return .ignored }
                    preview = selection
                    return .handled
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(model.isMoving)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !model.recommendations.isEmpty { recommendations }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer(scan, plan, shown: groups.flatMap(\.items)) }
    }

    // MARK: List

    private func header(_ group: SortModel.Group) -> some View {
        HStack(spacing: 8) {
            Toggle("Move all", isOn: Binding(
                get: { group.items.allSatisfy(\.moves) },
                set: { model.setMoves($0, for: group.items) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help("Move all files of this group")
            Image(systemName: "folder.fill").foregroundStyle(FolderColor(folder: group.folder).color)
            Text(group.folder).font(.headline).foregroundStyle(.primary)
            Text(files(group.items.count)).foregroundStyle(.secondary)
            if group.folder == DuplicateFinder.folder {
                let duplicates = group.items.filter { model.original(of: $0.item) != nil }
                Spacer()
                Button("Move All to Trash…", systemImage: "trash") { doomed = duplicates }
                    .disabled(isBusy || duplicates.isEmpty)
            }
        }
        .padding(.vertical, 4)
    }

    private func row(_ planned: PlannedItem) -> some View {
        HStack(spacing: 8) {
            Toggle("Move", isOn: Binding(
                get: { planned.moves }, set: { model.setMoves($0, for: [planned]) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
            Image(nsImage: NSWorkspace.shared.icon(forFile: planned.item.url.path))
                .resizable()
                .frame(width: 20, height: 20)
            Text(planned.item.name).lineLimit(1).truncationMode(.middle).help(planned.item.name)
            if let original = model.original(of: planned.item) {
                Label("Same as \(original.lastPathComponent)", systemImage: "doc.on.doc.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .help(original.path)
            } else if let folder = planned.item.folder {
                note(folder.isExtracted ? "Extracted archive, moves as a whole" : "Folder, moves as a whole")
            } else if planned.item.wasExtracted {
                note("Already extracted")
            }
            if let reason = planned.reason.text {
                Text(verbatim: reason).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .help("Why it goes to this folder")
            }
            Spacer(minLength: 16)
            Text(planned.item.size.map { Int64($0).formatted(.byteCount(style: .file)) } ?? "–")
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .trailing)
            Text(planned.documentDate ?? planned.item.date, format: .dateTime.day().month().year())
                .foregroundStyle(.secondary)
                .help(planned.documentDate == nil ? "Date of the file" : "Date in the document")
                .frame(width: 110, alignment: .trailing)
            Menu(planned.folder) { destinations(for: planned) }
                .frame(width: 180, alignment: .trailing)
            Button("Move to Trash", systemImage: "trash") { trash(planned) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(isBusy)
                .help(model.original(of: planned.item) == nil
                      ? "Move to Trash" : "Move this duplicate to the Trash. The original stays.")
        }
        .monospacedDigit()
        .opacity(planned.moves ? 1 : 0.5)
        .listRowBackground(model.original(of: planned.item) == nil ? nil : Color.orange.opacity(0.12))
        .contextMenu {
            Button("Quick Look") { preview = planned.item.url }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([planned.item.url]) }
            Menu("Move to") { destinations(for: planned) }
            Divider()
            Button("Move to Trash", systemImage: "trash") { trash(planned) }.disabled(isBusy)
        }
    }

    /// Folders can hold a lot, so those need a confirmation.
    private func trash(_ planned: PlannedItem) {
        if planned.item.folder != nil {
            doomedFolder = planned
        } else {
            Task { await model.trash(planned) }
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }

    @ViewBuilder private func destinations(for planned: PlannedItem) -> some View {
        if model.hasOwnFolder(planned) {
            Button("Suggested Folder") { model.setFolder(nil, for: planned) }
            Divider()
        }
        ForEach(model.destinations, id: \.self) { folder in
            Button(folder) { model.setFolder(folder, for: planned) }
        }
    }

    // MARK: Recommendations

    private var recommendations: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Recommended folders", systemImage: "sparkles").font(.headline)
            ForEach(model.recommendations) { recommendation in
                HStack {
                    Text(verbatim: "\(recommendation.id) · \(files(recommendation.count))")
                    Spacer()
                    if recommendation.changes != nil {
                        Button("Change Rule") { model.accept(recommendation) }
                            .help("Your rule sends these files to another folder than you do. This changes the rule.")
                    } else if recommendation.chosen != nil {
                        Button("Add Rule") { model.accept(recommendation) }
                            .help("You moved several of these files there. The rule does it for all of them.")
                    } else {
                        Button("Create Folder") { model.accept(recommendation) }
                            .help("Adds a rule. The folder is created when you sort.")
                    }
                    Button("Do not recommend again", systemImage: "xmark") { model.decline(recommendation) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .help("Do not recommend again")
                }
            }
        }
        .padding(12)
        .background(.bar)
    }

    // MARK: Footer

    private func footer(_ scan: Scan, _ plan: Plan, shown: [PlannedItem]) -> some View {
        let moving = plan.moving
        let size = Int64(moving.compactMap(\.item.size).reduce(0, +)).formatted(.byteCount(style: .file))
        let folders = String(localized: "\(Set(moving.map(\.folder)).count) folders")
        return VStack(alignment: .leading, spacing: 8) {
            if let report = model.report { reportView(report) }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "\(files(moving.count)) · \(size) → \(folders)")
                    Text(staying(scan, plan)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.isMoving { ProgressView().controlSize(.small) }
                if let reading = model.reading, reading.total > 0 {
                    ProgressView(value: Double(reading.done), total: Double(reading.total)) {
                        Text("Reading files: \(reading.done) of \(reading.total)").font(.caption)
                    }
                    .frame(width: 180)
                    Button("Stop") { model.stopReading() }
                        .help("Sort the remaining files without looking into them")
                }
                let isAnyTicked = shown.contains(where: \.moves)
                Button(isAnyTicked ? "Deselect All" : "Select All") { model.setMoves(!isAnyTicked, for: shown) }
                    .controlSize(.large)
                    .disabled(shown.isEmpty || model.isMoving)
                    .help("Tick or untick all files in the list")
                Button("Sort \(files(moving.count))") { Task { await model.sort() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(moving.isEmpty || isBusy)
                    .help("Move the ticked files into the folders shown. You can undo it.")
            }
        }
        .monospacedDigit()
        .padding(12)
        .background(.bar)
    }

    private func reportView(_ report: SortModel.Report) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(report.title, systemImage: report.failures.isEmpty
                      ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(report.failures.isEmpty ? .green : .orange)
                Spacer()
                Button("Dismiss", systemImage: "xmark") { model.report = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
            }
            if !report.failures.isEmpty {
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(report.failures) { Text(verbatim: "\($0.name): \($0.reason.text)") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                }
                .font(.caption)
                .frame(maxHeight: 80)
            }
        }
    }

    private func staying(_ scan: Scan, _ plan: Plan) -> String {
        var parts = [String(localized: "\(scan.folders + plan.keptFolders) existing folders")]
        if plan.tooNew > 0 { parts.append(String(localized: "\(plan.tooNew) newer files")) }
        if scan.ignored > 0 {
            parts.append(String(localized: "\(scan.ignored) links, unfinished downloads or app libraries"))
        }
        return String(localized: "Left alone: \(parts.joined(separator: ", "))")
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if let release = updater.release {
            ToolbarItem(placement: .primaryAction) {
                Button("Update") { updater.showsWindow = true }
                    .help("Version \(release.version.description) is available")
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { showsHistory.toggle() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                .help("Undo an earlier sort")
                .disabled(model.batches.isEmpty || isBusy)
                .popover(isPresented: $showsHistory, arrowEdge: .bottom) { historyList }
            Button { showsOptions.toggle() } label: { Label("Options", systemImage: "slider.horizontal.3") }
                .help("Folders and rules")
                .disabled(model.isMoving)
                .popover(isPresented: $showsOptions, arrowEdge: .bottom) { OptionsView(settings: $model.settings, updater: updater) }
            Button { Task { await model.refresh() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .help("Read the folders again")
                .disabled(isBusy)
        }
    }

    private func name(of batch: Batch) -> String {
        model.sources.first { $0.url.path == batch.root.path }?.name ?? batch.root.lastPathComponent
    }

    private var historyList: some View {
        ScrollView {
            VStack(spacing: 10) {
                ForEach(model.batches) { batch in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(verbatim: "\(name(of: batch)) · \(files(batch.moves.count))")
                            Text(batch.date, format: .dateTime.day().month().year().hour().minute())
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Undo") {
                            showsHistory = false
                            Task { await model.undo(batch) }
                        }
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 300)
        .frame(maxHeight: 360)
    }
}

extension PlannedItem.Reason {
    /// Nil if there is nothing to explain, or the list shows it anyway.
    var text: String? {
        switch self {
        case .chosen, .duplicate, .kind, .topic(nil): nil
        case .rule(let text): String(localized: "Rule: \(text)")
        case .topic(let evidence?):
            switch evidence.place {
            case .name: String(localized: "Name: \(evidence.word)")
            case .heading: String(localized: "Heading: \(evidence.word)")
            case .title: String(localized: "Title: \(evidence.word)")
            case .text: String(localized: "Text: \(evidence.word)")
            case .program: String(localized: "Made with \(evidence.word)")
            case .number: String(localized: "Number: \(evidence.word)")
            case .electronicInvoice: String(localized: "Electronic invoice")
            case .documents: String(localized: "Most documents in it")
            case .model: String(localized: "Decided by Apple's model")
            }
        }
    }
}

extension FolderColor {
    var color: Color {
        switch self {
        case .gray: .gray
        case .green: .green
        case .purple: .purple
        case .blue: .blue
        case .yellow: .yellow
        case .red: .red
        case .orange: .orange
        }
    }
}
