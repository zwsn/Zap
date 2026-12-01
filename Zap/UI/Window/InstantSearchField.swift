import AppKit
import SwiftUI

/// Native NSTextField wrapper that handles macOS IME composition properly
/// while delivering instant arrow/enter/escape/delete key commands.
public struct InstantSearchField: NSViewRepresentable {
    @Binding public var text: String
    public var placeholder: String
    public var fontSize: CGFloat
    public var focusTrigger: Int
    public var onMoveUp: () -> Void
    public var onMoveDown: () -> Void
    public var onSubmit: (_ isCommandPressed: Bool) -> Void
    public var onCancel: () -> Void
    public var onDeleteSelected: (() -> Void)?

    public init(
        text: Binding<String>,
        placeholder: String,
        fontSize: CGFloat = 20,
        focusTrigger: Int,
        onMoveUp: @escaping () -> Void,
        onMoveDown: @escaping () -> Void,
        onSubmit: @escaping (_ isCommandPressed: Bool) -> Void,
        onCancel: @escaping () -> Void,
        onDeleteSelected: (() -> Void)? = nil
    ) {
        self._text = text
        self.placeholder = placeholder
        self.fontSize = fontSize
        self.focusTrigger = focusTrigger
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
        let field = NSTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        field.textColor = .labelColor
        field.placeholderString = placeholder
        field.lineBreakMode = .byTruncatingTail
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        context.coordinator.textField = field
        return field
    }

    public func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
            if let editor = nsView.currentEditor() {
                editor.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            }
        }
        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async {
                guard let window = nsView.window else { return }
                window.makeFirstResponder(nsView)
                if let editor = nsView.currentEditor() {
                    editor.selectedRange = NSRange(location: (nsView.stringValue as NSString).length, length: 0)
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
            case #selector(NSResponder.deleteBackward(_:)):
                let flags = NSApp.currentEvent?.modifierFlags ?? []
                if flags.contains(.command), let onDelete = parent.onDeleteSelected {
                    onDelete()
                    return true
                }
                return false
            default:
                return false
            }
        }
    }
}
