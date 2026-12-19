import Carbon.HIToolbox

final class Hotkey {
    fileprivate let reference: EventHotKeyRef
    fileprivate let identifier: UInt32

    fileprivate init(reference: EventHotKeyRef, identifier: UInt32) {
        self.reference = reference
        self.identifier = identifier
    }

    func unregister() {
        HotkeyCenter.shared.remove(self)
    }
}

final class HotkeyCenter {
    static let shared = HotkeyCenter()

    private static let signature: OSType = 0x4E49_564C
    private static let keyCodes: [String: Int] = [
        "A": kVK_ANSI_A, "B": kVK_ANSI_B, "C": kVK_ANSI_C, "D": kVK_ANSI_D, "E": kVK_ANSI_E, "F": kVK_ANSI_F, "G": kVK_ANSI_G,
        "H": kVK_ANSI_H, "I": kVK_ANSI_I, "J": kVK_ANSI_J, "K": kVK_ANSI_K, "L": kVK_ANSI_L, "M": kVK_ANSI_M, "N": kVK_ANSI_N,
        "O": kVK_ANSI_O, "P": kVK_ANSI_P, "Q": kVK_ANSI_Q, "R": kVK_ANSI_R, "S": kVK_ANSI_S, "T": kVK_ANSI_T, "U": kVK_ANSI_U,
        "V": kVK_ANSI_V, "W": kVK_ANSI_W, "X": kVK_ANSI_X, "Y": kVK_ANSI_Y, "Z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
        "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
        "return": kVK_Return, "=": kVK_ANSI_Equal, "-": kVK_ANSI_Minus,
        "F1": kVK_F1, "F2": kVK_F2, "F3": kVK_F3, "F4": kVK_F4, "F5": kVK_F5, "F6": kVK_F6, "F7": kVK_F7, "F8": kVK_F8, "F9": kVK_F9,
        "F10": kVK_F10, "F11": kVK_F11, "F12": kVK_F12, "F13": kVK_F13, "F14": kVK_F14, "F15": kVK_F15, "F16": kVK_F16, "F17": kVK_F17,
        "F18": kVK_F18, "F19": kVK_F19,
    ]

    private var actions: [UInt32: () -> Void] = [:]
    private var nextIdentifier: UInt32 = 1

    private init() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            HotkeyCenter.shared.actions[hotKeyID.id]?()
            return noErr
        }, 1, &eventType, nil, nil)
    }

    func register(_ shortcut: Shortcut, action: @escaping () -> Void) -> Hotkey? {
        guard let code = Self.keyCodes[shortcut.key] else { return nil }
        let identifier = nextIdentifier
        nextIdentifier += 1
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(code), Self.carbonModifiers(shortcut.mods), EventHotKeyID(signature: Self.signature, id: identifier),
                                         GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else { return nil }
        actions[identifier] = action
        return Hotkey(reference: reference, identifier: identifier)
    }

    fileprivate func remove(_ hotkey: Hotkey) {
        UnregisterEventHotKey(hotkey.reference)
        actions[hotkey.identifier] = nil
    }

    func isAssignable(_ shortcut: Shortcut) -> Bool {
        guard let probe = register(shortcut, action: {}) else { return false }
        probe.unregister()
        return true
    }

    func isSystemAssigned(_ shortcut: Shortcut) -> Bool {
        guard let code = Self.keyCodes[shortcut.key] else { return false }
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr, let entries = unmanaged?.takeRetainedValue() as? [[String: Any]] else { return false }
        let modifiers = Self.carbonModifiers(shortcut.mods)
        return entries.contains { entry in
            (entry[kHISymbolicHotKeyEnabled as String] as? Bool) == true
                && (entry[kHISymbolicHotKeyCode as String] as? Int) == code
                && (entry[kHISymbolicHotKeyModifiers as String] as? UInt32).map { $0 & Self.relevantModifiers == modifiers } == true
        }
    }

    func isBindable(_ shortcut: Shortcut) -> Bool {
        !isSystemAssigned(shortcut) && isAssignable(shortcut)
    }

    private static let relevantModifiers = UInt32(cmdKey | optionKey | controlKey | shiftKey)

    private static func carbonModifiers(_ mods: [Modifier]) -> UInt32 {
        mods.reduce(0) { flags, modifier in
            switch modifier {
            case .cmd: return flags | UInt32(cmdKey)
            case .alt: return flags | UInt32(optionKey)
            case .ctrl: return flags | UInt32(controlKey)
            case .shift: return flags | UInt32(shiftKey)
            }
        }
    }
}

final class HotkeyGroup {
    private var hotkeys: [Hotkey] = []

    var isEmpty: Bool { hotkeys.isEmpty }

    func bind(_ shortcut: Shortcut, action: @escaping () -> Void) -> Bool {
        guard let hotkey = HotkeyCenter.shared.register(shortcut, action: action) else { return false }
        hotkeys.append(hotkey)
        return true
    }

    func clear() {
        hotkeys.forEach { $0.unregister() }
        hotkeys = []
    }
}
