//! The save shortcut and the rule that checks it (`Hotkey.swift`).
//!
//! Modifier bits are Carbon's (command 0x100, shift 0x200, option 0x800, control 0x1000) so a stored shortcut loads on
//! both platforms. Key codes are macOS virtual key codes. What the OS holds (`SystemShortcut`) comes in as an argument.

use crate::json::{self, Value};
use crate::words;
use std::collections::BTreeMap;

pub const CMD: u32 = 0x100;
pub const SHIFT: u32 = 0x200;
pub const OPTION: u32 = 0x800;
pub const CONTROL: u32 = 0x1000;
pub const SPACE_KEY_CODE: u32 = 49;

/// The four modifiers that can be tapped twice, with the symbol each is drawn as.
pub const TAPPABLE: [(u32, &str); 4] = [(CONTROL, "⌃"), (OPTION, "⌥"), (SHIFT, "⇧"), (CMD, "⌘")];

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Hotkey {
    pub key_code: u32,
    pub modifiers: u32,
    /// What the key is called: "Space", "K", "F5". For a double tap, the modifier's own symbol.
    pub key: String,
    pub double_tap: bool,
}

impl Default for Hotkey {
    fn default() -> Self {
        Hotkey { key_code: SPACE_KEY_CODE, modifiers: CONTROL | OPTION, key: "Space".into(), double_tap: false }
    }
}

impl Hotkey {
    pub fn new(key_code: u32, modifiers: u32, key: &str) -> Hotkey {
        Hotkey { key_code, modifiers, key: key.into(), double_tap: false }
    }

    /// A modifier tapped twice, or None when `modifier` is not exactly one of the four.
    pub fn double_tap(modifier: u32) -> Option<Hotkey> {
        let (bit, symbol) = TAPPABLE.iter().find(|(b, _)| *b == modifier)?;
        Some(Hotkey { key_code: 0, modifiers: *bit, key: (*symbol).into(), double_tap: true })
    }

    /// Modifier symbols in the order macOS shows them, then the key. A double tap is its symbol twice.
    pub fn caps(&self) -> Vec<String> {
        if self.double_tap {
            return vec![self.key.clone(), self.key.clone()];
        }
        let mut c: Vec<String> = TAPPABLE.iter().filter(|(b, _)| self.modifiers & b != 0).map(|(_, s)| (*s).to_string()).collect();
        c.push(self.key.clone());
        c
    }

    pub fn display(&self) -> String {
        self.caps().concat()
    }

    /// Names for keys that have no printable character.
    pub fn special_key_name(key_code: u32) -> Option<&'static str> {
        Some(match key_code {
            49 => "Space", 36 => "Return", 48 => "Tab", 51 => "Delete", 117 => "Forward Delete", 53 => "Esc",
            123 => "Left", 124 => "Right", 125 => "Down", 126 => "Up", 115 => "Home", 119 => "End",
            116 => "Page Up", 121 => "Page Down",
            122 => "F1", 120 => "F2", 99 => "F3", 118 => "F4", 96 => "F5", 97 => "F6", 98 => "F7", 100 => "F8",
            101 => "F9", 109 => "F10", 103 => "F11", 111 => "F12", 105 => "F13", 107 => "F14", 113 => "F15",
            106 => "F16", 64 => "F17", 79 => "F18", 80 => "F19", 90 => "F20",
            _ => return None,
        })
    }

    pub fn is_function_key(key_code: u32) -> bool {
        [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90].contains(&key_code)
    }

    /// Carbon modifier bits from NSEvent or CGEvent flag bits. The Fn, Caps Lock and device bits are dropped. (macOS only.)
    pub fn carbon_from_flags(raw: u64) -> u32 {
        let has = |f: u32| raw & u64::from(f) != 0;
        (if has(SystemShortcuts::CONTROL_FLAG) { CONTROL } else { 0 })
            | (if has(SystemShortcuts::OPTION_FLAG) { OPTION } else { 0 })
            | (if has(SystemShortcuts::SHIFT_FLAG) { SHIFT } else { 0 })
            | (if has(SystemShortcuts::CMD_FLAG) { CMD } else { 0 })
    }

    /// The stored form, as Swift's `JSONEncoder` with sorted keys writes it.
    pub fn to_json(&self) -> String {
        format!(
            "{{\"doubleTap\":{},\"key\":{},\"keyCode\":{},\"modifiers\":{}}}",
            self.double_tap,
            json::string(&self.key),
            self.key_code,
            self.modifiers
        )
    }

    /// A saved shortcut read back. None means unreadable: the caller uses the default. A shortcut saved by an older
    /// version has no `doubleTap` and still loads. Types are strict, as `JSONDecoder` is.
    pub fn from_json(text: &str) -> Option<Hotkey> {
        let v = json::parse(text)?;
        let o = v.as_object()?;
        let uint = |k: &str| -> Option<u32> {
            match o.get(k)? {
                Value::Int(n) => u32::try_from(*n).ok(),
                Value::Float(f) if f.fract() == 0.0 && *f >= 0.0 && *f <= f64::from(u32::MAX) => Some(*f as u32),
                _ => None,
            }
        };
        let key = o.get("key")?.as_str()?.to_string();
        let double_tap = match o.get("doubleTap") {
            None | Some(Value::Null) => false,
            Some(Value::Bool(b)) => *b,
            Some(_) => return None,
        };
        Some(Hotkey { key_code: uint("keyCode")?, modifiers: uint("modifiers")?, key, double_tap })
    }
}

/// A shortcut macOS has switched on. `flags` are NSEvent modifier bits.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SystemShortcut {
    pub id: i64,
    pub key_code: u32,
    pub flags: u32,
    pub name: String,
}

pub struct SystemShortcuts;

impl SystemShortcuts {
    pub const SHIFT_FLAG: u32 = 1 << 17;
    pub const CONTROL_FLAG: u32 = 1 << 18;
    pub const OPTION_FLAG: u32 = 1 << 19;
    pub const CMD_FLAG: u32 = 1 << 20;
    pub const MASK: u32 = Self::SHIFT_FLAG | Self::CONTROL_FLAG | Self::OPTION_FLAG | Self::CMD_FLAG;

    fn name(id: i64) -> &'static str {
        match id {
            60 => "the previous input source",
            61 => "the next input source",
            64 => "Spotlight",
            65 => "Finder search",
            32 => "Mission Control",
            33 => "application windows",
            28..=31 => "screenshots",
            184 => "screenshot options",
            _ => "another macOS action",
        }
    }

    /// `plist` is the value of `AppleSymbolicHotKeys` as JSON. Entries that are off, or have no key, are skipped. (macOS only.)
    pub fn parse(plist: &BTreeMap<String, Value>) -> Vec<SystemShortcut> {
        let mut out = Vec::new();
        for (k, v) in plist {
            let Ok(id) = k.parse::<i64>() else { continue };
            let Some(e) = v.as_object() else { continue };
            // `(e["enabled"] as? NSNumber)?.boolValue == true`: a bool, or any non-zero number.
            let on = match e.get("enabled") {
                Some(Value::Bool(b)) => *b,
                Some(Value::Int(n)) => *n != 0,
                Some(Value::Float(f)) => *f != 0.0,
                _ => false,
            };
            if !on {
                continue;
            }
            let Some(Value::Array(p)) = e.get("value").and_then(Value::as_object).and_then(|v| v.get("parameters")) else { continue };
            if p.len() < 3 {
                continue;
            }
            let (Some(code), Some(flags)) = (p[1].as_int().and_then(|n| u32::try_from(n).ok()), p[2].as_int().and_then(|n| u32::try_from(n).ok())) else {
                continue;
            };
            if code == 65535 {
                continue;
            }
            out.push(SystemShortcut { id, key_code: code, flags: flags & Self::MASK, name: Self::name(id).into() });
        }
        out.sort_by_key(|s| s.id);
        out
    }

    fn flags(modifiers: u32) -> u32 {
        let has = |m: u32| modifiers & m != 0;
        (if has(CONTROL) { Self::CONTROL_FLAG } else { 0 })
            | (if has(OPTION) { Self::OPTION_FLAG } else { 0 })
            | (if has(SHIFT) { Self::SHIFT_FLAG } else { 0 })
            | (if has(CMD) { Self::CMD_FLAG } else { 0 })
    }

    pub fn conflict<'a>(h: &Hotkey, list: &'a [SystemShortcut]) -> Option<&'a SystemShortcut> {
        list.iter().find(|s| s.key_code == h.key_code && s.flags == Self::flags(h.modifiers))
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum HotkeyProblem {
    NeedsModifier,
    MacOs(String),
    /// Another app holds it. Only known when registering.
    Taken,
    Failed(i64),
}

impl HotkeyProblem {
    pub fn message(&self) -> String {
        match self {
            HotkeyProblem::NeedsModifier => words::HOTKEY_NEEDS_MODIFIER.to_string(),
            HotkeyProblem::MacOs(what) => words::hotkey_macos(what),
            HotkeyProblem::Taken => words::HOTKEY_TAKEN.to_string(),
            HotkeyProblem::Failed(_) => words::HOTKEY_FAILED.to_string(),
        }
    }

    /// Names the problem for the notice the person closed. The code in `Failed` is dropped.
    pub fn key(&self) -> String {
        match self {
            HotkeyProblem::NeedsModifier => "needsModifier".into(),
            HotkeyProblem::MacOs(what) => format!("macOS:{what}"),
            HotkeyProblem::Taken => "taken".into(),
            HotkeyProblem::Failed(_) => "failed".into(),
        }
    }
}

/// Where in System Settings a shortcut macOS holds is turned off. macOS only.
pub struct SystemSettingsPage;

impl SystemSettingsPage {
    pub const KEYBOARD_PANE: &'static str = "com.apple.Keyboard-Settings.extension";

    pub fn section(for_macos_action: &str) -> &'static str {
        if for_macos_action == "Spotlight" || for_macos_action == "Finder search" { "Spotlight" } else { "Shortcuts" }
    }

    pub fn link(p: &HotkeyProblem) -> Option<String> {
        match p {
            HotkeyProblem::MacOs(action) => Some(format!("x-apple.systempreferences:{}?{}", Self::KEYBOARD_PANE, Self::section(action))),
            _ => None,
        }
    }

    pub fn fallback() -> String {
        format!("x-apple.systempreferences:{}", Self::KEYBOARD_PANE)
    }
}

/// A global shortcut with only Command, Shift or nothing would take keys the app in front needs. F-keys are the one
/// exception. A double tap needs none of that, but must be exactly one of the four modifiers.
pub fn validate(h: &Hotkey, system: &[SystemShortcut]) -> Option<HotkeyProblem> {
    if h.double_tap {
        return if TAPPABLE.iter().any(|(b, _)| *b == h.modifiers) { None } else { Some(HotkeyProblem::NeedsModifier) };
    }
    let strong = h.modifiers & (CONTROL | OPTION) != 0;
    if !strong && !Hotkey::is_function_key(h.key_code) {
        return Some(HotkeyProblem::NeedsModifier);
    }
    SystemShortcuts::conflict(h, system).map(|c| HotkeyProblem::MacOs(c.name.clone()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::Value as J;

    fn hk(v: &J) -> Hotkey {
        Hotkey {
            key_code: v["keyCode"].as_u64().unwrap() as u32,
            modifiers: v["modifiers"].as_u64().unwrap() as u32,
            key: v["key"].as_str().unwrap().into(),
            double_tap: v["doubleTap"].as_bool().unwrap(),
        }
    }

    fn sys(v: &J) -> Vec<SystemShortcut> {
        v.as_array()
            .unwrap()
            .iter()
            .map(|s| SystemShortcut {
                id: s["id"].as_i64().unwrap(),
                key_code: s["keyCode"].as_u64().unwrap() as u32,
                flags: s["flags"].as_u64().unwrap() as u32,
                name: s["name"].as_str().unwrap().into(),
            })
            .collect()
    }

    #[test]
    fn validate_cases() {
        let cs = cases("hotkey/validate.json");
        assert!(!cs.is_empty());
        for c in cs {
            let n = name(&c);
            let h = hk(&c["input"]["hotkey"]);
            let s = sys(&c["input"]["system"]);
            let e = &c["expected"];
            let p = validate(&h, &s);
            let caps: Vec<String> = e["caps"].as_array().unwrap().iter().map(|x| x.as_str().unwrap().into()).collect();
            assert_eq!(h.caps(), caps, "{n}");
            assert_eq!(h.display(), e["display"].as_str().unwrap(), "{n}");
            assert_eq!(p.as_ref().map(HotkeyProblem::key), e["key"].as_str().map(String::from), "{n}");
            assert_eq!(p.as_ref().map(HotkeyProblem::message), e["message"].as_str().map(String::from), "{n}");
            let dbg = p.as_ref().map(|p| match p {
                HotkeyProblem::NeedsModifier => "needsModifier".to_string(),
                HotkeyProblem::MacOs(w) => format!("macOS(\"{w}\")"),
                HotkeyProblem::Taken => "taken".into(),
                HotkeyProblem::Failed(n) => format!("failed({n})"),
            });
            assert_eq!(dbg, e["problem"].as_str().map(String::from), "{n}");
            assert_eq!(p.as_ref().and_then(SystemSettingsPage::link), e["settingsLink"].as_str().map(String::from), "{n}");
        }
    }

    #[test]
    fn problem_keys_and_messages() {
        assert_eq!(HotkeyProblem::Failed(1).key(), HotkeyProblem::Failed(2).key());
        assert_eq!(HotkeyProblem::Taken.message(), words::HOTKEY_TAKEN);
        assert_eq!(HotkeyProblem::Failed(7).message(), words::HOTKEY_FAILED);
        assert_eq!(SystemSettingsPage::fallback(), "x-apple.systempreferences:com.apple.Keyboard-Settings.extension");
        assert_eq!(SystemSettingsPage::section("Finder search"), "Spotlight");
    }

    #[test]
    fn key_names() {
        for c in cases("hotkey/key-names.json") {
            let code = c["input"]["keyCode"].as_u64().unwrap() as u32;
            let e = &c["expected"];
            assert_eq!(Hotkey::special_key_name(code), e["name"].as_str(), "{}", name(&c));
            assert_eq!(Hotkey::is_function_key(code), e["isFunctionKey"].as_bool().unwrap(), "{}", name(&c));
        }
    }

    #[test]
    fn stored() {
        let f = load("hotkey/stored.json");
        for c in f["cases"].as_array().unwrap() {
            let got = Hotkey::from_json(c["input"]["json"].as_str().unwrap());
            let e = &c["expected"];
            assert_eq!(got, if e.is_null() { None } else { Some(hk(e)) }, "{}", name(c));
        }
        let enc: Vec<&str> = f["encoded"].as_array().unwrap().iter().map(|s| s.as_str().unwrap()).collect();
        assert_eq!(Hotkey::default().to_json(), enc[0]);
        assert_eq!(Hotkey::double_tap(CMD).unwrap().to_json(), enc[1]);
        assert_eq!(Hotkey::double_tap(CMD | SHIFT), None);
        assert_eq!(Hotkey::from_json(&Hotkey::default().to_json()), Some(Hotkey::default()));
    }

    #[test]
    fn carbon_from_flags() {
        for c in cases("hotkey/carbon-from-flags.json") {
            let raw = c["input"]["flags"].as_u64().unwrap();
            assert_eq!(u64::from(Hotkey::carbon_from_flags(raw)), c["expected"].as_u64().unwrap(), "{}", name(&c));
        }
    }

    #[test]
    fn system_shortcuts_parse() {
        let f = load("hotkey/system-shortcuts-parse.json");
        let plist = json::parse(&f["input"].to_string()).unwrap();
        let got = SystemShortcuts::parse(plist.as_object().unwrap());
        assert_eq!(got, sys(&f["expected"]));
    }
}
