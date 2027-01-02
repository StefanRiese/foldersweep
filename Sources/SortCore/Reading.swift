import Foundation

/// What speaks most for the topic of a file.
public struct Evidence: Hashable, Codable, Sendable {
    public enum Place: String, Codable, Sendable {
        case name, heading, title, text, program, number, electronicInvoice
        /// Most documents of a folder.
        case documents
        /// Apple's language model.
        case model
    }

    public var place: Place
    /// As it is written there. Empty if the place says it all.
    public var word: String

    public init(_ place: Place, _ word: String = "") {
        self.place = place
        self.word = word
    }
}

/// What came out of reading a file.
public struct Reading: Sendable {
    public var text: String
    public var topic: Topic?
    public var evidence: Evidence?
    /// The details of the picture say so.
    public var isScreenshot: Bool

    public init(text: String, topic: Topic? = nil, evidence: Evidence? = nil, isScreenshot: Bool = false) {
        self.text = text
        self.topic = topic
        self.evidence = evidence
        self.isScreenshot = isScreenshot
    }
}
