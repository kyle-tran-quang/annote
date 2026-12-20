//! AREA: card. Owner: the card agent. The save flow, the note card, delete and undo, Copy on the card, screen access.
//! Ported from `AppModel.swift` lines 89 to 105 (screen access), 394 to 560 (save, card, delete) and 800 to 960 (delete, undo, copy).
//!
//! The fields below are the ones other areas read. Add more as needed, but do not rename or remove these.

use annote_core::figma_link::{self, FigmaLink};
use annote_core::item::{Item, Kind, Props};
use annote_core::note_rules::{self, CloseMode};
use annote_core::{text, words};

use super::api::*;
use super::model::AppModel;
use super::types::*;

/// The preference key the Mac app uses too: the app version screen access was last asked for.
const SCREEN_ASKED_KEY: &str = "screenAskedVersion";

/// What Undo needs to put an item back: the item as it was (note and star included) and its pictures.
#[derive(Debug, Clone, PartialEq)]
pub struct DeletedItem {
    pub item: Item,
    pub image: Option<Vec<u8>>,
    pub edited: Option<Vec<u8>>,
}

#[derive(Default)]
pub struct CardState {
    pub item_id: Option<i64>,
    pub draft: String,
    pub has_keyboard: bool,
    /// A word that replaces the card's key hint for a moment: "Copied", "Image copied".
    pub status: Option<String>,
    /// A save is in flight (the selection is up). A second press does nothing.
    pub saving: bool,
    /// The Figma link read at the hotkey. It waits here until the selection ends (Swift keeps it in a local of `trigger`).
    pub link: Option<FigmaLink>,
    /// Whether the card that the running selection will open takes the keyboard.
    pub keyboard: bool,
    /// Deleted items, oldest first. Undo takes the newest. A stack: a second delete does not lose the first Undo.
    pub deleted: Vec<DeletedItem>,
    /// When the newest delete happened (whole seconds). Each delete restarts the `UNDO_SECONDS` for the whole stack.
    pub deleted_at: i64,
}

impl AppModel {
    // MARK: screen access

    /// Screen access is asked once per version of the app. Inside one version a save with no grant shows the island error.
    pub fn screen_asked(&self) -> bool {
        self.sv.store.get(SCREEN_ASKED_KEY).as_deref() == Some(self.sv.app_version.as_str())
    }
    /// True when this call asked.
    fn ask_screen_once(&mut self) -> bool {
        if self.screen_asked() {
            return false;
        }
        let v = self.sv.app_version.clone();
        self.sv.store.set(SCREEN_ASKED_KEY, &v);
        self.sv.capture.reset_permission(); // not just an ask: after an update a stale entry makes a plain ask show nothing
        true
    }
    /// The island error's button and Settings' button while access is off. Always acts.
    pub fn reset_screen_access(&mut self) {
        let v = self.sv.app_version.clone();
        self.sv.store.set(SCREEN_ASKED_KEY, &v);
        self.sv.capture.reset_permission();
    }

    // MARK: triggers and the save flow

    pub fn hotkey_pressed(&mut self) {
        self.trigger(false);
    }
    pub fn corner_fired(&mut self) {
        self.trigger(true);
    }

    fn trigger(&mut self, via_corner: bool) {
        if self.is_paused() {
            self.show(IslandView::Error(IslandError::Paused));
            return;
        }
        if self.view == IslandView::Card {
            self.close_card(CloseMode::Save, false, true);
            return;
        }
        if self.view == IslandView::Selecting || self.card.saving {
            return;
        }
        if !self.sv.vault.is_available() {
            self.show(IslandView::Error(IslandError::FolderMissing));
            return;
        }
        self.card.saving = true;
        self.flush_panel_note();
        let keyboard = !via_corner || note_rules::corner_takes_keyboard(self.sv.idle.seconds_since_key());
        let front = self.sv.front.read();
        let req = SelectionRequest { front_app: front.name.clone(), front_window: front.window_title.clone(), takes_keyboard: keyboard };
        // PRD 5.4: Frame only when Figma is in front AND the clipboard holds a Figma link with node-id. Read once, now.
        let link = if front.is_figma { self.sv.clipboard.read_string().and_then(|s| figma_link::parse(&s)) } else { None };
        if !self.sv.capture.has_permission() {
            self.ask_screen_once();
            self.card.saving = false;
            self.show(IslandView::Error(IslandError::ScreenOff));
            return;
        }
        self.card.link = link;
        self.card.keyboard = keyboard;
        self.show(IslandView::Selecting);
        self.sv.capture.begin(&req);
    }

    /// The selection ended. `Saved` writes the item and opens the card, the rest show the right error or collapse.
    pub fn on_capture_done(&mut self, o: CaptureOutcome) {
        self.card.saving = false;
        let link = self.card.link.take();
        let keyboard = self.card.keyboard;
        match o {
            CaptureOutcome::Cancelled => {
                self.library_capture_target = None;
                self.show(IslandView::Collapsed);
            }
            CaptureOutcome::NoPermission => {
                self.library_capture_target = None;
                self.show(IslandView::Error(IslandError::ScreenOff));
            }
            CaptureOutcome::Failed => {
                self.library_capture_target = None;
                self.show(IslandView::Error(IslandError::CaptureFailed));
            }
            // A Figma link read at the hotkey belongs to the Figma window then. If the person went elsewhere before choosing, it is not in the shot.
            CaptureOutcome::Saved(shot) => {
                let link = if shot.left_front_app { None } else { link };
                self.save(shot, link, keyboard)
            }
        }
    }

    fn save(&mut self, shot: Shot, link: Option<FigmaLink>, keyboard: bool) {
        let t = self.now();
        let lib_target = self.library_capture_target.take();
        let project = lib_target.as_deref().unwrap_or(&self.active_project).to_string();
        let added = match link {
            Some(l) => {
                let file = (!l.file_name.is_empty()).then(|| l.file_name.clone());
                let title = file.clone().unwrap_or_else(|| "Figma frame".to_string());
                let props = Props { link: Some(l.url.clone()), file, ..Props::default() };
                self.sv.vault.add(Kind::Frame, &title, props, Some(&shot.png), "", &project, t)
            }
            None => {
                let props = Props { app: Some(shot.app.clone()), window: Some(shot.window.clone()), size: Some(shot.size.clone()), ..Props::default() };
                self.sv.vault.add(Kind::Image, &format!("Screenshot of {}", shot.app), props, Some(&shot.png), "", &project, t)
            }
        };
        match added {
            Ok(it) => {
                self.refresh();
                if lib_target.is_some() {
                    self.lib_clear_query();
                    if self.library.frame.mode == crate::app::library::Mode::Arrange {
                        self.arrange_place(it.id);
                    }
                    self.library_select(it.id, true);
                    self.show(IslandView::Collapsed);
                } else {
                    self.open_card(it.id, keyboard);
                }
            }
            Err(_) => self.show(IslandView::Error(IslandError::SaveFailed)),
        }
    }

    // MARK: the card

    pub fn open_card(&mut self, id: i64, keyboard: bool) {
        self.card.item_id = Some(id);
        self.card.draft.clear();
        self.clear_card_status();
        self.card.has_keyboard = keyboard;
        self.show(IslandView::Card);
        self.arm_idle(note_rules::IDLE_SECONDS);
    }

    /// The user clicked into the note after a corner trigger that did not take the keyboard.
    pub fn card_clicked(&mut self) {
        if self.view == IslandView::Card {
            self.card.has_keyboard = true;
            self.sv.scheduler.cancel(Timer::Idle);
        }
    }
    pub fn set_draft(&mut self, t: &str) {
        self.card.draft = t.to_string();
        if text::trim_ws(&self.card.draft).is_empty() {
            self.arm_idle(note_rules::IDLE_SECONDS);
        } else {
            self.sv.scheduler.cancel(Timer::Idle);
        }
    }
    /// Return, the Save button, clicking away and the hotkey keep the text. Esc drops it. `announce: false` is for the app
    /// closing the card on its way to something else (the panel, a move, a screenshot).
    pub fn close_card(&mut self, mode: CloseMode, copy: bool, announce: bool) {
        if self.view != IslandView::Card {
            return;
        }
        let Some(id) = self.card.item_id else { return };
        if let Some(n) = note_rules::note_to_store(mode, &self.card.draft) {
            let _ = self.sv.vault.set_note(id, &n);
        }
        self.refresh();
        if copy {
            if let Some(it) = self.item(id) {
                let c = self.comment(it);
                self.sv.clipboard.write_text(&c);
            }
        }
        self.card.draft.clear();
        self.card.item_id = None;
        self.card.has_keyboard = false;
        self.clear_card_status();
        if copy {
            self.show(IslandView::Confirm(words::SAVED_COPIED.into()));
        } else if announce && mode == CloseMode::Save {
            self.show(IslandView::Confirm(words::SAVED.into()));
        } else {
            self.show(IslandView::Collapsed);
        }
    }
    pub fn save_and_copy_card(&mut self) {
        self.close_card(CloseMode::Save, true, true);
    }
    /// "Copy only" in the Save menu. Copies the comment as it would read with the typed note and keeps the card open and the item
    /// as it is: nothing is saved, nothing closes, the keyboard and the draft stay.
    pub fn copy_card_only(&mut self) {
        if self.view != IslandView::Card {
            return;
        }
        let Some(mut it) = self.card_item().cloned() else { return };
        let t = text::trim_ws(&self.card.draft);
        if !t.is_empty() {
            it.note = t.to_string();
        }
        let c = self.comment(&it);
        self.sv.clipboard.write_text(&c);
        self.set_card_status(words::COPIED);
    }
    /// A click on the picture. Writes the PNG to the clipboard, leaves the island open. False for an item with no picture.
    pub fn copy_card_image(&mut self) -> bool {
        if self.view != IslandView::Card {
            return false;
        }
        let Some(it) = self.card_item() else { return false };
        if !matches!(it.kind, Kind::Frame | Kind::Image) {
            return false;
        }
        let Some(png) = self.sv.vault.shown_image_path(it).and_then(|p| std::fs::read(p).ok()) else { return false };
        self.sv.clipboard.write_png(&png, None);
        self.set_card_status(words::IMAGE_COPIED);
        true
    }
    fn set_card_status(&mut self, s: &str) {
        self.card.status = Some(s.to_string());
        self.sv.scheduler.after(note_rules::TOAST_SECONDS, Timer::CardStatus);
    }
    fn clear_card_status(&mut self) {
        self.card.status = None;
        self.sv.scheduler.cancel(Timer::CardStatus);
    }
    pub fn on_card_status_timer(&mut self) {
        self.card.status = None;
    }

    /// Delete, in red on the card. Removes what this card saved and shows the Undo message. A failed delete keeps the card and says so.
    pub fn delete_card_item(&mut self) {
        if self.view != IslandView::Card {
            return;
        }
        let Some(id) = self.card.item_id else { return };
        let Some(kind) = self.item(id).map(|i| i.kind) else { return };
        if !self.delete(id) {
            self.tell(IslandError::DeleteFailed);
            return;
        }
        self.card.draft.clear();
        self.card.item_id = None;
        self.card.has_keyboard = false;
        self.clear_card_status();
        // "Note deleted" with an Undo button, for as long as the delete can be undone. Another kind keeps the word it had.
        let said = if kind == Kind::Note { words::NOTE_DELETED } else { words::DELETED };
        self.show(IslandView::Undo(said.into()));
    }
    /// The card's project menu. Moves this item and makes that project the one saves go to. The same project again changes nothing.
    pub fn move_card_item(&mut self, project: &str) {
        let Some(id) = self.card.item_id else { return };
        if !self.project_exists(project) {
            return;
        }
        if self.item(id).map(|i| i.project.as_str()) != Some(project) {
            if self.sv.vault.move_item(id, project).is_err() {
                self.tell(IslandError::SaveFailed);
                return;
            }
            self.refresh();
        }
        self.set_active(project);
    }
    /// The island's Undo button: brings back the newest deleted item and closes the message. If something else already brought it
    /// back there is nothing to restore and the message just closes. A restore that fails stays on the island as an error.
    pub fn undo_from_island(&mut self) {
        if !matches!(self.view, IslandView::Undo(_)) {
            return;
        }
        self.drop_expired_deletes();
        let restored = self.card.deleted.is_empty() || self.undo_delete().is_some();
        self.show(IslandView::Collapsed);
        if !restored {
            self.tell(IslandError::UndoFailed);
        }
    }

    // MARK: delete and undo (used by other areas)

    /// There is no timer for Undo's life, so a delete older than `UNDO_SECONDS` is dropped when next looked at. The clock counts
    /// whole seconds, so Undo may last up to a second longer than 6 s, never shorter.
    fn drop_expired_deletes(&mut self) {
        if !self.card.deleted.is_empty() && self.now() - self.card.deleted_at > note_rules::UNDO_SECONDS as i64 {
            self.card.deleted.clear();
        }
    }
    /// The newest deleted item, for an Undo bar.
    pub fn deleted_item(&mut self) -> Option<&Item> {
        self.drop_expired_deletes();
        self.card.deleted.last().map(|d| &d.item)
    }
    /// Removes an item (to the trash) and keeps what Undo needs for `NoteRules::UNDO_SECONDS`. False when it failed.
    pub fn delete(&mut self, id: i64) -> bool {
        let Some(it) = self.item(id).cloned() else { return false };
        self.drop_expired_deletes();
        let image = self.sv.vault.image_path(&it).and_then(|p| std::fs::read(p).ok());
        let edited = it
            .edited
            .as_deref()
            .filter(|e| annote_core::vault::is_edit_path(e))
            .and_then(|e| std::fs::read(self.sv.vault.root().join(&it.project).join(e)).ok());
        if self.sv.vault.trash(id).is_err() {
            return false;
        }
        self.card.deleted.push(DeletedItem { item: it, image, edited });
        self.card.deleted_at = self.now();
        self.refresh();
        true
    }
    /// Brings back the newest deleted item. None when there is none or it failed.
    pub fn undo_delete(&mut self) -> Option<i64> {
        self.drop_expired_deletes();
        let d = self.card.deleted.last()?.clone();
        if self.sv.vault.restore(&d.item, &d.item.project, d.image.as_deref(), d.edited.as_deref()).is_err() {
            return None;
        }
        self.card.deleted.pop();
        self.refresh();
        Some(d.item.id)
    }

    // MARK: idle

    /// Gives the keyboard back after a while when the card is empty. Starts `Timer::Idle`.
    pub fn arm_idle(&mut self, seconds: f64) {
        self.sv.scheduler.cancel(Timer::Idle);
        if self.view != IslandView::Card || !self.card.has_keyboard {
            return;
        }
        self.sv.scheduler.after(seconds, Timer::Idle);
    }
    pub fn on_idle_timer(&mut self) {
        if self.view == IslandView::Card
            && self.card.has_keyboard
            && !self.island.hold_idle
            && !self.panel.naming_project
            && note_rules::should_idle_close(&self.card.draft, self.island.pointer_inside)
        {
            self.card.has_keyboard = false;
        }
    }

    pub fn card_item(&self) -> Option<&Item> {
        self.card.item_id.and_then(|id| self.item(id))
    }
    pub fn fill_card(&self, ui: &mut UiState) {
        ui.card_item = self.card_item().map(|i| ItemView::new(&self.sv.vault, i));
        ui.draft = self.card.draft.clone();
        ui.card_has_keyboard = self.card.has_keyboard;
        ui.card_status = self.card.status.clone();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::app::fakes::Rig;
    use crate::app::services::Store;
    use annote_core::vault::Vault;

    const LINK: &str = "https://www.figma.com/design/AbCdEfGhIjKlMnOpQr/Mock-up?node-id=1-3";

    /// The hotkey, then a selection that ends with a picture (Swift `open`: hotkeyPressed and settle).
    fn open(r: &mut Rig) {
        r.send(Event::Hotkey);
        r.send(Event::CaptureDone(Rig::shot()));
    }
    fn view(r: &Rig) -> IslandView {
        r.model.view().clone()
    }
    /// A Note item made straight in the vault, with its card open (Swift `noteCard`, without the panel).
    fn note_card(r: &mut Rig, text: &str) -> i64 {
        let project = r.model.active_project.clone();
        let created = r.model.now();
        let it = r.model.sv.vault.add(Kind::Note, text, Props::default(), None, text, &project, created).unwrap();
        r.model.refresh();
        r.model.open_card(it.id, true);
        it.id
    }

    // ---- the save flow ----

    #[test]
    fn hotkey_saves_an_image_item_then_opens_the_card_with_the_keyboard() {
        let mut r = Rig::new();
        r.send(Event::Hotkey);
        assert_eq!(view(&r), IslandView::Selecting);
        {
            let c = r.cap.0.borrow();
            assert_eq!(c.begins.len(), 1);
            assert_eq!((c.begins[0].front_app.as_str(), c.begins[0].front_window.as_str()), ("Notes", "Untitled"));
            assert!(c.begins[0].takes_keyboard);
        }
        assert!(r.model.items.is_empty(), "nothing is saved until the selection ends");
        r.send(Event::CaptureDone(Rig::shot()));
        assert_eq!(view(&r), IslandView::Card);
        assert_eq!(r.model.items.len(), 1);
        let it = r.model.items[0].clone();
        assert_eq!(it.kind, Kind::Image);
        assert_eq!(it.title, "Screenshot of Notes");
        assert_eq!(it.props.app.as_deref(), Some("Notes"));
        assert_eq!(it.props.window.as_deref(), Some("Untitled"));
        assert_eq!(it.props.size.as_deref(), Some("640 x 420"));
        assert_eq!(it.created, r.clock.0.get());
        assert!(r.model.sv.vault.image_path(&it).unwrap().exists());
        assert_eq!(r.model.card.item_id, Some(it.id));
        assert!(r.model.card.has_keyboard);
        assert_eq!(r.sched.seconds(Timer::Idle), Some(note_rules::IDLE_SECONDS));
        assert!(r.cap.0.borrow().begins.len() == 1);
        r.cleanup();
    }

    #[test]
    fn a_second_press_while_selecting_does_nothing() {
        let mut r = Rig::new();
        r.send(Event::Hotkey);
        r.send(Event::Hotkey);
        r.send(Event::CornerFired);
        assert_eq!(r.cap.0.borrow().begins.len(), 1);
        assert_eq!(view(&r), IslandView::Selecting);
        r.cleanup();
    }

    #[test]
    fn a_selection_that_ends_without_a_picture_shows_the_right_thing() {
        let mut r = Rig::new();
        r.send(Event::Hotkey);
        r.send(Event::CaptureDone(CaptureOutcome::Cancelled));
        assert_eq!(view(&r), IslandView::Collapsed);
        r.send(Event::Hotkey);
        r.send(Event::CaptureDone(CaptureOutcome::NoPermission));
        assert_eq!(view(&r), IslandView::Error(IslandError::ScreenOff));
        r.model.dismiss_error();
        r.send(Event::Hotkey);
        r.send(Event::CaptureDone(CaptureOutcome::Failed));
        assert_eq!(view(&r), IslandView::Error(IslandError::CaptureFailed));
        assert!(r.model.items.is_empty());
        assert!(!r.model.card.saving, "a failed selection lets the next press start one");
        r.model.dismiss_error();
        r.send(Event::Hotkey);
        assert_eq!(view(&r), IslandView::Selecting);
        r.cleanup();
    }

    #[test]
    fn a_save_that_cannot_be_written_says_so() {
        let mut r = Rig::new();
        r.send(Event::Hotkey);
        r.model.active_project = "no such project".into();
        r.send(Event::CaptureDone(Rig::shot()));
        assert_eq!(view(&r), IslandView::Error(IslandError::SaveFailed));
        assert!(r.model.items.is_empty());
        r.cleanup();
    }

    #[test]
    fn paused_shows_paused_and_saves_nothing() {
        let mut r = Rig::new();
        r.model.settings.paused = true;
        r.send(Event::Hotkey);
        assert_eq!(view(&r), IslandView::Error(IslandError::Paused));
        assert!(r.model.items.is_empty());
        assert!(r.cap.0.borrow().begins.is_empty());
        r.cleanup();
    }

    #[test]
    fn a_missing_save_folder_shows_folder_missing() {
        let mut r = Rig::new();
        std::fs::remove_dir_all(&r.root).unwrap();
        std::fs::write(&r.root, b"not a folder").unwrap();
        r.send(Event::Hotkey);
        assert_eq!(view(&r), IslandView::Error(IslandError::FolderMissing));
        assert!(r.cap.0.borrow().begins.is_empty());
        let _ = std::fs::remove_file(&r.root);
    }

    #[test]
    fn the_hotkey_again_saves_what_is_typed() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.set_draft("kept by the hotkey");
        r.send(Event::Hotkey);
        assert_eq!(view(&r), IslandView::Confirm(words::SAVED.into()));
        assert_eq!(r.model.items.len(), 1);
        assert_eq!(r.model.items[0].note, "kept by the hotkey");
        r.cleanup();
    }

    // ---- the hot corner never swallows a sentence ----

    #[test]
    fn a_corner_within_two_seconds_of_typing_opens_the_card_without_the_keyboard() {
        let mut r = Rig::new();
        r.idle.0.set((0.5, 0.5));
        r.send(Event::CornerFired);
        assert!(!r.cap.0.borrow().begins[0].takes_keyboard);
        r.send(Event::CaptureDone(Rig::shot()));
        assert_eq!(view(&r), IslandView::Card);
        assert!(!r.model.card.has_keyboard);
        assert!(!r.sched.is_pending(Timer::Idle), "a card with no keyboard arms no idle timer");
        r.model.card_clicked();
        assert!(r.model.card.has_keyboard);
        r.cleanup();
    }

    #[test]
    fn a_corner_after_a_pause_takes_the_keyboard() {
        let mut r = Rig::new();
        r.idle.0.set((3.0, 3.0));
        r.send(Event::CornerFired);
        r.send(Event::CaptureDone(Rig::shot()));
        assert!(r.model.card.has_keyboard);
        r.cleanup();
    }

    #[test]
    fn the_hotkey_takes_the_keyboard_even_right_after_typing() {
        let mut r = Rig::new();
        r.idle.0.set((0.1, 0.1));
        open(&mut r);
        assert!(r.model.card.has_keyboard);
        r.cleanup();
    }

    // ---- Figma ----

    #[test]
    fn the_clipboard_is_read_once_and_only_when_figma_is_in_front() {
        let mut r = Rig::new();
        r.clip.0.borrow_mut().text = Some(LINK.into());
        open(&mut r);
        assert_eq!(r.clip.0.borrow().reads, 0, "Notes is in front: the clipboard is not touched");
        assert_eq!(r.model.items[0].kind, Kind::Image);
        r.cleanup();

        let mut r = Rig::new();
        r.front.0.borrow_mut().is_figma = true;
        r.clip.0.borrow_mut().text = Some(LINK.into());
        r.send(Event::Hotkey);
        assert_eq!(r.clip.0.borrow().reads, 1);
        r.send(Event::CaptureDone(Rig::shot()));
        assert_eq!(r.clip.0.borrow().reads, 1, "read once, at the hotkey");
        let it = &r.model.items[0];
        assert_eq!(it.kind, Kind::Frame);
        assert_eq!(it.title, "Mock up");
        assert_eq!(it.props.link.as_deref(), Some(LINK));
        assert_eq!(it.props.file.as_deref(), Some("Mock up"));
        assert!(r.model.card.link.is_none(), "the link is not kept past the selection");
        r.cleanup();
    }

    #[test]
    fn figma_in_front_without_a_figma_link_on_the_clipboard_saves_an_image() {
        let mut r = Rig::new();
        r.front.0.borrow_mut().is_figma = true;
        r.clip.0.borrow_mut().text = Some("buy milk".into());
        open(&mut r);
        assert_eq!(r.model.items[0].kind, Kind::Image);
        assert_eq!(r.clip.0.borrow().reads, 1);
        r.cleanup();
    }

    #[test]
    fn a_link_is_dropped_when_the_person_left_the_front_app() {
        let mut r = Rig::new();
        r.front.0.borrow_mut().is_figma = true;
        r.clip.0.borrow_mut().text = Some(LINK.into());
        r.send(Event::Hotkey);
        r.send(Event::CaptureDone(CaptureOutcome::Saved(Shot {
            png: vec![1],
            app: "Safari".into(),
            window: "News".into(),
            size: "10 x 10".into(),
            left_front_app: true,
        })));
        let it = &r.model.items[0];
        assert_eq!(it.kind, Kind::Image);
        assert_eq!(it.title, "Screenshot of Safari");
        assert!(it.props.link.is_none());
        r.cleanup();
    }

    #[test]
    fn a_link_does_not_outlive_a_cancelled_selection() {
        let mut r = Rig::new();
        r.front.0.borrow_mut().is_figma = true;
        r.clip.0.borrow_mut().text = Some(LINK.into());
        r.send(Event::Hotkey);
        r.send(Event::CaptureDone(CaptureOutcome::Cancelled));
        r.front.0.borrow_mut().is_figma = false;
        open(&mut r);
        assert_eq!(r.model.items[0].kind, Kind::Image);
        r.cleanup();
    }

    // ---- screen access ----

    #[test]
    fn no_permission_asks_once_per_version_then_shows_screen_off() {
        let mut r = Rig::new();
        r.cap.0.borrow_mut().has_permission = false;
        r.send(Event::Hotkey);
        assert_eq!(view(&r), IslandView::Error(IslandError::ScreenOff));
        assert_eq!(r.cap.0.borrow().resets, 1);
        assert!(r.model.screen_asked());
        assert_eq!(r.store.get("screenAskedVersion").as_deref(), Some("0.1.0"));
        assert!(r.cap.0.borrow().begins.is_empty());
        assert!(!r.model.card.saving);
        r.send(Event::Hotkey);
        assert_eq!(view(&r), IslandView::Error(IslandError::ScreenOff));
        assert_eq!(r.cap.0.borrow().resets, 1, "the second press does not ask again");
        r.store.set("screenAskedVersion", "0.0.1");
        assert!(!r.model.screen_asked());
        r.send(Event::Hotkey);
        assert_eq!(r.cap.0.borrow().resets, 2, "a new version may ask once more");
        assert!(r.model.screen_asked());
        r.cleanup();
    }

    #[test]
    fn reset_screen_access_always_acts() {
        let mut r = Rig::new();
        r.model.reset_screen_access();
        r.model.reset_screen_access();
        assert_eq!(r.cap.0.borrow().resets, 2);
        assert_eq!(r.store.get("screenAskedVersion").as_deref(), Some("0.1.0"));
        r.cleanup();
    }

    // ---- Save, Esc, and what the card says ----

    #[test]
    fn return_saves_the_typed_note_and_says_saved() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.set_draft("kept");
        r.model.close_card(CloseMode::Save, false, true);
        assert_eq!(r.model.items[0].note, "kept");
        assert!(r.model.card.item_id.is_none());
        assert_eq!(view(&r), IslandView::Confirm(words::SAVED.into()));
        assert_eq!(r.model.items.len(), 1);
        let fresh = {
            let mut v = Vault::new(&r.root);
            v.reload().unwrap();
            v
        };
        assert_eq!(fresh.items()[0].note, "kept");
        r.cleanup();
    }

    #[test]
    fn the_close_command_from_the_page_saves_too() {
        let mut r = Rig::new();
        open(&mut r);
        r.cmd(Command::SetDraft { text: "from the page".into() });
        r.cmd(Command::CloseCard { mode: CloseKind::Save });
        assert_eq!(r.model.items[0].note, "from the page");
        r.cleanup();
    }

    #[test]
    fn save_with_an_empty_note_keeps_the_item_with_no_note() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.close_card(CloseMode::Save, false, true);
        assert_eq!(r.model.items.len(), 1);
        assert!(r.model.items[0].note.is_empty());
        assert_eq!(view(&r), IslandView::Confirm(words::SAVED.into()));
        r.cleanup();
    }

    #[test]
    fn esc_keeps_the_item_with_no_note_and_says_nothing() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.set_draft("dropped");
        r.model.close_card(CloseMode::Skip, false, true);
        assert_eq!(r.model.items.len(), 1);
        assert!(r.model.items[0].note.is_empty());
        assert_eq!(view(&r), IslandView::Collapsed);
        r.cleanup();
    }

    #[test]
    fn a_close_the_app_makes_says_nothing() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.set_draft("kept");
        r.model.close_card(CloseMode::Save, false, false);
        assert_eq!(view(&r), IslandView::Collapsed);
        assert_eq!(r.model.items[0].note, "kept");
        r.cleanup();
    }

    #[test]
    fn closing_with_no_card_open_does_nothing() {
        let mut r = Rig::new();
        r.model.close_card(CloseMode::Save, true, true);
        assert_eq!(view(&r), IslandView::Collapsed);
        assert!(r.clip.0.borrow().writes.is_empty());
        r.cleanup();
    }

    #[test]
    fn a_message_that_arrived_while_the_card_was_open_waits_behind_saved() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.tell(IslandError::Paused);
        r.model.close_card(CloseMode::Save, false, true);
        assert_eq!(view(&r), IslandView::Confirm(words::SAVED.into()));
        r.fire(Timer::Toast);
        assert_eq!(view(&r), IslandView::Error(IslandError::Paused));
        r.cleanup();
    }

    #[test]
    fn save_and_copy_saves_copies_the_comment_and_says_so() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.set_draft("Because");
        r.model.save_and_copy_card();
        assert_eq!(r.model.items[0].note, "Because");
        assert!(r.clip.0.borrow().writes.last().unwrap().contains("Note: Because"));
        assert_eq!(view(&r), IslandView::Confirm(words::SAVED_COPIED.into()));
        r.cleanup();
    }

    // ---- Copy only, and the picture ----

    #[test]
    fn copy_only_keeps_the_card_open_and_saves_nothing() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.set_draft("  typed but not saved  ");
        r.model.copy_card_only();
        let out = r.clip.0.borrow().writes.last().cloned().unwrap_or_default();
        assert!(out.contains("Note: typed but not saved"), "{out}");
        assert_eq!(view(&r), IslandView::Card);
        assert!(r.model.card.has_keyboard);
        assert!(r.model.items[0].note.is_empty());
        assert_eq!(r.model.card.draft, "  typed but not saved  ");
        assert_eq!(r.model.card.status.as_deref(), Some(words::COPIED));
        assert_eq!(r.sched.seconds(Timer::CardStatus), Some(note_rules::TOAST_SECONDS));
        assert_eq!(r.clip.0.borrow().reads, 0);
        r.fire(Timer::CardStatus);
        assert!(r.model.card.status.is_none(), "the status clears itself");
        r.model.close_card(CloseMode::Skip, false, true);
        assert!(r.model.items[0].note.is_empty(), "Esc after Copy only still leaves the note empty");
        r.cleanup();
    }

    #[test]
    fn copy_only_with_no_note_has_no_note_line() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.copy_card_only();
        assert!(!r.clip.0.borrow().writes.last().unwrap().contains("Note:"));
        r.cleanup();
    }

    #[test]
    fn with_no_card_open_the_cards_actions_do_nothing() {
        let mut r = Rig::new();
        r.model.copy_card_only();
        assert!(!r.model.copy_card_image());
        r.model.delete_card_item();
        let c = r.clip.0.borrow();
        assert!(c.writes.is_empty() && c.pngs.is_empty());
        drop(c);
        assert_eq!(view(&r), IslandView::Collapsed);
        r.cleanup();
    }

    #[test]
    fn a_click_on_the_picture_writes_the_png_and_leaves_the_card_open() {
        let mut r = Rig::new();
        open(&mut r);
        let kb = r.model.card.has_keyboard;
        assert!(r.model.copy_card_image());
        assert_eq!(view(&r), IslandView::Card);
        assert!(r.model.card.item_id.is_some());
        {
            let c = r.clip.0.borrow();
            assert_eq!(c.pngs.len(), 1);
            assert_eq!(c.pngs[0].0, vec![1u8]);
            assert_eq!(c.pngs[0].1, None, "the write carries no text");
            assert_eq!(c.reads, 0, "a write, never a read");
        }
        assert_eq!(r.model.card.has_keyboard, kb);
        assert_eq!(r.model.card.status.as_deref(), Some(words::IMAGE_COPIED));
        assert_eq!(r.model.items.len(), 1);
        r.fire(Timer::CardStatus);
        assert!(r.model.card.status.is_none());
        r.cleanup();
    }

    #[test]
    fn closing_the_card_clears_a_status() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.copy_card_image();
        r.model.close_card(CloseMode::Save, false, true);
        assert!(r.model.card.status.is_none());
        assert!(!r.sched.is_pending(Timer::CardStatus));
        r.cleanup();
    }

    #[test]
    fn a_note_has_no_picture_to_copy() {
        let mut r = Rig::new();
        note_card(&mut r, "just text");
        assert!(!r.model.copy_card_image());
        assert!(r.clip.0.borrow().pngs.is_empty());
        r.cleanup();
    }

    // ---- the idle rule ----

    #[test]
    fn an_empty_card_hands_the_keyboard_back_by_itself_and_stays() {
        let mut r = Rig::new();
        open(&mut r);
        r.fire(Timer::Idle);
        assert_eq!(view(&r), IslandView::Card);
        assert!(!r.model.card.has_keyboard);
        assert_eq!(r.model.items.len(), 1);
        r.model.pointer_left();
        assert!(!r.sched.is_pending(Timer::Idle), "a keyboardless card arms no idle timer");
        r.model.card_clicked();
        assert!(r.model.card.has_keyboard);
        r.model.set_draft("back");
        r.model.set_draft("");
        assert_eq!(r.sched.seconds(Timer::Idle), Some(note_rules::IDLE_SECONDS), "emptying the note re-arms it");
        r.fire(Timer::Idle);
        r.model.close_card(CloseMode::Save, false, true);
        assert_eq!(view(&r), IslandView::Confirm(words::SAVED.into()));
        r.cleanup();
    }

    #[test]
    fn a_card_with_text_never_hands_the_keyboard_back() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.set_draft("mid sentence");
        assert!(!r.sched.is_pending(Timer::Idle));
        r.model.on_idle_timer();
        assert_eq!(view(&r), IslandView::Card);
        assert!(r.model.card.has_keyboard);
        r.cleanup();
    }

    #[test]
    fn the_pointer_on_the_card_or_the_microphone_or_a_name_field_holds_the_keyboard() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.island.pointer_inside = true;
        r.model.on_idle_timer();
        assert!(r.model.card.has_keyboard);
        r.model.island.pointer_inside = false;
        r.model.island.hold_idle = true;
        r.model.on_idle_timer();
        assert!(r.model.card.has_keyboard);
        r.model.island.hold_idle = false;
        r.model.panel.naming_project = true;
        r.model.on_idle_timer();
        assert!(r.model.card.has_keyboard);
        r.model.panel.naming_project = false;
        r.model.on_idle_timer();
        assert!(!r.model.card.has_keyboard);
        r.cleanup();
    }

    // ---- Delete and Undo ----

    #[test]
    fn delete_then_undo_brings_back_the_item_with_its_number_and_note() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.set_draft("Cut the tour.");
        r.model.close_card(CloseMode::Save, false, false);
        let id = r.model.items[0].id;
        r.model.open_card(id, true);
        r.model.delete_card_item();
        assert!(r.model.items.is_empty());
        assert_eq!(view(&r), IslandView::Undo(words::DELETED.into()));
        assert!(r.model.card.item_id.is_none());
        assert_eq!(r.model.deleted_item().map(|i| i.id), Some(id));
        assert_eq!(r.sched.seconds(Timer::Toast), Some(note_rules::UNDO_SECONDS));
        r.model.undo_from_island();
        assert_eq!(view(&r), IslandView::Collapsed);
        assert!(r.model.items.iter().any(|i| i.id == id && i.note == "Cut the tour."));
        assert!(r.model.card.deleted.is_empty());
        let mut fresh = Vault::new(&r.root);
        fresh.reload().unwrap();
        assert_eq!(fresh.item(id).map(|i| i.note.clone()).as_deref(), Some("Cut the tour."));
        let back = r.model.items[0].clone();
        assert!(r.model.sv.vault.image_path(&back).unwrap().exists(), "the picture came back with it");
        r.cleanup();
    }

    #[test]
    fn a_deleted_number_is_not_reused() {
        let mut r = Rig::new();
        open(&mut r);
        let first = r.model.items[0].id;
        r.model.delete_card_item();
        r.fire(Timer::Toast);
        open(&mut r);
        assert_eq!(r.model.items[0].id, first + 1);
        r.cleanup();
    }

    #[test]
    fn deleting_a_note_says_note_deleted_and_other_kinds_say_deleted() {
        let mut r = Rig::new();
        let id = note_card(&mut r, "Cut the tour.");
        r.model.delete_card_item();
        assert_eq!(view(&r), IslandView::Undo(words::NOTE_DELETED.into()));
        assert!(r.model.item(id).is_none());
        r.model.undo_from_island();
        assert!(r.model.item(id).is_some());
        r.cleanup();
    }

    #[test]
    fn delete_does_not_save_the_typed_note() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.set_draft("oops");
        r.model.delete_card_item();
        assert!(r.model.items.is_empty());
        assert_eq!(view(&r), IslandView::Undo(words::DELETED.into()));
        r.model.undo_from_island();
        assert!(r.model.items[0].note.is_empty());
        r.cleanup();
    }

    #[test]
    fn when_the_time_is_up_the_delete_can_no_longer_be_undone() {
        let mut r = Rig::new();
        let id = note_card(&mut r, "Keep this one.");
        r.model.delete_card_item();
        r.fire(Timer::Toast);
        assert_eq!(view(&r), IslandView::Collapsed);
        r.clock.0.set(r.clock.0.get() + 7);
        assert_eq!(r.model.undo_delete(), None);
        assert!(r.model.card.deleted.is_empty());
        assert!(r.model.item(id).is_none());
        r.cleanup();
    }

    #[test]
    fn a_second_delete_does_not_lose_the_first_undo() {
        let mut r = Rig::new();
        open(&mut r);
        let a = r.model.items[0].id;
        r.model.close_card(CloseMode::Save, false, false);
        open(&mut r);
        let b = r.model.items[0].id;
        r.model.close_card(CloseMode::Save, false, false);
        assert!(r.model.delete(a));
        r.clock.0.set(r.clock.0.get() + 4);
        assert!(r.model.delete(b));
        r.clock.0.set(r.clock.0.get() + 4);
        assert_eq!(r.model.undo_delete(), Some(b), "the newest first, and each delete restarts the 6 seconds");
        assert_eq!(r.model.undo_delete(), Some(a));
        assert_eq!(r.model.undo_delete(), None);
        r.cleanup();
    }

    #[test]
    fn an_undo_already_done_elsewhere_leaves_the_island_closing_quietly() {
        let mut r = Rig::new();
        let id = note_card(&mut r, "Back already.");
        r.model.delete_card_item();
        assert_eq!(r.model.undo_delete(), Some(id));
        let count = r.model.items.len();
        r.model.undo_from_island();
        assert_eq!(view(&r), IslandView::Collapsed);
        assert_eq!(r.model.items.len(), count);
        r.cleanup();
    }

    #[test]
    fn a_restore_that_fails_says_so_in_the_librarys_words() {
        let mut r = Rig::new();
        let id = note_card(&mut r, "Cannot return.");
        r.model.delete_card_item();
        let items = r.root.join(&r.model.active_project).join("items");
        std::fs::remove_dir_all(&items).unwrap();
        std::fs::write(&items, b"block").unwrap();
        r.model.undo_from_island();
        assert_eq!(view(&r), IslandView::Error(IslandError::UndoFailed));
        assert!(r.model.item(id).is_none());
        assert_eq!(IslandError::UndoFailed.text(), words::library::UNDO_FAILED);
        r.cleanup();
    }

    #[test]
    fn a_failed_delete_keeps_the_card_and_the_item_and_says_so_after_the_card_closes() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.sv.vault.trasher = Box::new(|_| Err(std::io::Error::other("boom")));
        r.model.delete_card_item();
        assert_eq!(view(&r), IslandView::Card);
        assert_eq!(r.model.items.len(), 1);
        assert!(r.model.card.item_id.is_some());
        assert!(r.model.card.deleted.is_empty());
        r.model.close_card(CloseMode::Save, false, true);
        r.fire(Timer::Toast);
        assert_eq!(view(&r), IslandView::Error(IslandError::DeleteFailed));
        r.cleanup();
    }

    #[test]
    fn undo_from_island_does_nothing_unless_the_undo_message_is_up() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.undo_from_island();
        assert_eq!(view(&r), IslandView::Card);
        r.cleanup();
    }

    // ---- move ----

    #[test]
    fn moving_the_cards_item_moves_it_and_makes_that_project_active() {
        let mut r = Rig::new();
        open(&mut r);
        let id = r.model.items[0].id;
        r.model.sv.vault.create_project("Other").unwrap();
        r.model.refresh();
        let other = r.model.projects.iter().find(|p| p.name == "Other").unwrap().id.clone();
        r.model.move_card_item(&other);
        assert_eq!(r.model.item(id).unwrap().project, other);
        assert_eq!(r.model.active_project, other);
        let before = r.model.items.clone();
        r.model.move_card_item(&other);
        assert_eq!(r.model.items, before, "the same project again changes nothing");
        r.model.move_card_item("no such project");
        assert_eq!(r.model.active_project, other);
        r.cleanup();
    }

    // ---- what the page draws ----

    #[test]
    fn fill_card_shows_the_item_the_draft_the_keyboard_and_the_status() {
        let mut r = Rig::new();
        let mut ui = UiState::default();
        r.model.fill_card(&mut ui);
        assert!(ui.card_item.is_none() && ui.draft.is_empty() && !ui.card_has_keyboard && ui.card_status.is_none());
        open(&mut r);
        r.model.set_draft("hello");
        r.model.copy_card_only();
        r.model.fill_card(&mut ui);
        assert_eq!(ui.card_item.as_ref().map(|i| i.id), Some(r.model.items[0].id));
        assert_eq!(ui.card_item.as_ref().map(|i| i.kind.as_str()), Some("Image"));
        assert_eq!(ui.draft, "hello");
        assert!(ui.card_has_keyboard);
        assert_eq!(ui.card_status.as_deref(), Some(words::COPIED));
        r.cleanup();
    }

    #[test]
    fn opening_the_card_clears_an_old_draft_and_status() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.set_draft("old");
        r.model.copy_card_only();
        r.model.close_card(CloseMode::Skip, false, true);
        open(&mut r);
        assert!(r.model.card.draft.is_empty());
        assert!(r.model.card.status.is_none());
        r.cleanup();
    }
}
