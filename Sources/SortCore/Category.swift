import Foundation

/// The kind of a file. The raw value is the name of the folder it goes to.
public enum Category: String, CaseIterable, Codable, Sendable {
    case pdfs = "PDFs"
    case texts = "Texte"
    case spreadsheets = "Tabellen"
    case presentations = "Präsentationen"
    case books = "Bücher"
    case images = "Bilder"
    case screenshots = "Screenshots"
    case videos = "Videos"
    case audio = "Audio"
    case archives = "Archive"
    case installers = "Programme"
    case models = "3D-Modelle"
    case fonts = "Schriften"
    case code = "Code"
    case other = "Sonstiges"

    /// Files that can be about a topic, such as an invoice.
    public var isDocument: Bool {
        [.pdfs, .texts, .spreadsheets, .presentations, .images, .screenshots].contains(self)
    }

    private var extensions: String {
        switch self {
        case .pdfs: "pdf"
        case .texts: "doc docx dot dotx odt rtf rtfd txt md pages tex"
        case .spreadsheets: "xls xlsx xlsm xlsb ods csv tsv numbers"
        case .presentations: "ppt pptx pps ppsx odp key"
        case .books: "epub mobi azw3"
        case .images: "jpg jpeg png gif heic heif webp avif tif tiff bmp svg ico raw dng cr2 cr3 nef arw psd ai eps"
        case .videos: "mp4 m4v mov avi mkv webm wmv mpg mpeg"
        case .audio: "mp3 m4a wav aac flac ogg opus aif aiff mid midi m4b"
        case .archives: "zip rar 7z tar gz tgz bz2 xz zst"
        case .installers: "dmg pkg mpkg app iso exe msi deb"
        case .models: "stl 3mf step stp obj scad f3d gcode dxf dwg"
        case .fonts: "ttf otf ttc woff woff2"
        case .code: "py js ts swift c cpp h java rs go sh html htm css json xml yaml yml sql ipynb"
        // Pictures like all others, see `isScreenshot`.
        case .screenshots, .other: ""
        }
    }

    private static let byExtension: [String: Category] = {
        var result: [String: Category] = [:]
        for category in allCases {
            for ext in category.extensions.split(separator: " ") { result[String(ext)] = category }
        }
        return result
    }()

    public init(fileName: String) {
        let ext = (fileName as NSString).pathExtension.lowercased()
        self = Self.byExtension[ext] ?? .other
    }

    /// Whether a picture was taken of the screen. Its name tells, or a mark that macOS leaves on the file.
    public static func isScreenshot(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        guard Category(fileName: name) == .images else { return false }
        let words = Document.words(in: name)
        if ["screenshot", "screen shot", "bildschirmfoto", "cleanshot"].contains(where: words.contains) { return true }
        #if os(macOS)
        return getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
        #else
        return false
        #endif
    }
}
