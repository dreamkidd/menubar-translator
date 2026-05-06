import Carbon
import Foundation

struct HotkeyDescriptor: Equatable, Sendable {
    let keyCode: UInt32
    let carbonModifiers: UInt32

    static let translateDefault = HotkeyDescriptor(
        keyCode: UInt32(kVK_ANSI_T),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )

    static let pillDefault = HotkeyDescriptor(
        keyCode: UInt32(kVK_Space),
        carbonModifiers: UInt32(optionKey | shiftKey)
    )
}

struct HotkeyBinding {
    let id: String
    let descriptor: HotkeyDescriptor
    let action: () -> Void
}

enum HotkeyError: Error {
    case registrationFailed(OSStatus)
}

@MainActor
final class HotkeyManager {
    private struct Registered {
        let binding: HotkeyBinding
        let ref: EventHotKeyRef?
        let idNumber: UInt32
    }

    private var registered: [String: Registered] = [:]
    private var eventHandlerRef: EventHandlerRef?
    private var nextID: UInt32 = 1
    private let registersWithSystem: Bool
    private static let signature: OSType = fourCharCode(from: "NIB ")

    var onTrigger: (() -> Void)?

    init(registersWithSystem: Bool = true) {
        self.registersWithSystem = registersWithSystem
    }

    deinit {
        MainActor.assumeIsolated {
            unregisterAll()
            if registersWithSystem, let eventHandlerRef {
                RemoveEventHandler(eventHandlerRef)
            }
        }
    }

    func registerDefaultHotkey() {
        let binding = HotkeyBinding(
            id: "translate",
            descriptor: .translateDefault,
            action: { [weak self] in self?.onTrigger?() }
        )
        try? register(binding: binding)
    }

    func register(binding: HotkeyBinding) throws {
        if let existing = registered[binding.id] {
            if let ref = existing.ref {
                UnregisterEventHotKey(ref)
            }
            registered.removeValue(forKey: binding.id)
        }
        let idNumber = nextID
        nextID &+= 1

        guard registersWithSystem else {
            registered[binding.id] = Registered(binding: binding, ref: nil, idNumber: idNumber)
            return
        }

        installHandlerIfNeeded()
        let hotKeyID = EventHotKeyID(signature: HotkeyManager.signature, id: idNumber)
        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            binding.descriptor.keyCode,
            binding.descriptor.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        guard status == noErr, let ref = hotKeyRef else {
            throw HotkeyError.registrationFailed(status)
        }
        registered[binding.id] = Registered(binding: binding, ref: ref, idNumber: idNumber)
    }

    func unregister(id: String) {
        guard let existing = registered[id] else { return }
        if let ref = existing.ref {
            UnregisterEventHotKey(ref)
        }
        registered.removeValue(forKey: id)
    }

    func unregisterAll() {
        for entry in registered.values {
            if let ref = entry.ref {
                UnregisterEventHotKey(ref)
            }
        }
        registered.removeAll()
    }

    func simulateTrigger(bindingID: String) {
        registered[bindingID]?.binding.action()
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData else { return noErr }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                return manager.handleHotkeyEvent(event)
            },
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )
    }

    private func handleHotkeyEvent(_ event: EventRef?) -> OSStatus {
        guard let event else { return noErr }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr else { return status }
        guard hotKeyID.signature == HotkeyManager.signature else { return noErr }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let entry = self.registered.values.first(where: { $0.idNumber == hotKeyID.id }) {
                entry.binding.action()
            }
        }
        return noErr
    }
}

private func fourCharCode(from string: String) -> OSType {
    string.utf8.reduce(0) { partialResult, character in
        (partialResult << 8) + OSType(character)
    }
}
