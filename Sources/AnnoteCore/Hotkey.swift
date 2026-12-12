import Foundation

/// The save shortcut. Assignable by the user (PRD 5.1). Modifier bits are Carbon's, because the app registers
/// it with `RegisterEventHotKey`, which needs no Accessibility permission.
public struct Hotkey: Equatable, Codable, Sendable {
    public static let cmd: UInt32 = 0x100, shift: UInt32 = 0x200, option: UInt32 = 0x800, control: UInt32 = 0x1000
    public static let spaceKeyCode: UInt32 = 49

    public var keyCode: UInt32
    public var modifiers: UInt32
    public var key: String          // what the key is called: "Space", "K", "F5". For a double tap, the modifier's own symbol.
    /// A modifier tapped twice (owner, 2026-12-12: "remapping to, for example, double-command press"). `modifiers` is that one modifier,
    /// `keyCode` is 0 and `key` is its symbol. Carbon cannot register it, so it is watched by `ModifierTapRegistrar`.
    public var doubleTap: Bool

    public init(keyCode: UInt32, modifiers: UInt32, key: String, doubleTap: Bool = false) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.key = key; self.doubleTap = doubleTap
    }

    /// A shortcut saved by an older version has no `doubleTap`, and must still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try c.decode(UInt32.self, forKey: .keyCode); modifiers = try c.decode(UInt32.self, forKey: .modifiers)
        key = try c.decode(String.self, forKey: .key); doubleTap = try c.decodeIfPresent(Bool.self, forKey: .doubleTap) ?? false
    }

    public static let `default` = Hotkey(keyCode: spaceKeyCode, modifiers: control | option, key: "Space")

    /// The four modifiers that can be tapped twice, with the symbol each is drawn as.
    public static let tappable: [(bit: UInt32, symbol: String)] = [(control, "⌃"), (option, "⌥"), (shift, "⇧"), (cmd, "⌘")]
    public static func doubleTap(_ modifier: UInt32) -> Hotkey? {
        guard let m = tappable.first(where: { $0.bit == modifier }) else { return nil }
        return Hotkey(keyCode: 0, modifiers: m.bit, key: m.symbol, doubleTap: true)
    }
    /// Carbon modifier bits from NSEvent or CGEvent flag bits (they are the same bits). The Fn, Caps Lock and device bits are dropped.
    public static func carbon(fromFlags raw: UInt) -> UInt32 {
        (raw & UInt(SystemShortcuts.controlFlag) != 0 ? control : 0) | (raw & UInt(SystemShortcuts.optionFlag) != 0 ? option : 0)
            | (raw & UInt(SystemShortcuts.shiftFlag) != 0 ? shift : 0) | (raw & UInt(SystemShortcuts.cmdFlag) != 0 ? cmd : 0)
    }

    /// Modifier symbols in the order macOS shows them, then the key. Each is drawn as one key cap. A double tap is its symbol twice.
    public var caps: [String] {
        if doubleTap { return [key, key] }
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

    /// Names the problem for the notice the person closed, so a closed notice stays closed at the next launch. The code in `failed` is dropped:
    /// the same failure with another number is the same notice.
    public var key: String {
        switch self {
        case .needsModifier: return "needsModifier"
        case .macOS(let what): return "macOS:\(what)"
        case .taken: return "taken"
        case .failed: return "failed"
        }
    }
}

/// Where in System Settings a shortcut macOS holds is turned off (owner, 2026-12-12: "change an assigned hotkey ... create a shortcut to the
/// corresponding macOS settings"). Only a shortcut macOS holds has such a page: one taken by another app is changed in that app.
///
/// The names come from this Mac's own Keyboard settings extension (`com.apple.Keyboard-Settings.extension`, whose `Keyboard.searchTerms`
/// lists the sections `Shortcuts`, `InputSources`, `Spotlight`, `Services`, `FunctionKeys`, `Dictation`). CHECKED: that those names exist.
/// UNVERIFIED: that `x-apple.systempreferences:<pane>?<section>` lands on that section. `open` returned 0, but this shell has no window
/// server session to see what opened. That is why `fallback` exists: the pane without a section, which is the Keyboard page itself.
public enum SystemSettingsPage {
    public static let keyboardPane = "com.apple.Keyboard-Settings.extension"

    /// The section for what macOS uses the shortcut for (`SystemShortcuts.names`). Spotlight has its own. Every other shortcut, including
    /// the input source ones, Mission Control and screenshots, is listed under Keyboard Shortcuts.
    public static func section(forMacOSAction name: String) -> String {
        name == "Spotlight" || name == "Finder search" ? "Spotlight" : "Shortcuts"
    }

    /// The link to open for this problem, or nil when there is no page: another app holds it, or the shortcut itself is not allowed.
    public static func link(for p: HotkeyProblem) -> String? {
        guard case .macOS(let action) = p else { return nil }
        return "x-apple.systempreferences:\(keyboardPane)?\(section(forMacOSAction: action))"
    }
    /// The same pane with no section. Tried when the section link cannot be opened.
    public static var fallback: String { "x-apple.systempreferences:\(keyboardPane)" }
}

public enum HotkeyRule {
    /// A global shortcut with only Command, Shift or nothing would take keys the app in front needs. F-keys are the
    /// one exception, because nothing types with them.
    /// A double tap needs none of that: it ends at the second release, and a key or a click in between cancels it (`DoubleTap`), so it never
    /// takes a key someone types with. macOS has no shortcut of this shape to clash with (UNVERIFIED: Dictation can be set to a double press).
    public static func validate(_ h: Hotkey, system: [SystemShortcut]) -> HotkeyProblem? {
        if h.doubleTap { return Hotkey.tappable.contains { $0.bit == h.modifiers } ? nil : .needsModifier }
        let strong = h.modifiers & (Hotkey.control | Hotkey.option) != 0
        if !strong && !Hotkey.isFunctionKey(h.keyCode) { return .needsModifier }
        if let c = SystemShortcuts.conflict(for: h, in: system) { return .macOS(c.name) }
        return nil
    }
}
