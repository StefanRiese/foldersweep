import Foundation

/// What a document is about, whatever kind of file it is. The raw value is the name of its folder.
public enum Topic: String, CaseIterable, Codable, Sendable {
    case invoices = "Rechnungen"
    case contracts = "Verträge"
    case taxes = "Steuern"
    case bank = "Bank"
    case healthInsurance = "Krankenkasse"
    case insurance = "Versicherungen"
    case pension = "Rente"
    case housing = "Wohnen"
    case car = "Auto"
    case school = "Schule und Kita"
    case work = "Gehalt und Arbeit"
    case health = "Gesundheit"
    case authorities = "Behörden"
    case travel = "Reisen und Tickets"
    case manuals = "Anleitungen"
    case papers = "Wissenschaft"
    case music = "Noten"

    /// Terms in German and English. They also match inside of words, because German joins them;
    /// a leading or trailing space stands for the start or end of a word.
    private var terms: (strong: [String], weak: [String]) {
        switch self {
        case .invoices:
            (["rechnungsnummer", "rechnungsdatum", "rechnungsbetrag", "invoice number", "invoice date", " invoice ",
              "rechnung ", "rechnung nr", " rechnungen ", " invoices ", "quittung", " receipt "],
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
        case .healthInsurance:
            (["krankenkasse", "techniker krankenkasse", " aok ", " barmer ", " dak ", "versichertennummer",
              "gesundheitskarte", "health insurance"],
             ["krankenversicherung", "pflegeversicherung", "krankengeld", "kostenerstattung", "heil- und kostenplan",
              "mitgliedsbescheinigung", "zusatzbeitrag"])
        case .pension:
            (["rentenversicherung", "renteninformation", "altersvorsorge", "riester", "betriebsrente"],
             [" rente", "entgeltpunkte", "versicherungsverlauf", "pension"])
        case .housing:
            (["nebenkostenabrechnung", "betriebskostenabrechnung", "heizkostenabrechnung", "hausverwaltung",
              "wohnungsubergabe", "eigentumerversammlung", "grundbuch"],
             ["nebenkosten", "wohnflache", "hausgeld", "mieter", "heizkosten", "grundstuck"])
        case .car:
            (["fahrzeugschein", "fahrzeugbrief", "hauptuntersuchung", "kfz-", "zulassungsbescheinigung",
              "fahrzeug-ident"],
             ["fahrzeug", "kennzeichen", "kilometerstand", "werkstatt", " tuv", " dekra ", "reifen"])
        case .school:
            (["schulzeugnis", "elternbrief", "elternabend", "stundenplan", "kindertagesstatte", "kindergarten"],
             ["schule", "schuljahr", "klassenlehrer", "eltern", " kita ", "unterricht", "schuler"])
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
             ["diagnose", " patient", "praxis", "krankenhaus", "klinik", "befund", " arzt", "therapie", "diagnosis"])
        case .authorities:
            (["rechtsbehelfsbelehrung", "geburtsurkunde", "meldebescheinigung", "fuhrungszeugnis",
              "aktenzeichen"],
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

    /// Programs that are only used for one thing.
    private var programs: [String] {
        switch self {
        case .music: [" musescore", " lilypond", " sibelius ", " finale ", " dorico", " capella "]
        default: []
        }
    }

    /// Numbers with a fixed form.
    private var pattern: String? {
        switch self {
        case .papers: #"\b10\.\d{4,9}/\S"# // DOI
        case .bank: #"\b[A-Z]{2}[A-Z0-9]{9}\d\b"# // ISIN
        default: nil
        }
    }

    /// Nil when nothing speaks clearly for one topic.
    public static func suggest(name: String, text: String, clues: Clues = Clues()) -> Topic? {
        find(name: name, text: text, clues: clues)?.topic
    }

    /// The topic and what speaks most for it. Nil when nothing speaks clearly for one.
    public static func find(name: String, text: String,
                            clues: Clues = Clues()) -> (topic: Topic, evidence: Evidence)? {
        if clues.isElectronicInvoice { return (.invoices, Evidence(.electronicInvoice)) }
        let stem = (name as NSString).deletingPathExtension
        let start = String(text.prefix(12_000))
        let heading = normalize(clues.heading)
        let title = normalize([stem, clues.title, String(text.prefix(400))].joined(separator: " "))
        let all = normalize([stem, clues.title, clues.heading, start].joined(separator: " "))
        let program = normalize(clues.program)
        // In the order in which they are named as the reason.
        let places: [(place: Evidence.Place, original: String, text: String)] = [
            (.heading, clues.heading, heading), (.name, stem, normalize(stem)),
            (.title, clues.title, normalize(clues.title)), (.text, start, all),
        ]

        var ranking: [(topic: Topic, score: Int, evidence: Evidence)] = []
        for topic in allCases {
            // "Gehaltsabrechnung" ends like "Rechnung", but is none.
            func searched(_ text: String) -> String {
                topic == .invoices ? text.replacingOccurrences(of: "abrechnung ", with: " ") : text
            }
            let (heading, title, all) = (searched(heading), searched(title), searched(all))
            var score = 0
            var best = (points: 0, term: "")
            func count(_ terms: [String], _ inHeading: Int, _ inTitle: Int, _ elsewhere: Int) {
                for term in terms where all.contains(term) {
                    let points = heading.contains(term) ? inHeading : title.contains(term) ? inTitle : elsewhere
                    score += points
                    if points > best.points { best = (points, term) }
                }
            }
            count(topic.terms.strong, 7, 5, 3)
            count(topic.terms.weak, 3, 2, 1)
            var evidence = Evidence(.text)
            if let place = places.first(where: { searched($0.text).contains(best.term) }), best.points > 0 {
                evidence = Evidence(place.place, word(with: best.term, in: place.original))
            }
            if let term = topic.programs.first(where: program.contains) {
                score += 5
                if best.points < 5 { evidence = Evidence(.program, word(with: term, in: clues.program)) }
            }
            if let pattern = topic.pattern, let found = start.range(of: pattern, options: .regularExpression) {
                score += 2
                if best.points < 2 { evidence = Evidence(.number, String(start[found])) }
            }
            ranking.append((topic, score, evidence))
        }
        ranking.sort { $0.score > $1.score }
        guard ranking[0].score >= 4, ranking[0].score >= ranking[1].score + 2 else { return nil }
        return (ranking[0].topic, ranking[0].evidence)
    }

    /// The whole words around a term, as they are written in the text.
    private static func word(with term: String, in text: String) -> String {
        let term = term.trimmingCharacters(in: .whitespaces)
        guard let found = text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) else { return term }
        func isPart(_ sign: Character) -> Bool { sign.isLetter || sign.isNumber || sign == "-" }
        let before = text[..<found.lowerBound].reversed().prefix(while: isPart).count
        let after = text[found.upperBound...].prefix(while: isPart).count
        let start = text.index(found.lowerBound, offsetBy: -before)
        let end = text.index(found.upperBound, offsetBy: after)
        return String(text[start..<end].prefix(40))
    }

    /// What a folder is about: its name decides, or else more than half of the documents in it.
    public static func common(folder: String, topics: [Topic?]) -> Topic? {
        find(folder: folder, topics: topics)?.topic
    }

    public static func find(folder: String, topics: [Topic?]) -> (topic: Topic, evidence: Evidence)? {
        if let found = find(name: folder + ".", text: "") { return found }
        let counts = Dictionary(grouping: topics.compactMap { $0 }, by: { $0 }).mapValues(\.count)
        return counts.first { $0.value * 2 > topics.count }.map { ($0.key, Evidence(.documents)) }
    }

    /// Lower case without accents, one space between words and around the text.
    static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "'")
        let words = folded.split { !($0.isLetter || $0.isNumber || ".-'".contains($0)) }
        return " " + words.joined(separator: " ") + " "
    }
}

/// Remembers what was read, so that each file is only read once.
public struct DocumentCache: Sendable {
    private struct Entry: Codable {
        var text: String
        var topic: String?
        var isScreenshot: Bool
        var evidence: Evidence?
    }

    private struct File: Codable {
        var version: Int
        var entries: [String: Entry]
    }

    /// Raise it when the topics, their terms or the way files are read change.
    private static let version = 3
    private let file: URL
    private var entries: [String: Entry] = [:]

    public init(folder: URL) {
        file = folder.appending(path: "documents.json")
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(File.self, from: data),
           saved.version == Self.version {
            entries = saved.entries
        }
    }

    private func key(_ item: Item) -> String {
        "\(item.url.path)|\(item.size ?? 0)|\(Int(item.date.timeIntervalSince1970))"
    }

    public func knows(_ item: Item) -> Bool { entries[key(item)] != nil }

    public func document(for item: Item) -> Document? {
        entries[key(item)].map {
            Document(Reading(text: $0.text, topic: $0.topic.flatMap(Topic.init), evidence: $0.evidence,
                             isScreenshot: $0.isScreenshot))
        }
    }

    /// Keeps the beginning of the text, which is what rules and recommendations look at.
    public mutating func set(_ reading: Reading, for item: Item) -> Document {
        var reading = reading
        reading.text = String(reading.text.prefix(4000))
        entries[key(item)] = Entry(text: reading.text, topic: reading.topic?.rawValue,
                                   isScreenshot: reading.isScreenshot, evidence: reading.evidence)
        return Document(reading)
    }

    /// Forgets all files but these.
    public mutating func save(keeping items: [Item]) throws {
        let keys = Set(items.map(key))
        entries = entries.filter { keys.contains($0.key) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(File(version: Self.version, entries: entries)).write(to: file, options: .atomic)
        // It holds parts of documents, so nobody else on this Mac may read it.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
