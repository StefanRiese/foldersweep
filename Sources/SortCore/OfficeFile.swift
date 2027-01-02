import Foundation
#if canImport(Compression)
import Compression
#endif

/// Reads the text of Excel and PowerPoint files. Those are zip archives with XML in them.
public enum OfficeFile {
    public static let extensions: Set = ["xlsx", "xlsm", "pptx", "ppsx"]
    private static let maxFile = 100_000_000
    private static let maxText = 12_000

    /// Nil if the file is damaged, encrypted or too large.
    public static func read(_ url: URL) -> (text: String, clues: Clues)? {
        guard let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber,
              size.intValue <= maxFile, let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let archive = ZipArchive(data) else { return nil }
        var parts = (1...5).map { "ppt/slides/slide\($0).xml" }
        if url.pathExtension.lowercased().hasPrefix("xls") {
            // Texts are normally shared by all sheets, but some programs write them into the sheet.
            parts = ["xl/sharedStrings.xml", "xl/worksheets/sheet1.xml"]
        }
        var text = ""
        for part in parts where text.count < maxText {
            guard let xml = archive.content(of: part) else { continue }
            text += Self.text(in: xml, tags: ["t", "a:t"], ends: ["/si", "/is", "/a:p"])
        }
        var clues = Clues()
        if let xml = archive.content(of: "docProps/core.xml") {
            let tags: Set = ["dc:title", "dc:subject", "cp:keywords"]
            clues.title = String(Self.text(in: xml, tags: tags, ends: Set(tags.map { "/" + $0 })).prefix(300))
        }
        return (String(text.prefix(maxText)), clues)
    }

    /// The text inside of some tags, with a new line after others. The XML may be cut off.
    static func text(in xml: Data, tags: Set<String>, ends: Set<String>) -> String {
        var result = ""
        for part in String(decoding: xml, as: UTF8.self).split(separator: "<") {
            guard let end = part.firstIndex(of: ">") else { continue }
            let tag = part[..<end]
            let name = String(tag.prefix { !$0.isWhitespace })
            if ends.contains(name) {
                result += "\n"
            } else if tags.contains(name) && !tag.hasSuffix("/") {
                result += unescape(part[part.index(after: end)...])
            }
            if result.utf8.count > maxText * 4 { break }
        }
        return result
    }

    private static func unescape(_ text: Substring) -> String {
        guard text.contains("&") else { return String(text) }
        var result = String(text)
        for (code, sign) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&#10;", "\n"),
                             ("&amp;", "&")] {
            result = result.replacingOccurrences(of: code, with: sign)
        }
        return result
    }
}

/// Just enough of a zip archive to read single small files. Nothing in it is trusted.
struct ZipArchive {
    private struct Entry {
        var method: Int
        var size: Int
        var offset: Int
    }

    /// More is never unpacked of one file, whatever the archive claims.
    private static let maxContent = 1_000_000
    private static let maxEntries = 10_000
    private let data: Data
    private var entries: [String: Entry] = [:]

    init?(_ data: Data) {
        self.data = data
        // The directory is at the end, followed only by a comment.
        let lowest = max(0, data.count - 65_557)
        guard data.count >= 22,
              let end = stride(from: data.count - 22, through: lowest, by: -1).first(where: { number($0, 4) == 0x0605_4b50 }),
              let count = number(end + 10, 2), var position = number(end + 16, 4), count <= Self.maxEntries
        else { return nil }
        for _ in 0..<count {
            guard number(position, 4) == 0x0201_4b50, let flags = number(position + 8, 2),
                  let method = number(position + 10, 2), let size = number(position + 20, 4),
                  let nameLength = number(position + 28, 2), let extraLength = number(position + 30, 2),
                  let commentLength = number(position + 32, 2), let offset = number(position + 42, 4),
                  let name = bytes(position + 46, nameLength) else { return nil }
            // The first bit says that it is encrypted.
            if flags & 1 == 0 {
                entries[String(decoding: name, as: UTF8.self)] = Entry(method: method, size: size, offset: offset)
            }
            position += 46 + nameLength + extraLength + commentLength
        }
    }

    /// The beginning of a file, nil if it cannot be read.
    func content(of name: String) -> Data? {
        guard let entry = entries[name], number(entry.offset, 4) == 0x0403_4b50,
              let nameLength = number(entry.offset + 26, 2), let extraLength = number(entry.offset + 28, 2),
              let packed = bytes(entry.offset + 30 + nameLength + extraLength, entry.size) else { return nil }
        switch entry.method {
        case 0: return packed.prefix(Self.maxContent)
        case 8: return Self.inflate(packed)
        default: return nil
        }
    }

    private static func inflate(_ packed: Data) -> Data? {
        #if canImport(Compression)
        guard !packed.isEmpty else { return nil }
        var result = Data(count: maxContent)
        let count = result.withUnsafeMutableBytes { target in
            packed.withUnsafeBytes { source in
                compression_decode_buffer(target.bindMemory(to: UInt8.self).baseAddress!, maxContent,
                                          source.bindMemory(to: UInt8.self).baseAddress!, packed.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        return count > 0 ? result.prefix(count) : nil
        #else
        return nil
        #endif
    }

    private func bytes(_ position: Int, _ count: Int) -> Data? {
        guard position >= 0, count >= 0, position <= data.count - count else { return nil }
        let start = data.startIndex + position
        return data[start..<start + count]
    }

    private func number(_ position: Int, _ count: Int) -> Int? {
        bytes(position, count)?.reversed().reduce(0) { $0 << 8 | Int($1) }
    }
}
