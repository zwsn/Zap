import AppKit
import Foundation
import Observation

@Observable
public final class LauncherViewModel {
    public var query: String = "" {
        didSet {
            guard query != oldValue else { return }
            recomputeResults()
        }
    }

    public var results: [SearchResult] = []
    public var selectedIndex: Int = 0
    public var focusTrigger: Int = 0
    public var toastMessage: String?

    public var onHeightChange: ((CGFloat) -> Void)?
    public var onDismiss: (() -> Void)?

    private var cachedApps: [AppItem] = []
    private var cachedLaunchCounts: [String: Int] = [:]
    private var currencyFetchTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    public static let searchBarHeight: CGFloat = 58
    public static let rowHeight: CGFloat = 52
    public static let maxVisibleRows: Int = 8
    public static let footerHeight: CGFloat = 28

    public var preferredHeight: CGFloat {
        if results.isEmpty {
            return Self.searchBarHeight
        }
        let rows = min(results.count, Self.maxVisibleRows)
        return Self.searchBarHeight + 1 + CGFloat(rows) * Self.rowHeight + Self.footerHeight + 8
    }

    public func prepareForDisplay() {
        query = ""
        results = []
        selectedIndex = 0
        toastMessage = nil
        focusTrigger += 1
        notifyHeight()

        Task {
            let snap = await AppIndexer.shared.snapshot()
            self.cachedApps = snap.apps
            self.cachedLaunchCounts = snap.launchCounts
            if !self.query.isEmpty {
                self.recomputeResults()
            }
        }
    }

    public func refreshAppSnapshot() {
        Task {
            let snap = await AppIndexer.shared.snapshot()
            self.cachedApps = snap.apps
            self.cachedLaunchCounts = snap.launchCounts
            if !self.query.isEmpty {
                self.recomputeResults()
            }
        }
    }

    public func moveSelectionUp() {
        guard !results.isEmpty else { return }
        selectedIndex = (selectedIndex - 1 + results.count) % results.count
    }

    public func moveSelectionDown() {
        guard !results.isEmpty else { return }
        selectedIndex = (selectedIndex + 1) % results.count
    }

    public func executeSelected(isCommandPressed: Bool = false) {
        guard results.indices.contains(selectedIndex) else { return }
        execute(result: results[selectedIndex], isCommandPressed: isCommandPressed)
    }

    public func execute(result: SearchResult, isCommandPressed: Bool = false) {
        switch result.kind {
        case .app(let app):
            if isCommandPressed {
                NSWorkspace.shared.activateFileViewerSelecting([app.url])
                onDismiss?()
                return
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: app.url, configuration: config)
            Task {
                await AppIndexer.shared.recordLaunch(appID: app.id)
                let snap = await AppIndexer.shared.snapshot()
                self.cachedLaunchCounts = snap.launchCounts
            }
            onDismiss?()

        case .webSearch(let rule, let searchQuery):
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                // Auto-complete prefix + space so user can type search term immediately
                query = "\(rule.keyword) "
                return
            }
            if let url = rule.buildURL(for: trimmed) {
                NSWorkspace.shared.open(url)
            }
            onDismiss?()

        case .calculator(_, let formattedResult, let copyText):
            let textToCopy = isCommandPressed ? formattedResult : copyText
            ClipboardMonitor.shared.copyPlainText(textToCopy, recordInHistory: true)
            onDismiss?()

        case .currency(_, _, _, let copyText, _):
            ClipboardMonitor.shared.copyPlainText(copyText, recordInHistory: true)
            onDismiss?()

        case .currencyStatus(let code, _, let isError):
            if isError, let currency = CurrencyCode(rawValue: code) {
                triggerCurrencyFetch(for: currency, force: true)
            }
        }
    }

    private func recomputeResults() {
        currencyFetchTask?.cancel()
        currencyFetchTask = nil

        let currentQuery = query
        if let currencyQuery = LauncherEngine.parseCurrencyQuery(currentQuery) {
            Task {
                let cached = await ExchangeRateService.shared.cachedQuote(for: currencyQuery.currency)
                let stale = await ExchangeRateService.shared.isStale(cached)
                guard self.query == currentQuery else { return }

                self.results = LauncherEngine.buildCurrencyResults(
                    query: currencyQuery,
                    quote: cached,
                    isLoading: stale || cached == nil
                )
                self.selectedIndex = 0
                self.notifyHeight()

                if stale || cached == nil {
                    self.triggerCurrencyFetch(for: currencyQuery.currency, force: false)
                }
            }
            return
        }

        let computed = LauncherEngine.evaluateNonCurrency(
            rawInput: currentQuery,
            apps: cachedApps,
            launchCounts: cachedLaunchCounts,
            webSearchRules: AppSettings.shared.webSearchRules
        )
        results = computed
        selectedIndex = 0
        notifyHeight()
    }

    private func triggerCurrencyFetch(for currency: CurrencyCode, force: Bool) {
        let capturedQuery = query
        currencyFetchTask?.cancel()
        currencyFetchTask = Task {
            let latest = await ExchangeRateService.shared.fetchLatest(for: currency, force: force)
            guard !Task.isCancelled, self.query == capturedQuery else { return }
            guard let currencyQuery = LauncherEngine.parseCurrencyQuery(capturedQuery) else { return }
            self.results = LauncherEngine.buildCurrencyResults(
                query: currencyQuery,
                quote: latest,
                isLoading: false
            )
            if self.selectedIndex >= self.results.count {
                self.selectedIndex = 0
            }
            self.notifyHeight()
        }
    }

    private func notifyHeight() {
        onHeightChange?(preferredHeight)
    }
}
