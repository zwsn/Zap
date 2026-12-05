import AppKit
import Foundation
import Observation
import ServiceManagement
import SwiftUI

public nonisolated enum LauncherFontWeight: String, CaseIterable, Codable, Identifiable, Sendable {
    case ultraLight
    case light
    case regular
    case medium

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ultraLight: return "极细"
        case .light: return "细体"
        case .regular: return "常规"
        case .medium: return "中等"
        }
    }

    public var nsWeight: NSFont.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        }
    }

    public var swiftUIWeight: Font.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        }
    }

    /// AppKit NSFontManager weight scale (0..15, where 5 is regular, 3 is light, 2 is ultraLight, 6 is medium).
    public var fontManagerWeight: Int {
        switch self {
        case .ultraLight: return 2
        case .light: return 3
        case .regular: return 5
        case .medium: return 6
        }
    }
}

@Observable
public final class AppSettings {
    public static let shared = AppSettings()

    private enum Keys {
        static let launcherHotkey = "zap.settings.launcherHotkey"
        static let clipboardHotkey = "zap.settings.clipboardHotkey"
        static let clipboardRetention = "zap.settings.clipboardRetention"
        static let webSearchRules = "zap.settings.webSearchRules"
        static let launcherZoomLevel = "zap.settings.launcherZoomLevel"
        static let launcherFontFamily = "zap.settings.launcherFontFamily"
        static let launcherFontWeight = "zap.settings.launcherFontWeight"
        static let preservePanelStateEnabled = "zap.settings.preservePanelStateEnabled"
        static let preservePanelStateDuration = "zap.settings.preservePanelStateDuration"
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

    public var launcherZoomLevel: Double {
        didSet {
            let clamped = min(max(launcherZoomLevel, 0.70), 1.50)
            if clamped != launcherZoomLevel {
                launcherZoomLevel = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.launcherZoomLevel)
            onAppearanceChanged?()
        }
    }

    /// Empty string means system default font (SF Pro).
    public var launcherFontFamily: String {
        didSet {
            defaults.set(launcherFontFamily, forKey: Keys.launcherFontFamily)
            onAppearanceChanged?()
        }
    }

    public var launcherFontWeight: LauncherFontWeight {
        didSet {
            save(launcherFontWeight, forKey: Keys.launcherFontWeight)
            onAppearanceChanged?()
        }
    }

    /// Whether reopening a panel within `preservePanelStateDuration` seconds restores its previous query & results.
    public var preservePanelStateEnabled: Bool {
        didSet {
            defaults.set(preservePanelStateEnabled, forKey: Keys.preservePanelStateEnabled)
        }
    }

    /// Retention window in seconds (1...60, default 5s) for preserving panel state after hiding.
    public var preservePanelStateDuration: Double {
        didSet {
            let clamped = round(min(max(preservePanelStateDuration, 1.0), 60.0))
            if clamped != preservePanelStateDuration {
                preservePanelStateDuration = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.preservePanelStateDuration)
        }
    }

    public var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != oldValue, !isSyncingLoginItem else { return }
            updateLoginItem(enabled: launchAtLogin)
        }
    }

    public var settingsRefreshTrigger: Int = 0

    public var onHotkeysChanged: (() -> Void)?
    public var onRetentionChanged: ((ClipboardRetention) -> Void)?
    public var onAppearanceChanged: (() -> Void)?

    private let defaults = UserDefaults.standard
    private var isSyncingLoginItem = false

    private init() {
        let d = UserDefaults.standard
        self.launcherHotkey = Self.load(HotkeyDescriptor.self, forKey: Keys.launcherHotkey, from: d)
            ?? .defaultLauncher
        self.clipboardHotkey = Self.load(HotkeyDescriptor.self, forKey: Keys.clipboardHotkey, from: d)
            ?? .defaultClipboard
        self.clipboardRetention = Self.load(ClipboardRetention.self, forKey: Keys.clipboardRetention, from: d)
            ?? .oneMonth
        self.webSearchRules = Self.load([WebSearchRule].self, forKey: Keys.webSearchRules, from: d)
            ?? WebSearchRule.defaults

        let storedZoom = d.object(forKey: Keys.launcherZoomLevel) as? Double ?? 1.0
        self.launcherZoomLevel = min(max(storedZoom, 0.70), 1.50)
        self.launcherFontFamily = d.string(forKey: Keys.launcherFontFamily) ?? ""
        self.launcherFontWeight = Self.load(LauncherFontWeight.self, forKey: Keys.launcherFontWeight, from: d)
            ?? .light
        self.preservePanelStateEnabled = d.object(forKey: Keys.preservePanelStateEnabled) as? Bool ?? true
        let storedPreserveDuration = d.object(forKey: Keys.preservePanelStateDuration) as? Double ?? 5.0
        self.preservePanelStateDuration = round(min(max(storedPreserveDuration, 1.0), 60.0))
        self.launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    public func launcherNSFont(size: CGFloat, weightOverride: LauncherFontWeight? = nil) -> NSFont {
        let effectiveWeight = weightOverride ?? launcherFontWeight
        let family = launcherFontFamily.trimmingCharacters(in: .whitespacesAndNewlines)
        if family.isEmpty {
            return NSFont.systemFont(ofSize: size, weight: effectiveWeight.nsWeight)
        }
        if let matched = NSFontManager.shared.font(
            withFamily: family,
            traits: [],
            weight: effectiveWeight.fontManagerWeight,
            size: size
        ) {
            return matched
        }
        if let named = NSFont(name: family, size: size) {
            return named
        }
        return NSFont.systemFont(ofSize: size, weight: effectiveWeight.nsWeight)
    }

    public func launcherSwiftUIFont(size: CGFloat, weightOverride: LauncherFontWeight? = nil) -> Font {
        let effectiveWeight = weightOverride ?? launcherFontWeight
        let family = launcherFontFamily.trimmingCharacters(in: .whitespacesAndNewlines)
        if family.isEmpty {
            return .system(size: size, weight: effectiveWeight.swiftUIWeight)
        }
        return Font(launcherNSFont(size: size, weightOverride: effectiveWeight))
    }

    public func resetWebSearchDefaults() {
        webSearchRules = WebSearchRule.defaults
    }

    public func resetHotkeys() {
        launcherHotkey = .defaultLauncher
        clipboardHotkey = .defaultClipboard
    }

    public func resetAppearance() {
        launcherZoomLevel = 1.0
        launcherFontFamily = ""
        launcherFontWeight = .light
    }

    public func syncLaunchAtLoginStatus() {
        let actual = SMAppService.mainApp.status == .enabled
        if launchAtLogin != actual {
            isSyncingLoginItem = true
            launchAtLogin = actual
            isSyncingLoginItem = false
        }
    }

    private func updateLoginItem(enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            syncLaunchAtLoginStatus()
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
