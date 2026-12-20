//! Timing and keyboard rules from AGENTS.md "Interaction model" and "Hot corner" (`NoteRules.swift`).

use crate::text::trim_ws;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CloseMode {
    Save,
    Skip,
    Idle,
}

/// An empty card hands the keyboard back after this long.
pub const IDLE_SECONDS: f64 = 8.0;
/// After the pointer leaves an empty card.
pub const HOVER_REARM_SECONDS: f64 = 3.0;
/// The pointer must rest in the corner this long.
pub const CORNER_DWELL: f64 = 0.4;
pub const CORNER_COOLDOWN: f64 = 1.5;
/// A corner trigger never takes the keyboard from someone who typed this recently.
pub const TYPING_WINDOW: f64 = 2.0;
pub const TOAST_SECONDS: f64 = 1.6;
pub const ERROR_SECONDS: f64 = 7.0;
/// How long a delete can be undone.
pub const UNDO_SECONDS: f64 = 6.0;
/// Autohide: the pointer rests in the top zone this long before the hidden island shows...
pub const REVEAL_DWELL: f64 = 0.3;
/// ...and stays away this long before it hides again.
pub const REVEAL_HIDE_DELAY: f64 = 0.6;

/// Return, clicking away and the hotkey keep the text. Esc drops it. An empty note changes nothing.
/// None means "leave the note as it is".
pub fn note_to_store(mode: CloseMode, draft: &str) -> Option<String> {
    let t = trim_ws(draft);
    if mode == CloseMode::Skip || t.is_empty() { None } else { Some(t.to_string()) }
}

/// A card with text never closes by itself.
pub fn should_idle_close(draft: &str, pointer_inside: bool) -> bool {
    trim_ws(draft).is_empty() && !pointer_inside
}

pub fn corner_takes_keyboard(seconds_since_key: f64) -> bool {
    seconds_since_key >= TYPING_WINDOW
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;

    #[test]
    fn constants() {
        let f = load("note-rules/constants.json");
        let want = |k: &str| f[k].as_f64().unwrap_or_else(|| panic!("{k}"));
        assert_eq!(f.as_object().unwrap().len(), 10);
        assert_eq!(IDLE_SECONDS, want("idleSeconds"));
        assert_eq!(HOVER_REARM_SECONDS, want("hoverRearmSeconds"));
        assert_eq!(CORNER_DWELL, want("cornerDwell"));
        assert_eq!(CORNER_COOLDOWN, want("cornerCooldown"));
        assert_eq!(TYPING_WINDOW, want("typingWindow"));
        assert_eq!(TOAST_SECONDS, want("toastSeconds"));
        assert_eq!(ERROR_SECONDS, want("errorSeconds"));
        assert_eq!(UNDO_SECONDS, want("undoSeconds"));
        assert_eq!(REVEAL_DWELL, want("revealDwell"));
        assert_eq!(REVEAL_HIDE_DELAY, want("revealHideDelay"));
    }

    #[test]
    fn note_to_store_cases() {
        let cs = cases("note-rules/note-to-store.json");
        assert!(!cs.is_empty());
        for c in cs {
            let mode = match c["input"]["mode"].as_str().unwrap() {
                "save" => CloseMode::Save,
                "skip" => CloseMode::Skip,
                "idle" => CloseMode::Idle,
                m => panic!("mode {m}"),
            };
            let got = note_to_store(mode, c["input"]["draft"].as_str().unwrap());
            assert_eq!(got.as_deref(), c["expected"].as_str(), "{}", name(&c));
        }
    }

    #[test]
    fn idle_close_cases() {
        let cs = cases("note-rules/idle-close.json");
        assert!(!cs.is_empty());
        for c in cs {
            let i = &c["input"];
            let got = should_idle_close(i["draft"].as_str().unwrap(), i["pointerInside"].as_bool().unwrap());
            assert_eq!(got, c["expected"].as_bool().unwrap(), "{}", name(&c));
        }
    }

    #[test]
    fn corner_takes_keyboard_cases() {
        let cs = cases("note-rules/corner-takes-keyboard.json");
        assert!(!cs.is_empty());
        for c in cs {
            let got = corner_takes_keyboard(c["input"]["secondsSinceKey"].as_f64().unwrap());
            assert_eq!(got, c["expected"].as_bool().unwrap(), "{}", name(&c));
        }
    }
}
