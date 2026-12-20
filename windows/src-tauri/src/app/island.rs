//! AREA: island. Owner: the island agent. What the island shows, timers, the pointer, errors, autohide, and what the shell watches.
//! Ported from `AppModel.swift` lines 106 to 135 (autohide), 365 to 410 (transitions) and the pointer methods.
//!
//! The fields below are the ones other areas read. Add more as needed, but do not rename or remove these.

use annote_core::hot_corner::Corner;
use annote_core::note_rules;

use super::api::*;
use super::model::AppModel;
use super::types::*;

#[derive(Default)]
pub struct IslandState {
    /// Read by the card (an empty card does not hand the keyboard back while the pointer is on it).
    pub pointer_inside: bool,
    /// True while the microphone is open or its permission prompt is up. Written by the shell, read by the card.
    pub hold_idle: bool,
    /// An error that arrived while the user was typing. It waits and shows when the island is next idle.
    pub waiting_error: Option<IslandError>,
    pub revealed: bool,
    /// Written only by `on_screen_changed`. False until then, so a model with no island never hides anything.
    pub on_notchless_screen: bool,
    /// What `sync_watchers` last gave `sv.pointer`, so a call that changes nothing never reaches the service.
    last_watch: Option<(Option<Corner>, bool)>,
    /// What the hotkey will save, read when the peek or the panel opens. `fill_island` takes `&self` and the front app is read
    /// through `&mut`, so it is kept here (the Swift `doesNow` is computed when drawn).
    does_now: String,
}

impl AppModel {
    /// Whether the island is somewhere the user is working. An error from the system must not replace it.
    pub fn is_busy(&self) -> bool {
        matches!(self.view, IslandView::Card | IslandView::Panel | IslandView::Selecting)
    }

    /// An error from the system. Waits in `waiting_error` when busy, otherwise shows at once.
    pub fn tell(&mut self, e: IslandError) {
        if self.is_busy() {
            self.island.waiting_error = Some(e);
        } else {
            self.show(IslandView::Error(e));
        }
    }

    /// The one place the island's view changes. Cancels the idle, toast and error timers, drops a half typed new project name,
    /// starts the timer the new view needs (`Confirm` and `Undo` use `Timer::Toast`, `Nudge` uses `Timer::Error`), and surfaces a
    /// waiting error when the island goes back to `Collapsed`.
    ///
    /// An error stays until the person acts on it (owner, 2026-12-12). Only the "Saved" toast and the nudge are timed.
    pub fn show(&mut self, v: IslandView) {
        self.sv.scheduler.cancel(Timer::Idle);
        self.sv.scheduler.cancel(Timer::Toast);
        self.sv.scheduler.cancel(Timer::Error);
        self.drop_new_project();
        self.view = v.clone();
        // Whatever shows now is on screen anyway, and afterwards the island hides again.
        if v != IslandView::Collapsed {
            self.island.revealed = false;
        }
        if v == IslandView::Panel {
            self.refresh_does_now();
        }
        if v == IslandView::Collapsed && !self.is_busy() {
            if let Some(e) = self.island.waiting_error.take() {
                self.view = IslandView::Error(e);
                return;
            }
        }
        match v {
            // Through `show`, so an error that arrived while the toast was up still surfaces when it ends.
            IslandView::Confirm(_) => self.sv.scheduler.after(note_rules::TOAST_SECONDS, Timer::Toast),
            // The delete message stays as long as the delete can be undone.
            IslandView::Undo(_) => self.sv.scheduler.after(note_rules::UNDO_SECONDS, Timer::Toast),
            // The nudge goes away by itself. That is not a dismissal: it counts as shown.
            IslandView::Nudge(_) => self.sv.scheduler.after(note_rules::ERROR_SECONDS, Timer::Error),
            _ => {}
        }
    }

    pub fn pointer_entered(&mut self) {
        self.island.pointer_inside = true;
        if self.view == IslandView::Collapsed && self.hover_opens_peek() {
            self.view = IslandView::Peek;
            self.refresh_does_now();
        }
        if self.view == IslandView::Card {
            self.sv.scheduler.cancel(Timer::Idle);
        }
    }

    pub fn pointer_left(&mut self) {
        self.island.pointer_inside = false;
        if self.view == IslandView::Peek {
            self.view = IslandView::Collapsed;
        }
        if self.view == IslandView::Card {
            self.arm_idle(note_rules::HOVER_REARM_SECONDS);
        }
    }

    /// A click on the collapsed island opens the Timeline. Does nothing when notch gestures are off, or while the island is hidden.
    /// A click on the peek always opens it (the peek only exists with gestures on).
    pub fn click_island(&mut self) {
        let opens = match self.view {
            IslandView::Collapsed => self.settings.notch_gestures && !self.island_hidden(),
            IslandView::Peek => true,
            _ => false,
        };
        if opens {
            self.open_panel(PanelTab::Timeline);
        }
    }

    pub fn dismiss_error(&mut self) {
        self.show(IslandView::Collapsed);
    }

    /// The error's own button. `ScreenOff` calls `reset_screen_access`, `FolderMissing` pushes `Effect::OpenSettings`. Both then dismiss.
    pub fn error_fix(&mut self) {
        let IslandView::Error(e) = self.view.clone() else { return };
        match e {
            IslandError::ScreenOff => self.reset_screen_access(),
            IslandError::FolderMissing => self.push_effect(Effect::OpenSettings),
            _ => {}
        }
        self.dismiss_error();
    }

    // MARK: autohide

    /// Draw nothing. Every state but the resting one is on screen whatever this says, so a save, a nudge or an error never waits for a reveal.
    pub fn island_hidden(&self) -> bool {
        self.view == IslandView::Collapsed && self.hides_idle_island() && !self.island.revealed
    }

    pub fn reveal_island(&mut self) {
        if self.watches_reveal() && matches!(self.view, IslandView::Collapsed | IslandView::Peek) {
            self.island.revealed = true;
        }
    }

    pub fn unreveal_island(&mut self) {
        self.island.revealed = false;
    }

    /// `Timer::Toast` and `Timer::Error` are the island's own. `Idle` and `CardStatus` go to the card, `Nudge` to settings.
    pub fn on_timer(&mut self, t: Timer) {
        match t {
            Timer::Toast => {
                if matches!(self.view, IslandView::Confirm(_) | IslandView::Undo(_)) {
                    self.show(IslandView::Collapsed);
                }
            }
            Timer::Error => {
                if matches!(self.view, IslandView::Nudge(_)) {
                    self.view = IslandView::Collapsed;
                }
            }
            Timer::Idle => self.on_idle_timer(),
            Timer::CardStatus => self.on_card_status_timer(),
            Timer::Nudge => self.on_nudge_timer(),
        }
    }

    /// Windows has no notch, so the shell sends `notch: false` and autohide applies.
    pub fn on_screen_changed(&mut self, notch: bool) {
        self.island.on_notchless_screen = !notch;
    }

    /// Tells `sv.pointer` which corner and whether the autohide strip to watch. Called after every event and command.
    /// A call that changes nothing must not reach the service (compare with the last values).
    pub fn sync_watchers(&mut self) {
        // The corner watches nothing while saving is paused (UX 2.4).
        let corner = if self.settings.paused { None } else { self.settings.corner };
        let pair = (corner, self.watches_reveal());
        if self.island.last_watch != Some(pair) {
            self.island.last_watch = Some(pair);
            self.sv.pointer.configure(pair.0, pair.1);
        }
    }

    pub fn fill_island(&self, ui: &mut UiState) {
        ui.view = self.view.clone();
        ui.hidden = self.island_hidden();
        ui.does_now = self.island.does_now.clone();
    }

    /// What the island window needs to place and focus itself. The controller builds it after every event.
    pub fn presentation(&self) -> Presentation {
        Presentation { view: self.view.clone(), card_has_keyboard: self.card.has_keyboard, hidden: self.island_hidden() }
    }

    fn refresh_does_now(&mut self) {
        self.island.does_now = self.does_now();
    }
}

#[cfg(test)]
mod tests {
    use annote_core::hot_corner::Corner;
    use annote_core::note_rules;
    use annote_core::words;

    use crate::app::fakes::Rig;
    use crate::app::*;

    fn notchless(r: &mut Rig) {
        r.send(Event::ScreenChanged { notch: false });
    }

    // ---- toast, undo, error, nudge timers (ModelChecks, CardChecks "notices stay until the person acts") ----

    #[test]
    fn toast_times_out_and_surfaces_a_waiting_error() {
        let mut r = Rig::new();
        r.model.show(IslandView::Card);
        r.model.tell(IslandError::Paused);
        assert_eq!(r.model.view, IslandView::Card, "a message does not replace a card");
        r.model.show(IslandView::Confirm(words::SAVED.into()));
        assert_eq!(r.model.view, IslandView::Confirm(words::SAVED.into()), "a queued message waits behind the Saved status");
        assert_eq!(r.sched.seconds(Timer::Toast), Some(note_rules::TOAST_SECONDS));
        r.fire(Timer::Toast);
        assert_eq!(r.model.view, IslandView::Error(IslandError::Paused), "the toast ends through show(), so the error surfaces");
        assert!(!r.sched.is_pending(Timer::Error), "and stays until it is dismissed");
        r.cleanup();
    }

    #[test]
    fn toast_with_nothing_waiting_goes_back_to_collapsed() {
        let mut r = Rig::new();
        r.model.show(IslandView::Confirm(words::SAVED.into()));
        r.fire(Timer::Toast);
        assert_eq!(r.model.view, IslandView::Collapsed);
        r.cleanup();
    }

    #[test]
    fn undo_message_lasts_undo_seconds() {
        let mut r = Rig::new();
        r.model.show(IslandView::Undo(words::NOTE_DELETED.into()));
        assert_eq!(r.sched.seconds(Timer::Toast), Some(note_rules::UNDO_SECONDS));
        r.fire(Timer::Toast);
        assert_eq!(r.model.view, IslandView::Collapsed);
        r.cleanup();
    }

    #[test]
    fn an_error_stays_until_it_is_dismissed() {
        let mut r = Rig::new();
        r.model.tell(IslandError::CaptureFailed);
        assert!(!r.sched.is_pending(Timer::Error) && !r.sched.is_pending(Timer::Toast), "an error sets no timer");
        r.model.tell(IslandError::ScreenOff);
        assert_eq!(r.model.view, IslandView::Error(IslandError::ScreenOff), "a second error replaces the first");
        assert!(!r.sched.is_pending(Timer::Error));
        // A timer that was never set still must not clear it.
        r.send(Event::Timer(Timer::Error));
        r.send(Event::Timer(Timer::Toast));
        assert_eq!(r.model.view, IslandView::Error(IslandError::ScreenOff));
        r.model.dismiss_error();
        assert_eq!(r.model.view, IslandView::Collapsed);
        r.cleanup();
    }

    #[test]
    fn a_nudge_times_out_to_collapsed() {
        let mut r = Rig::new();
        r.model.show(IslandView::Nudge(45));
        assert_eq!(r.sched.seconds(Timer::Error), Some(note_rules::ERROR_SECONDS), "the nudge is timed");
        r.fire(Timer::Error);
        assert_eq!(r.model.view, IslandView::Collapsed);
        r.cleanup();
    }

    #[test]
    fn another_view_cancels_the_toast_and_nudge_timers() {
        let mut r = Rig::new();
        r.model.show(IslandView::Confirm(words::SAVED.into()));
        r.model.show(IslandView::Selecting);
        assert!(!r.sched.is_pending(Timer::Toast));
        r.model.show(IslandView::Nudge(30));
        r.model.show(IslandView::Collapsed);
        assert!(!r.sched.is_pending(Timer::Error));
        r.cleanup();
    }

    #[test]
    fn a_timer_for_the_wrong_view_does_nothing() {
        let mut r = Rig::new();
        r.model.show(IslandView::Panel);
        r.model.on_timer(Timer::Toast);
        r.model.on_timer(Timer::Error);
        assert_eq!(r.model.view, IslandView::Panel);
        r.cleanup();
    }

    // ---- tell ----

    #[test]
    fn tell_while_busy_waits() {
        for busy in [IslandView::Card, IslandView::Panel, IslandView::Selecting] {
            let mut r = Rig::new();
            r.model.show(busy.clone());
            r.model.tell(IslandError::SaveFailed);
            assert_eq!(r.model.view, busy);
            assert_eq!(r.model.island.waiting_error, Some(IslandError::SaveFailed));
            r.model.show(IslandView::Collapsed);
            assert_eq!(r.model.view, IslandView::Error(IslandError::SaveFailed), "it shows when the island is next idle");
            assert_eq!(r.model.island.waiting_error, None);
            r.cleanup();
        }
    }

    #[test]
    fn tell_when_idle_shows_at_once() {
        let mut r = Rig::new();
        r.model.tell(IslandError::DeleteFailed);
        assert_eq!(r.model.view, IslandView::Error(IslandError::DeleteFailed));
        r.cleanup();
    }

    #[test]
    fn is_busy_is_card_panel_and_selecting_only() {
        let mut r = Rig::new();
        for (v, busy) in [
            (IslandView::Collapsed, false),
            (IslandView::Peek, false),
            (IslandView::Selecting, true),
            (IslandView::Card, true),
            (IslandView::Panel, true),
            (IslandView::Error(IslandError::Paused), false),
            (IslandView::Confirm("x".into()), false),
            (IslandView::Nudge(30), false),
            (IslandView::Undo("x".into()), false),
        ] {
            r.model.view = v.clone();
            assert_eq!(r.model.is_busy(), busy, "{v:?}");
        }
        r.cleanup();
    }

    // ---- the error's own button ----

    #[test]
    fn the_permission_error_offers_the_fix_which_resets_access_and_dismisses() {
        let mut r = Rig::new();
        assert_eq!(IslandError::ScreenOff.fix(), Some(words::RESET_SCREEN));
        r.model.tell(IslandError::ScreenOff);
        r.model.error_fix();
        assert_eq!(r.cap.0.borrow().resets, 1);
        assert_eq!(r.model.view, IslandView::Collapsed);
        r.cleanup();
    }

    #[test]
    fn the_folder_error_fix_opens_settings_and_dismisses() {
        let mut r = Rig::new();
        r.model.tell(IslandError::FolderMissing);
        r.model.error_fix();
        assert_eq!(r.model.take_effects(), vec![Effect::OpenSettings]);
        assert_eq!(r.model.view, IslandView::Collapsed);
        r.cleanup();
    }

    #[test]
    fn error_fix_outside_an_error_does_nothing() {
        let mut r = Rig::new();
        r.model.show(IslandView::Card);
        r.model.error_fix();
        assert_eq!(r.model.view, IslandView::Card);
        assert!(r.model.take_effects().is_empty());
        r.cleanup();
    }

    // ---- the pointer (ModelChecks lines 366 to 400) ----

    #[test]
    fn peek_only_when_gestures_on_and_display_not_off() {
        let mut r = Rig::new();
        r.model.set_notch_gestures(true);
        r.model.pointer_entered();
        assert_eq!(r.model.view, IslandView::Peek, "gestures on: hover shows the peek");
        r.model.set_notch_gestures(false);
        assert_eq!(r.model.view, IslandView::Collapsed, "turning them off while the peek is up closes it");
        r.model.pointer_entered();
        assert!(r.model.view == IslandView::Collapsed && r.model.island.pointer_inside, "gestures off: no peek");
        r.model.pointer_left();
        r.model.set_notch_gestures(true);
        r.model.pointer_entered();
        assert_eq!(r.model.view, IslandView::Peek, "enabled again: the peek is back");
        r.model.pointer_left();
        assert_eq!(r.model.view, IslandView::Collapsed, "leaving closes the peek");
        assert!(!r.model.island.pointer_inside);

        r.model.set_display(DisplayStyle::Off);
        r.model.pointer_entered();
        assert!(r.model.view == IslandView::Collapsed && r.model.island.pointer_inside && !r.model.hover_opens_peek(), "display Off: no peek");
        r.model.pointer_left();
        r.model.set_display(DisplayStyle::Automatic);
        r.model.pointer_entered();
        assert_eq!(r.model.view, IslandView::Peek, "display Off then Automatic: the peek is back");
        r.model.set_display(DisplayStyle::Off);
        assert_eq!(r.model.view, IslandView::Collapsed, "choosing Off while the peek is up closes it");
        r.cleanup();
    }

    #[test]
    fn pointer_entering_a_busy_island_does_not_change_its_view() {
        let mut r = Rig::new();
        r.model.set_notch_gestures(true);
        for v in [IslandView::Selecting, IslandView::Panel, IslandView::Error(IslandError::Paused)] {
            r.model.show(v.clone());
            r.model.pointer_entered();
            assert_eq!(r.model.view, v);
            r.model.pointer_left();
            assert_eq!(r.model.view, v);
        }
        r.cleanup();
    }

    #[test]
    fn the_pointer_on_a_card_cancels_idle_and_leaving_rearms_a_shorter_one() {
        let mut r = Rig::new();
        r.model.show(IslandView::Card);
        r.model.card.has_keyboard = true;
        r.model.arm_idle(note_rules::IDLE_SECONDS);
        r.model.pointer_entered();
        assert!(!r.sched.is_pending(Timer::Idle));
        r.model.pointer_left();
        assert_eq!(r.sched.seconds(Timer::Idle), Some(note_rules::HOVER_REARM_SECONDS));
        r.cleanup();
    }

    // ---- the click on the island ----

    #[test]
    fn a_click_on_the_collapsed_island_opens_the_timeline_only_with_gestures_on() {
        let mut r = Rig::new();
        r.model.set_notch_gestures(false);
        r.model.click_island();
        assert_eq!(r.model.view, IslandView::Collapsed, "gestures off: a click does nothing");
        r.model.set_notch_gestures(true);
        r.model.click_island();
        assert_eq!(r.model.view, IslandView::Panel);
        r.cleanup();
    }

    #[test]
    fn a_click_on_another_view_does_nothing() {
        let mut r = Rig::new();
        for v in [IslandView::Selecting, IslandView::Error(IslandError::Paused), IslandView::Confirm("x".into())] {
            r.model.view = v.clone();
            r.model.click_island();
            assert_eq!(r.model.view, v);
        }
        r.cleanup();
    }

    // ---- autohide (RevealChecks, "the model") ----

    #[test]
    fn an_unwired_model_never_hides() {
        let r = Rig::new();
        assert!(!r.model.island_hidden() && !r.model.hides_idle_island() && r.model.settings.hide_when_idle);
        r.cleanup();
    }

    #[test]
    fn reveal_only_on_a_notchless_screen_with_gestures_on() {
        let mut r = Rig::new();
        notchless(&mut r);
        assert!(r.model.island_hidden(), "notchless, on, gestures on, collapsed, not revealed");
        r.model.reveal_island();
        assert!(r.model.island.revealed && !r.model.island_hidden(), "revealed shows it");
        r.model.unreveal_island();
        assert!(r.model.island_hidden(), "unrevealed hides it again");
        r.model.set_hide_when_idle(false);
        assert!(!r.model.island_hidden() && !r.model.hides_idle_island(), "the setting off shows it");
        r.model.set_hide_when_idle(true);
        r.model.set_notch_gestures(false);
        assert!(r.model.island_hidden() && r.model.hides_idle_island(), "gestures off keeps it hidden");
        assert!(!r.model.watches_reveal(), "and the strip is not watched");
        r.model.reveal_island();
        assert!(!r.model.island.revealed && r.model.island_hidden(), "reveal is ignored when gestures are off");
        r.model.set_notch_gestures(true);
        assert!(r.model.watches_reveal() && r.model.island_hidden());
        r.send(Event::ScreenChanged { notch: true });
        assert!(!r.model.island_hidden(), "a screen with a notch never hides");
        r.cleanup();
    }

    #[test]
    fn every_view_but_the_resting_one_is_drawn_and_clears_the_reveal() {
        let mut r = Rig::new();
        notchless(&mut r);
        for (name, v) in [
            ("peek", IslandView::Peek),
            ("selecting", IslandView::Selecting),
            ("card", IslandView::Card),
            ("panel", IslandView::Panel),
            ("error", IslandView::Error(IslandError::ScreenOff)),
            ("confirm", IslandView::Confirm(words::SAVED.into())),
            ("nudge", IslandView::Nudge(30)),
        ] {
            r.model.show(v);
            assert!(!r.model.island_hidden(), "{name} is drawn");
        }
        r.model.show(IslandView::Collapsed);
        r.model.reveal_island();
        r.model.show(IslandView::Card);
        assert!(!r.model.island.revealed, "another state clears the reveal");
        r.model.show(IslandView::Collapsed);
        assert!(r.model.island_hidden(), "and the island hides again after it");
        r.model.show(IslandView::Card);
        r.model.reveal_island();
        assert!(!r.model.island.revealed, "reveal is ignored while a card is up");
        r.model.show(IslandView::Collapsed);
        r.model.pointer_entered();
        r.model.reveal_island();
        assert!(r.model.view == IslandView::Peek && r.model.island.revealed && !r.model.island_hidden(), "a reveal on the peek is kept");
        r.cleanup();
    }

    #[test]
    fn an_error_and_a_nudge_do_not_wait_for_a_reveal() {
        let mut r = Rig::new();
        notchless(&mut r);
        r.model.tell(IslandError::ScreenOff);
        assert!(r.model.view == IslandView::Error(IslandError::ScreenOff) && !r.model.island_hidden());
        r.model.dismiss_error();
        assert!(r.model.island_hidden(), "dismissing the error hides again");
        r.model.show(IslandView::Nudge(45));
        assert!(!r.model.island_hidden());
        r.fire(Timer::Error);
        assert!(r.model.island_hidden(), "the nudge going away hides again");
        r.cleanup();
    }

    #[test]
    fn reveal_events_from_the_shell_reach_the_model() {
        let mut r = Rig::new();
        notchless(&mut r);
        r.send(Event::RevealEnter);
        assert!(r.model.island.revealed);
        r.send(Event::RevealLeave);
        assert!(!r.model.island.revealed);
        r.cleanup();
    }

    #[test]
    fn the_notchless_flag_is_false_until_the_shell_says_otherwise() {
        let mut r = Rig::new();
        assert!(!r.model.island.on_notchless_screen);
        r.send(Event::ScreenChanged { notch: false });
        assert!(r.model.island.on_notchless_screen);
        r.send(Event::ScreenChanged { notch: true });
        assert!(!r.model.island.on_notchless_screen);
        r.cleanup();
    }

    // ---- what the shell watches ----

    #[test]
    fn sync_watchers_drops_a_no_change_call() {
        let mut r = Rig::new();
        let before = r.pointer.0.borrow().len();
        assert_eq!(before, 1, "start configured it once");
        r.model.sync_watchers();
        r.model.sync_watchers();
        assert_eq!(r.pointer.0.borrow().len(), before, "a call that changes nothing never reaches the service");
        notchless(&mut r);
        assert_eq!(r.pointer.0.borrow().last(), Some(&(None, true)), "a notchless screen starts watching the strip");
        let n = r.pointer.0.borrow().len();
        assert_eq!(n, before + 1);
        r.send(Event::RevealEnter);
        assert_eq!(r.pointer.0.borrow().len(), n, "an event that changes nothing reaches nothing");
        r.cleanup();
    }

    #[test]
    fn sync_watchers_follows_the_corner_and_pause() {
        let mut r = Rig::new();
        r.model.set_corner(Some(Corner::Bl));
        r.model.sync_watchers();
        assert_eq!(r.pointer.0.borrow().last(), Some(&(Some(Corner::Bl), false)));
        r.model.set_paused(true);
        r.model.sync_watchers();
        assert_eq!(r.pointer.0.borrow().last(), Some(&(None, false)), "the corner watches nothing while paused");
        r.model.set_paused(false);
        r.model.sync_watchers();
        assert_eq!(r.pointer.0.borrow().last(), Some(&(Some(Corner::Bl), false)));
        r.cleanup();
    }

    // ---- what the page and the window get ----

    #[test]
    fn fill_island_and_presentation_agree_on_view_and_hidden() {
        let mut r = Rig::new();
        notchless(&mut r);
        let mut ui = UiState::default();
        r.model.fill_island(&mut ui);
        let p = r.model.presentation();
        assert!(ui.hidden && p.hidden && ui.view == IslandView::Collapsed && p.view == IslandView::Collapsed);
        r.model.tell(IslandError::Paused);
        r.model.fill_island(&mut ui);
        let p = r.model.presentation();
        assert!(!ui.hidden && !p.hidden, "an error is drawn");
        assert_eq!(ui.view, IslandView::Error(IslandError::Paused));
        assert_eq!(p.view, ui.view);
        r.cleanup();
    }

    #[test]
    fn the_peek_and_the_panel_carry_what_the_hotkey_does() {
        let mut r = Rig::new();
        r.model.set_notch_gestures(true);
        r.model.pointer_entered();
        let mut ui = UiState::default();
        r.model.fill_island(&mut ui);
        assert_eq!(ui.does_now, words::DOES_IMAGE);
        r.model.pointer_left();
        r.front.0.borrow_mut().is_figma = true;
        r.model.show(IslandView::Panel);
        r.model.fill_island(&mut ui);
        assert_eq!(ui.does_now, words::DOES_FIGMA);
        r.cleanup();
    }
}
