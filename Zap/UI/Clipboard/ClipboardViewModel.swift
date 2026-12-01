import Foundation
import Observation

@Observable
public final class ClipboardViewModel {
    public var searchQuery: String = "" {
        didSet {
            guard searchQuery != oldValue else { return }
            reloadItems()
        }
    }

    public var filter: ClipboardFilter = .all {
        didSet {
            guard filter != oldValue else { return }
            reloadItems()
        }
    }

    public var items: [ClipboardItem] = []
    public var selectedIndex: Int = 0
    public var focusTrigger: Int = 0
    public var visibilityPhase: PanelVisibilityPhase = .hidden

    public var onDismiss: ((PanelDismissReason) -> Void)?

    private var fetchTask: Task<Void, Never>?

    public var selectedItem: ClipboardItem? {
        guard items.indices.contains(selectedIndex) else { return nil }
        return items[selectedIndex]
    }

    public func prepareForDisplay() {
        searchQuery = ""
        filter = .all
        selectedIndex = 0
        focusTrigger += 1
        reloadItems()
    }

    public func reloadItems() {
        fetchTask?.cancel()
        let query = searchQuery
        let currentFilter = filter
        fetchTask = Task {
            let fetched = await ClipboardStore.shared.fetchItems(query: query, filter: currentFilter, limit: 300)
            guard !Task.isCancelled else { return }
            self.items = fetched
            if self.selectedIndex >= fetched.count {
                self.selectedIndex = max(0, fetched.count - 1)
            }
        }
    }

    public func moveSelectionUp() {
        guard !items.isEmpty else { return }
        selectedIndex = (selectedIndex - 1 + items.count) % items.count
    }

    public func moveSelectionDown() {
        guard !items.isEmpty else { return }
        selectedIndex = (selectedIndex + 1) % items.count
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
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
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
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd"
        return formatter.string(from: date)
    }
}
