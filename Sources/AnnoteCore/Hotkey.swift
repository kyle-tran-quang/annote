import Foundation

/// The save shortcut. Assignable by the user (PRD 5.1). Modifier bits are Carbon's, because the app registers
/// it with `RegisterEventHotKey`, which needs no Accessibility permission.
public struct Hotkey: Equatable, Codable, Sendable {
    public static let cmd: UInt32 = 0x100, shift: UInt32 = 0x200, option: UInt32 = 0x800, control: UInt32 = 0x1000
    public static let spaceKeyCode: UInt32 = 49

    public var keyCode: UInt32
    public var modifiers: UInt32
    public var key: String          // what the key is called: "Space", "K", "F5"

    public init(keyCode: UInt32, modifiers: UInt32, key: String) { self.keyCode = keyCode; self.modifiers = modifiers; self.key = key }

    public static let `default` = Hotkey(keyCode: spaceKeyCode, modifiers: control | option, key: "Space")

    /// Modifier symbols in the order macOS shows them, then the key. Each is drawn as one key cap.
    public var caps: [String] {
        var c: [String] = []
        if modifiers & Hotkey.control != 0 { c.append("⌃") }
        if modifiers & Hotkey.option != 0 { c.append("⌥") }
        if modifiers & Hotkey.shift != 0 { c.append("⇧") }
        if modifiers & Hotkey.cmd != 0 { c.append("⌘") }
        return c + [key]
    }
    public var display: String { caps.joined() }

    /// Names for keys that have no printable character. Printable keys are named by the caller from the event.
    public static func specialKeyName(_ keyCode: UInt32) -> String? {
        let t: [UInt32: String] = [49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 117: "Forward Delete", 53: "Esc",
            123: "Left", 124: "Right", 125: "Down", 126: "Up", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
            103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"]
        return t[keyCode]
    }
    public static func isFunctionKey(_ keyCode: UInt32) -> Bool {
        [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90].contains(keyCode)
    }
}

/// A shortcut macOS has switched on, read from `com.apple.symbolichotkeys`. The app never keeps its own list of
/// what macOS uses (same rule as the hot corner: the truth comes from the system).
public struct SystemShortcut: Equatable, Sendable {
    public var id: Int
    public var keyCode: UInt32
    public var flags: UInt32       // NSEvent modifier bits
    public var name: String
    public init(id: Int, keyCode: UInt32, flags: UInt32, name: String) { self.id = id; self.keyCode = keyCode; self.flags = flags; self.name = name }
}

public enum SystemShortcuts {
    public static let shiftFlag: UInt32 = 1 << 17, controlFlag: UInt32 = 1 << 18, optionFlag: UInt32 = 1 << 19, cmdFlag: UInt32 = 1 << 20
    public static let mask = shiftFlag | controlFlag | optionFlag | cmdFlag

    /// Only a few ids are named, from memory. Any other enabled shortcut is called "another macOS action".
    static let names: [Int: String] = [
        60: "the previous input source", 61: "the next input source", 64: "Spotlight", 65: "Finder search",
        32: "Mission Control", 33: "application windows", 28: "screenshots", 29: "screenshots", 30: "screenshots",
        31: "screenshots", 184: "screenshot options",
    ]

    /// `plist` is the value of `AppleSymbolicHotKeys`. Entries that are off, or have no key, are skipped.
    public static func parse(_ plist: [String: Any]) -> [SystemShortcut] {
        var out: [SystemShortcut] = []
        for (k, v) in plist {
            guard let id = Int(k), let e = v as? [String: Any], (e["enabled"] as? NSNumber)?.boolValue == true,
                  let value = e["value"] as? [String: Any], let p = value["parameters"] as? [Any], p.count >= 3,
                  let code = (p[1] as? NSNumber)?.uint32Value, let flags = (p[2] as? NSNumber)?.uint32Value, code != 65535 else { continue }
            out.append(SystemShortcut(id: id, keyCode: code, flags: flags & mask, name: names[id] ?? "another macOS action"))
        }
        return out.sorted { $0.id < $1.id }
    }
    static func flags(for modifiers: UInt32) -> UInt32 {
        (modifiers & Hotkey.control != 0 ? controlFlag : 0) | (modifiers & Hotkey.option != 0 ? optionFlag : 0)
            | (modifiers & Hotkey.shift != 0 ? shiftFlag : 0) | (modifiers & Hotkey.cmd != 0 ? cmdFlag : 0)
    }
    public static func conflict(for h: Hotkey, in list: [SystemShortcut]) -> SystemShortcut? {
        list.first { $0.keyCode == h.keyCode && $0.flags == flags(for: h.modifiers) }
    }
}

public enum HotkeyProblem: Equatable, Sendable {
    case needsModifier
    case macOS(String)
    case taken                       // another app holds it. Only known when registering.
    case failed(Int)

    public var message: String {
        switch self {
        case .needsModifier: return Words.hotkeyNeedsModifier
        case .macOS(let what): return Words.hotkeyMacOS(what)
        case .taken: return Words.hotkeyTaken
        case .failed: return Words.hotkeyFailed
        }
    }
}

public enum HotkeyRule {
    /// A global shortcut with only Command, Shift or nothing would take keys the app in front needs. F-keys are the
    /// one exception, because nothing types with them.
    public static func validate(_ h: Hotkey, system: [SystemShortcut]) -> HotkeyProblem? {
        let strong = h.modifiers & (Hotkey.control | Hotkey.option) != 0
        if !strong && !Hotkey.isFunctionKey(h.keyCode) { return .needsModifier }
        if let c = SystemShortcuts.conflict(for: h, in: system) { return .macOS(c.name) }
        return nil
    }
}
