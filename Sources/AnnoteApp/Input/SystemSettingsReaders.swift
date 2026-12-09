import Foundation
import Carbon.HIToolbox
import AnnoteCore

/// Reads the shortcuts macOS has switched ON right now, defaults included.
/// The plist `AppleSymbolicHotKeys` only holds what the user CHANGED, so on a stock Mac it lists none of Spotlight, Mission Control or the
/// input source shortcuts. `CopySymbolicHotKeys` (Carbon, no permission) returns the effective list: on this Mac 173 enabled against 0 from the plist.
/// Its modifier bits are Carbon's, which is what `Hotkey` uses. The Fn bit (0x20000) is set on arrow and F keys and is not part of a user's combination.
/// It cannot say WHICH action an entry is, so the plist is read for names where it has the same key and modifiers, and the rest are
/// called "another macOS action". ASSUMED: that the same API and keys work on other macOS versions. Not run elsewhere.
@MainActor public final class SymbolicHotkeysReader: SystemShortcutReader {
    public init() {}

    public func read() -> [SystemShortcut] {
        let named = SystemShortcuts.parse(Self.rawPlist())
        var out: [SystemShortcut] = []
        var seen = Set<String>()
        var arr: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&arr) == noErr, let list = arr?.takeRetainedValue() as? [[String: Any]] {
            for e in list {
                guard (e[kHISymbolicHotKeyEnabled as String] as? NSNumber)?.boolValue == true,
                      let code = (e[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value, code != 65535,
                      let mods = (e[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value else { continue }
                let carbon = mods & (Hotkey.control | Hotkey.option | Hotkey.shift | Hotkey.cmd)
                let flags = Self.flags(fromCarbon: carbon)
                guard seen.insert("\(code)/\(flags)").inserted else { continue }
                let name = named.first { $0.keyCode == code && $0.flags == flags }?.name ?? "another macOS action"
                out.append(SystemShortcut(id: out.count, keyCode: code, flags: flags, name: name))
            }
        }
        // If the Carbon call fails, fall back to what the plist knows rather than to nothing.
        return out.isEmpty ? named : out
    }

    /// Carbon modifier bits to the NSEvent bits `SystemShortcut.flags` uses.
    public static func flags(fromCarbon m: UInt32) -> UInt32 {
        (m & Hotkey.control != 0 ? SystemShortcuts.controlFlag : 0) | (m & Hotkey.option != 0 ? SystemShortcuts.optionFlag : 0)
            | (m & Hotkey.shift != 0 ? SystemShortcuts.shiftFlag : 0) | (m & Hotkey.cmd != 0 ? SystemShortcuts.cmdFlag : 0)
    }

    /// The raw plist. Empty when the key is missing, which parses to no shortcuts.
    static func rawPlist() -> [String: Any] {
        let domain = "com.apple.symbolichotkeys" as CFString
        CFPreferencesAppSynchronize(domain)
        guard let v = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, domain) as? [String: Any] else { return [:] }
        return v
    }
}

/// Reads the four Hot Corner settings from the Dock's preferences: `wvous-<tl|tr|bl|br>-corner`.
/// A corner that macOS has never set has no key, so it is missing from the result (the rule reads that as free).
@MainActor public final class DockCornerReader: CornerReader {
    /// A corner with a modifier key held is a different action from the plain one. It is reported as taken, with this value.
    /// `HotCornerRule` does not know it, so it says "another action".
    public static let modifierTakenValue = 1000

    public init() {}

    public func read() -> [Corner: Int] {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        var out: [Corner: Int] = [:]
        for c in Corner.allCases {
            let raw = Self.raw(c)
            guard let action = raw.action else { continue }
            // A modifier on a corner that does nothing changes nothing, so it does not make the corner taken.
            let hasAction = action != 0 && action != 1
            out[c] = hasAction && (raw.modifier ?? 0) != 0 ? Self.modifierTakenValue : action
        }
        return out
    }

    /// The two numbers as macOS stores them. Used by `read()` and by the diagnostics.
    static func raw(_ c: Corner) -> (action: Int?, modifier: Int?) {
        let domain = "com.apple.dock" as CFString
        func int(_ key: String) -> Int? { (CFPreferencesCopyAppValue(key as CFString, domain) as? NSNumber)?.intValue }
        return (int(c.defaultsKey), int("wvous-\(c.rawValue)-modifier"))
    }
}
