import AppKit
import SortCore
import Testing
@testable import SortBuddy

@Suite struct UpdaterTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sortbuddy-\(UUID().uuidString)")
    let identifier = #"identifier "io.github.stefanriese.sortbuddy""#

    /// A small signed app and a zip of it.
    func makeApp(_ version: String, in name: String) throws -> (app: URL, zip: URL) {
        let app = folder.appending(path: "\(name)/Sort Buddy.app")
        let program = app.appending(path: "Contents/MacOS/SortBuddy")
        try FileManager.default.createDirectory(
            at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: program)
        let info: NSDictionary = ["CFBundleIdentifier": "io.github.stefanriese.sortbuddy",
                                  "CFBundleExecutable": "SortBuddy", "CFBundlePackageType": "APPL",
                                  "CFBundleShortVersionString": version]
        try info.write(to: app.appending(path: "Contents/Info.plist"))
        try run("/usr/bin/codesign", "--force", "--sign", "-", app.path)
        let zip = folder.appending(path: "\(name).zip")
        try run("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, zip.path)
        return (app, zip)
    }

    func run(_ tool: String, _ arguments: String...) throws {
        let process = try Process.run(URL(fileURLWithPath: tool), arguments: arguments)
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }

    func version(_ app: URL) -> String? {
        NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }

    @Test func scheduleOfTheCheck() {
        let (now, old) = (Date.now, Date.now.addingTimeInterval(-25 * 3600))
        #expect(Updater.Schedule.launch.isDue(last: now))
        #expect(!Updater.Schedule.daily.isDue(last: now))
        #expect(Updater.Schedule.daily.isDue(last: old) && Updater.Schedule.daily.isDue(last: nil))
        #expect(!Updater.Schedule.never.isDue(last: nil))
    }

    @MainActor @Test func scheduleIsRemembered() throws {
        let suite = "sortbuddy-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(Updater(defaults: defaults).schedule == .daily)
        defaults.set(true, forKey: "noUpdateCheck") // switched off in version 0.3.0
        #expect(Updater(defaults: defaults).schedule == .never)
        Updater(defaults: defaults).schedule = .launch
        #expect(Updater(defaults: defaults).schedule == .launch)
    }

    @Test func onlyAGoodUpdateReplacesTheApp() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = try makeApp("0.1.0", in: "old").app
        let zip = try makeApp("0.2.0", in: "new").zip
        let new = try #require(Version("0.2.0"))

        #expect(throws: UpdateError.signature) { // not signed with the release certificate
            try Updater.replace(old, with: zip, sha256: nil, version: new)
        }
        #expect(throws: UpdateError.damaged) {
            try Updater.replace(old, with: zip, sha256: "00", version: new, requirement: identifier)
        }
        #expect(throws: UpdateError.damaged) { // says it is another version
            try Updater.replace(old, with: zip, sha256: nil, version: Version("0.3.0")!, requirement: identifier)
        }
        #expect(version(old) == "0.1.0")

        try Updater.replace(old, with: zip, sha256: nil, version: new, requirement: identifier)
        #expect(version(old) == "0.2.0")
        try Updater.checkSignature(of: old, requirement: identifier)
    }

    @Test func aChangedAppIsRejected() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = try makeApp("0.2.0", in: "new").app
        try Updater.checkSignature(of: app, requirement: identifier)
        try Data("x".utf8).write(to: app.appending(path: "Contents/MacOS/extra"))
        #expect(throws: UpdateError.signature) { try Updater.checkSignature(of: app, requirement: identifier) }
    }

    @MainActor @Test func releaseNotesAreReadable() {
        let notes = UpdateView.formatted("\n### Added\n\n- One `thing`.\n  More.\n")
        #expect(String(notes.characters) == "Added\n\n• One thing.\n  More.\n")
    }

    @Test func hiddenDownloadPlaceIsRefused() {
        #expect(throws: UpdateError.place) {
            try Updater.checkPlace(of: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/1/d/Sort Buddy.app"))
        }
    }
}
