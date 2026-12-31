import Foundation

/// What a PDF is about. The raw value is the name of its folder below "PDFs".
public enum Topic: String, CaseIterable, Codable, Sendable {
    case invoices = "Rechnungen"
    case contracts = "Verträge"
    case taxes = "Steuern"
    case bank = "Bank"
    case insurance = "Versicherungen"
    case work = "Gehalt und Arbeit"
    case health = "Gesundheit"
    case authorities = "Behörden"
    case travel = "Reisen und Tickets"
    case manuals = "Anleitungen"
    case papers = "Wissenschaft"
    case music = "Noten"

    public var path: String { "\(Category.pdfs.rawValue)/\(rawValue)" }

    /// Terms in German and English. They also match inside of words, because German joins them;
    /// a leading or trailing space stands for the start or end of a word.
    private var terms: (strong: [String], weak: [String]) {
        switch self {
        case .invoices:
            (["rechnungsnummer", "rechnungsdatum", "rechnungsbetrag", "invoice number", "invoice date", " invoice ",
              "rechnung ", "rechnung nr", "quittung", " receipt "],
             ["mwst", "umsatzsteuer", "ust-id", "zahlbar", "nettobetrag", "bruttobetrag", "zwischensumme",
              "amount due", "subtotal", " vat ", "lieferdatum", "kundennummer", "gesamtbetrag"])
        case .contracts:
            (["mietvertrag", "kaufvertrag", "vertragspartner", "vertragsparteien", "vertragsgegenstand",
              "this agreement", "vertragslaufzeit", "auftragsbestatigung"],
             ["vertrag", "kundigungsfrist", "laufzeit", " agreement ", "vermieter", "termination", "hereinafter",
              "unterschrift", "gerichtsstand"])
        case .taxes:
            (["steuerbescheid", "einkommensteuer", "steuererklarung", "lohnsteuerbescheinigung", " elster ",
              "tax return", "steuerbescheinigung"],
             ["finanzamt", "steuernummer", "identifikationsnummer", "solidaritatszuschlag", "veranlagung", "taxable"])
        case .bank:
            (["kontoauszug", "bank statement", "depotauszug", "wertpapierabrechnung", "kreditkartenabrechnung",
              "account statement"],
             ["kontostand", "buchungstag", "valuta", "sparkasse", "volksbank", "opening balance", "closing balance",
              " depot", " isin "])
        case .insurance:
            (["versicherungsschein", "versicherungsnummer", "insurance policy", "versicherungspolice",
              "versicherungsnehmer", "policyholder"],
             ["versicherung", "haftpflicht", "schadensfall", "insurance", "selbstbeteiligung", "deckungssumme"])
        case .work:
            (["gehaltsabrechnung", "entgeltabrechnung", "lohnabrechnung", "verdienstabrechnung", "payslip",
              "arbeitsvertrag", "arbeitszeugnis", "lebenslauf", "curriculum vitae"],
             ["arbeitgeber", "arbeitnehmer", "bruttolohn", "nettolohn", "personalnummer", "employer", "employee",
              "sozialversicherung"])
        case .health:
            (["arztbrief", "laborbefund", "befundbericht", "uberweisungsschein", "impfausweis",
              "arbeitsunfahigkeit", "medical report"],
             ["diagnose", " patient", "praxis", "krankenhaus", "klinik", "befund", " arzt", "therapie", "diagnosis",
              "krankenkasse"])
        case .authorities:
            (["rechtsbehelfsbelehrung", "geburtsurkunde", "meldebescheinigung", "fuhrungszeugnis",
              "zulassungsbescheinigung", "aktenzeichen"],
             ["stadtverwaltung", "burgeramt", "landratsamt", "bescheid", "widerspruch", "amtsgericht", "behorde"])
        case .travel:
            (["boarding pass", "bordkarte", "buchungsbestatigung", "booking confirmation", "fahrkarte",
              "online-ticket", "reiseplan", "itinerary", "eintrittskarte"],
             [" flug", "flight", " hotel", "check-in", "abfahrt", "departure", "sitzplatz", " seat ", "gate ",
              "reisende", "passenger", "ticket"])
        case .manuals:
            (["bedienungsanleitung", "gebrauchsanweisung", "betriebsanleitung", "montageanleitung", "user manual",
              "instruction manual", "user guide", "owner's manual", "datasheet", "data sheet", "datenblatt",
              "quick start"],
             ["sicherheitshinweise", "inbetriebnahme", "troubleshooting", "technische daten", "specifications",
              "lieferumfang", "safety instructions", "installation", " manual "])
        case .papers:
            ([" abstract ", " doi ", "doi.org", " arxiv", "et al.", "bachelorarbeit", "masterarbeit",
              "dissertation"],
             [" references ", " keywords ", "introduction", "literaturverzeichnis", "journal of", " university",
              "conclusion", "proceedings"])
        case .music:
            (["sheet music", "partitur", "trompete in", "trumpet in", "notenblatt", " etude", "play-along"],
             ["trompete", "trumpet", "allegro", "andante", "moderato", "arranged by", "arr.", "komponist", "klavier"])
        }
    }

    /// Nil when nothing speaks clearly for one topic.
    public static func suggest(name: String, text: String) -> Topic? {
        let stem = (name as NSString).deletingPathExtension
        let title = normalize(stem + " " + text.prefix(400))
        let all = normalize(stem + " " + text.prefix(12_000))
        var ranking = allCases.map { topic in
            let terms = topic.terms
            var score = 0
            for term in terms.strong where all.contains(term) { score += title.contains(term) ? 5 : 3 }
            for term in terms.weak where all.contains(term) { score += title.contains(term) ? 2 : 1 }
            return (topic: topic, score: score)
        }
        ranking.sort { $0.score > $1.score }
        return ranking[0].score >= 4 && ranking[0].score >= ranking[1].score + 2 ? ranking[0].topic : nil
    }

    /// Lower case without accents, one space between words and around the text.
    static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "'")
        let words = folded.split { !($0.isLetter || $0.isNumber || ".-'".contains($0)) }
        return " " + words.joined(separator: " ") + " "
    }
}

/// Remembers what was found out about PDFs, so that each is only read once.
public struct TopicCache: Sendable {
    private struct File: Codable {
        var version: Int
        var topics: [String: String]
    }

    /// Raise it when the topics or their terms change.
    private static let version = 1
    private let file: URL
    /// An empty text stands for a PDF without a clear topic.
    private var topics: [String: String] = [:]

    public init(folder: URL) {
        file = folder.appending(path: "topics.json")
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(File.self, from: data),
           saved.version == Self.version {
            topics = saved.topics
        }
    }

    private func key(_ item: Item) -> String {
        "\(item.url.path)|\(item.size ?? 0)|\(Int(item.date.timeIntervalSince1970))"
    }

    public func knows(_ item: Item) -> Bool { topics[key(item)] != nil }
    public func topic(of item: Item) -> Topic? { topics[key(item)].flatMap(Topic.init) }
    public mutating func set(_ topic: Topic?, for item: Item) { topics[key(item)] = topic?.rawValue ?? "" }

    /// Forgets all files but these.
    public mutating func save(keeping items: [Item]) throws {
        let keys = Set(items.map(key))
        topics = topics.filter { keys.contains($0.key) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(File(version: Self.version, topics: topics)).write(to: file, options: .atomic)
    }
}
