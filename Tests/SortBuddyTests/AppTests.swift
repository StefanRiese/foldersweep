import AppKit
import SortCore
import PDFKit
import Testing
@testable import SortBuddy

@MainActor @Test func demoSortsAndUndoes() async throws {
    let model = try SortModel.demo()
    defer { try? FileManager.default.removeItem(at: model.sources[0].url.deletingLastPathComponent()) }
    await model.refresh()
    let plan = try #require(model.plan(for: model.source))
    #expect(plan.items.count == 22)
    let folders = Dictionary(uniqueKeysWithValues: plan.items.map { ($0.item.name, $0.folder) })
    #expect(folders["Rechnung 2026-11.pdf"] == "Rechnungen")
    #expect(folders["Boarding Pass.pdf"] == "Reisen und Tickets")
    #expect(folders["Manual M1.pdf"] == "Anleitungen")
    #expect(folders["Krankenkasse Bescheid.pdf"] == "Krankenkasse")
    #expect(folders["Krankenkasse Karte.png"] == "Krankenkasse")
    #expect(folders["bracket (1).stl"] == "Duplikate" && folders["bracket.stl"] == "3D-Modelle")
    #expect(folders["robot-arm"] == "3D-Modelle")
    #expect(folders["Screenshot 1.png"] == "Screenshots" && folders["IMG_2041.heic"] == "Bilder")
    #expect(folders["Barmer 2025"] == "Krankenkasse")
    let bill = try #require(plan.items.first { $0.item.name == "Rechnung 2026-11.pdf" })
    #expect(bill.reason.text?.contains("Rechnung") == true)
    let recommendation = try #require(model.recommendations.first)
    #expect(recommendation.name.contains("Nordwind") && recommendation.count == 3)
    model.accept(recommendation)
    #expect(model.plan(for: model.source)?.items.count { $0.folder == recommendation.name } == 3)
    model.setMoves(false, for: [plan.items[0]])
    model.setFolder("Code", for: plan.items[1])
    #expect(model.plan(for: model.source)?.items[1].folder == "Code")

    await model.sort()
    #expect(model.report?.failures.isEmpty == true)
    #expect(model.plan(for: model.source)?.items.count == 1)

    await model.undo(try #require(model.batches.first))
    #expect(model.plan(for: model.source)?.items.count == 22)
    #expect(model.batches.isEmpty)
}

@MainActor @Test func learnsARuleAndChangesIt() async throws {
    let model = try SortModel.demo()
    defer { try? FileManager.default.removeItem(at: model.sources[0].url.deletingLastPathComponent()) }
    await model.refresh()
    func offer(_ folder: String) async throws -> Recommendation? {
        let items = try #require(model.plan(for: model.source)).items
        for name in ["nordwind-app.pdf", "Meter.pdf"] {
            model.setFolder(folder, for: try #require(items.first { $0.item.name == name }))
        }
        for _ in 0..<50 {
            if let one = model.recommendations.first(where: { $0.chosen == folder }) { return one }
            try await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }
    let new = try #require(try await offer("Wohnen"))
    #expect(new.changes == nil)
    model.accept(new)
    #expect(model.settings.rules.map(\.folder) == ["Wohnen"])
    let change = try #require(try await offer("Bank"))
    model.accept(change)
    #expect(model.settings.rules.map(\.folder) == ["Bank"])
}

@MainActor @Test func deselectsAndSelectsAll() async throws {
    let model = try SortModel.demo()
    defer { try? FileManager.default.removeItem(at: model.sources[0].url.deletingLastPathComponent()) }
    await model.refresh()
    let items = try #require(model.plan(for: model.source)).items
    model.setMoves(false, for: items)
    #expect(model.plan(for: model.source)?.moving.isEmpty == true)
    await model.refresh()
    #expect(model.plan(for: model.source)?.moving.isEmpty == true)
    model.setMoves(true, for: items)
    #expect(model.plan(for: model.source)?.moving.count == items.count)
}

/// Linux does not know packages and hidden flags, so this part of the scanner is only covered here.
@Test func macScan() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "sortbuddy-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    for name in ["Tool.app", "Pictures.photoslibrary", "Folder"] {
        try FileManager.default.createDirectory(at: root.appending(path: name), withIntermediateDirectories: true)
    }
    try Data().write(to: root.appending(path: "a.pdf"))
    let scan = try Scanner.scan(Source(name: "", url: root, usesDateAdded: true))
    #expect(scan.items.map(\.name) == ["a.pdf", "Folder", "Tool.app"])
    #expect(scan.folders == 0 && scan.ignored == 1)
    #expect(abs(scan.items[0].date.timeIntervalSinceNow) < 60)
}

/// A PDF that is only a picture, like from a scanner.
@Test func readsScans() async throws {
    let image = NSImage(size: NSSize(width: 595, height: 842), flipped: false) { page in
        NSColor.white.setFill()
        page.fill()
        NSAttributedString(string: "Kontoauszug\nKontostand am 1. Dezember\nBuchungstag",
                           attributes: [.font: NSFont.systemFont(ofSize: 28), .foregroundColor: NSColor.black])
            .draw(in: page.insetBy(dx: 60, dy: 60))
        return true
    }
    let bitmap = try #require(image.tiffRepresentation.flatMap(NSImage.init(data:)))
    let document = PDFDocument()
    document.insert(try #require(PDFPage(image: bitmap)), at: 0)
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(document.write(to: url))
    let layer = PDFDocument(url: url)?.string ?? ""
    #expect(!layer.contains("Konto"))
    #expect(await TopicAnalyzer.analyze(url).topic == .bank)
}

/// The heading stands out and the title is in the details of the file.
@Test func readsLayoutAndDetailsOfPDFs() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: url) }
    func write(_ text: NSAttributedString, title: String) throws {
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = try #require(CGContext(url as CFURL, mediaBox: &page,
                                             [kCGPDFContextTitle: title] as CFDictionary))
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        text.draw(in: page.insetBy(dx: 60, dy: 60))
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
    }
    func text(_ string: String, _ size: CGFloat) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: size)])
    }
    let letter = NSMutableAttributedString(attributedString: text("Rechnung\n", 24))
    letter.append(text("Ihre Krankenkasse, Versichertennummer A1\nRechnungsdatum 1.2.\nVielen Dank und freundliche Grüße", 11))
    try write(letter, title: "")
    #expect(await TopicAnalyzer.analyze(url).topic == .invoices)

    try write(text("Some words that say nothing at all about what this page could be for", 11), title: "Kontoauszug")
    #expect(await TopicAnalyzer.analyze(url).topic == .bank)
}

/// An electronic invoice carries its data as an attached file.
@Test func recognizesElectronicInvoices() async throws {
    let objects = [
        "<< /Type /Catalog /Pages 2 0 R /AF [4 0 R] >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] >>",
        "<< /Type /Filespec /F (factur-x.xml) /UF (factur-x.xml) /EF << /F 5 0 R >> >>",
        "<< /Type /EmbeddedFile /Length 4 >>\nstream\n<a/>\nendstream",
    ]
    var file = "%PDF-1.7\n"
    var table = "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
    for (index, object) in objects.enumerated() {
        table += String(format: "%010d 00000 n \n", file.utf8.count)
        file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
    }
    let start = file.utf8.count
    file += table + "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(start)\n%%EOF\n"
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data(file.utf8).write(to: url)
    #expect(await TopicAnalyzer.analyze(url).topic == .invoices)
}

/// Screenshots of a phone have a name like a photo.
@Test func recognizesScreenshots() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: url) }
    let context = try #require(CGContext(data: nil, width: 50, height: 50, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let picture = try #require(context.makeImage())
    for comment in ["Screenshot", "Beach"] {
        let file = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        let exif = [kCGImagePropertyExifUserComment: comment] as CFDictionary
        CGImageDestinationAddImage(file, picture, [kCGImagePropertyExifDictionary: exif] as CFDictionary)
        #expect(CGImageDestinationFinalize(file))
        #expect(await TopicAnalyzer.analyze(url).isScreenshot == (comment == "Screenshot"))
    }
    #expect(!Category.isScreenshot(url))
    #expect(setxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", "1", 1, 0, 0) == 0)
    #expect(Category.isScreenshot(url))
}

/// Real Office files are compressed.
@Test func readsCompressedOfficeFiles() async throws {
    let base = FileManager.default.temporaryDirectory.appending(path: "sortbuddy-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: base) }
    try FileManager.default.createDirectory(at: base.appending(path: "xl"), withIntermediateDirectories: true)
    let cells = String(repeating: "<si><t>Kontoauszug</t></si><si><t>Buchungstag</t></si>", count: 200)
    try Data("<sst>\(cells)</sst>".utf8).write(to: base.appending(path: "xl/sharedStrings.xml"))
    let zip = Process()
    zip.executableURL = URL(filePath: "/usr/bin/zip")
    zip.arguments = ["-qr", "a.xlsx", "xl"]
    zip.currentDirectoryURL = base
    try zip.run()
    zip.waitUntilExit()
    let url = base.appending(path: "a.xlsx")
    #expect(try #require(url.resourceValues(forKeys: [.fileSizeKey]).fileSize) < cells.count / 4)
    let reading = await TopicAnalyzer.analyze(url)
    #expect(reading.topic == .bank && reading.evidence == Evidence(.text, "Kontoauszug"))
}

/// The same result as one after another.
@Test func readsSeveralFilesAtOnce() async throws {
    let base = FileManager.default.temporaryDirectory.appending(path: "sortbuddy-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: base) }
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    var items: [Item] = []
    for index in 0..<4 {
        let lines = (0..<5).map { "Zeile \($0) auf der Seite \(index) mit etwas Text" }.joined(separator: "\n")
        let image = NSImage(size: NSSize(width: 595, height: 842), flipped: false) { page in
            NSColor.white.setFill()
            page.fill()
            NSAttributedString(string: "Kontoauszug \(index)\n" + lines,
                               attributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.black])
                .draw(in: page.insetBy(dx: 40, dy: 40))
            return true
        }
        let bitmap = try #require(image.tiffRepresentation.flatMap(NSImage.init(data:)))
        let document = PDFDocument()
        document.insert(try #require(PDFPage(image: bitmap)), at: 0)
        let url = base.appending(path: "\(index).pdf")
        #expect(document.write(to: url))
        items.append(Item(url: url, date: .now, size: 1))
    }
    var texts: [[URL: String]] = []
    for atOnce in [1, 3] {
        var found: [URL: String] = [:]
        for await (item, reading) in TopicAnalyzer.readings(of: items, atOnce: atOnce) {
            #expect(reading.topic == .bank)
            found[item.url] = reading.text
        }
        #expect(found.count == items.count)
        texts.append(found)
    }
    #expect(texts[0] == texts[1])
}

@Test func readsTablesAsText() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).csv")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("Kontoauszug;Buchungstag;Valuta\n".utf8).write(to: url)
    #expect(await TopicAnalyzer.analyze(url).topic == .bank)
}

/// Finder's colors only exist on the Mac.
@Test func colorsFolders() throws {
    let base = FileManager.default.temporaryDirectory.appending(path: "sortbuddy-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: base) }
    let root = base.appending(path: "Downloads")
    for name in ["Bilder", "Audio"] {
        try FileManager.default.createDirectory(at: root.appending(path: name), withIntermediateDirectories: true)
    }
    func label(_ name: String) throws -> Int {
        // A new URL, because the old one remembers its values.
        try URL(filePath: root.appending(path: name).path).resourceValues(forKeys: [.labelNumberKey]).labelNumber ?? 0
    }
    try (root.appending(path: "Audio") as NSURL).setResourceValue(6, forKey: .labelNumberKey)
    for name in ["a.jpg", "b.mp3", "c.pdf"] { try Data().write(to: root.appending(path: name)) }
    let items = Plan(items: try Scanner.scan(Source(name: "", url: root, usesDateAdded: false)).items,
                     settings: Settings()).moving
    let history = History(folder: base.appending(path: "Support"))
    _ = try Mover(history: history).sort(items, in: root, colors: true)
    #expect(try label("Bilder") == FolderColor.blue.rawValue)
    #expect(try label("PDFs") == FolderColor.blue.rawValue)
    #expect(try label("Audio") == 6)
    let batch = try #require(try history.load().first)
    _ = try Mover(history: history).undo(batch)
    #expect(try label("Bilder") == 0)
    #expect(try label("Audio") == 6)
}

@MainActor @Test func trashesADuplicateOfTheDemo() async throws {
    let model = try SortModel.demo()
    defer { try? FileManager.default.removeItem(at: model.sources[0].url.deletingLastPathComponent()) }
    await model.refresh()
    let first = try #require(model.plan(for: model.source).map { model.groups(of: $0) }?.first)
    #expect(first.folder == DuplicateFinder.folder && first.items.count == 1)
    let original = try #require(model.original(of: first.items[0].item))
    await model.trash(first.items)
    #expect(model.report?.failures.isEmpty == true)
    #expect(!FileManager.default.fileExists(atPath: first.items[0].item.url.path))
    #expect(FileManager.default.fileExists(atPath: original.path))
}

@MainActor @Test func trashesOneFile() async throws {
    let model = try SortModel.demo()
    defer { try? FileManager.default.removeItem(at: model.sources[0].url.deletingLastPathComponent()) }
    await model.refresh()
    let items = try #require(model.plan(for: model.source)).items
    for name in ["gridfinity-bin.3mf", "robot-arm"] {
        let planned = try #require(items.first { $0.item.name == name })
        #expect(model.original(of: planned.item) == nil)
        await model.trash(planned)
        #expect(model.report?.failures.isEmpty == true)
        #expect(!FileManager.default.fileExists(atPath: planned.item.url.path))
    }
    #expect(model.plan(for: model.source)?.items.count == items.count - 2)
}

@MainActor @Test func ownFoldersAreRemembered() async throws {
    let base = FileManager.default.temporaryDirectory.appending(path: "sortbuddy-\(UUID().uuidString)")
    let suite = "sortbuddy-test-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        try? FileManager.default.removeItem(at: base)
        defaults.removePersistentDomain(forName: suite)
    }
    let (first, own) = (base.appending(path: "First"), base.appending(path: "Scans"))
    for folder in [first, own] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    try Data("x".utf8).write(to: own.appending(path: "a.mp3"))
    func makeModel() -> SortModel {
        SortModel(sources: [Source(name: "First", url: first, usesDateAdded: false)],
                  support: base.appending(path: "Support"), defaults: defaults)
    }
    let model = makeModel()
    model.addFolders([own])
    #expect(model.source.name == "Scans" && model.folderProblem == nil)
    model.addFolders([own])
    #expect(model.sources.count == 2 && model.folderProblem != nil)

    let next = makeModel()
    #expect(next.sources.map(\.name) == ["First", "Scans"])
    await next.refresh()
    next.sourceID = next.sources[1].id
    #expect(next.plan(for: next.source)?.items.map(\.folder) == ["Audio"])
    await next.sort()
    #expect(FileManager.default.fileExists(atPath: own.appending(path: "Audio/a.mp3").path))
    next.removeFolder(next.source)
    #expect(next.sources.count == 1 && makeModel().sources.count == 1)
}
