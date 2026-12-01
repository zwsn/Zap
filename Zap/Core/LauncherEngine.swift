import Foundation

public nonisolated struct CurrencyQuery: Equatable, Sendable {
    public let currency: CurrencyCode
    public let amount: Double?
    public let amountString: String?
}

public nonisolated enum LauncherEngine {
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
        isLoading: Bool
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
                        subtitle: "请检查网络连接后重试",
                        badge: code
                    )
                ]
            }
        }

        let rateStr = formatNumber(quote.rate, maxFraction: 4)
        let timeText = relativeUpdateTime(quote.updatedAt)
        let statusSuffix = isLoading ? " · 更新中…" : " · \(timeText) (\(quote.source))"

        var results: [SearchResult] = [
            SearchResult(
                id: "currency-rate-\(code)",
                kind: .currency(
                    currencyCode: code,
                    title: "1 \(code) = \(rateStr) CNY",
                    subtitle: "当前最新汇率\(statusSuffix) · 回车复制汇率",
                    copyText: rateStr,
                    badge: "汇率"
                ),
                title: "1 \(code) = \(rateStr) CNY",
                subtitle: "当前最新汇率\(statusSuffix) · 回车复制",
                badge: "汇率"
            )
        ]

        if let amount = query.amount, let amountDisplay = query.amountString {
            let multiplied = amount * quote.rate
            let divided = quote.rate > 0 ? amount / quote.rate : 0
            let mulStr = formatNumber(multiplied, maxFraction: 2)
            let divStr = formatNumber(divided, maxFraction: 4)

            results.append(
                SearchResult(
                    id: "currency-mul-\(code)-\(amountDisplay)",
                    kind: .currency(
                        currencyCode: code,
                        title: "\(mulStr) CNY",
                        subtitle: "\(amountDisplay) \(code) × \(rateStr) = \(mulStr) CNY · 回车复制",
                        copyText: mulStr,
                        badge: "× 汇率"
                    ),
                    title: "\(mulStr) CNY",
                    subtitle: "\(amountDisplay) \(code) × \(rateStr) = \(mulStr) CNY · 回车复制",
                    badge: "× 汇率"
                )
            )

            results.append(
                SearchResult(
                    id: "currency-div-\(code)-\(amountDisplay)",
                    kind: .currency(
                        currencyCode: code,
                        title: "\(divStr) \(code)",
                        subtitle: "\(amountDisplay) CNY ÷ \(rateStr) = \(divStr) \(code) · 回车复制",
                        copyText: divStr,
                        badge: "÷ 汇率"
                    ),
                    title: "\(divStr) \(code)",
                    subtitle: "\(amountDisplay) CNY ÷ \(rateStr) = \(divStr) \(code) · 回车复制",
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

    public static func evaluateNonCurrency(
        rawInput: String,
        apps: [AppItem],
        launchCounts: [String: Int],
        webSearchRules: [WebSearchRule]
    ) -> [SearchResult] {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var results: [SearchResult] = []
        let enabledRules = webSearchRules.filter { $0.isEnabled && !$0.keyword.isEmpty && !$0.urlTemplate.isEmpty }

        // 1. Web Search with keyword + space + query
        if let spaceIdx = trimmed.firstIndex(where: { $0.isWhitespace }) {
            let prefix = String(trimmed[..<spaceIdx]).lowercased()
            let searchQuery = String(trimmed[trimmed.index(after: spaceIdx)...])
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
                    subtitle: "用默认浏览器打开 · \(detected.url.absoluteString)",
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
                    subtitle: "回车复制：\(eval.copyText)",
                    badge: "计算器"
                )
            )
        }

        // 3. Exact web search keyword match (without space yet)
        let lowered = trimmed.lowercased()
        let exactRule = enabledRules.first(where: { $0.keyword == lowered })
        if let rule = exactRule {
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

        // 4. App Launcher fuzzy search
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

        return results
    }

    private static func formatNumber(_ value: Double, maxFraction: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.minimumFractionDigits = min(2, maxFraction)
        formatter.maximumFractionDigits = maxFraction
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    private static func relativeUpdateTime(_ date: Date) -> String {
        let elapsed = Int(Date().timeIntervalSince(date))
        if elapsed < 30 { return "刚刚更新" }
        if elapsed < 60 { return "\(elapsed) 秒前" }
        let minutes = elapsed / 60
        if minutes < 60 { return "\(minutes) 分钟前" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) 小时前" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
