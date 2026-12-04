import Foundation

public nonisolated struct SearchResult: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case app(AppItem)
        case openURL(url: URL)
        case webSearch(rule: WebSearchRule, query: String)
        case fallbackGoogleSearch(query: String, url: URL)
        case calculator(expression: String, formattedResult: String, copyText: String)
        case currency(currencyCode: String, copyText: String)
        case currencyStatus(currencyCode: String, message: String, isError: Bool)
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let subtitle: String
    public let badge: String?

    public init(id: String, kind: Kind, title: String, subtitle: String, badge: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
    }
}
