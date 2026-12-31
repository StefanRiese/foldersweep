import Foundation

/// The colors of Finder, with the numbers it uses for them.
public enum FolderColor: Int, CaseIterable, Sendable {
    case gray = 1, green, purple, blue, yellow, red, orange

    /// The color of a destination such as "Bilder/2026". Related folders share one.
    public init(folder: String) {
        let top = String(folder.prefix { $0 != "/" })
        if top == DuplicateFinder.folder {
            self = .gray
        } else if let topic = Topic(rawValue: top) {
            switch topic {
            case .invoices, .taxes, .bank, .pension: self = .green
            case .healthInsurance, .health: self = .red
            case .contracts, .insurance, .authorities: self = .orange
            case .housing, .car, .school, .travel, .work, .manuals, .papers, .music: self = .yellow
            }
        } else if let category = Category(rawValue: top) {
            switch category {
            case .archives, .installers, .other: self = .gray
            default: self = .blue
            }
        } else {
            // Folders of the user's own rules.
            self = .purple
        }
    }

    /// Colors the folder in Finder. False if it has a color or tags already, those stay.
    func paint(_ folder: URL) -> Bool {
        #if os(macOS)
        guard let values = try? folder.resourceValues(forKeys: [.labelNumberKey, .tagNamesKey]),
              (values.labelNumber ?? 0) == 0, (values.tagNames ?? []).isEmpty else { return false }
        return (try? (folder as NSURL).setResourceValue(rawValue, forKey: .labelNumberKey)) != nil
        #else
        return false
        #endif
    }

    /// Takes the color away, unless the user has changed it.
    func remove(from folder: URL) {
        #if os(macOS)
        guard (try? folder.resourceValues(forKeys: [.labelNumberKey]))?.labelNumber == rawValue else { return }
        try? (folder as NSURL).setResourceValue(0, forKey: .labelNumberKey)
        #endif
    }
}
