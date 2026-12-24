import Foundation
import Observation

@Observable
public final class ClipboardViewModel {
    private static let pageSize = 100
    private static let exactDateStyle = Date.FormatStyle()
        .locale(Locale(identifier: "en_US_POSIX"))
        .year(.defaultDigits)
        .month(.twoDigits)
        .day(.twoDigits)
        .hour(.twoDigits(amPM: .omitted))
        .minute(.twoDigits)
        .second(.twoDigits)
    private static let shortDateStyle = Date.FormatStyle()
        .locale(Locale(identifier: "en_US_POSIX"))
        .month(.twoDigits)
        .day(.twoDigits)

    public var searchQuery: String = "" {
        didSet {
            guard searchQuery != oldValue else { return }
            scheduleReload(debounced: !searchQuery.isEmpty, resetSelection: true)
        }
    }

    public var filter: ClipboardFilter = .all {
        didSet {
            guard filter != oldValue else { return }
            scheduleReload(debounced: false, resetSelection: true)
        }
    }

    public var items: [ClipboardItem] = []
    public var totalMatchingCount: Int = 0
    public var hasMore: Bool = false
    public var isLoadingMore: Bool = false
    public var selectedIndex: Int = 0
    public var focusTrigger: Int = 0
    public var selectAllOnFocus: Bool = false
    public var visibilityPhase: PanelVisibilityPhase = .hidden

    public var onDismiss: ((PanelDismissReason) -> Void)?

    private var fetchTask: Task<Void, Never>?
    private var loadMoreTask: Task<Void, Never>?
    private var lastHiddenAt: Date?

    public var selectedItem: ClipboardItem? {
        guard items.indices.contains(selectedIndex) else { return nil }
        return items[selectedIndex]
    }

    public func markHidden(at date: Date = Date()) {
        lastHiddenAt = date
    }

    public func shouldPreserveState(
        at now: Date,
        enabled: Bool,
        duration: TimeInterval
    ) -> Bool {
        guard enabled, let hiddenAt = lastHiddenAt else { return false }
        let hasState = !searchQuery.isEmpty || filter != .all || selectedIndex > 0
        guard hasState else { return false }
        let elapsed = now.timeIntervalSince(hiddenAt)
        return elapsed >= 0 && elapsed <= duration
    }

    public func prepareForDisplay(
        now: Date = Date(),
        preserveEnabled: Bool? = nil,
        preserveDuration: TimeInterval? = nil
    ) {
        let enabled = preserveEnabled ?? AppSettings.shared.preservePanelStateEnabled
        let duration = preserveDuration ?? AppSettings.shared.preservePanelStateDuration

        if shouldPreserveState(at: now, enabled: enabled, duration: duration) {
            selectAllOnFocus = !searchQuery.isEmpty
            focusTrigger += 1
            reloadItems()
        } else {
            selectAllOnFocus = false
            searchQuery = ""
            filter = .all
            selectedIndex = 0
            focusTrigger += 1
            reloadItems()
        }
    }

    public func reloadItems() {
        scheduleReload(debounced: false, resetSelection: false)
    }

    private func scheduleReload(debounced: Bool, resetSelection: Bool = false) {
        fetchTask?.cancel()
        loadMoreTask?.cancel()
        isLoadingMore = false

        let query = searchQuery
        let currentFilter = filter
        fetchTask = Task {
            if debounced {
                try? await Task.sleep(for: .milliseconds(90))
                guard !Task.isCancelled else { return }
            }
            let page = await ClipboardStore.shared.fetchPage(
                query: query,
                filter: currentFilter,
                limit: Self.pageSize,
                offset: 0
            )
            guard !Task.isCancelled else { return }
            self.items = page.items
            self.totalMatchingCount = page.totalMatchingCount
            self.hasMore = page.hasMore
            if resetSelection {
                self.selectedIndex = 0
            } else if self.selectedIndex >= page.items.count {
                self.selectedIndex = max(0, page.items.count - 1)
            }
        }
    }

    public func loadMoreIfNeeded(currentItem: ClipboardItem) {
        guard hasMore, !isLoadingMore else { return }
        guard let idx = items.firstIndex(where: { $0.id == currentItem.id }),
              idx >= max(0, items.count - 15) else {
            return
        }
        loadNextPage()
    }

    public func loadMoreIfNearEnd() {
        guard hasMore, !isLoadingMore else { return }
        if selectedIndex >= max(0, items.count - 15) {
            loadNextPage()
        }
    }

    private func loadNextPage() {
        isLoadingMore = true
        let query = searchQuery
        let currentFilter = filter
        let currentOffset = items.count

        loadMoreTask?.cancel()
        loadMoreTask = Task {
            let page = await ClipboardStore.shared.fetchPage(
                query: query,
                filter: currentFilter,
                limit: Self.pageSize,
                offset: currentOffset
            )
            guard !Task.isCancelled else { return }
            // Verify query/filter didn't change mid-flight
            guard self.searchQuery == query, self.filter == currentFilter else {
                self.isLoadingMore = false
                return
            }
            let existingIDs = Set(self.items.map(\.id))
            let newItems = page.items.filter { !existingIDs.contains($0.id) }
            self.items.append(contentsOf: newItems)
            self.totalMatchingCount = page.totalMatchingCount
            self.hasMore = page.hasMore
            self.isLoadingMore = false
        }
    }

    public func moveSelectionUp() {
        guard !items.isEmpty else { return }
        selectedIndex = (selectedIndex - 1 + items.count) % items.count
    }

    public func moveSelectionDown() {
        guard !items.isEmpty else { return }
        selectedIndex = (selectedIndex + 1) % items.count
        loadMoreIfNearEnd()
    }

    public func copySelected() {
        guard let item = selectedItem else { return }
        ClipboardMonitor.shared.copyBackToPasteboard(item)
        onDismiss?(.execute)
    }

    public func copy(item: ClipboardItem) {
        ClipboardMonitor.shared.copyBackToPasteboard(item)
        onDismiss?(.execute)
    }

    public func deleteSelected() {
        guard let item = selectedItem else { return }
        delete(item: item)
    }

    public func delete(item: ClipboardItem) {
        Task {
            await ClipboardStore.shared.deleteItem(id: item.id)
            self.reloadItems()
        }
    }

    public static func formatExactDate(_ date: Date) -> String {
        date.formatted(exactDateStyle)
    }

    public static func formatRelativeDate(_ date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 10 { return "刚刚" }
        if seconds < 60 { return "\(seconds)秒前" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)分钟前" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)小时前" }
        let days = hours / 24
        if days < 30 { return "\(days)天前" }
        return date.formatted(shortDateStyle)
    }
}
