import Foundation

public nonisolated struct AppItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let englishName: String
    public let bundleIdentifier: String?
    public let path: String
    public let url: URL

    /// Lowercased searchable keys: primary name, english name, pinyin full, pinyin initials, acronyms.
    public let primaryKeys: [String]
    public let acronymKeys: [String]

    public init(
        name: String,
        englishName: String,
        bundleIdentifier: String?,
        path: String,
        primaryKeys: [String],
        acronymKeys: [String]
    ) {
        self.id = path
        self.name = name
        self.englishName = englishName
        self.bundleIdentifier = bundleIdentifier
        self.path = path
        self.url = URL(fileURLWithPath: path)
        self.primaryKeys = primaryKeys
        self.acronymKeys = acronymKeys
    }
}
