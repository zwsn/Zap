import AppKit
import SwiftUI

public final class PanelCoordinator {
    public static let shared = PanelCoordinator()

    public let launcherViewModel = LauncherViewModel()
    public let clipboardViewModel = ClipboardViewModel()

    private var launcherPanel: FloatingPanel?
    private var clipboardPanel: FloatingPanel?
    private var settingsWindow: NSWindow?

    private let launcherWidth: CGFloat = 660
    private let clipboardSize = NSSize(width: 760, height: 480)
    private var launcherTopY: CGFloat = 0

    private init() {
        launcherViewModel.onDismiss = { [weak self] in
            self?.hideLauncher()
        }
        launcherViewModel.onHeightChange = { [weak self] newHeight in
            self?.resizeLauncherPanel(toHeight: newHeight)
        }
        clipboardViewModel.onDismiss = { [weak self] in
            self?.hideClipboard()
        }
    }

    // MARK: - Launcher Panel

    public func toggleLauncher() {
        if let panel = launcherPanel, panel.isVisible {
            hideLauncher()
        } else {
            showLauncher()
        }
    }

    public func showLauncher() {
        hideClipboard()

        let panel = ensureLauncherPanel()
        launcherViewModel.prepareForDisplay()

        let screen = activeScreen()
        let visibleFrame = screen.visibleFrame
        let height = launcherViewModel.preferredHeight
        let x = visibleFrame.midX - launcherWidth / 2
        let topY = visibleFrame.maxY - visibleFrame.height * 0.20
        launcherTopY = topY
        let y = topY - height

        panel.setFrame(NSRect(x: x, y: y, width: launcherWidth, height: height), display: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    public func hideLauncher() {
        guard let panel = launcherPanel, panel.isVisible else { return }
        panel.orderOut(nil)
        IconCache.shared.clear()
    }

    private func ensureLauncherPanel() -> FloatingPanel {
        if let existing = launcherPanel {
            return existing
        }
        let panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: launcherWidth, height: LauncherViewModel.searchBarHeight)
        )
        let hostingView = NSHostingView(rootView: LauncherView(viewModel: launcherViewModel))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
        panel.onResignKey = { [weak self] in
            self?.hideLauncher()
        }
        launcherPanel = panel
        return panel
    }

    private func resizeLauncherPanel(toHeight targetHeight: CGFloat) {
        guard let panel = launcherPanel, panel.isVisible else { return }
        let currentFrame = panel.frame
        guard abs(currentFrame.height - targetHeight) > 0.5 else { return }
        let newY = launcherTopY - targetHeight
        let newFrame = NSRect(x: currentFrame.origin.x, y: newY, width: launcherWidth, height: targetHeight)
        panel.setFrame(newFrame, display: true)
    }

    // MARK: - Clipboard Panel

    public func toggleClipboard() {
        if let panel = clipboardPanel, panel.isVisible {
            hideClipboard()
        } else {
            showClipboard()
        }
    }

    public func showClipboard() {
        hideLauncher()

        let panel = ensureClipboardPanel()
        clipboardViewModel.prepareForDisplay()

        let screen = activeScreen()
        let visibleFrame = screen.visibleFrame
        let x = visibleFrame.midX - clipboardSize.width / 2
        let y = visibleFrame.midY - clipboardSize.height / 2 + 30

        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: clipboardSize), display: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    public func hideClipboard() {
        guard let panel = clipboardPanel, panel.isVisible else { return }
        panel.orderOut(nil)
        ClipboardImageCache.shared.clear()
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
        let panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: clipboardSize))
        let hostingView = NSHostingView(rootView: ClipboardView(viewModel: clipboardViewModel))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
        panel.onResignKey = { [weak self] in
            self?.hideClipboard()
        }
        clipboardPanel = panel
        return panel
    }

    // MARK: - Settings Window

    public func showSettings() {
        hideLauncher()
        hideClipboard()

        if let window = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 430),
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

    private func activeScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        if let matched = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return matched
        }
        return NSScreen.main ?? NSScreen.screens.first!
    }
}
