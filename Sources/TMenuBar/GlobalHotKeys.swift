import Carbon
import Foundation

@MainActor
final class GlobalHotKeys {
    private static let signature: OSType = 0x544D4252

    private var eventHandler: EventHandlerRef?
    private var registrations: [MenuBarCommand: EventHotKeyRef] = [:]
    private let action: @MainActor (MenuBarCommand) -> Void

    init(action: @escaping @MainActor (MenuBarCommand) -> Void) {
        self.action = action
    }

    deinit {
        for reference in registrations.values { UnregisterEventHotKey(reference) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    func update(_ shortcuts: [MenuBarCommand: MenuBarShortcut]) -> String? {
        for reference in registrations.values { UnregisterEventHotKey(reference) }
        registrations.removeAll()
        guard shortcuts.values.contains(where: { $0 != .off }) else { return nil }

        if eventHandler == nil {
            var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                          eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(
                GetApplicationEventTarget(), Self.receive, 1, &eventType,
                Unmanaged.passUnretained(self).toOpaque(), &eventHandler
            )
            guard result == noErr else { return "Служба сочетаний клавиш недоступна." }
        }

        var unavailable: [String] = []
        var used: Set<MenuBarShortcut> = []
        for command in MenuBarCommand.allCases {
            guard let shortcut = shortcuts[command], let modifiers = Self.modifiers(for: shortcut) else { continue }
            guard used.insert(shortcut).inserted else {
                unavailable.append(shortcut.title)
                continue
            }
            var reference: EventHotKeyRef?
            let result = RegisterEventHotKey(
                UInt32(kVK_ANSI_M), modifiers, EventHotKeyID(signature: Self.signature, id: command.rawValue),
                GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference
            )
            if result == noErr, let reference { registrations[command] = reference }
            else { unavailable.append(shortcut.title) }
        }
        guard !unavailable.isEmpty else { return nil }
        return "Не удалось зарегистрировать \(unavailable.joined(separator: ", ")). Выберите другое сочетание."
    }

    private static func modifiers(for shortcut: MenuBarShortcut) -> UInt32? {
        switch shortcut {
        case .off: nil
        case .controlCommandM: UInt32(controlKey | cmdKey)
        case .controlShiftM: UInt32(controlKey | shiftKey)
        case .controlOptionM: UInt32(controlKey | optionKey)
        case .optionCommandM: UInt32(optionKey | cmdKey)
        }
    }

    private static let receive: EventHandlerUPP = { _, event, context in
        guard let event, let context else { return OSStatus(eventNotHandledErr) }
        var id = EventHotKeyID()
        let result = GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &id
        )
        guard result == noErr, id.signature == signature, let command = MenuBarCommand(rawValue: id.id) else {
            return OSStatus(eventNotHandledErr)
        }
        let keys = Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue()
        Task { @MainActor [weak keys] in
            guard let keys, keys.registrations[command] != nil else { return }
            keys.action(command)
        }
        return noErr
    }
}
