import AppKit
import SwiftUI

public final class PanelCoordinator {
    public static let shared = PanelCoordinator()

    public let launcherViewModel = LauncherViewModel()
    public let clipboardViewModel = ClipboardViewModel()

    private var launcherPanel: FloatingPanel?
    private var clipboardPanel: FloatingPanel?
    private var settingsWindow: NSWindow?

    /// Transparent canvas margin around floating cards (>= 3.5× shadow radius + offset)
    /// so Gaussian drop shadows always fade to exact 0 alpha before reaching NSWindow bounds.
    public static let shadowPadding: CGFloat = 68
    private let clipboardCardSize = NSSize(width: 760, height: 480)

    private var launcherToken: Int = 0
    private var clipboardToken: Int = 0

    private init() {
        launcherViewModel.onDismiss = { [weak self] reason in
            self?.hideLauncher(reason: reason)
        }
        clipboardViewModel.onDismiss = { [weak self] reason in
            self?.hideClipboard(reason: reason)
        }
    }

    // MARK: - Launcher Panel

    public func toggleLauncher() {
        if let panel = launcherPanel, panel.isVisible, launcherViewModel.visibilityPhase == .visible {
            hideLauncher(reason: .cancel)
        } else {
            showLauncher()
        }
    }

    public func showLauncher() {
        hideClipboard(reason: .cancel, immediate: true)

        launcherToken += 1
        let token = launcherToken

        let panel = ensureLauncherPanel()
        panel.resetInputSession()
        positionLauncherCanvas(panel: panel)

        launcherViewModel.visibilityPhase = .hidden
        launcherViewModel.prepareForDisplay()

        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        InputSourceSwitcher.switchToASCII()

        DispatchQueue.main.async { [weak self] in
            guard let self, self.launcherToken == token else { return }
            self.launcherViewModel.visibilityPhase = .visible
        }
    }

    public func hideLauncher(reason: PanelDismissReason = .cancel, immediate: Bool = false) {
        guard let panel = launcherPanel, panel.isVisible else { return }
        if !immediate && (launcherViewModel.visibilityPhase == .dismissingCancel || launcherViewModel.visibilityPhase == .dismissingExecute) {
            return
        }

        launcherToken += 1
        let token = launcherToken
        launcherViewModel.markHidden()

        if immediate {
            launcherViewModel.visibilityPhase = .hidden
            panel.orderOut(nil)
            panel.resetInputSession()
            return
        }

        let delay: TimeInterval
        switch reason {
        case .cancel:
            launcherViewModel.visibilityPhase = .dismissingCancel
            delay = 0.12
        case .execute:
            launcherViewModel.visibilityPhase = .dismissingExecute
            delay = 0.085
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.launcherToken == token else { return }
            panel.orderOut(nil)
            panel.resetInputSession()
            self.launcherViewModel.visibilityPhase = .hidden
        }
    }

    public func updateLauncherLayoutIfVisible() {
        guard let panel = launcherPanel, panel.isVisible else { return }
        positionLauncherCanvas(panel: panel)
    }

    private func positionLauncherCanvas(panel: FloatingPanel) {
        guard let screen = activeScreen() else { return }
        let zoom = AppSettings.shared.launcherZoomLevel
        let visibleFrame = screen.visibleFrame

        let cardWidth = LauncherViewModel.scaledWidth(zoom: zoom)
        let searchHeight = LauncherViewModel.scaledSearchBarHeight(zoom: zoom)
        let rowHeight = LauncherViewModel.scaledRowHeight(zoom: zoom)
        let desiredListHeight = CGFloat(LauncherViewModel.maxVisibleRows) * rowHeight + 16

        let pad = Self.shadowPadding
        let topMargin = max(visibleFrame.height * 0.18, pad + 16)
        let maxAvailableCardHeight = max(searchHeight + rowHeight * 3, visibleFrame.height - topMargin - pad - 24)
        let clampedListHeight = min(desiredListHeight, max(rowHeight * 2, maxAvailableCardHeight - searchHeight - 1))
        launcherViewModel.maxListHeight = clampedListHeight

        let maxCardHeight = searchHeight + 1 + clampedListHeight
        let canvasWidth = cardWidth + pad * 2
        let canvasHeight = maxCardHeight + pad * 2

        let cardTopY = visibleFrame.maxY - topMargin
        let canvasOriginX = round(visibleFrame.midX - canvasWidth / 2)
        let canvasOriginY = round(cardTopY + pad - canvasHeight)

        panel.setFrame(NSRect(x: canvasOriginX, y: canvasOriginY, width: canvasWidth, height: canvasHeight), display: true)
    }

    private func ensureLauncherPanel() -> FloatingPanel {
        if let existing = launcherPanel {
            return existing
        }
        let panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 620, height: 600))
        let hostingView = NSHostingView(rootView: LauncherView(viewModel: launcherViewModel))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
        panel.onResignKey = { [weak self] in
            self?.hideLauncher(reason: .cancel)
        }
        launcherPanel = panel
        return panel
    }

    // MARK: - Clipboard Panel

    public func toggleClipboard() {
        if let panel = clipboardPanel, panel.isVisible, clipboardViewModel.visibilityPhase == .visible {
            hideClipboard(reason: .cancel)
        } else {
            showClipboard()
        }
    }

    public func showClipboard() {
        hideLauncher(reason: .cancel, immediate: true)

        clipboardToken += 1
        let token = clipboardToken

        let panel = ensureClipboardPanel()
        panel.resetInputSession()
        clipboardViewModel.visibilityPhase = .hidden
        clipboardViewModel.prepareForDisplay()

        let pad = Self.shadowPadding
        let canvasSize = NSSize(
            width: clipboardCardSize.width + pad * 2,
            height: clipboardCardSize.height + pad * 2
        )
        guard let screen = activeScreen() else { return }
        let visibleFrame = screen.visibleFrame
        let x = round(visibleFrame.midX - canvasSize.width / 2)
        let y = round(visibleFrame.midY - canvasSize.height / 2 + 24)

        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: canvasSize), display: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        InputSourceSwitcher.switchToASCII()

        DispatchQueue.main.async { [weak self] in
            guard let self, self.clipboardToken == token else { return }
            self.clipboardViewModel.visibilityPhase = .visible
        }
    }

    public func hideClipboard(reason: PanelDismissReason = .cancel, immediate: Bool = false) {
        guard let panel = clipboardPanel, panel.isVisible else { return }
        if !immediate && (clipboardViewModel.visibilityPhase == .dismissingCancel || clipboardViewModel.visibilityPhase == .dismissingExecute) {
            return
        }

        clipboardToken += 1
        let token = clipboardToken
        clipboardViewModel.markHidden()

        if immediate {
            clipboardViewModel.visibilityPhase = .hidden
            panel.orderOut(nil)
            panel.resetInputSession()
            ClipboardImageCache.shared.clearPreviewOnly()
            return
        }

        let delay: TimeInterval
        switch reason {
        case .cancel:
            clipboardViewModel.visibilityPhase = .dismissingCancel
            delay = 0.12
        case .execute:
            clipboardViewModel.visibilityPhase = .dismissingExecute
            delay = 0.085
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.clipboardToken == token else { return }
            panel.orderOut(nil)
            panel.resetInputSession()
            self.clipboardViewModel.visibilityPhase = .hidden
            ClipboardImageCache.shared.clearPreviewOnly()
        }
    }

    public func reloadClipboardIfVisible() {
        if let panel = clipboardPanel, panel.isVisible {
            clipboardViewModel.reloadItems()
        }
    }

    private func ensureClipboardPanel() -> FloatingPanel {
        if let existing = clipboardPanel {
            return existing
        }
        let pad = Self.shadowPadding
        let panel = FloatingPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: clipboardCardSize.width + pad * 2,
                height: clipboardCardSize.height + pad * 2
            )
        )
        let hostingView = NSHostingView(rootView: ClipboardView(viewModel: clipboardViewModel))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
        panel.onResignKey = { [weak self] in
            self?.hideClipboard(reason: .cancel)
        }
        clipboardPanel = panel
        return panel
    }

    // MARK: - Settings Window

    public func showSettings() {
        hideLauncher(reason: .cancel, immediate: true)
        hideClipboard(reason: .cancel, immediate: true)

        AppSettings.shared.settingsRefreshTrigger += 1

        if let window = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 500),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Zap 偏好设置"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView())
        window.center()

        settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Screen Helper

    private func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        if let matched = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return matched
        }
        return NSScreen.main ?? NSScreen.screens.first
    }
}
