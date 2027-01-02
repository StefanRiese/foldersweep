import Foundation

/// What the layout and the details of a file tell about it, besides its plain text.
public struct Clues: Sendable {
    /// A piece of text in one font.
    public struct Run: Sendable {
        public var text: String
        var size: Double
        var isBold: Bool

        public init(text: String, size: Double, isBold: Bool = false) {
            self.text = text
            self.size = size
            self.isBold = isBold
        }
    }

    /// Text that is clearly larger than the rest.
    public var heading = ""
    /// Bold text, such as the subject of a letter, and the title in the details of the file.
    public var title = ""
    /// The program that made the file.
    public var program = ""
    /// The names of files inside of the file.
    public var attachments: [String] = []
    /// The details of a picture say that it was taken of the screen.
    public var isScreenshot = false

    public init() {}

    /// Finds the headings of a page. `factor` is how much larger than the normal text they are.
    public init(runs: [Run], factor: Double = 1.25) {
        let sizes = runs.map { (size: $0.size, letters: $0.text.count(where: \.isLetter)) }.sorted { $0.size < $1.size }
        let total = sizes.reduce(0) { $0 + $1.letters }
        // The size that the letter in the middle has.
        var seen = 0
        guard total > 0, let normal = sizes.first(where: { seen += $0.letters; return seen * 2 >= total })?.size
        else { return }
        heading = Self.join(runs.filter { $0.size >= normal * factor })
        let bold = runs.filter { $0.isBold && $0.size < normal * factor }
        // On a page that is mostly bold it means nothing.
        if bold.reduce(0, { $0 + $1.text.count(where: \.isLetter) }) * 3 <= total { title = Self.join(bold) }
    }

    private static func join(_ runs: [Run]) -> String {
        String(runs.map(\.text).joined(separator: "\n").prefix(400))
    }

    /// Some PDFs have no text, or only signs without a meaning because their fonts do not tell which letters they
    /// show. Those have to be recognized like a scan.
    public static func isUsable(_ text: String) -> Bool {
        guard text.count(where: \.isLetter) >= 40 else { return false }
        let signs = text.unicodeScalars.filter { !$0.properties.isWhitespace }
        let broken = signs.count {
            $0 == "\u{FFFD}" || [.privateUse, .control, .unassigned].contains($0.properties.generalCategory)
        }
        return broken * 10 <= signs.count
    }

    /// Electronic invoices (ZUGFeRD, Factur-X, XRechnung) carry their data as a file with a fixed name.
    var isElectronicInvoice: Bool {
        attachments.contains {
            ["factur-x.xml", "zugferd-invoice.xml", "xrechnung.xml"].contains($0.lowercased())
        }
    }
}
