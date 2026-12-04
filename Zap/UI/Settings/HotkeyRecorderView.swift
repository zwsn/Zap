import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

/// Coordinates hotkey recording across all HotkeyRecorderView instances so only one slot can record
/// at a time and global hotkeys are always resumed when focus is lost or recording ends.
@Observable
public final class HotkeyRecorderCoordinator {
    public static let shared = HotkeyRecorderCoordinator()

    public private(set) var activeSlot: HotkeyManager.Slot?
    public private(set) var inlineWarningBySlot: [HotkeyManager.Slot: String] = [:]

    private var eventMonitor: Any?
    private var resignObservers: [NSObjectProtocol] = []
    private var warningClearTask: Task<Void, Never>?

    private init() {}

    public func toggle(
        slot: HotkeyManager.Slot,
        conflictingDescriptor: HotkeyDescriptor,
        onCapture: @escaping (HotkeyDescriptor) -> Void
    ) {
        if activeSlot == slot {
            stopRecording()
        } else {
            startRecording(
                slot: slot,
                conflictingDescriptor: conflictingDescriptor,
                onCapture: onCapture
            )
        }
    }

    public func stopRecording(ifMatching slot: HotkeyManager.Slot? = nil) {
        if let slot, activeSlot != slot {
            return
        }
        guard activeSlot != nil || eventMonitor != nil else { return }

        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
        for observer in resignObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        resignObservers.removeAll()
        activeSlot = nil
        HotkeyManager.shared.resume()
    }

    private func startRecording(
        slot: HotkeyManager.Slot,
        conflictingDescriptor: HotkeyDescriptor,
        onCapture: @escaping (HotkeyDescriptor) -> Void
    ) {
        // Cleanly cancel any previously active recorder first
        if activeSlot != nil {
            stopRecording()
        }

        inlineWarningBySlot[slot] = nil
        activeSlot = slot
        HotkeyManager.shared.suspend()

        let resignApp = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                HotkeyRecorderCoordinator.shared.stopRecording()
            }
        }
        let resignWindow = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                HotkeyRecorderCoordinator.shared.stopRecording()
            }
        }
        resignObservers = [resignApp, resignWindow]

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.activeSlot == slot else { return event }
            let keyCode = UInt32(event.keyCode)

            // Esc cancels recording
            if Int(keyCode) == kVK_Escape {
                self.stopRecording()
                return nil
            }

            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let carbonMods = HotkeyDescriptor.carbonModifiers(from: flags)

            // Require at least one primary modifier key (Cmd / Option / Control)
            let hasPrimaryMod = (carbonMods & UInt32(cmdKey | optionKey | controlKey)) != 0
            guard hasPrimaryMod else {
                NSSound.beep()
                self.showTemporaryWarning("请至少配合 ⌘ / ⌥ / ⌃ 修饰键使用", for: slot)
                return nil
            }

            let candidate = HotkeyDescriptor(keyCode: keyCode, modifiers: carbonMods)
            if candidate == conflictingDescriptor {
                NSSound.beep()
                self.showTemporaryWarning("该快捷键与另一项功能重复，请更换组合", for: slot)
                return nil
            }

            onCapture(candidate)
            self.stopRecording()
            return nil
        }
    }

    private func showTemporaryWarning(_ message: String, for slot: HotkeyManager.Slot) {
        inlineWarningBySlot[slot] = message
        warningClearTask?.cancel()
        warningClearTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self.inlineWarningBySlot[slot] = nil
        }
    }
}

public struct HotkeyRecorderView: View {
    public let title: String
    public let slot: HotkeyManager.Slot
    @Binding public var descriptor: HotkeyDescriptor
    public let conflictingDescriptor: HotkeyDescriptor
    public let registrationError: String?

    @Bindable private var recorder = HotkeyRecorderCoordinator.shared

    private var isRecording: Bool {
        recorder.activeSlot == slot
    }

    private var activeWarning: String? {
        recorder.inlineWarningBySlot[slot] ?? registrationError
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Button {
                    recorder.toggle(
                        slot: slot,
                        conflictingDescriptor: conflictingDescriptor
                    ) { captured in
                        descriptor = captured
                    }
                } label: {
                    Text(isRecording ? "请按下快捷键组合… (Esc 取消)" : descriptor.displayString)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .frame(minWidth: 130)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isRecording ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.07))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(
                                    isRecording ? Color.accentColor : (registrationError != nil ? Color.orange : Color.primary.opacity(0.15)),
                                    lineWidth: 1
                                )
                        )
                }
                .buttonStyle(.plain)
            }

            if let warning = activeWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
            }
        }
        .onDisappear {
            recorder.stopRecording(ifMatching: slot)
        }
    }
}
