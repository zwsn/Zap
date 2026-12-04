import Carbon.HIToolbox
import Foundation
import OSLog

/// Switches the active macOS keyboard input source to an ASCII/English keyboard layout
/// whenever a floating panel is summoned, while still allowing the user to manually switch
/// back to another IME after the panel is open.
public enum InputSourceSwitcher {
    private static let logger = Logger(subsystem: "com.h3r4.zap", category: "InputSource")

    /// Returns the input source ID of the user's preferred ASCII keyboard layout (e.g. `com.apple.keylayout.ABC`).
    public static func preferredASCIIInputSourceID() -> String? {
        guard let source = preferredASCIILayoutSource() else { return nil }
        return inputSourceID(of: source)
    }

    /// Switches to an ASCII-capable keyboard layout if the current source is an IME / non-ASCII input mode.
    /// Returns the active ASCII input source ID on success.
    @discardableResult
    public static func switchToASCII() -> String? {
        if let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
           isASCIIKeyboardLayout(current),
           let currentID = inputSourceID(of: current) {
            return currentID
        }

        guard let asciiSource = preferredASCIILayoutSource() else {
            logger.warning("No ASCII-capable keyboard layout found on this system")
            return nil
        }

        let status = TISSelectInputSource(asciiSource)
        if status == noErr {
            return inputSourceID(of: asciiSource)
        }

        logger.error("TISSelectInputSource failed with OSStatus \(status, privacy: .public)")
        return nil
    }

    private static func preferredASCIILayoutSource() -> TISInputSource? {
        if let layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue() {
            return layout
        }

        let filter: [CFString: Any] = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as CFString,
            kTISPropertyInputSourceType: kTISTypeKeyboardLayout as CFString,
            kTISPropertyInputSourceIsASCIICapable: true,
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

    /// Checks BOTH that the source is a pure keyboard layout (not a Chinese/Japanese input mode that
    /// may falsely report ASCII capability, e.g. WeType/Sogou/Rime) AND that it is ASCII-capable.
    private static func isASCIIKeyboardLayout(_ source: TISInputSource) -> Bool {
        guard let typeRaw = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else {
            return false
        }
        let sourceType = Unmanaged<CFString>.fromOpaque(typeRaw).takeUnretainedValue() as String
        guard sourceType == (kTISTypeKeyboardLayout as String) else {
            return false
        }

        guard let asciiRaw = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsASCIICapable) else {
            return false
        }
        let cfBool = Unmanaged<CFBoolean>.fromOpaque(asciiRaw).takeUnretainedValue()
        return CFBooleanGetValue(cfBool)
    }

    private static func inputSourceID(of source: TISInputSource) -> String? {
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else {
            return nil
        }
        return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    }
}
