import AppKit
import FolderCore
import SwiftUI

@main
struct FolderSweepApp: App {
    @State private var model: SweepModel

    init() {
        let model: SweepModel
        if CommandLine.arguments.contains("--demo"), let demo = try? SweepModel.demo() {
            model = demo
        } else {
            model = SweepModel(
                sources: [
                    Source(name: "Downloads", url: .downloadsDirectory, usesDateAdded: true),
                    Source(name: String(localized: "Documents"), url: .documentsDirectory, usesDateAdded: false),
                ],
                history: History(folder: .applicationSupportDirectory.appending(path: "Folder Sweep")),
                defaults: .standard)
        }
        _model = State(initialValue: model)
    }

    var body: some Scene {
        Window("Folder Sweep", id: "main") {
            RootView(model: model)
                .frame(minWidth: 820, minHeight: 520)
                .task { await model.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    Task { await model.refresh() }
                }
        }
        .defaultSize(width: 1100, height: 760)
    }
}
