import AppKit
import Carbon.HIToolbox
import Foundation

struct HotkeyConfig: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let defaultHotkey = HotkeyConfig(
        keyCode: UInt32(kVK_ANSI_T),
        modifiers: UInt32(cmdKey)
    )

    static let meetingNotesHotkey = HotkeyConfig(
        keyCode: UInt32(kVK_ANSI_M),
        modifiers: UInt32(cmdKey)
    )

    private static let defaultsKey = "yaprflow.hotkey.v1"

    private static let meetingKey = "yaprflow.meetingHotkey.v1"

    static func loadMeeting() -> HotkeyConfig? {
        guard let data = UserDefaults.standard.data(forKey: meetingKey) else { return nil }
        return try? JSONDecoder().decode(HotkeyConfig.self, from: data)
    }

    func save(meeting: Bool = false) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: meeting ? Self.meetingKey : Self.defaultsKey)
    }

    static func load() -> HotkeyConfig? {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(HotkeyConfig.self, from: data)
    }

    /// Carbon hotkeys require a non-modifier key. Modifier-only shortcuts are
    /// handled by GlobalHotkey's event monitors instead.
    var isModifierOnly: Bool {
        guard let modifier = Self.carbonModifier(for: keyCode) else { return false }
        return modifiers == modifier
    }

    var displayString: String {
        if isModifierOnly {
            return Self.modifierSymbol(for: keyCode) ?? ""
        }

        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0  { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0   { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0     { s += "⌘" }
        s += Self.name(for: keyCode)
        return s
    }

    static func carbonModifier(for keyCode: UInt32) -> UInt32? {
        switch Int(keyCode) {
        case kVK_Command, kVK_RightCommand:
            return UInt32(cmdKey)
        case kVK_Option, kVK_RightOption:
            return UInt32(optionKey)
        case kVK_Control, kVK_RightControl:
            return UInt32(controlKey)
        case kVK_Shift, kVK_RightShift:
            return UInt32(shiftKey)
        default:
            return nil
        }
    }

    static func eventModifierFlag(for keyCode: UInt32) -> NSEvent.ModifierFlags? {
        switch Int(keyCode) {
        case kVK_Command, kVK_RightCommand:
            return .command
        case kVK_Option, kVK_RightOption:
            return .option
        case kVK_Control, kVK_RightControl:
            return .control
        case kVK_Shift, kVK_RightShift:
            return .shift
        default:
            return nil
        }
    }

    private static func modifierSymbol(for keyCode: UInt32) -> String? {
        switch Int(keyCode) {
        case kVK_Command, kVK_RightCommand: return "⌘"
        case kVK_Option, kVK_RightOption: return "⌥"
        case kVK_Control, kVK_RightControl: return "⌃"
        case kVK_Shift, kVK_RightShift: return "⇧"
        default: return nil
        }
    }

    private static func name(for code: UInt32) -> String {
        switch Int(code) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_Space: return "Space"
        case kVK_Return: return "Return"
        case kVK_Tab: return "Tab"
        case kVK_Escape: return "Esc"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_Grave: return "`"
        default: return "Key\(code)"
        }
    }
}
