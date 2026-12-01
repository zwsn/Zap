import AppKit
import Foundation

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var launcherMenuItem: NSMenuItem?
    private var clipboardMenuItem: NSMenuItem?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupMenuBar()
        setupSettingsCallbacks()
        registerHotkeys()

        ClipboardMonitor.shared.onItemsDidChange = {
            PanelCoordinator.shared.reloadClipboardIfVisible()
        }
        ClipboardMonitor.shared.start()

        Task {
            await AppIndexer.shared.start()
            PanelCoordinator.shared.launcherViewModel.refreshAppSnapshot()
        }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        ClipboardMonitor.shared.stop()
    }

    private func setupSettingsCallbacks() {
        let settings = AppSettings.shared
        settings.onHotkeysChanged = { [weak self] in
            self?.registerHotkeys()
            self?.updateMenuTitles()
        }
        settings.onRetentionChanged = { retention in
            Task {
                await ClipboardStore.shared.prune(retention: retention)
                PanelCoordinator.shared.reloadClipboardIfVisible()
            }
        }
        settings.onAppearanceChanged = {
            PanelCoordinator.shared.updateLauncherLayoutIfVisible()
        }
    }

    private func registerHotkeys() {
        let settings = AppSettings.shared
        HotkeyManager.shared.register(slot: .launcher, descriptor: settings.launcherHotkey) {
            PanelCoordinator.shared.toggleLauncher()
        }
        HotkeyManager.shared.register(slot: .clipboard, descriptor: settings.clipboardHotkey) {
            PanelCoordinator.shared.toggleClipboard()
        }
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(named: "MenuBarIcon")
                ?? NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "Zap")
            image?.isTemplate = true
            image?.size = NSSize(width: 18, height: 18)
            button.image = image
            button.toolTip = "Zap 启动器"
        }

        let menu = NSMenu()

        let openLauncher = NSMenuItem(
            title: "打开启动器",
            action: #selector(handleOpenLauncher),
            keyEquivalent: ""
        )
        openLauncher.target = self
        menu.addItem(openLauncher)
        launcherMenuItem = openLauncher

        let openClipboard = NSMenuItem(
            title: "打开剪切板历史",
            action: #selector(handleOpenClipboard),
            keyEquivalent: ""
        )
        openClipboard.target = self
        menu.addItem(openClipboard)
        clipboardMenuItem = openClipboard

        menu.addItem(.separator())

        let rescan = NSMenuItem(
            title: "重新扫描应用",
            action: #selector(handleRescanApps),
            keyEquivalent: ""
        )
        rescan.target = self
        menu.addItem(rescan)

        let settingsItem = NSMenuItem(
            title: "偏好设置…",
            action: #selector(handleOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "退出 Zap",
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)

        item.menu = menu
        statusItem = item
        updateMenuTitles()
    }

    private func updateMenuTitles() {
        let settings = AppSettings.shared
        launcherMenuItem?.title = "打开启动器   (\(settings.launcherHotkey.displayString))"
        clipboardMenuItem?.title = "打开剪切板历史   (\(settings.clipboardHotkey.displayString))"
    }

    @objc private func handleOpenLauncher() {
        PanelCoordinator.shared.showLauncher()
    }

    @objc private func handleOpenClipboard() {
        PanelCoordinator.shared.showClipboard()
    }

    @objc private func handleRescanApps() {
        Task {
            await AppIndexer.shared.refresh()
            PanelCoordinator.shared.launcherViewModel.refreshAppSnapshot()
        }
    }

    @objc private func handleOpenSettings() {
        PanelCoordinator.shared.showSettings()
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }
}
