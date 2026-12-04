import Carbon.HIToolbox
import Foundation
import OSLog

/// Switches the active macOS keyboard input source to an enabled ASCII/English keyboard layout
/// whenever a floating panel is summoned (for users who have ABC/U.S. enabled alongside IMEs).
/// For users who only enable a single bilingual IME (e.g. Rime/Squirrel with no enabled ABC layout),
/// `FloatingPanel.resetInputSession()` destroys and recreates the field editor's `NSTextInputContext`
/// on each panel display so the IME starts a fresh session in its default ASCII mode.
public enum InputSourceSwitcher {
    private static let logger = Logger(subsystem: "com.h3r4.zap", category: "InputSource")

    /// Returns the input source ID of the user's preferred **enabled** ASCII keyboard layout (e.g. `com.apple.keylayout.ABC`),
    /// or `nil` if no pure ASCII keyboard layout is enabled in System Settings.
    public static func preferredASCIIInputSourceID() -> String? {
        guard let source = preferredEnabledASCIILayoutSource() else { return nil }
        return inputSourceID(of: source)
    }

    /// Switches to an enabled ASCII-capable keyboard layout if one is available and the current source
    /// is not already a pure ASCII keyboard layout.
    /// Returns the active ASCII input source ID if a switch succeeded or was already active, or `nil`
    /// when no enabled ASCII keyboard layout exists on the system.
    @discardableResult
    public static func switchToASCII() -> String? {
        if let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
           isASCIIKeyboardLayout(current),
           let currentID = inputSourceID(of: current) {
            return currentID
        }

        guard let asciiSource = preferredEnabledASCIILayoutSource() else {
            return nil
        }

        let status = TISSelectInputSource(asciiSource)
        if status == noErr {
            return inputSourceID(of: asciiSource)
        }

        logger.error("TISSelectInputSource failed with OSStatus \(status, privacy: .public)")
        return nil
    }

    private static func preferredEnabledASCIILayoutSource() -> TISInputSource? {
        if let layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
           isEnabled(layout),
           isSelectable(layout) {
            return layout
        }

        let filter: [CFString: Any] = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as CFString,
            kTISPropertyInputSourceType: kTISTypeKeyboardLayout as CFString,
            kTISPropertyInputSourceIsASCIICapable: true,
            kTISPropertyInputSourceIsEnabled: true,
            kTISPropertyInputSourceIsSelectCapable: true
        ]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource],
              !list.isEmpty else {
            return nil
        }

        if let preferred = list.first(where: {
            let id = inputSourceID(of: $0) ?? ""
            return id == "com.apple.keylayout.ABC" || id == "com.apple.keylayout.US"
        }) {
            return preferred
        }
        return list.first
    }

    private static func isASCIIKeyboardLayout(_ source: TISInputSource) -> Bool {
        guard let typeRaw = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else {
            return false
        }
        let sourceType = Unmanaged<CFString>.fromOpaque(typeRaw).takeUnretainedValue() as String
        guard sourceType == (kTISTypeKeyboardLayout as String) else {
            return false
        }
        return boolProperty(source, key: kTISPropertyInputSourceIsASCIICapable)
    }

    private static func isEnabled(_ source: TISInputSource) -> Bool {
        boolProperty(source, key: kTISPropertyInputSourceIsEnabled)
    }

    private static func isSelectable(_ source: TISInputSource) -> Bool {
        boolProperty(source, key: kTISPropertyInputSourceIsSelectCapable)
    }

    private static func boolProperty(_ source: TISInputSource, key: CFString) -> Bool {
        guard let raw = TISGetInputSourceProperty(source, key) else {
            return false
        }
        let cfBool = Unmanaged<CFBoolean>.fromOpaque(raw).takeUnretainedValue()
        return CFBooleanGetValue(cfBool)
    }

    private static func inputSourceID(of source: TISInputSource) -> String? {
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else {
            return nil
        }
        return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    }
}
