import AppKit
import Carbon.HIToolbox
import SwiftUI

public struct HotkeyRecorderView: View {
    public let title: String
    @Binding public var descriptor: HotkeyDescriptor

    @State private var isRecording = false
    @State private var monitor: Any?

    public var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button {
                toggleRecording()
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
                            .strokeBorder(isRecording ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        HotkeyManager.shared.suspend()

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let keyCode = UInt32(event.keyCode)

            // Esc cancels recording
            if Int(keyCode) == kVK_Escape {
                stopRecording()
                return nil
            }

            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let carbonMods = HotkeyDescriptor.carbonModifiers(from: flags)

            // Require at least one modifier key (Cmd / Option / Control)
            let hasPrimaryMod = (carbonMods & UInt32(cmdKey | optionKey | controlKey)) != 0
            guard hasPrimaryMod else {
                NSSound.beep()
                return nil
            }

            descriptor = HotkeyDescriptor(keyCode: keyCode, modifiers: carbonMods)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecording = false
        HotkeyManager.shared.resume()
    }
}
