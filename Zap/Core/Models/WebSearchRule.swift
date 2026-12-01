import Foundation

public nonisolated struct WebSearchRule: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var keyword: String
    public var urlTemplate: String
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        keyword: String,
        urlTemplate: String,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.urlTemplate = urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isEnabled = isEnabled
    }

    public var displayTitle: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let host = URL(string: urlTemplate.replacingOccurrences(of: "{query}", with: "test"))?.host {
            return host.replacingOccurrences(of: "www.", with: "")
        }
        return keyword.uppercased()
    }

    public func buildURL(for query: String) -> URL? {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+#?/"))
        let encoded = trimmedQuery.addingPercentEncoding(withAllowedCharacters: allowed) ?? trimmedQuery

        let rawURL: String
        if urlTemplate.contains("{query}") {
            rawURL = urlTemplate.replacingOccurrences(of: "{query}", with: encoded)
        } else {
            rawURL = urlTemplate + encoded
        }
        return URL(string: rawURL)
    }

    public static let defaults: [WebSearchRule] = [
        WebSearchRule(name: "Google", keyword: "gg", urlTemplate: "https://www.google.com/search?q={query}"),
        WebSearchRule(name: "百度", keyword: "bd", urlTemplate: "https://www.baidu.com/s?wd={query}"),
        WebSearchRule(name: "GitHub", keyword: "gh", urlTemplate: "https://github.com/search?q={query}"),
        WebSearchRule(name: "Amazon", keyword: "amz", urlTemplate: "https://www.amazon.com/s?k={query}"),
        WebSearchRule(name: "Yahoo", keyword: "yh", urlTemplate: "https://search.yahoo.com/search?p={query}")
    ]
}
