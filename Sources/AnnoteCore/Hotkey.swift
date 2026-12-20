import CAnnoteCore
import Foundation

/// The save shortcut. Assignable by the user (PRD 5.1). Modifier bits are Carbon's, because the app registers
/// it with `RegisterEventHotKey`, which needs no Accessibility permission. The rules live in `annote_core::hotkey`.
public struct Hotkey: Equatable, Codable, Sendable {
    public static let cmd: UInt32 = annote_hotkey_constant("cmd")
    public static let shift: UInt32 = annote_hotkey_constant("shift")
    public static let option: UInt32 = annote_hotkey_constant("option")
    public static let control: UInt32 = annote_hotkey_constant("control")
    public static let spaceKeyCode: UInt32 = annote_hotkey_constant("space_key_code")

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
    public static let tappable: [(bit: UInt32, symbol: String)] = [control, option, shift, cmd].map {
        (bit: $0, symbol: RustBridge.takeStringOrEmpty(annote_hotkey_double_tap_symbol($0)))
    }
    public static func doubleTap(_ modifier: UInt32) -> Hotkey? {
        guard let symbol = RustBridge.takeString(annote_hotkey_double_tap_symbol(modifier)) else { return nil }
        return Hotkey(keyCode: 0, modifiers: modifier, key: symbol, doubleTap: true)
    }
    /// Carbon modifier bits from NSEvent or CGEvent flag bits (they are the same bits). The Fn, Caps Lock and device bits are dropped.
    public static func carbon(fromFlags raw: UInt) -> UInt32 {
        annote_hotkey_carbon_from_flags(UInt64(raw))
    }

    /// Modifier symbols in the order macOS shows them, then the key. Each is drawn as one key cap. A double tap is its symbol twice.
    public var caps: [String] {
        guard let json = RustBridge.takeString(annote_hotkey_caps_json(keyCode, modifiers, key, doubleTap)),
              let list = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String] else { return [] }
        return list
    }
    public var display: String {
        RustBridge.takeStringOrEmpty(annote_hotkey_display(keyCode, modifiers, key, doubleTap))
    }

    /// Names for keys that have no printable character. Printable keys are named by the caller from the event.
    public static func specialKeyName(_ keyCode: UInt32) -> String? {
        RustBridge.takeString(annote_hotkey_special_key_name(keyCode))
    }
    public static func isFunctionKey(_ keyCode: UInt32) -> Bool {
        annote_hotkey_is_function_key(keyCode)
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
    public static let shiftFlag: UInt32 = annote_hotkey_constant("shift_flag")
    public static let controlFlag: UInt32 = annote_hotkey_constant("control_flag")
    public static let optionFlag: UInt32 = annote_hotkey_constant("option_flag")
    public static let cmdFlag: UInt32 = annote_hotkey_constant("cmd_flag")
    public static let mask = shiftFlag | controlFlag | optionFlag | cmdFlag

    /// `plist` is the value of `AppleSymbolicHotKeys`. Entries that are off, or have no key, are skipped. The names and the rules are in Rust.
    public static func parse(_ plist: [String: Any]) -> [SystemShortcut] {
        guard JSONSerialization.isValidJSONObject(plist),
              let data = try? JSONSerialization.data(withJSONObject: plist),
              let text = String(data: data, encoding: .utf8),
              let json = RustBridge.takeString(annote_system_shortcuts_parse(text)),
              let list = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]] else { return [] }
        return list.compactMap { e in
            guard let id = (e["id"] as? NSNumber)?.intValue, let code = (e["keyCode"] as? NSNumber)?.uint32Value,
                  let flags = (e["flags"] as? NSNumber)?.uint32Value, let name = e["name"] as? String else { return nil }
            return SystemShortcut(id: id, keyCode: code, flags: flags, name: name)
        }
    }
    /// The list as the JSON `annote_system_shortcuts_parse` answers, which the conflict and validate rules take.
    fileprivate static func json(_ list: [SystemShortcut]) -> String {
        let items: [[String: Any]] = list.map { ["id": $0.id, "keyCode": Int($0.keyCode), "flags": Int($0.flags), "name": $0.name] }
        guard let data = try? JSONSerialization.data(withJSONObject: items), let text = String(data: data, encoding: .utf8) else { return "[]" }
        return text
    }
    public static func conflict(for h: Hotkey, in list: [SystemShortcut]) -> SystemShortcut? {
        let i = annote_system_shortcuts_conflict(h.keyCode, h.modifiers, json(list))
        return i >= 0 && Int(i) < list.count ? list[Int(i)] : nil
    }
}

public enum HotkeyProblem: Equatable, Sendable {
    case needsModifier
    case macOS(String)
    case taken                       // another app holds it. Only known when registering.
    case failed(Int)

    /// The shape the Rust rules take: a kind (0 needs a modifier, 1 macOS holds it, 2 another app holds it, 3 registering failed),
    /// what macOS uses it for, and the code.
    var parts: (kind: Int32, what: String, code: Int64) {
        switch self {
        case .needsModifier: return (0, "", 0)
        case .macOS(let what): return (1, what, 0)
        case .taken: return (2, "", 0)
        case .failed(let code): return (3, "", Int64(code))
        }
    }

    public var message: String {
        let p = parts
        return RustBridge.takeStringOrEmpty(annote_hotkey_problem_message(p.kind, p.what, p.code))
    }

    /// Names the problem for the notice the person closed, so a closed notice stays closed at the next launch. The code in `failed` is dropped:
    /// the same failure with another number is the same notice.
    public var key: String {
        let p = parts
        return RustBridge.takeStringOrEmpty(annote_hotkey_problem_key(p.kind, p.what, p.code))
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
    public static let keyboardPane = RustBridge.takeStringOrEmpty(annote_settings_page_keyboard_pane())

    /// The section for what macOS uses the shortcut for (`annote_core::hotkey` names). Spotlight has its own. Every other shortcut, including
    /// the input source ones, Mission Control and screenshots, is listed under Keyboard Shortcuts.
    public static func section(forMacOSAction name: String) -> String {
        RustBridge.takeStringOrEmpty(annote_settings_page_section(name))
    }

    /// The link to open for this problem, or nil when there is no page: another app holds it, or the shortcut itself is not allowed.
    public static func link(for p: HotkeyProblem) -> String? {
        let q = p.parts
        return RustBridge.takeString(annote_settings_page_link(q.kind, q.what, q.code))
    }
    /// The same pane with no section. Tried when the section link cannot be opened.
    public static var fallback: String { RustBridge.takeStringOrEmpty(annote_settings_page_fallback()) }
}

public enum HotkeyRule {
    /// A global shortcut with only Command, Shift or nothing would take keys the app in front needs. F-keys are the
    /// one exception, because nothing types with them.
    /// A double tap needs none of that: it ends at the second release, and a key or a click in between cancels it (`DoubleTap`), so it never
    /// takes a key someone types with. macOS has no shortcut of this shape to clash with (UNVERIFIED: Dictation can be set to a double press).
    public static func validate(_ h: Hotkey, system: [SystemShortcut]) -> HotkeyProblem? {
        guard let json = RustBridge.takeString(annote_hotkey_validate(h.keyCode, h.modifiers, h.key, h.doubleTap, SystemShortcuts.json(system))),
              let o = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let kind = (o["kind"] as? NSNumber)?.intValue else { return nil }
        switch kind {
        case 0: return .needsModifier
        case 1: return .macOS(o["what"] as? String ?? "")
        case 2: return .taken
        default: return .failed((o["code"] as? NSNumber)?.intValue ?? 0)
        }
    }
}
