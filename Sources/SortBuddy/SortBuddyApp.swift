import AppKit
import SortCore
import SwiftUI

@main
struct SortBuddyApp: App {
    @State private var model: SortModel
    @State private var updater = Updater()
    private let isDemo = CommandLine.arguments.contains("--demo")

    init() {
        let model: SortModel
        if CommandLine.arguments.contains("--demo"), let demo = try? SortModel.demo() {
            model = demo
        } else {
            model = SortModel(
                sources: [
                    Source(name: "Downloads", url: .downloadsDirectory, usesDateAdded: true, ticksFolders: true,
                           symbol: "arrow.down.circle"),
                    Source(name: String(localized: "Documents"), url: .documentsDirectory, usesDateAdded: false,
                           symbol: "doc"),
                    Source(name: String(localized: "Desktop"), url: .desktopDirectory, usesDateAdded: true,
                           symbol: "menubar.dock.rectangle"),
                ],
                support: .applicationSupportDirectory.appending(path: "Sort Buddy"),
                defaults: .standard)
        }
        _model = State(initialValue: model)
    }

    var body: some Scene {
        Window("Sort Buddy", id: "main") {
            RootView(model: model, updater: updater)
                .task { if !isDemo { await updater.checkInBackground() } }
                .frame(minWidth: 820, minHeight: 520)
                .task { await model.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    Task { await model.refresh() }
                }
        }
        .defaultSize(width: 1100, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Task { await updater.checkNow() } }
            }
        }
    }
}
