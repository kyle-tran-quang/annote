//! AREA: settings. Owner: the settings agent. The save shortcut, the hot corner, display, pause, notch gestures, the nudge, preferences.
//! Ported from `AppModel.swift` lines 66 to 88 (hotkey notice), 106 to 171 (state, init), 207 to 250 (setters, nudge), 328 to 363 (system, hotkey, corner).
//!
//! The fields below are the ones other areas read. Add more as needed, but do not rename or remove these.
//! Preference keys are the Mac app's (`hotkey`, `display`, `paused`, `notchGestures`, `hideIdleIsland`, `nudge`, `nudgeState`,
//! `corner`, `active`, `hotkeyNoticeClosed`, `screenAskedVersion`) so the names agree, but the values are the Windows app's own.

use std::collections::BTreeMap;

use annote_core::hot_corner::{self, Corner, CornerStatus};
use annote_core::hotkey::{self, Hotkey, HotkeyProblem, SystemShortcut};
use annote_core::json::{self, Value};
use annote_core::nudge;

use super::api::*;
use super::model::AppModel;
use super::services::Store;
use super::types::*;

const KEY_HOTKEY: &str = "hotkey";
const KEY_DISPLAY: &str = "display";
const KEY_PAUSED: &str = "paused";
const KEY_NOTCH_GESTURES: &str = "notchGestures";
const KEY_HIDE_IDLE: &str = "hideIdleIsland";
const KEY_NUDGE: &str = "nudge";
const KEY_NUDGE_STATE: &str = "nudgeState";
const KEY_CORNER: &str = "corner";
const KEY_NOTICE_CLOSED: &str = "hotkeyNoticeClosed";

/// The Mac modifier symbols the core draws, as Windows names them. Core stays as it is so the Mac app reads the same fixtures.
fn win_cap(cap: &str) -> String {
    match cap {
        "⌃" => "Ctrl",
        "⌥" => "Alt",
        "⇧" => "Shift",
        "⌘" => "Win",
        other => other,
    }
    .to_string()
}

/// The key caps of a shortcut with Windows names: Ctrl, Alt, Shift, Win.
pub fn win_caps(h: &Hotkey) -> Vec<String> {
    h.caps().iter().map(|c| win_cap(c)).collect()
}

/// A shortcut as one line: "Ctrl+Alt+Space".
pub fn win_display(h: &Hotkey) -> String {
    win_caps(h).join("+")
}

/// The words for a shortcut problem, with Windows key names.
pub fn win_problem_message(p: &HotkeyProblem) -> String {
    match p {
        HotkeyProblem::NeedsModifier => "Add Ctrl or Alt to the shortcut. Plain keys would block typing in other apps.".to_string(),
        other => other.message(),
    }
}

/// One minute between checks of the nudge.
const NUDGE_TICK_SECONDS: f64 = 60.0;

pub struct SettingsState {
    pub hotkey: Hotkey,
    pub hotkey_problem: Option<HotkeyProblem>,
    /// The problem the shortcut notice window shows. Stays until the person closes it or the problem goes away.
    pub hotkey_notice: Option<HotkeyProblem>,
    pub corner: Option<Corner>,
    pub corner_statuses: Vec<CornerStatus>,
    pub display: DisplayStyle,
    pub paused: bool,
    pub notch_gestures: bool,
    pub hide_when_idle: bool,
    pub nudge_on: bool,
    pub nudge_state: nudge::State,
    pub system_list: Vec<SystemShortcut>,
}

impl SettingsState {
    /// Reads the preferences. A missing or unreadable value takes the default the Mac app has.
    pub fn load(store: &dyn Store) -> SettingsState {
        SettingsState {
            hotkey: store.get(KEY_HOTKEY).and_then(|t| Hotkey::from_json(&t)).unwrap_or_default(),
            hotkey_problem: None,
            hotkey_notice: None,
            corner: store.get(KEY_CORNER).and_then(|c| Corner::from_raw(&c)),
            corner_statuses: vec![],
            display: store.get(KEY_DISPLAY).and_then(|d| DisplayStyle::from_raw(&d)).unwrap_or_default(),
            paused: store.get_bool(KEY_PAUSED).unwrap_or(false),
            notch_gestures: store.get_bool(KEY_NOTCH_GESTURES).unwrap_or(true),
            hide_when_idle: store.get_bool(KEY_HIDE_IDLE).unwrap_or(true),
            nudge_on: store.get_bool(KEY_NUDGE).unwrap_or(false),
            nudge_state: store.get(KEY_NUDGE_STATE).and_then(|t| nudge_state_from_json(&t)).unwrap_or_default(),
            system_list: vec![],
        }
    }
}

/// The core's `nudge::State` has no serializer. Whole seconds and counts as JSON numbers, an absent date left out.
pub fn nudge_state_to_json(s: &nudge::State) -> String {
    let mut o = BTreeMap::new();
    let mut put = |k: &str, v: Option<i64>| {
        if let Some(n) = v {
            o.insert(k.to_string(), Value::Int(n));
        }
    };
    put("day", s.day);
    put("activeSinceSave", Some(s.active_since_save));
    put("activeSinceNudge", Some(s.active_since_nudge));
    put("shownToday", Some(s.shown_today));
    put("lastDismissedDay", s.last_dismissed_day);
    put("streak", Some(s.streak));
    put("quietUntil", s.quiet_until);
    put("seenSave", s.seen_save);
    json::compact(&Value::Object(o))
}

/// None when the text is not what `nudge_state_to_json` writes: the caller starts a fresh count.
pub fn nudge_state_from_json(text: &str) -> Option<nudge::State> {
    let v = json::parse(text)?;
    let o = v.as_object()?;
    // Absent or null is None. A value that is not a whole number makes the whole state unreadable.
    let opt = |k: &str| -> Result<Option<i64>, ()> {
        match o.get(k) {
            None | Some(Value::Null) => Ok(None),
            Some(Value::Int(n)) => Ok(Some(*n)),
            Some(_) => Err(()),
        }
    };
    let count = |k: &str| -> Result<i64, ()> { opt(k).map(|n| n.unwrap_or(0)) };
    Some(nudge::State {
        day: opt("day").ok()?,
        active_since_save: count("activeSinceSave").ok()?,
        active_since_nudge: count("activeSinceNudge").ok()?,
        shown_today: count("shownToday").ok()?,
        last_dismissed_day: opt("lastDismissedDay").ok()?,
        streak: count("streak").ok()?,
        quiet_until: opt("quietUntil").ok()?,
        seen_save: opt("seenSave").ok()?,
    })
}

impl AppModel {
    // MARK: read by other areas

    pub fn is_paused(&self) -> bool {
        self.settings.paused
    }
    /// Notch gestures on and Display not Off.
    pub fn hover_opens_peek(&self) -> bool {
        self.settings.notch_gestures && self.settings.display != DisplayStyle::Off
    }
    /// Autohide applies: `hide_when_idle` and the island is on a screen with no notch.
    pub fn hides_idle_island(&self) -> bool {
        self.settings.hide_when_idle && self.island.on_notchless_screen
    }
    /// The strip at the top middle is watched: `hides_idle_island` and notch gestures on.
    pub fn watches_reveal(&self) -> bool {
        self.hides_idle_island() && self.settings.notch_gestures
    }
    /// What the hover state says the hotkey will save. Names the app, never the clipboard.
    pub fn does_now(&mut self) -> String {
        if self.sv.front.read().is_figma { annote_core::words::DOES_FIGMA } else { annote_core::words::DOES_IMAGE }.to_string()
    }
    /// The corner the shell should watch: set, and saving not paused. A paused app watches no corner.
    pub fn corner_for_watch(&self) -> Option<Corner> {
        if self.settings.paused {
            None
        } else {
            self.settings.corner
        }
    }

    // MARK: start up

    /// Registers the hotkey unless paused, reads the system lists, starts the nudge timer when it is on.
    pub fn start_settings(&mut self) {
        if !self.settings.paused {
            self.apply_hotkey();
        }
        self.refresh_system();
        if self.settings.nudge_on {
            self.arm_nudge_timer();
        }
    }
    /// Re-reads the system shortcut list and the corner list. Turns the corner off and says so when the OS now holds it.
    pub fn refresh_system(&mut self) {
        self.settings.system_list = self.sv.system_shortcuts.read();
        let held = self.sv.corners.read();
        self.settings.corner_statuses = hot_corner::all(|c| held.get(&c).copied());
        // PRD 5.1: if the OS takes our corner later, ours turns off and says so.
        if let Some(c) = self.settings.corner {
            let taken = self.settings.corner_statuses.iter().find(|s| s.corner == c).and_then(|s| s.mac_action.clone());
            if let Some(action) = taken {
                self.settings.corner = None;
                self.sv.store.remove(KEY_CORNER);
                self.tell(IslandError::CornerTaken { corner: c, action });
            }
        }
        // The saved shortcut may have been taken by the OS since last time. Say so once per new problem, not on every refresh.
        match hotkey::validate(&self.settings.hotkey, &self.settings.system_list) {
            Some(p @ HotkeyProblem::MacOs(_)) => {
                if self.settings.hotkey_problem.as_ref() != Some(&p) {
                    self.settings.hotkey_problem = Some(p.clone());
                    self.raise_hotkey_notice(p);
                }
            }
            _ => {
                if matches!(self.settings.hotkey_problem, Some(HotkeyProblem::MacOs(_))) {
                    self.settings.hotkey_problem = None;
                    self.clear_hotkey_notice();
                }
            }
        }
    }

    // MARK: setters

    pub fn set_display(&mut self, d: DisplayStyle) {
        self.settings.display = d;
        self.sv.store.set(KEY_DISPLAY, d.raw());
        if !self.hover_opens_peek() && self.view == IslandView::Peek {
            self.view = IslandView::Collapsed;
        }
    }
    pub fn set_notch_gestures(&mut self, on: bool) {
        self.settings.notch_gestures = on;
        self.sv.store.set_bool(KEY_NOTCH_GESTURES, on);
        if !on {
            self.island.revealed = false;
            if self.view == IslandView::Peek {
                self.view = IslandView::Collapsed;
            }
        }
    }
    pub fn set_paused(&mut self, on: bool) {
        self.settings.paused = on;
        self.sv.store.set_bool(KEY_PAUSED, on);
        if on {
            self.sv.hotkeys.unregister();
        } else if matches!(self.settings.hotkey_problem, None | Some(HotkeyProblem::NeedsModifier)) {
            self.apply_hotkey();
        }
    }
    pub fn set_hide_when_idle(&mut self, on: bool) {
        self.settings.hide_when_idle = on;
        self.sv.store.set_bool(KEY_HIDE_IDLE, on);
        self.island.revealed = false;
    }
    /// Turning it on starts a fresh count.
    pub fn set_nudge(&mut self, on: bool) {
        if on == self.settings.nudge_on {
            return;
        }
        self.settings.nudge_on = on;
        self.sv.store.set_bool(KEY_NUDGE, on);
        self.settings.nudge_state = nudge::State::default();
        self.save_nudge_state();
        if on {
            self.arm_nudge_timer();
        } else {
            self.sv.scheduler.cancel(Timer::Nudge);
            if matches!(self.view, IslandView::Nudge(_)) {
                self.view = IslandView::Collapsed;
            }
        }
    }
    /// None when the new shortcut is now live. A failed attempt keeps the old one.
    pub fn assign_hotkey(&mut self, h: &Hotkey) -> Option<HotkeyProblem> {
        self.settings.system_list = self.sv.system_shortcuts.read();
        if let Some(p) = hotkey::validate(h, &self.settings.system_list) {
            return Some(p);
        }
        if let Some(p) = self.sv.hotkeys.register(h) {
            return Some(p);
        }
        self.settings.hotkey = h.clone();
        self.settings.hotkey_problem = None;
        self.clear_hotkey_notice();
        self.sv.store.set(KEY_HOTKEY, &h.to_json());
        None
    }
    pub fn reset_hotkey(&mut self) -> Option<HotkeyProblem> {
        self.assign_hotkey(&Hotkey::default())
    }
    /// The person closed the notice window. The same problem for the same shortcut is not raised again, even after a relaunch.
    pub fn close_hotkey_notice(&mut self) {
        if let Some(p) = self.settings.hotkey_notice.take() {
            let key = self.notice_key(&p);
            self.sv.store.set(KEY_NOTICE_CLOSED, &key);
        }
    }
    /// Only a corner the OS leaves free can be chosen.
    pub fn set_corner(&mut self, c: Option<Corner>) {
        self.refresh_system();
        match c {
            Some(corner) => {
                let free = self.settings.corner_statuses.iter().find(|s| s.corner == corner).map(CornerStatus::is_free) == Some(true);
                if !free {
                    return;
                }
                self.sv.store.set(KEY_CORNER, corner.raw());
            }
            None => self.sv.store.remove(KEY_CORNER),
        }
        self.settings.corner = c;
    }

    fn apply_hotkey(&mut self) {
        if let Some(p) = self.sv.hotkeys.register(&self.settings.hotkey) {
            self.settings.hotkey_problem = Some(p.clone());
            self.raise_hotkey_notice(p);
        }
    }
    /// Names the shortcut and the problem, so another shortcut, or another problem with the same one, is raised again.
    fn notice_key(&self, p: &HotkeyProblem) -> String {
        format!("{}|{}", self.settings.hotkey.display(), p.key())
    }
    fn raise_hotkey_notice(&mut self, p: HotkeyProblem) {
        if self.sv.store.get(KEY_NOTICE_CLOSED) != Some(self.notice_key(&p)) {
            self.settings.hotkey_notice = Some(p);
        }
    }
    fn clear_hotkey_notice(&mut self) {
        self.settings.hotkey_notice = None;
        self.sv.store.remove(KEY_NOTICE_CLOSED);
    }

    // MARK: nudge

    fn save_nudge_state(&mut self) {
        let text = nudge_state_to_json(&self.settings.nudge_state);
        self.sv.store.set(KEY_NUDGE_STATE, &text);
    }
    fn arm_nudge_timer(&mut self) {
        self.sv.scheduler.cancel(Timer::Nudge);
        if self.settings.nudge_on {
            self.sv.scheduler.after(NUDGE_TICK_SECONDS, Timer::Nudge);
        }
    }
    /// One check a minute. Counts the minute if the person was at the machine, and shows the nudge when the rules say so and the island
    /// is quiet. It never replaces a card, a panel, a screenshot selection, an error or the hover state, and never takes the keyboard.
    fn check_nudge(&mut self) {
        if !self.settings.nudge_on {
            return;
        }
        // Collapsed already rules out a card, the panel and a selection, so the island's `is_busy` is not asked.
        let ready = self.view == IslandView::Collapsed && !self.settings.paused;
        let now = self.sv.clock.now();
        let offset = self.sv.clock.utc_offset();
        let idle = self.sv.idle.seconds_since_input();
        let since_key = self.sv.idle.seconds_since_key();
        let last_save = self.items.iter().map(|i| i.created).max();
        let said = nudge::tick(&mut self.settings.nudge_state, now, idle, since_key, last_save, ready, offset);
        self.save_nudge_state();
        if let Some(minutes) = said {
            self.show(IslandView::Nudge(minutes));
        }
    }

    /// The minute tick: check, then arm the next one.
    pub fn on_nudge_timer(&mut self) {
        self.check_nudge();
        self.arm_nudge_timer();
    }
    /// Dismiss closes it and keeps it quiet for the rest of today. Two days in a row, and it stays quiet for a week.
    pub fn dismiss_nudge(&mut self) {
        let now = self.sv.clock.now();
        let offset = self.sv.clock.utc_offset();
        nudge::dismiss(&mut self.settings.nudge_state, now, offset);
        self.save_nudge_state();
        if matches!(self.view, IslandView::Nudge(_)) {
            self.view = IslandView::Collapsed;
        }
    }

    pub fn fill_settings(&self, ui: &mut UiState) {
        let s = &self.settings;
        ui.hotkey = win_display(&s.hotkey);
        ui.hotkey_caps = win_caps(&s.hotkey);
        ui.hotkey_problem = s.hotkey_problem.as_ref().map(win_problem_message);
        ui.hotkey_notice = s.hotkey_notice.as_ref().map(win_problem_message);
        ui.corner = s.corner.map(|c| c.raw().to_string());
        // The list is read in `refresh_system`, which runs at start. Before that, no corner is held.
        let statuses = if s.corner_statuses.is_empty() { hot_corner::all_free() } else { s.corner_statuses.clone() };
        ui.corners = statuses
            .into_iter()
            .map(|st| CornerView {
                corner: st.corner.raw().to_string(),
                title: st.corner.title().to_string(),
                free: st.is_free(),
                taken_by: st.mac_action,
            })
            .collect();
        ui.display = s.display.raw().to_string();
        ui.paused = s.paused;
        ui.notch_gestures = s.notch_gestures;
        ui.hide_when_idle = s.hide_when_idle;
        ui.nudge_on = s.nudge_on;
        ui.screen_access = self.sv.capture.has_permission();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::app::fakes::Rig;
    use crate::app::services::Store;
    use annote_core::hotkey::{CMD, CONTROL, OPTION};
    use annote_core::item::{Kind, Props};

    fn k() -> Hotkey {
        Hotkey::new(40, CONTROL | OPTION, "K")
    }
    fn j() -> Hotkey {
        Hotkey::new(38, CONTROL | OPTION, "J")
    }
    fn next_source() -> SystemShortcut {
        SystemShortcut {
            id: 61,
            key_code: 49,
            flags: annote_core::hotkey::SystemShortcuts::CONTROL_FLAG | annote_core::hotkey::SystemShortcuts::OPTION_FLAG,
            name: "the next input source".into(),
        }
    }
    fn hold(r: &Rig, c: Corner, action: i64) {
        r.corners.0.borrow_mut().insert(c, action);
    }
    fn refuse(r: &Rig, p: Option<HotkeyProblem>) {
        r.keys.0.borrow_mut().refuse = p;
    }
    fn current(r: &Rig) -> Option<Hotkey> {
        r.keys.0.borrow().current.clone()
    }
    fn fill(r: &Rig) -> UiState {
        let mut ui = UiState::default();
        r.model.fill_settings(&mut ui);
        ui
    }
    fn save_one(r: &mut Rig, when: i64) {
        let project = r.model.active_project.clone();
        r.model.sv.vault.add(Kind::Note, "A", Props::default(), None, "n", &project, when).unwrap();
        r.model.refresh();
    }
    /// `n` checks, one a minute from `from`, with the person at the machine and a key pressed 10 s ago.
    fn minutes(r: &mut Rig, n: i64, from: i64, since_key: f64) {
        for i in 0..n {
            r.clock.0.set(from + i * 60);
            r.idle.0.set((since_key, 5.0));
            r.model.check_nudge();
        }
    }

    // ---------- defaults and the stored values ----------

    #[test]
    fn a_new_install_has_the_defaults() {
        let r = Rig::new();
        let s = &r.model.settings;
        assert_eq!(s.hotkey, Hotkey::default());
        assert_eq!(s.display, DisplayStyle::Automatic);
        assert!(!s.paused && s.notch_gestures && s.hide_when_idle && !s.nudge_on);
        assert_eq!(s.corner, None);
        assert_eq!(s.nudge_state, nudge::State::default());
        assert_eq!(current(&r), Some(Hotkey::default()));
        assert!(r.store.get(KEY_NUDGE).is_none() && !r.sched.is_pending(Timer::Nudge));
        assert!(r.model.hover_opens_peek());
        let ui = fill(&r);
        assert_eq!(ui.hotkey, "Ctrl+Alt+Space");
        assert_eq!(ui.hotkey_caps, vec!["Ctrl", "Alt", "Space"]);
        assert!(ui.hotkey_problem.is_none() && ui.hotkey_notice.is_none() && ui.corner.is_none());
        assert_eq!(ui.corners.iter().map(|c| c.corner.as_str()).collect::<Vec<_>>(), ["tl", "tr", "bl", "br"]);
        assert!(ui.corners.iter().all(|c| c.free && c.taken_by.is_none()));
        assert_eq!(ui.display, "automatic");
        assert!(ui.screen_access && ui.notch_gestures && ui.hide_when_idle && !ui.nudge_on && !ui.paused);
        r.cleanup();
    }

    #[test]
    fn every_setting_survives_a_relaunch() {
        let mut r = Rig::new();
        r.model.set_display(DisplayStyle::Island);
        r.model.set_notch_gestures(false);
        r.model.set_hide_when_idle(false);
        r.model.set_nudge(true);
        r.model.set_corner(Some(Corner::Tl));
        assert_eq!(r.model.assign_hotkey(&k()), None);
        let r2 = r.relaunch();
        let s = &r2.model.settings;
        assert_eq!(s.display, DisplayStyle::Island);
        assert!(!s.notch_gestures && !s.hide_when_idle && s.nudge_on && !s.paused);
        assert_eq!(s.corner, Some(Corner::Tl));
        assert_eq!(s.hotkey, k());
        assert_eq!(current(&r2), Some(k()));
        assert!(r2.sched.seconds(Timer::Nudge) == Some(60.0), "a relaunch with the nudge on starts its timer");
        r.cleanup();
    }

    #[test]
    fn pause_and_display_off_survive_a_relaunch() {
        let mut r = Rig::new();
        r.model.set_display(DisplayStyle::Off);
        r.model.set_paused(true);
        let r2 = r.relaunch();
        assert_eq!(r2.model.settings.display, DisplayStyle::Off);
        assert!(r2.model.is_paused());
        assert_eq!(current(&r2), None, "a launch while paused does not register the shortcut");
        r.cleanup();
    }

    #[test]
    fn display_off_or_gestures_off_stop_the_peek() {
        let mut r = Rig::new();
        r.model.view = IslandView::Peek;
        r.model.set_display(DisplayStyle::Off);
        assert_eq!(r.model.view, IslandView::Collapsed);
        assert!(!r.model.hover_opens_peek());
        r.model.set_display(DisplayStyle::Automatic);
        assert!(r.model.hover_opens_peek());
        r.model.view = IslandView::Peek;
        r.model.set_notch_gestures(false);
        assert_eq!(r.model.view, IslandView::Collapsed);
        assert!(!r.model.hover_opens_peek());
        for d in [DisplayStyle::Automatic, DisplayStyle::Notch, DisplayStyle::Island] {
            r.model.set_notch_gestures(true);
            r.model.set_display(d);
            assert!(r.model.hover_opens_peek(), "{d:?}");
        }
        r.cleanup();
    }

    #[test]
    fn autohide_needs_a_notchless_screen_and_the_reveal_strip_needs_gestures() {
        let mut r = Rig::new();
        assert!(!r.model.hides_idle_island(), "a model with no island hides nothing");
        r.model.island.on_notchless_screen = true;
        assert!(r.model.hides_idle_island() && r.model.watches_reveal());
        r.model.set_notch_gestures(false);
        assert!(r.model.hides_idle_island() && !r.model.watches_reveal());
        r.model.set_hide_when_idle(false);
        assert!(!r.model.hides_idle_island());
        r.model.island.on_notchless_screen = false;
        r.model.set_hide_when_idle(true);
        assert!(!r.model.hides_idle_island(), "a notch is never hidden");
        r.cleanup();
    }

    #[test]
    fn turning_gestures_or_autohide_off_ends_a_reveal() {
        let mut r = Rig::new();
        r.model.island.revealed = true;
        r.model.set_notch_gestures(false);
        assert!(!r.model.island.revealed);
        r.model.island.revealed = true;
        r.model.set_hide_when_idle(false);
        assert!(!r.model.island.revealed);
        r.cleanup();
    }

    #[test]
    fn does_now_names_figma_only_for_figma() {
        let mut r = Rig::new();
        assert_eq!(r.model.does_now(), annote_core::words::DOES_IMAGE);
        r.front.0.borrow_mut().is_figma = true;
        assert_eq!(r.model.does_now(), annote_core::words::DOES_FIGMA);
        r.cleanup();
    }

    // ---------- the save shortcut ----------

    #[test]
    fn a_free_shortcut_is_assigned_stored_and_used_at_the_next_launch() {
        let mut r = Rig::new();
        assert_eq!(r.model.assign_hotkey(&k()), None);
        assert_eq!(r.model.settings.hotkey, k());
        assert_eq!(current(&r), Some(k()));
        assert_eq!(Hotkey::from_json(&r.store.get("hotkey").unwrap()), Some(k()));
        assert_eq!(fill(&r).hotkey_caps, vec!["Ctrl", "Alt", "K"]);
        let r2 = r.relaunch();
        assert!(r2.model.settings.hotkey == k() && current(&r2) == Some(k()));
        r.cleanup();
    }

    #[test]
    fn a_refused_shortcut_keeps_the_old_one() {
        let mut r = Rig::new();
        refuse(&r, Some(HotkeyProblem::Taken));
        assert_eq!(r.model.assign_hotkey(&k()), Some(HotkeyProblem::Taken));
        assert_eq!(r.model.settings.hotkey, Hotkey::default());
        assert!(r.store.get("hotkey").is_none(), "nothing is stored for a shortcut that did not register");
        refuse(&r, None);
        let tries = r.keys.0.borrow().registered.len();
        assert_eq!(r.model.assign_hotkey(&Hotkey::new(40, 0, "K")), Some(HotkeyProblem::NeedsModifier));
        assert_eq!(r.keys.0.borrow().registered.len(), tries, "a plain key is refused before registering");
        *r.sys.0.borrow_mut() = vec![SystemShortcut { id: 64, key_code: 40, flags: next_source().flags, name: "Spotlight".into() }];
        assert_eq!(r.model.assign_hotkey(&k()), Some(HotkeyProblem::MacOs("Spotlight".into())));
        assert_eq!(r.model.settings.hotkey, Hotkey::default());
        assert_eq!(r.model.reset_hotkey(), None);
        assert_eq!(r.model.settings.hotkey, Hotkey::default());
        r.cleanup();
    }

    #[test]
    fn a_double_tap_is_accepted_remembered_and_reset_goes_back() {
        let mut r = Rig::new();
        let h = Hotkey::double_tap(CMD).unwrap();
        assert_eq!(r.model.assign_hotkey(&h), None);
        assert_eq!(current(&r), Some(h.clone()));
        assert!(Hotkey::from_json(&r.store.get("hotkey").unwrap()).unwrap().double_tap);
        let r2 = r.relaunch();
        assert!(r2.model.settings.hotkey == h && current(&r2) == Some(h.clone()));
        assert_eq!(r.model.reset_hotkey(), None);
        assert!(r.model.settings.hotkey == Hotkey::default() && current(&r) == Some(Hotkey::default()));
        r.cleanup();
    }

    #[test]
    fn a_macos_held_shortcut_raises_the_notice_and_closing_it_keeps_it_closed() {
        let mut r = Rig::new();
        *r.sys.0.borrow_mut() = vec![next_source()];
        r.model.refresh_system();
        let p = HotkeyProblem::MacOs("the next input source".into());
        assert_eq!(r.model.settings.hotkey_problem, Some(p.clone()));
        assert_eq!(r.model.settings.hotkey_notice, Some(p.clone()));
        assert_eq!(fill(&r).hotkey_notice, Some(p.message()));
        assert_eq!(r.model.view, IslandView::Collapsed, "the notice window is not the island");
        r.model.close_hotkey_notice();
        assert!(r.model.settings.hotkey_notice.is_none() && r.model.settings.hotkey_problem.is_some());
        assert_eq!(r.store.get("hotkeyNoticeClosed").as_deref(), Some("⌃⌥Space|macOS:the next input source"));
        r.model.refresh_system();
        assert!(r.model.settings.hotkey_notice.is_none(), "a closed notice is not raised again for the same problem");
        *r.sys.0.borrow_mut() = vec![];
        r.model.refresh_system();
        assert!(r.model.settings.hotkey_problem.is_none() && r.model.settings.hotkey_notice.is_none());
        assert!(r.store.get("hotkeyNoticeClosed").is_none(), "forgotten once the problem is gone");
        *r.sys.0.borrow_mut() = vec![next_source()];
        r.model.refresh_system();
        assert_eq!(r.model.settings.hotkey_notice, Some(p));
        r.cleanup();
    }

    #[test]
    fn a_closed_notice_stays_closed_across_a_relaunch_until_the_problem_changes() {
        let mut r = Rig::new();
        *r.sys.0.borrow_mut() = vec![next_source()];
        r.model.refresh_system();
        r.model.close_hotkey_notice();
        let mut r2 = r.relaunch();
        *r2.sys.0.borrow_mut() = vec![next_source()];
        r2.model.refresh_system();
        let p = HotkeyProblem::MacOs("the next input source".into());
        assert_eq!(r2.model.settings.hotkey_problem, Some(p.clone()), "the problem is still known, so Settings still says it");
        assert!(r2.model.settings.hotkey_notice.is_none());
        // The same shortcut with another problem is a new notice.
        *r2.sys.0.borrow_mut() = vec![SystemShortcut { name: "Spotlight".into(), ..next_source() }];
        r2.model.refresh_system();
        assert_eq!(r2.model.settings.hotkey_notice, Some(HotkeyProblem::MacOs("Spotlight".into())));
        // Another shortcut with the same kind of problem is a new notice too.
        r2.model.close_hotkey_notice();
        *r2.sys.0.borrow_mut() = vec![];
        assert_eq!(r2.model.assign_hotkey(&j()), None);
        *r2.sys.0.borrow_mut() = vec![SystemShortcut { key_code: 38, ..next_source() }];
        r2.model.refresh_system();
        assert_eq!(r2.model.settings.hotkey_notice, Some(HotkeyProblem::MacOs("the next input source".into())));
        assert_eq!(HotkeyProblem::Failed(1).key(), HotkeyProblem::Failed(2).key());
        r.cleanup();
    }

    #[test]
    fn a_shortcut_that_cannot_register_at_launch_raises_the_notice_and_a_working_one_clears_it() {
        let mut r = Rig::new();
        refuse(&r, Some(HotkeyProblem::Taken));
        r.model.start_settings();
        assert_eq!(r.model.settings.hotkey_notice, Some(HotkeyProblem::Taken));
        assert_eq!(r.model.settings.hotkey_problem, Some(HotkeyProblem::Taken));
        assert_eq!(r.model.view, IslandView::Collapsed);
        refuse(&r, None);
        assert_eq!(r.model.assign_hotkey(&k()), None);
        assert!(r.model.settings.hotkey_notice.is_none() && r.model.settings.hotkey_problem.is_none());
        r.cleanup();
    }

    // ---------- pause ----------

    #[test]
    fn pause_unregisters_the_shortcut_and_resume_registers_it() {
        let mut r = Rig::new();
        r.model.set_paused(true);
        assert_eq!(current(&r), None);
        assert_eq!(r.model.corner_for_watch(), None);
        r.model.set_paused(false);
        assert_eq!(current(&r), Some(Hotkey::default()));
        assert!(!r.model.is_paused());
        r.cleanup();
    }

    #[test]
    fn resume_does_not_register_a_shortcut_with_a_hard_problem() {
        let mut r = Rig::new();
        *r.sys.0.borrow_mut() = vec![next_source()];
        r.model.refresh_system();
        r.model.set_paused(true);
        let tries = r.keys.0.borrow().registered.len();
        r.model.set_paused(false);
        assert_eq!(r.keys.0.borrow().registered.len(), tries);
        assert_eq!(current(&r), None);
        r.cleanup();
    }

    // ---------- the hot corner ----------

    #[test]
    fn a_corner_the_os_holds_is_refused() {
        let mut r = Rig::new();
        hold(&r, Corner::Br, 14);
        r.model.refresh_system();
        assert_eq!(r.model.settings.corner_statuses.iter().filter(|s| s.is_free()).count(), 3);
        let ui = fill(&r);
        let br = ui.corners.iter().find(|c| c.corner == "br").unwrap();
        assert!(!br.free && br.taken_by.as_deref() == Some("Quick Note") && br.title == "Bottom right");
        r.model.set_corner(Some(Corner::Br));
        assert_eq!(r.model.settings.corner, None);
        assert!(r.store.get("corner").is_none());
        r.model.set_corner(Some(Corner::Bl));
        assert_eq!(r.model.settings.corner, Some(Corner::Bl));
        assert_eq!(r.store.get("corner").as_deref(), Some("bl"));
        assert_eq!(fill(&r).corner.as_deref(), Some("bl"));
        r.model.set_corner(None);
        assert!(r.model.settings.corner.is_none() && r.store.get("corner").is_none());
        r.cleanup();
    }

    #[test]
    fn a_corner_taken_later_turns_ours_off_and_says_so() {
        let mut r = Rig::new();
        r.model.set_corner(Some(Corner::Bl));
        hold(&r, Corner::Bl, 2);
        r.model.refresh_system();
        assert_eq!(r.model.settings.corner, None);
        assert!(r.store.get("corner").is_none());
        let said = IslandError::CornerTaken { corner: Corner::Bl, action: "Mission Control".into() };
        assert_eq!(r.model.view, IslandView::Error(said.clone()));
        assert_eq!(said.text(), "Bottom left now runs Mission Control in macOS. Annote's corner is off.");
        r.cleanup();
    }

    #[test]
    fn a_corner_taken_while_a_note_is_open_waits_and_still_turns_off() {
        let mut r = Rig::new();
        r.model.set_corner(Some(Corner::Bl));
        r.model.view = IslandView::Card;
        hold(&r, Corner::Bl, 2);
        r.model.refresh_system();
        assert_eq!(r.model.view, IslandView::Card);
        assert_eq!(r.model.settings.corner, None);
        assert_eq!(r.model.island.waiting_error, Some(IslandError::CornerTaken { corner: Corner::Bl, action: "Mission Control".into() }));
        r.cleanup();
    }

    #[test]
    fn the_corner_is_watched_only_while_saving_is_not_paused() {
        let mut r = Rig::new();
        assert_eq!(r.model.corner_for_watch(), None);
        r.model.set_corner(Some(Corner::Tl));
        assert_eq!(r.model.corner_for_watch(), Some(Corner::Tl));
        r.model.set_paused(true);
        assert_eq!(r.model.corner_for_watch(), None);
        r.model.set_paused(false);
        assert_eq!(r.model.corner_for_watch(), Some(Corner::Tl));
        r.cleanup();
    }

    // ---------- the nudge ----------

    #[test]
    fn the_nudge_state_round_trips_through_its_json() {
        let full = nudge::State {
            day: Some(1_797_638_400),
            active_since_save: 52,
            active_since_nudge: 7,
            shown_today: 1,
            last_dismissed_day: Some(1_797_552_000),
            streak: 2,
            quiet_until: Some(1_798_156_800),
            seen_save: Some(1_797_681_600),
        };
        for s in [full, nudge::State::default()] {
            assert_eq!(nudge_state_from_json(&nudge_state_to_json(&s)), Some(s));
        }
        assert_eq!(nudge_state_from_json("not json"), None);
        assert_eq!(nudge_state_from_json("[1]"), None);
        assert_eq!(nudge_state_from_json(r#"{"streak":"two"}"#), None);
        assert_eq!(nudge_state_from_json("{}"), Some(nudge::State::default()));
    }

    #[test]
    fn the_nudge_is_off_until_turned_on_and_then_ticks_every_minute() {
        let mut r = Rig::new();
        assert!(!r.model.settings.nudge_on && !r.sched.is_pending(Timer::Nudge));
        r.model.set_nudge(true);
        assert!(r.model.settings.nudge_on);
        assert_eq!(r.store.get("nudge").as_deref(), Some("true"));
        assert_eq!(r.sched.seconds(Timer::Nudge), Some(60.0));
        r.sched.0.borrow_mut().remove(&Timer::Nudge);
        r.model.on_nudge_timer();
        assert_eq!(r.sched.seconds(Timer::Nudge), Some(60.0), "each tick arms the next one");
        r.model.set_nudge(false);
        assert!(!r.sched.is_pending(Timer::Nudge));
        r.cleanup();
    }

    #[test]
    fn the_nudge_shows_after_45_active_minutes_when_the_island_is_quiet_and_dismiss_quiets_it() {
        let mut r = Rig::new();
        let t0 = r.clock.0.get();
        save_one(&mut r, t0);
        r.model.set_nudge(true);
        minutes(&mut r, 1, t0, 10.0); // the first look
        minutes(&mut r, 50, t0 + 60, 10.0);
        assert_eq!(r.model.view, IslandView::Nudge(45));
        r.model.dismiss_nudge();
        assert_eq!(r.model.view, IslandView::Collapsed);
        assert_eq!(r.model.settings.nudge_state.last_dismissed_day, Some(nudge::start_of_day(t0, 0)));
        minutes(&mut r, 120, t0 + 3600, 10.0);
        assert_eq!(r.model.view, IslandView::Collapsed, "Dismiss keeps it quiet for the rest of the day");
        r.cleanup();
    }

    #[test]
    fn the_nudge_never_replaces_anything_on_screen_and_comes_when_the_island_is_quiet() {
        for busy in [IslandView::Card, IslandView::Panel, IslandView::Selecting, IslandView::Peek, IslandView::Error(IslandError::ScreenOff)] {
            let mut r = Rig::new();
            let t0 = r.clock.0.get();
            save_one(&mut r, t0);
            r.model.set_nudge(true);
            minutes(&mut r, 1, t0, 10.0);
            r.model.view = busy.clone();
            minutes(&mut r, 60, t0 + 60, 10.0);
            assert_eq!(r.model.view, busy, "it never replaces {busy:?}");
            // The minutes still counted, so it comes at the next check once the island is quiet.
            r.model.view = IslandView::Collapsed;
            minutes(&mut r, 1, t0 + 3700, 10.0);
            assert!(matches!(r.model.view, IslandView::Nudge(_)), "{:?}", r.model.view);
            r.cleanup();
        }
    }

    #[test]
    fn pause_stops_the_nudge() {
        let mut r = Rig::new();
        let t0 = r.clock.0.get();
        save_one(&mut r, t0);
        r.model.set_nudge(true);
        minutes(&mut r, 1, t0, 10.0);
        r.model.set_paused(true);
        minutes(&mut r, 60, t0 + 60, 10.0);
        assert_eq!(r.model.view, IslandView::Collapsed);
        r.cleanup();
    }

    #[test]
    fn the_nudge_never_lands_on_a_sentence() {
        let mut r = Rig::new();
        let t0 = r.clock.0.get();
        save_one(&mut r, t0);
        r.model.set_nudge(true);
        minutes(&mut r, 1, t0, 10.0);
        minutes(&mut r, 59, t0 + 60, 0.5);
        assert_eq!(r.model.view, IslandView::Collapsed);
        minutes(&mut r, 1, t0 + 3700, 5.0);
        assert!(matches!(r.model.view, IslandView::Nudge(_)), "it comes at the first pause: {:?}", r.model.view);
        r.cleanup();
    }

    #[test]
    fn nothing_saved_means_nothing_is_overdue() {
        let mut r = Rig::new();
        let t0 = r.clock.0.get();
        r.model.set_nudge(true);
        minutes(&mut r, 120, t0, 10.0);
        assert_eq!(r.model.view, IslandView::Collapsed);
        r.cleanup();
    }

    #[test]
    fn turning_the_nudge_on_starts_a_fresh_count_and_off_forgets_it() {
        let mut r = Rig::new();
        let t0 = r.clock.0.get();
        save_one(&mut r, t0);
        r.model.set_nudge(true);
        minutes(&mut r, 20, t0, 10.0);
        assert!(r.model.settings.nudge_state.active_since_save >= 20);
        r.model.set_nudge(false);
        assert_eq!(r.model.settings.nudge_state, nudge::State::default());
        assert!(!r.sched.is_pending(Timer::Nudge));
        r.model.set_nudge(true);
        assert_eq!(r.model.settings.nudge_state, nudge::State::default(), "minutes worked before it was on never show up");
        minutes(&mut r, 5, t0 + 3600, 10.0);
        let counted = r.model.settings.nudge_state.active_since_save;
        r.model.set_nudge(true);
        assert_eq!(r.model.settings.nudge_state.active_since_save, counted, "turning it on twice changes nothing");
        r.cleanup();
    }

    #[test]
    fn turning_the_nudge_off_takes_it_off_the_island() {
        let mut r = Rig::new();
        r.model.set_nudge(true);
        r.model.view = IslandView::Nudge(45);
        r.model.set_nudge(false);
        assert_eq!(r.model.view, IslandView::Collapsed);
        r.cleanup();
    }

    #[test]
    fn the_nudge_count_survives_a_relaunch() {
        let mut r = Rig::new();
        let t0 = r.clock.0.get();
        save_one(&mut r, t0);
        r.model.set_nudge(true);
        minutes(&mut r, 10, t0, 10.0);
        r.model.dismiss_nudge();
        let r2 = r.relaunch();
        assert_eq!(r2.model.settings.nudge_state, r.model.settings.nudge_state);
        assert!(r2.model.settings.nudge_state.active_since_save >= 10 && r2.model.settings.nudge_state.last_dismissed_day.is_some());
        r.cleanup();
    }
}
