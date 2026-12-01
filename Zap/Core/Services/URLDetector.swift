import Foundation

public nonisolated struct DetectedURL: Equatable, Sendable {
    public let url: URL
    public let displayTitle: String
}

/// Smart URL detector that recognizes:
/// - Explicit http:// and https:// URLs
/// - localhost (with optional :port /path)
/// - IPv4 addresses (with optional :port /path)
/// - Schemeless domains (e.g. google.com, github.com/apple/swift, claude.ai, x.com, sub.site.co.uk:8080/a)
/// while avoiding false positives on numbers, math expressions, plain words, or code tokens.
public nonisolated enum URLDetector {
    private static let knownTLDs: Set<String> = [
        // Major gTLDs & tech TLDs
        "com", "net", "org", "edu", "gov", "mil", "int",
        "io", "ai", "app", "dev", "co", "me", "tv", "cc", "gg",
        "xyz", "top", "vip", "icu", "site", "online", "store", "shop",
        "tech", "cloud", "info", "biz", "pro", "name", "club", "fun",
        "run", "sh", "so", "to", "fm", "im", "ly", "gl", "link", "page",
        "web", "blog", "news", "live", "work", "design", "studio", "digital",
        "agency", "media", "space", "world", "zone", "life", "today", "email",
        "network", "systems", "tools", "wiki", "docs", "host", "money", "finance",
        "games", "game", "art", "music", "video", "photo", "pics", "chat",
        "social", "team", "group", "company", "center", "plus", "one", "moe",
        "ac", "la", "vc", "ws", "bz", "cx", "is", "it", "st", "sx", "tk", "ml",
        // Local / intranet domains
        "local", "lan", "internal", "home", "corp", "localhost",
        // Country-code TLDs (ccTLDs)
        "cn", "hk", "tw", "mo", "jp", "kr", "sg", "us", "uk", "de", "fr",
        "ca", "au", "nz", "eu", "ru", "in", "br", "nl", "se", "no", "fi",
        "dk", "ch", "at", "be", "es", "pt", "pl", "cz", "ie", "gr", "hu",
        "ro", "bg", "ua", "by", "tr", "il", "ae", "sa", "qa", "vn", "th",
        "my", "id", "ph", "mx", "ar", "cl", "pe", "za", "eg", "ng", "ke"
    ]

    public static func detect(_ rawInput: String) -> DetectedURL? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2048 else { return nil }
        // URLs entered directly cannot contain whitespace
        guard !trimmed.contains(where: { $0.isWhitespace }) else { return nil }

        let lowered = trimmed.lowercased()

        // 1. Explicit http:// or https:// scheme
        if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") {
            guard let url = makeURL(trimmed),
                  let host = url.host, !host.isEmpty else {
                return nil
            }
            guard isValidHost(host, allowSingleLabel: true) else { return nil }
            return DetectedURL(url: url, displayTitle: stripScheme(trimmed))
        }

        // Reject other schemes like mailto:, javascript:, or math-like colons unless it's host:port
        if let colonRange = trimmed.range(of: "://") {
            let scheme = String(trimmed[..<colonRange.lowerBound]).lowercased()
            if scheme != "http" && scheme != "https" {
                return nil
            }
        }

        // Split authority (host[:port]) from path/query/fragment
        let authorityEnd = trimmed.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? trimmed.endIndex
        let authority = String(trimmed[..<authorityEnd])
        let rest = String(trimmed[authorityEnd...])

        guard !authority.isEmpty else { return nil }
        // Reject userinfo or stray symbols in schemeless input
        if authority.contains("@") || authority.contains("+") || authority.contains("*") || authority.contains("=") {
            return nil
        }

        let host: String
        let port: Int?
        if let colonIdx = authority.lastIndex(of: ":") {
            host = String(authority[..<colonIdx])
            let portStr = String(authority[authority.index(after: colonIdx)...])
            guard !portStr.isEmpty, let parsedPort = Int(portStr), (1...65535).contains(parsedPort) else {
                return nil
            }
            port = parsedPort
        } else {
            host = authority
            port = nil
        }

        guard !host.isEmpty else { return nil }
        let lowerHost = host.lowercased()

        // 2. localhost
        if lowerHost == "localhost" {
            guard let url = makeURL("http://\(trimmed)") else { return nil }
            return DetectedURL(url: url, displayTitle: trimmed)
        }

        // 3. IPv4 address (e.g. 192.168.1.1, 127.0.0.1:8080/api)
        if isIPv4(lowerHost) {
            guard let url = makeURL("http://\(trimmed)") else { return nil }
            return DetectedURL(url: url, displayTitle: trimmed)
        }

        // 4. Schemeless domain name
        guard isValidDomain(lowerHost, hasPortOrPath: port != nil || !rest.isEmpty) else {
            return nil
        }

        let scheme = isLocalDomain(lowerHost) ? "http" : "https"
        guard let url = makeURL("\(scheme)://\(trimmed)") else { return nil }
        return DetectedURL(url: url, displayTitle: trimmed)
    }

    private static func makeURL(_ raw: String) -> URL? {
        if let direct = URL(string: raw), direct.host != nil {
            return direct
        }
        if let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
           let url = URL(string: encoded), url.host != nil {
            return url
        }
        return nil
    }

    private static func stripScheme(_ text: String) -> String {
        if text.lowercased().hasPrefix("https://") {
            return String(text.dropFirst(8))
        }
        if text.lowercased().hasPrefix("http://") {
            return String(text.dropFirst(7))
        }
        return text
    }

    private static func isIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        for part in parts {
            guard !part.isEmpty, part.count <= 3, part.allSatisfy(\.isNumber),
                  let value = Int(part), (0...255).contains(value) else {
                return false
            }
        }
        return true
    }

    private static func isValidHost(_ host: String, allowSingleLabel: Bool) -> Bool {
        let lower = host.lowercased()
        if lower == "localhost" || isIPv4(lower) { return true }
        let labels = lower.split(separator: ".", omittingEmptySubsequences: false)
        if !allowSingleLabel && labels.count < 2 { return false }
        guard !labels.isEmpty else { return false }
        return labels.allSatisfy { isValidLabel(String($0)) }
    }

    private static func isValidDomain(_ lowerHost: String, hasPortOrPath: Bool) -> Bool {
        let labels = lowerHost.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        guard labels.allSatisfy({ isValidLabel(String($0)) }) else { return false }

        let tld = String(labels.last!)
        // TLD must be alphabetic (2..24 chars) or punycode (xn--...)
        let isPunycode = tld.hasPrefix("xn--") && tld.count >= 6
        let isAlphaTLD = tld.count >= 2 && tld.count <= 24 && tld.allSatisfy({ $0.isASCII && $0.isLetter })
        guard isPunycode || isAlphaTLD else { return false }

        // Known TLD -> always valid
        if knownTLDs.contains(tld) || isPunycode {
            return true
        }

        // Starts with www. (e.g. www.something.museum)
        if labels.first == "www" && labels.count >= 3 {
            return true
        }

        // Uncommon TLD (length >= 3) accompanied by explicit :port or /path
        if hasPortOrPath && tld.count >= 3 {
            return true
        }

        return false
    }

    private static func isValidLabel(_ label: String) -> Bool {
        guard !label.isEmpty, label.count <= 63 else { return false }
        guard !label.hasPrefix("-"), !label.hasSuffix("-") else { return false }
        return label.allSatisfy { ch in
            ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-")
        }
    }

    private static func isLocalDomain(_ lowerHost: String) -> Bool {
        lowerHost.hasSuffix(".local")
            || lowerHost.hasSuffix(".lan")
            || lowerHost.hasSuffix(".internal")
            || lowerHost.hasSuffix(".localhost")
    }
}
