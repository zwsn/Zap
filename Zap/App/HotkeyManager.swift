import Carbon.HIToolbox
import Foundation
import Observation
import OSLog

@Observable
public final class HotkeyManager {
    public static let shared = HotkeyManager()

    public enum Slot: UInt32, CaseIterable, Hashable, Sendable {
        case launcher = 1
        case clipboard = 2
    }

    public private(set) var registrationErrors: [Slot: String] = [:]

    private let logger = Logger(subsystem: "com.h3r4.zap", category: "HotkeyManager")
    private let signature: OSType = 0x5A415021 // 'ZAP!'
    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [Slot: EventHotKeyRef] = [:]
    private var handlers: [Slot: () -> Void] = [:]
    private var activeDescriptors: [Slot: HotkeyDescriptor] = [:]
    private var isSuspended = false

    private init() {
        installEventHandler()
    }

    deinit {
        unregisterAll()
        if let ref = eventHandlerRef {
            RemoveEventHandler(ref)
        }
    }

    public func register(slot: Slot, descriptor: HotkeyDescriptor, handler: @escaping () -> Void) {
        handlers[slot] = handler
        activeDescriptors[slot] = descriptor
        guard !isSuspended else { return }
        reconcileAllHotKeys()
    }

    public func update(slot: Slot, descriptor: HotkeyDescriptor) {
        activeDescriptors[slot] = descriptor
        guard !isSuspended else { return }
        reconcileAllHotKeys()
    }

    public func suspend() {
        guard !isSuspended else { return }
        isSuspended = true
        unregisterAll()
    }

    public func resume() {
        guard isSuspended else { return }
        isSuspended = false
        reconcileAllHotKeys()
    }

    private func reconcileAllHotKeys() {
        unregisterAll()
        var errors: [Slot: String] = [:]
        var usedDescriptors: [HotkeyDescriptor: Slot] = [:]

        for slot in Slot.allCases {
            guard let descriptor = activeDescriptors[slot] else { continue }
            if let existingSlot = usedDescriptors[descriptor], existingSlot != slot {
                let message = "快捷键 \(descriptor.displayString) 与另一项功能重复"
                errors[slot] = message
                logger.warning("Duplicate hotkey conflict for slot \(slot.rawValue, privacy: .public): \(descriptor.displayString, privacy: .public)")
                continue
            }
            usedDescriptors[descriptor] = slot

            if let errorMessage = registerCarbonHotKey(slot: slot, descriptor: descriptor) {
                errors[slot] = errorMessage
            }
        }

        registrationErrors = errors
    }

    private func registerCarbonHotKey(slot: Slot, descriptor: HotkeyDescriptor) -> String? {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: signature, id: slot.rawValue)
        let status = RegisterEventHotKey(
            descriptor.keyCode,
            descriptor.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs[slot] = ref
            return nil
        }

        logger.error("RegisterEventHotKey failed for slot \(slot.rawValue, privacy: .public) (\(descriptor.displayString, privacy: .public)) with OSStatus \(status, privacy: .public)")
        if descriptor == .defaultLauncher {
            return "注册失败（可能与系统「聚焦搜索」⌘ Space 冲突，请在系统设置中关闭聚焦快捷键或更换快捷键）"
        }
        return "注册失败（快捷键 \(descriptor.displayString) 可能已被系统或其他应用占用，状态码 \(status)）"
    }

    private func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func installEventHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, event, userData -> OSStatus in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard err == noErr else { return err }
            let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            let slotRaw = hotKeyID.id
            DispatchQueue.main.async {
                if let slot = Slot(rawValue: slotRaw) {
                    manager.handlers[slot]?()
                }
            }
            return noErr
        }
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            userData,
            &eventHandlerRef
        )
        if status != noErr {
            logger.error("InstallEventHandler failed with OSStatus \(status, privacy: .public)")
        }
    }
}
