import Foundation

/// Platform-independent Carbon modifier bitmask matching `<HIToolbox/Events.h>` constants.
public struct ShortcutModifierMask: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// Carbon `cmdKey` (1 << 8)
    public static let command = ShortcutModifierMask(rawValue: 0x0100)
    /// Carbon `shiftKey` (1 << 9)
    public static let shift = ShortcutModifierMask(rawValue: 0x0200)
    /// Carbon `optionKey` (1 << 11)
    public static let option = ShortcutModifierMask(rawValue: 0x0800)
    /// Carbon `controlKey` (1 << 12)
    public static let control = ShortcutModifierMask(rawValue: 0x1000)

    /// Mask covering all four supported global hotkey modifiers.
    public static let supported: ShortcutModifierMask = [.control, .option, .shift, .command]

    /// Canonical macOS symbol order: Control, Option, Shift, Command.
    public var displayString: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option) { result += "⌥" }
        if contains(.shift) { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result
    }
}

/// Immutable global shortcut key binding.
/// Safely supports `kVK_ANSI_A` (keyCode == 0) by validating modifiers and key catalog presence.
public struct ShortcutBinding: Codable, Equatable, Hashable, Sendable {
    public let keyCode: UInt32
    public let carbonModifiers: UInt32
    public let displayString: String

    public init(keyCode: UInt32, carbonModifiers: UInt32, displayString: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers & ShortcutModifierMask.supported.rawValue
        self.displayString = displayString
    }

    public var modifierMask: ShortcutModifierMask {
        ShortcutModifierMask(rawValue: carbonModifiers)
    }

    /// A valid global shortcut requires at least one modifier key and a recognized virtual key code.
    public var isValid: Bool {
        guard carbonModifiers != 0 else { return false }
        guard keyCode <= UInt32(UInt16.max) else { return false }
        return !KeyCodeCatalog.keyString(for: UInt16(keyCode)).isEmpty
    }
}

/// Built-in global shortcut presets.
public enum ShortcutPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case optShiftK = "optShiftK"
    case optCmdK = "optCmdK"
    case ctrlOptK = "ctrlOptK"
    case cmdShiftX = "cmdShiftX"

    public var id: String { rawValue }

    public var displayString: String {
        switch self {
        case .optShiftK: return "⌥⇧K"
        case .optCmdK: return "⌥⌘K"
        case .ctrlOptK: return "⌃⌥K"
        case .cmdShiftX: return "⌘⇧X"
        }
    }

    public var keyCode: UInt32 {
        switch self {
        case .optShiftK, .optCmdK, .ctrlOptK:
            return UInt32(KeyCodeCatalog.ansiK)
        case .cmdShiftX:
            return UInt32(KeyCodeCatalog.ansiX)
        }
    }

    public var carbonModifiers: UInt32 {
        switch self {
        case .optShiftK:
            return ShortcutModifierMask([.option, .shift]).rawValue
        case .optCmdK:
            return ShortcutModifierMask([.option, .command]).rawValue
        case .ctrlOptK:
            return ShortcutModifierMask([.control, .option]).rawValue
        case .cmdShiftX:
            return ShortcutModifierMask([.command, .shift]).rawValue
        }
    }

    public var binding: ShortcutBinding {
        ShortcutBinding(
            keyCode: keyCode,
            carbonModifiers: carbonModifiers,
            displayString: displayString
        )
    }
}

/// Pure macOS ANSI & special virtual key code catalog matching `<HIToolbox/Events.h>`.
public enum KeyCodeCatalog {
    public static let ansiA: UInt16 = 0x00
    public static let ansiK: UInt16 = 0x28
    public static let ansiX: UInt16 = 0x07
    public static let returnKey: UInt16 = 0x24
    public static let tabKey: UInt16 = 0x30
    public static let spaceKey: UInt16 = 0x31
    public static let deleteKey: UInt16 = 0x33
    public static let escapeKey: UInt16 = 0x35
    public static let keypadEnterKey: UInt16 = 0x4C
    public static let forwardDeleteKey: UInt16 = 0x75

    /// Maps a macOS virtual key code to its human-readable keycap glyph.
    public static func keyString(for keyCode: UInt16) -> String {
        switch keyCode {
        case 0x00: return "A"
        case 0x0B: return "B"
        case 0x08: return "C"
        case 0x02: return "D"
        case 0x0E: return "E"
        case 0x03: return "F"
        case 0x05: return "G"
        case 0x04: return "H"
        case 0x22: return "I"
        case 0x26: return "J"
        case 0x28: return "K"
        case 0x25: return "L"
        case 0x2E: return "M"
        case 0x2D: return "N"
        case 0x1F: return "O"
        case 0x23: return "P"
        case 0x0C: return "Q"
        case 0x0F: return "R"
        case 0x01: return "S"
        case 0x11: return "T"
        case 0x20: return "U"
        case 0x09: return "V"
        case 0x0D: return "W"
        case 0x07: return "X"
        case 0x10: return "Y"
        case 0x06: return "Z"
        case 0x1D: return "0"
        case 0x12: return "1"
        case 0x13: return "2"
        case 0x14: return "3"
        case 0x15: return "4"
        case 0x17: return "5"
        case 0x16: return "6"
        case 0x1A: return "7"
        case 0x1C: return "8"
        case 0x19: return "9"
        case 0x1B: return "-"
        case 0x18: return "="
        case 0x21: return "["
        case 0x1E: return "]"
        case 0x2A: return "\\"
        case 0x29: return ";"
        case 0x27: return "'"
        case 0x2B: return ","
        case 0x2F: return "."
        case 0x2C: return "/"
        case 0x32: return "`"
        case 0x31: return "Space"
        case 0x24, 0x4C: return "↩"
        case 0x30: return "⇥"
        case 0x33: return "⌫"
        case 0x75: return "⌦"
        case 0x35: return "⎋"
        case 0x7B: return "←"
        case 0x7C: return "→"
        case 0x7D: return "↓"
        case 0x7E: return "↑"
        case 0x73: return "Home"
        case 0x77: return "End"
        case 0x74: return "PgUp"
        case 0x79: return "PgDn"
        case 0x7A: return "F1"
        case 0x78: return "F2"
        case 0x63: return "F3"
        case 0x76: return "F4"
        case 0x60: return "F5"
        case 0x61: return "F6"
        case 0x62: return "F7"
        case 0x64: return "F8"
        case 0x65: return "F9"
        case 0x6D: return "F10"
        case 0x67: return "F11"
        case 0x6F: return "F12"
        case 0x69: return "F13"
        case 0x6B: return "F14"
        case 0x71: return "F15"
        case 0x6A: return "F16"
        case 0x40: return "F17"
        case 0x4F: return "F18"
        case 0x50: return "F19"
        default: return ""
        }
    }
}
