import AppKit
import SwiftUI

public nonisolated enum PanelDismissReason: Sendable {
    case cancel
    case execute
}

public nonisolated enum PanelVisibilityPhase: Equatable, Sendable {
    case hidden
    case visible
    case dismissingCancel
    case dismissingExecute
}

public final class FloatingPanel: NSPanel {
    public var onResignKey: (() -> Void)?

    /// Owned per-display field editor. Releasing it on hide/show destroys its `NSTextInputContext`
    /// and underlying TSM document so bilingual IMEs (such as Rime/Squirrel) create a fresh session
    /// with their default ASCII mode on every summon instead of retaining the previous session state.
    private var activeFieldEditor: NSTextView?

    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        // SwiftUI card draws its own GPU-composited drop shadow so scale/height animations never ghost
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.animationBehavior = .none
        self.isMovableByWindowBackground = false
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    public override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        if let existing = activeFieldEditor {
            return existing
        }
        guard createFlag else { return nil }

        let editor = NSTextView()
        editor.isFieldEditor = true
        editor.isRichText = false
        editor.importsGraphics = false
        editor.usesFontPanel = false
        editor.usesRuler = false
        editor.allowsUndo = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        activeFieldEditor = editor
        return editor
    }

    /// Ends editing, deactivates the current `NSTextInputContext`, and releases the field editor
    /// so the next summon starts with a brand-new input session.
    public func resetInputSession() {
        if let editor = activeFieldEditor {
            editor.inputContext?.discardMarkedText()
            editor.inputContext?.deactivate()
        }
        makeFirstResponder(nil)
        endEditing(for: nil)
        undoManager?.removeAllActions()
        activeFieldEditor?.removeFromSuperview()
        activeFieldEditor?.delegate = nil
        activeFieldEditor = nil
    }

    public override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}

public struct VisualEffectBackground: NSViewRepresentable {
    public var material: NSVisualEffectView.Material
    public var blendingMode: NSVisualEffectView.BlendingMode
    public var cornerRadius: CGFloat

    public init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        cornerRadius: CGFloat = 14
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.cornerRadius = cornerRadius
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.layer?.cornerRadius = cornerRadius
    }
}

public struct PanelMotionModifier: ViewModifier {
    public let phase: PanelVisibilityPhase
    public var scaleAnchor: UnitPoint

    public init(phase: PanelVisibilityPhase, scaleAnchor: UnitPoint = .center) {
        self.phase = phase
        self.scaleAnchor = scaleAnchor
    }

    private var opacity: Double {
        phase == .visible ? 1.0 : 0.0
    }

    private var scale: CGFloat {
        switch phase {
        case .hidden: return 0.96
        case .visible: return 1.0
        case .dismissingCancel: return 0.97
        case .dismissingExecute: return 1.015
        }
    }

    private var offsetY: CGFloat {
        switch phase {
        case .hidden: return -8
        case .visible: return 0
        case .dismissingCancel: return -6
        case .dismissingExecute: return 0
        }
    }

    private var activeAnimation: Animation? {
        switch phase {
        case .hidden:
            return nil
        case .visible:
            return .spring(response: 0.17, dampingFraction: 0.88)
        case .dismissingCancel:
            return .easeIn(duration: 0.11)
        case .dismissingExecute:
            return .easeOut(duration: 0.08)
        }
    }

    public func body(content: Content) -> some View {
        content
            .opacity(opacity)
            .scaleEffect(scale, anchor: scaleAnchor)
            .offset(y: offsetY)
            .animation(activeAnimation, value: phase)
    }
}

extension View {
    public func panelMotion(phase: PanelVisibilityPhase, anchor: UnitPoint = .center) -> some View {
        modifier(PanelMotionModifier(phase: phase, scaleAnchor: anchor))
    }
}
