import AppKit
import Foundation

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var launcherMenuItem: NSMenuItem?
    private var clipboardMenuItem: NSMenuItem?
    private var updateMenuItem: NSMenuItem?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupMainMenu()
        setupMenuBar()
        setupSettingsCallbacks()
        registerHotkeys()

        ClipboardMonitor.shared.onItemsDidChange = {
            PanelCoordinator.shared.reloadClipboardIfVisible()
        }
        ClipboardMonitor.shared.start()

        UpdateChecker.shared.onStatusChanged = { [weak self] in
            self?.updateCheckForUpdatesMenuItem()
        }
        UpdateChecker.shared.scheduleBackgroundCheckIfNeeded()

        Task {
            await AppIndexer.shared.setOnAppsDidChange {
                Task { @MainActor in
                    IconCache.shared.clear()
                    PanelCoordinator.shared.launcherViewModel.refreshAppSnapshot()
                }
            }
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
                await MainActor.run {
                    ClipboardImageCache.shared.clear()
                    PanelCoordinator.shared.reloadClipboardIfVisible()
                }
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

    /// Minimal standard menu bar so Cmd+C/V/X/A/Z, Cmd+W, Cmd+,, Cmd+Q work cleanly in Settings and panels.
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(title: "偏好设置…", action: #selector(handleOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出 Zap", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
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

        let updateItem = NSMenuItem(
            title: "检查更新…",
            action: #selector(handleCheckForUpdates),
            keyEquivalent: ""
        )
        updateItem.target = self
        menu.addItem(updateItem)
        updateMenuItem = updateItem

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
        updateCheckForUpdatesMenuItem()
    }

    private func updateCheckForUpdatesMenuItem() {
        if let release = UpdateChecker.shared.availableRelease {
            updateMenuItem?.title = "发现新版本 v\(release.version) — 前往下载…"
        } else {
            updateMenuItem?.title = "检查更新…   (v\(UpdateChecker.shared.currentVersion))"
        }
    }

    @objc private func handleCheckForUpdates() {
        if UpdateChecker.shared.availableRelease != nil {
            UpdateChecker.shared.openReleasePage()
            return
        }
        Task {
            await UpdateChecker.shared.checkForUpdates(manual: true)
            switch UpdateChecker.shared.status {
            case .available:
                PanelCoordinator.shared.showSettings()
            case .upToDate, .failed:
                PanelCoordinator.shared.showSettings()
            default:
                break
            }
        }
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
            IconCache.shared.clear()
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
