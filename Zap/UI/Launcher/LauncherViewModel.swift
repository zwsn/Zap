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
    public var visibilityPhase: PanelVisibilityPhase = .hidden
    public var maxListHeight: CGFloat = 520

    public var onDismiss: ((PanelDismissReason) -> Void)?

    private var cachedApps: [AppItem] = []
    private var cachedLaunchCounts: [String: Int] = [:]
    private var currencyFetchTask: Task<Void, Never>?

    // Base geometry at zoomLevel == 1.0 (compact width, bold Alfred-style height & typography)
    public static let baseWidth: CGFloat = 560
    public static let baseSearchBarHeight: CGFloat = 96
    public static let baseRowHeight: CGFloat = 64
    public static let baseSearchFontSize: CGFloat = 36
    public static let baseTitleFontSize: CGFloat = 20
    public static let baseHighlightTitleFontSize: CGFloat = 22
    public static let baseSubtitleFontSize: CGFloat = 12.5
    public static let baseIconSize: CGFloat = 42
    public static let maxVisibleRows: Int = 7

    public static func scaledWidth(zoom: Double) -> CGFloat {
        round(baseWidth * zoom)
    }

    public static func scaledSearchBarHeight(zoom: Double) -> CGFloat {
        round(baseSearchBarHeight * zoom)
    }

    public static func scaledRowHeight(zoom: Double) -> CGFloat {
        round(baseRowHeight * zoom)
    }

    public static func scaledIconSize(zoom: Double) -> CGFloat {
        round(baseIconSize * zoom)
    }

    public func prepareForDisplay() {
        query = ""
        results = []
        selectedIndex = 0
        focusTrigger += 1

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
                onDismiss?(.execute)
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
            onDismiss?(.execute)

        case .openURL(let url):
            if isCommandPressed {
                ClipboardMonitor.shared.copyPlainText(url.absoluteString, recordInHistory: true)
            } else {
                NSWorkspace.shared.open(url)
            }
            onDismiss?(.execute)

        case .webSearch(let rule, let searchQuery):
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                query = "\(rule.keyword) "
                return
            }
            if let url = rule.buildURL(for: trimmed) {
                NSWorkspace.shared.open(url)
            }
            onDismiss?(.execute)

        case .calculator(_, let formattedResult, let copyText):
            let textToCopy = isCommandPressed ? formattedResult : copyText
            ClipboardMonitor.shared.copyPlainText(textToCopy, recordInHistory: true)
            onDismiss?(.execute)

        case .currency(_, _, _, let copyText, _):
            ClipboardMonitor.shared.copyPlainText(copyText, recordInHistory: true)
            onDismiss?(.execute)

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
        }
    }
}
