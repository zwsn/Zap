import AppKit
import Carbon.HIToolbox
import SwiftUI

private final class ZapSearchTextField: NSTextField {
    var onCommandReturn: (() -> Void)?
    var onCommandDelete: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Only intercept when this field (or its field editor) is active
        let isFocused = (window?.firstResponder === self) || (window?.firstResponder === currentEditor())
        guard isFocused else {
            return super.performKeyEquivalent(with: event)
        }

        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let code = Int(event.keyCode)

        if flags == .command {
            if code == kVK_Return || code == kVK_ANSI_KeypadEnter {
                onCommandReturn?()
                return true
            }
            // Only intercept Cmd+Delete for item deletion when search text is empty;
            // otherwise let macOS perform standard "delete to start of line" in the search field.
            if code == kVK_Delete, stringValue.isEmpty, let onCommandDelete {
                onCommandDelete()
                return true
            }
        }

        // Ctrl+Delete always deletes the selected item even while searching
        if flags == .control, code == kVK_Delete, let onCommandDelete {
            onCommandDelete()
            return true
        }

        return super.performKeyEquivalent(with: event)
    }
}

/// Native NSTextField wrapper that respects macOS IME composition
/// while delivering instant arrow / return / Cmd+Return / escape / Cmd+Delete commands.
public struct InstantSearchField: NSViewRepresentable {
    @Binding public var text: String
    public var placeholder: String
    public var font: NSFont
    public var focusTrigger: Int
    public var selectAllOnFocus: Bool
    public var onMoveUp: () -> Void
    public var onMoveDown: () -> Void
    public var onSubmit: (_ isCommandPressed: Bool) -> Void
    public var onCancel: () -> Void
    public var onDeleteSelected: (() -> Void)?

    public init(
        text: Binding<String>,
        placeholder: String = "",
        font: NSFont = NSFont.systemFont(ofSize: 20, weight: .regular),
        focusTrigger: Int,
        selectAllOnFocus: Bool = false,
        onMoveUp: @escaping () -> Void,
        onMoveDown: @escaping () -> Void,
        onSubmit: @escaping (_ isCommandPressed: Bool) -> Void,
        onCancel: @escaping () -> Void,
        onDeleteSelected: (() -> Void)? = nil
    ) {
        self._text = text
        self.placeholder = placeholder
        self.font = font
        self.focusTrigger = focusTrigger
        self.selectAllOnFocus = selectAllOnFocus
        self.onMoveUp = onMoveUp
        self.onMoveDown = onMoveDown
        self.onSubmit = onSubmit
        self.onCancel = onCancel
        self.onDeleteSelected = onDeleteSelected
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> NSTextField {
        let field = ZapSearchTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = font
        field.textColor = .labelColor
        field.placeholderString = placeholder.isEmpty ? nil : placeholder
        field.lineBreakMode = .byTruncatingTail
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.delegate = context.coordinator

        field.onCommandReturn = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSubmit(true)
        }
        field.onCommandDelete = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onDeleteSelected?()
        }

        context.coordinator.textField = field
        return field
    }

    public func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self

        if let zapField = nsView as? ZapSearchTextField {
            zapField.onCommandReturn = { [weak coordinator = context.coordinator] in
                coordinator?.parent.onSubmit(true)
            }
            if onDeleteSelected != nil {
                zapField.onCommandDelete = { [weak coordinator = context.coordinator] in
                    coordinator?.parent.onDeleteSelected?()
                }
            } else {
                zapField.onCommandDelete = nil
            }
        }

        if nsView.font != font {
            nsView.font = font
            if let editor = nsView.currentEditor() as? NSTextView {
                editor.font = font
            }
        }

        let targetPlaceholder = placeholder.isEmpty ? nil : placeholder
        if nsView.placeholderString != targetPlaceholder {
            nsView.placeholderString = targetPlaceholder
        }

        if nsView.stringValue != text {
            nsView.stringValue = text
            if let editor = nsView.currentEditor() {
                editor.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            }
        }

        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            let shouldSelectAll = selectAllOnFocus
            DispatchQueue.main.async {
                guard let window = nsView.window else { return }
                window.makeFirstResponder(nsView)
                if let editor = nsView.currentEditor() as? NSTextView {
                    let length = (nsView.stringValue as NSString).length
                    if shouldSelectAll && length > 0 {
                        editor.selectedRange = NSRange(location: 0, length: length)
                    } else {
                        editor.selectedRange = NSRange(location: length, length: 0)
                    }
                    if let asciiID = InputSourceSwitcher.switchToASCII() {
                        editor.inputContext?.selectedKeyboardInputSource = asciiID
                    }
                } else {
                    InputSourceSwitcher.switchToASCII()
                }
            }
        }
    }

    public final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: InstantSearchField
        var lastFocusTrigger: Int = -1
        weak var textField: NSTextField?

        init(parent: InstantSearchField) {
            self.parent = parent
        }

        public func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
        }

        public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.moveUp(_:)):
                parent.onMoveUp()
                return true
            case #selector(NSResponder.moveDown(_:)):
                parent.onMoveDown()
                return true
            case #selector(NSResponder.insertNewline(_:)),
                 #selector(NSResponder.insertLineBreak(_:)),
                 #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                let flags = NSApp.currentEvent?.modifierFlags ?? []
                parent.onSubmit(flags.contains(.command))
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                return true
            default:
                return false
            }
        }
    }
}
