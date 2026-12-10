import AppKit
import Carbon.HIToolbox

struct KeyCombo: Codable, Hashable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    init(keyCode: UInt32, carbonModifiers: UInt32 = 0) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    init(event: NSEvent) {
        self.keyCode = UInt32(event.keyCode)
        var mods: UInt32 = 0
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        self.carbonModifiers = mods
    }

    var nsFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if carbonModifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if carbonModifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if carbonModifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if carbonModifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        return flags
    }

    var hasModifier: Bool {
        carbonModifiers != 0
    }

    var display: String {
        var text = ""
        if carbonModifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        text += KeyCodeNames.name(for: keyCode)
        return text
    }

    var symbolName: String { display }
}

enum KeyCodeNames {
    static let special: [UInt32: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc", 71: "Clear", 76: "⌤",
        115: "Home", 116: "Page Up", 117: "⌦", 119: "End", 121: "Page Down",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
        100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13",
        107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        55: "⌘", 56: "⇧", 58: "⌥", 59: "⌃", 63: "fn"
    ]

    static let letters: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8",
        29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 37: "L", 38: "J",
        39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".",
        50: "`"
    ]

    static func name(for keyCode: UInt32) -> String {
        if let name = special[keyCode] { return name }
        if let name = letters[keyCode] { return name }
        return "Key \(keyCode)"
    }

    static func isModifierOnly(_ keyCode: UInt32) -> Bool {
        [55, 56, 57, 58, 59, 60, 61, 62, 63].contains(keyCode)
    }
}

enum HotkeyAction: String, CaseIterable, Codable {
    case capture
    case captureCopy
    case repeatRegion
    case history
    case quick
    case pin
    case togglePins
    case pick
    case record
    case ocr
    case ocrCopy
    case window
    case long

    var id: UInt32 {
        switch self {
        case .repeatRegion: return 12
        case .history: return 13
        case .capture: return 1
        case .captureCopy: return 2
        case .quick: return 3
        case .pin: return 4
        case .togglePins: return 5
        case .pick: return 6
        case .record: return 7
        case .ocr: return 8
        case .ocrCopy: return 9
        case .window: return 10
        case .long: return 11
        }
    }

    var label: String {
        switch self {
        case .repeatRegion: return LM.t("REPEAT_REGION", "Capture last region")
        case .history: return LM.t("HISTORY", "Capture history")
        case .capture: return L.t("H_CAPTURE")
        case .captureCopy: return LM.t("CAPTURE_AND_COPY", "Capture and copy")
        case .quick: return L.t("H_QUICK")
        case .pin: return L.t("H_PIN")
        case .togglePins: return L.t("H_TOGGLE")
        case .pick: return L.t("H_PICK")
        case .record: return L.t("H_RECORD")
        case .ocr: return L.t("H_OCR")
        case .ocrCopy: return L.t("H_OCRCOPY")
        case .window: return L.t("H_WINDOW")
        case .long: return L.t("H_LONG")
        }
    }

    var defaultCombo: KeyCombo? {
        switch self {
        case .capture: return KeyCombo(keyCode: 122)                    // F1
        case .captureCopy, .repeatRegion, .history: return nil
        case .quick: return KeyCombo(keyCode: 122, carbonModifiers: UInt32(shiftKey)) // Shift+F1
        case .pin: return KeyCombo(keyCode: 99)                         // F3
        case .togglePins: return KeyCombo(keyCode: 99, carbonModifiers: UInt32(shiftKey)) // Shift+F3
        case .ocr: return KeyCombo(keyCode: 118)                        // F4
        case .ocrCopy: return KeyCombo(keyCode: 118, carbonModifiers: UInt32(shiftKey)) // Shift+F4
        case .pick: return nil
        case .record: return KeyCombo(keyCode: 15, carbonModifiers: UInt32(controlKey) | UInt32(shiftKey)) // Ctrl+Shift+R
        case .window: return nil
        case .long: return nil
        }
    }

    static var defaults: [String: KeyCombo] {
        var result: [String: KeyCombo] = [:]
        for action in allCases {
            if let combo = action.defaultCombo { result[action.rawValue] = combo }
        }
        return result
    }
}

// MARK: - Carbon hot keys

private func snipliteHotKeyHandler(_ callRef: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event, let userData else { return noErr }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                   nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
    guard status == noErr else { return status }
    let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
    manager.dispatch(id: hotKeyID.id)
    return noErr
}

final class HotkeyManager: ObservableObject {
    @Published private(set) var failedActions: Set<HotkeyAction> = []
    static let shared = HotkeyManager()

    var onAction: ((HotkeyAction) -> Void)?
    private var handlerRef: EventHandlerRef?
    private var registered: [EventHotKeyRef] = []
    private var combos: [HotkeyAction: KeyCombo] = [:]

    private init() {}

    func start() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), snipliteHotKeyHandler, 1, &eventType, userData, &handlerRef)
    }

    func register(_ newCombos: [HotkeyAction: KeyCombo]) {
        start()
        unregisterAll()
        var failed: Set<HotkeyAction> = []
        combos = newCombos
        let signature = OSType(0x534E504C) // 'SNPL'
        for (action, combo) in newCombos {
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: signature, id: action.id)
            let status = RegisterEventHotKey(combo.keyCode, combo.carbonModifiers, hotKeyID,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                registered.append(ref)
            } else {
                failed.insert(action)
                NSLog("SnapCorner: hotkey %@ could not be registered (%d)", action.rawValue, status)
            }
        }
        failedActions = failed
    }

    func unregisterAll() {
        for ref in registered { UnregisterEventHotKey(ref) }
        registered.removeAll()
    }

    fileprivate func dispatch(id: UInt32) {
        guard let action = HotkeyAction.allCases.first(where: { $0.id == id }) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onAction?(action)
        }
    }
}
