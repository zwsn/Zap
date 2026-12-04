import Foundation

public nonisolated struct CurrencyQuery: Equatable, Sendable {
    public let currency: CurrencyCode
    public let amount: Double?
    public let amountString: String?
}

public nonisolated enum LauncherEngine {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let displayLocale = Locale(identifier: "en_US")

    /// Parse `usd 100`, `usd100`, `usdt 25.5`, `usd`, `usdt` (case-insensitive).
    public static func parseCurrencyQuery(_ rawInput: String) -> CurrencyQuery? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        let code: CurrencyCode
        let restSubstring: Substring
        if lower.hasPrefix("usdt") {
            code = .usdt
            restSubstring = trimmed.dropFirst(4)
        } else if lower.hasPrefix("usd") {
            code = .usd
            restSubstring = trimmed.dropFirst(3)
        } else {
            return nil
        }

        // Next character must be end-of-string, whitespace, or a digit/dot
        if let first = restSubstring.first, !first.isWhitespace && !first.isNumber && first != "." {
            return nil
        }

        let numText = restSubstring.trimmingCharacters(in: .whitespacesAndNewlines)
        if numText.isEmpty {
            return CurrencyQuery(currency: code, amount: nil, amountString: nil)
        }

        let cleaned = numText.replacingOccurrences(of: ",", with: "")
        guard let amount = Double(cleaned), amount.isFinite, amount >= 0 else {
            return nil
        }

        return CurrencyQuery(currency: code, amount: amount, amountString: cleaned)
    }

    public static func buildCurrencyResults(
        query: CurrencyQuery,
        quote: ExchangeRateQuote?,
        isLoading: Bool,
        refreshFailed: Bool = false
    ) -> [SearchResult] {
        let code = query.currency.rawValue
        guard let quote else {
            if isLoading {
                return [
                    SearchResult(
                        id: "currency-loading-\(code)",
                        kind: .currencyStatus(currencyCode: code, message: "正在获取 \(code)/CNY 最新汇率…", isError: false),
                        title: "正在获取 \(code) / CNY 最新汇率…",
                        subtitle: "首次查询正在连接在线汇率数据源",
                        badge: code
                    )
                ]
            } else {
                return [
                    SearchResult(
                        id: "currency-error-\(code)",
                        kind: .currencyStatus(currencyCode: code, message: "无法获取 \(code)/CNY 汇率，请检查网络", isError: true),
                        title: "获取 \(code) / CNY 汇率失败",
                        subtitle: "请检查网络连接后按回车重试",
                        badge: code
                    )
                ]
            }
        }

        let rateDisplay = formatNumber(quote.rate, maxFraction: 4, grouping: true)
        let rateCopy = formatNumber(quote.rate, maxFraction: 4, grouping: false)
        let timeText = relativeUpdateTime(quote.updatedAt)
        let statusSuffix: String
        if isLoading {
            statusSuffix = " · 更新中…"
        } else if refreshFailed {
            statusSuffix = " · 刷新失败，显示缓存 (\(timeText))"
        } else {
            statusSuffix = " · \(timeText) (\(quote.source))"
        }

        var results: [SearchResult] = [
            SearchResult(
                id: "currency-rate-\(code)",
                kind: .currency(currencyCode: code, copyText: rateCopy),
                title: "1 \(code) = \(rateDisplay) CNY",
                subtitle: "当前最新汇率\(statusSuffix) · 回车复制",
                badge: "汇率"
            )
        ]

        if let amount = query.amount, let amountDisplay = query.amountString {
            let multiplied = amount * quote.rate
            let divided = quote.rate > 0 ? amount / quote.rate : 0
            let mulDisplay = formatNumber(multiplied, maxFraction: 2, grouping: true)
            let mulCopy = formatNumber(multiplied, maxFraction: 2, grouping: false)
            let divDisplay = formatNumber(divided, maxFraction: 4, grouping: true)
            let divCopy = formatNumber(divided, maxFraction: 4, grouping: false)

            results.append(
                SearchResult(
                    id: "currency-mul-\(code)-\(amountDisplay)",
                    kind: .currency(currencyCode: code, copyText: mulCopy),
                    title: "\(mulDisplay) CNY",
                    subtitle: "\(amountDisplay) \(code) × \(rateDisplay) = \(mulDisplay) CNY · 回车复制纯数字",
                    badge: "× 汇率"
                )
            )

            results.append(
                SearchResult(
                    id: "currency-div-\(code)-\(amountDisplay)",
                    kind: .currency(currencyCode: code, copyText: divCopy),
                    title: "\(divDisplay) \(code)",
                    subtitle: "\(amountDisplay) CNY ÷ \(rateDisplay) = \(divDisplay) \(code) · 回车复制纯数字",
                    badge: "÷ 汇率"
                )
            )
        } else {
            results.append(
                SearchResult(
                    id: "currency-hint-\(code)",
                    kind: .currencyStatus(currencyCode: code, message: "继续输入数字即可换算", isError: false),
                    title: "继续输入数字进行双向换算",
                    subtitle: "例如：\(code.lowercased()) 100（将同时显示 × 汇率 与 ÷ 汇率结果）",
                    badge: "提示"
                )
            )
        }

        return results
    }

    public static func buildGoogleSearchURL(for query: String) -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+#?/"))
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: allowed) ?? trimmed
        return URL(string: "https://www.google.com/search?q=\(encoded)")
    }

    public static func evaluateNonCurrency(
        rawInput: String,
        apps: [AppItem],
        launchCounts: [String: Int],
        webSearchRules: [WebSearchRule]
    ) -> [SearchResult] {
        // Keep trailing whitespace intact so "<keyword> " triggers active web search mode
        let leadingTrimmed = String(rawInput.drop(while: { $0.isWhitespace || $0.isNewline }))
        let trimmed = leadingTrimmed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var results: [SearchResult] = []
        let enabledRules = webSearchRules.filter { $0.isEnabled && !$0.keyword.isEmpty && !$0.urlTemplate.isEmpty }

        // 1. Web Search with keyword + space (+ optional query)
        if let spaceIdx = leadingTrimmed.firstIndex(where: { $0.isWhitespace }) {
            let prefix = String(leadingTrimmed[..<spaceIdx]).lowercased()
            let searchQuery = String(leadingTrimmed[leadingTrimmed.index(after: spaceIdx)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let rule = enabledRules.first(where: { $0.keyword == prefix }) {
                let title = searchQuery.isEmpty
                    ? "在 \(rule.displayTitle) 中搜索…"
                    : "在 \(rule.displayTitle) 中搜索 “\(searchQuery)”"
                let subtitle = searchQuery.isEmpty
                    ? "继续输入关键词，回车跳转 \(rule.displayTitle)"
                    : (rule.buildURL(for: searchQuery)?.absoluteString ?? rule.urlTemplate)
                results.append(
                    SearchResult(
                        id: "web-\(rule.id.uuidString)",
                        kind: .webSearch(rule: rule, query: searchQuery),
                        title: title,
                        subtitle: subtitle,
                        badge: rule.keyword.uppercased()
                    )
                )
                return results
            }
        }

        // 2. Direct URL detection (with or without http/https scheme)
        if let detected = URLDetector.detect(trimmed) {
            results.append(
                SearchResult(
                    id: "url-\(detected.url.absoluteString)",
                    kind: .openURL(url: detected.url),
                    title: detected.displayTitle,
                    subtitle: "用默认浏览器打开 · \(detected.url.absoluteString) · ⌘↩ 复制链接",
                    badge: "网址"
                )
            )
        }

        // 3. Calculator
        if let eval = MathEvaluator.evaluate(trimmed) {
            results.append(
                SearchResult(
                    id: "calc-\(eval.expression)",
                    kind: .calculator(
                        expression: eval.expression,
                        formattedResult: eval.formattedResult,
                        copyText: eval.copyText
                    ),
                    title: "= \(eval.formattedResult)",
                    subtitle: "↩ 复制结果：\(eval.formattedResult) · ⌘↩ 复制算式：\(eval.copyText)",
                    badge: "计算器"
                )
            )
        }

        // 4. Exact web search keyword match (without space yet)
        let lowered = trimmed.lowercased()
        if let rule = enabledRules.first(where: { $0.keyword == lowered }) {
            results.append(
                SearchResult(
                    id: "web-hint-\(rule.id.uuidString)",
                    kind: .webSearch(rule: rule, query: ""),
                    title: "\(rule.displayTitle) 网页搜索",
                    subtitle: "输入 “\(rule.keyword) 关键词” 后回车搜索",
                    badge: rule.keyword.uppercased()
                )
            )
        }

        // 5. App Launcher fuzzy search
        let matchedApps = FuzzyMatcher.search(
            query: trimmed,
            apps: apps,
            launchCounts: launchCounts,
            limit: 9
        )
        for app in matchedApps {
            let subtitle = app.name.caseInsensitiveCompare(app.englishName) == .orderedSame
                ? app.path
                : "\(app.englishName) · \(app.path)"
            results.append(
                SearchResult(
                    id: "app-\(app.id)",
                    kind: .app(app),
                    title: app.name,
                    subtitle: subtitle,
                    badge: nil
                )
            )
        }

        // 6. Fallback: when nothing matches, offer direct Google Search in Google Chrome
        if results.isEmpty, let googleURL = buildGoogleSearchURL(for: trimmed) {
            results.append(
                SearchResult(
                    id: "fallback-google-\(trimmed)",
                    kind: .fallbackGoogleSearch(query: trimmed, url: googleURL),
                    title: "在 Google 中搜索 “\(trimmed)”",
                    subtitle: "使用 Google Chrome 打开 · ⌘↩ 复制搜索链接",
                    badge: "Google"
                )
            )
        }

        return results
    }

    private static func formatNumber(_ value: Double, maxFraction: Int, grouping: Bool) -> String {
        value.formatted(
            .number
                .locale(grouping ? displayLocale : posixLocale)
                .grouping(grouping ? .automatic : .never)
                .precision(.fractionLength(min(2, maxFraction)...maxFraction))
        )
    }

    private static func relativeUpdateTime(_ date: Date) -> String {
        let elapsed = Int(Date().timeIntervalSince(date))
        if elapsed < 30 { return "刚刚更新" }
        if elapsed < 60 { return "\(elapsed) 秒前" }
        let minutes = elapsed / 60
        if minutes < 60 { return "\(minutes) 分钟前" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) 小时前" }
        return date.formatted(
            Date.FormatStyle()
                .locale(posixLocale)
                .month(.twoDigits)
                .day(.twoDigits)
                .hour(.twoDigits(amPM: .omitted))
                .minute(.twoDigits)
        )
    }
}
