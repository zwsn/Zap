import Foundation
import Observation
import ServiceManagement

@Observable
public final class AppSettings {
    public static let shared = AppSettings()

    private enum Keys {
        static let launcherHotkey = "zap.settings.launcherHotkey"
        static let clipboardHotkey = "zap.settings.clipboardHotkey"
        static let clipboardRetention = "zap.settings.clipboardRetention"
        static let webSearchRules = "zap.settings.webSearchRules"
    }

    public var launcherHotkey: HotkeyDescriptor {
        didSet {
            save(launcherHotkey, forKey: Keys.launcherHotkey)
            onHotkeysChanged?()
        }
    }

    public var clipboardHotkey: HotkeyDescriptor {
        didSet {
            save(clipboardHotkey, forKey: Keys.clipboardHotkey)
            onHotkeysChanged?()
        }
    }

    public var clipboardRetention: ClipboardRetention {
        didSet {
            save(clipboardRetention, forKey: Keys.clipboardRetention)
            onRetentionChanged?(clipboardRetention)
        }
    }

    public var webSearchRules: [WebSearchRule] {
        didSet {
            save(webSearchRules, forKey: Keys.webSearchRules)
        }
    }

    public var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != oldValue else { return }
            updateLoginItem(enabled: launchAtLogin)
        }
    }

    public var onHotkeysChanged: (() -> Void)?
    public var onRetentionChanged: ((ClipboardRetention) -> Void)?

    private let defaults = UserDefaults.standard

    private init() {
        self.launcherHotkey = Self.load(HotkeyDescriptor.self, forKey: Keys.launcherHotkey, from: UserDefaults.standard)
            ?? .defaultLauncher
        self.clipboardHotkey = Self.load(HotkeyDescriptor.self, forKey: Keys.clipboardHotkey, from: UserDefaults.standard)
            ?? .defaultClipboard
        self.clipboardRetention = Self.load(ClipboardRetention.self, forKey: Keys.clipboardRetention, from: UserDefaults.standard)
            ?? .oneMonth
        self.webSearchRules = Self.load([WebSearchRule].self, forKey: Keys.webSearchRules, from: UserDefaults.standard)
            ?? WebSearchRule.defaults
        self.launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    public func resetWebSearchDefaults() {
        webSearchRules = WebSearchRule.defaults
    }

    public func resetHotkeys() {
        launcherHotkey = .defaultLauncher
        clipboardHotkey = .defaultClipboard
    }

    private func updateLoginItem(enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Silently ignore if running from Xcode DerivedData without installed bundle
            let actual = SMAppService.mainApp.status == .enabled
            if launchAtLogin != actual {
                launchAtLogin = actual
            }
        }
    }

    private func save<T: Encodable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, forKey key: String, from defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
