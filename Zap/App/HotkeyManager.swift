import Carbon.HIToolbox
import Foundation

public final class HotkeyManager {
    public static let shared = HotkeyManager()

    public enum Slot: UInt32, CaseIterable {
        case launcher = 1
        case clipboard = 2
    }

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
        registerCarbonHotKey(slot: slot, descriptor: descriptor)
    }

    public func update(slot: Slot, descriptor: HotkeyDescriptor) {
        activeDescriptors[slot] = descriptor
        guard !isSuspended else { return }
        registerCarbonHotKey(slot: slot, descriptor: descriptor)
    }

    public func suspend() {
        guard !isSuspended else { return }
        isSuspended = true
        unregisterAll()
    }

    public func resume() {
        guard isSuspended else { return }
        isSuspended = false
        for (slot, descriptor) in activeDescriptors {
            registerCarbonHotKey(slot: slot, descriptor: descriptor)
        }
    }

    private func registerCarbonHotKey(slot: Slot, descriptor: HotkeyDescriptor) {
        if let existing = hotKeyRefs.removeValue(forKey: slot) {
            UnregisterEventHotKey(existing)
        }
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
        }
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
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            userData,
            &eventHandlerRef
        )
    }
}
