//! The state machine's shared body. Lead-owned: do not edit without asking the lead.
//! Area files add `impl AppModel` blocks and own one state struct each (`IslandState`, `CardState`, `PanelState`, `SettingsState`).

use annote_core::comment;
use annote_core::item::{Item, Project};

use super::api::*;
use super::card::CardState;
use super::island::IslandState;
use super::library::Library;
use super::panel::PanelState;
use super::services::Services;
use super::settings::SettingsState;
use super::types::*;

pub struct AppModel {
    pub(crate) sv: Services,
    pub(crate) view: IslandView,
    pub(crate) projects: Vec<Project>,
    pub(crate) items: Vec<Item>,
    pub(crate) active_project: String,
    pub(crate) island: IslandState,
    pub(crate) card: CardState,
    pub(crate) panel: PanelState,
    pub(crate) settings: SettingsState,
    pub(crate) effects: Vec<Effect>,
    /// The Library window's state (sub-task 8). Its own channel, see `library/mod.rs`.
    pub(crate) library: Library,
    pub(crate) library_notice: Option<String>,
    pub(crate) library_capture_target: Option<String>,
    pub(crate) first_run: super::firstrun::FirstRunState,
}

impl AppModel {
    pub fn new(sv: Services) -> AppModel {
        let settings = SettingsState::load(sv.store.as_ref());
        AppModel {
            sv,
            view: IslandView::Collapsed,
            projects: vec![],
            items: vec![],
            active_project: String::new(),
            island: IslandState::default(),
            card: CardState::default(),
            panel: PanelState::default(),
            settings,
            effects: vec![],
            library: Library::default(),
            library_notice: None,
            library_capture_target: None,
            first_run: super::firstrun::FirstRunState::default(),
        }
    }

    /// Reads the vault from disk, makes the first project on first run, registers the hotkey and reads the system lists.
    pub fn start(&mut self) {
        let loaded = self.sv.vault.reload().and_then(|_| {
            if self.sv.vault.projects().is_empty() {
                self.sv.vault.create_project("My project").map(|_| ())
            } else {
                Ok(())
            }
        });
        if loaded.is_err() {
            self.view = IslandView::Error(IslandError::SaveFailed);
        }
        self.refresh();
        let saved = self.sv.store.get("active");
        self.active_project = match saved {
            Some(id) if self.projects.iter().any(|p| p.id == id) => id,
            _ => self.projects.first().map(|p| p.id.clone()).unwrap_or_default(),
        };
        self.start_settings();
        self.library.frame.sidebar = self.sv.store.get_bool("librarySidebar").unwrap_or(true);
        self.sync_watchers();
        let done = self.sv.store.get_bool(super::firstrun::DONE_KEY).unwrap_or(false);
        let saved_step = self.sv.store.get(super::firstrun::STEP_KEY).and_then(|s| super::firstrun::FirstRunStep::from_raw(&s));
        let project_names: Vec<String> = self.projects.iter().map(|p| p.name.clone()).collect();
        let granted = self.sv.capture.has_permission();
        if let Some(step) = super::firstrun::step_at_launch(&project_names, self.items.len(), done, saved_step, granted) {
            self.first_run.active = true;
            self.first_run.step = step;
        }
    }

    pub fn show_first_save(&mut self) {
        self.open_panel(PanelTab::Timeline);
    }

    // MARK: shared helpers, used by every area

    /// Reloads `projects` and `items` from what the vault holds in memory.
    pub fn refresh(&mut self) {
        self.projects = self.sv.vault.projects().to_vec();
        self.items = self.sv.vault.items().to_vec();
    }
    pub fn now(&self) -> i64 {
        self.sv.clock.now()
    }
    pub fn item(&self, id: i64) -> Option<&Item> {
        self.items.iter().find(|i| i.id == id)
    }
    pub fn project_exists(&self, id: &str) -> bool {
        self.projects.iter().any(|p| p.id == id)
    }
    pub fn active_name(&self) -> String {
        self.name_of(&self.active_project)
    }
    pub fn name_of(&self, project: &str) -> String {
        self.projects.iter().find(|p| p.id == project).map(|p| p.name.clone()).unwrap_or_else(|| project.to_string())
    }
    /// The Copy text for one item (`Comment.make`).
    pub fn comment(&self, i: &Item) -> String {
        comment::make(i, &self.sv.vault.root().to_string_lossy())
    }
    pub fn push_effect(&mut self, e: Effect) {
        self.effects.push(e);
    }
    /// What the model asked the shell to do since the last call.
    pub fn take_effects(&mut self) -> Vec<Effect> {
        std::mem::take(&mut self.effects)
    }
    pub fn view(&self) -> &IslandView {
        &self.view
    }

    // MARK: the one way in

    pub fn handle_event(&mut self, e: Event) {
        match e {
            Event::Hotkey => self.hotkey_pressed(),
            Event::CornerFired => self.corner_fired(),
            Event::RevealEnter => self.reveal_island(),
            Event::RevealLeave => self.unreveal_island(),
            Event::CaptureDone(o) => self.on_capture_done(o),
            Event::Timer(t) => self.on_timer(t),
            Event::ScreenChanged { notch } => self.on_screen_changed(notch),
            Event::UpdateFetched(r) => self.on_update_fetched(r),
            Event::UpdateDownloaded(r) => self.on_update_downloaded(r),
            Event::FeedbackPosted(r) => self.on_feedback_posted(r),
        }
        self.sync_watchers();
    }

    /// The page's JSON in, the new `UiState` as JSON out. `{"error": "..."}` when the command does not parse.
    pub fn handle_command_json(&mut self, json: &str) -> String {
        match serde_json::from_str::<Command>(json) {
            Ok(c) => {
                self.handle_command(c);
                self.state_json()
            }
            Err(e) => serde_json::json!({ "error": e.to_string() }).to_string(),
        }
    }

    pub fn state_json(&self) -> String {
        serde_json::to_string(&self.ui_state()).unwrap_or_else(|_| "{}".into())
    }

    pub fn handle_command(&mut self, c: Command) {
        use Command::*;
        match c {
            PointerEntered => self.pointer_entered(),
            PointerLeft => self.pointer_left(),
            ClickIsland => self.click_island(),
            DismissError => self.dismiss_error(),
            ErrorFix => self.error_fix(),
            DismissNudge => self.dismiss_nudge(),
            UndoFromIsland => self.undo_from_island(),

            CardClicked => self.card_clicked(),
            SetDraft { text } => self.set_draft(&text),
            CloseCard { mode } => self.close_card(mode.mode(), false, true),
            SaveAndCopyCard => self.save_and_copy_card(),
            CopyCardOnly => self.copy_card_only(),
            CopyCardImage => {
                self.copy_card_image();
            }
            DeleteCardItem => self.delete_card_item(),
            MoveCardItem { project } => self.move_card_item(&project),

            OpenPanel { tab } => self.open_panel(tab),
            ClosePanel { keep_text } => self.close_panel(keep_text),
            SetPanelDraft { text } => self.set_panel_draft(&text),
            SubmitPanelNote => {
                self.flush_panel_note();
            }
            StartEdit { id } => self.start_edit(id),
            SetEditDraft { text } => self.set_edit_draft(&text),
            SubmitEdit => self.submit_edit(),
            CopyItem { id } => self.copy_item(id),
            CopySummary => self.copy_summary(),
            SetWeekOffset { offset } => self.set_week_offset(offset),
            OpenItem { id } => self.open_item(id),

            SetActive { project } => self.set_active(&project),
            BeginNewProject => self.begin_new_project(),
            SetProjectDraft { text } => self.set_project_draft(&text),
            SubmitNewProject => {
                self.submit_new_project();
            }
            CancelNewProject => self.cancel_new_project(),

            SetDisplay { display } => {
                if let Some(d) = DisplayStyle::from_raw(&display) {
                    self.set_display(d)
                }
            }
            SetNotchGestures { on } => self.set_notch_gestures(on),
            SetPaused { on } => self.set_paused(on),
            SetHideWhenIdle { on } => self.set_hide_when_idle(on),
            SetNudge { on } => self.set_nudge(on),
            AssignHotkey { key_code, modifiers, key, double_tap } => {
                if let Some(h) = Command::hotkey(key_code, modifiers, &key, double_tap) {
                    self.assign_hotkey(&h);
                }
            }
            ResetHotkey => {
                self.reset_hotkey();
            }
            CloseHotkeyNotice => self.close_hotkey_notice(),
            SetCorner { corner } => self.set_corner(corner.as_deref().and_then(annote_core::hot_corner::Corner::from_raw)),
            ResetScreenAccess => self.reset_screen_access(),
        }
        self.sync_watchers();
    }

    /// Everything the page draws. Each area fills its own fields.
    pub fn ui_state(&self) -> UiState {
        let mut ui = UiState::default();
        self.fill_island(&mut ui);
        self.fill_card(&mut ui);
        self.fill_panel(&mut ui);
        self.fill_settings(&mut ui);
        ui
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::app::fakes::Rig;

    fn state(r: &mut Rig, json: &str) -> serde_json::Value {
        serde_json::from_str(&r.model.handle_command_json(json)).expect("state is JSON")
    }

    #[test]
    fn the_whole_loop_runs_through_json_only() {
        let mut r = Rig::new();
        r.send(Event::Hotkey);
        assert_eq!(r.cap.0.borrow().begins.len(), 1, "the hotkey starts a selection");
        r.send(Event::CaptureDone(Rig::shot()));
        let s = state(&mut r, r#"{"type":"setDraft","text":"Keep the grey nav"}"#);
        assert_eq!(s["view"]["kind"], "card");
        assert_eq!(s["cardHasKeyboard"], true);
        assert_eq!(s["draft"], "Keep the grey nav");
        let s = state(&mut r, r#"{"type":"closeCard","mode":"save"}"#);
        assert_eq!(s["view"]["kind"], "confirm");
        assert_eq!(s["view"]["value"], annote_core::words::SAVED);
        assert_eq!(s["timeline"][0]["note"], "Keep the grey nav");
        assert_eq!(s["timeline"][0]["hasNote"], true);
        assert_eq!(s["projects"].as_array().map(|a| a.len()), Some(1), "first run makes one project");
        assert_eq!(s["activeProject"], s["projects"][0]["id"]);
        r.cleanup();
    }

    #[test]
    fn a_bad_command_says_so_and_changes_nothing() {
        let mut r = Rig::new();
        let before = r.model.state_json();
        let out: serde_json::Value = serde_json::from_str(&r.model.handle_command_json(r#"{"type":"nope"}"#)).unwrap();
        assert!(out["error"].is_string());
        assert_eq!(before, r.model.state_json());
        r.cleanup();
    }

    #[test]
    fn items_written_here_are_found_by_a_new_launch() {
        let mut r = Rig::new();
        r.send(Event::Hotkey);
        r.send(Event::CaptureDone(Rig::shot()));
        let again = r.relaunch();
        assert_eq!(again.model.items.len(), 1, "the vault is the source of truth");
        r.cleanup();
    }

    #[test]
    fn command_fields_are_camel_case_like_the_page_sends_them() {
        let mut r = Rig::new();
        for json in [
            r#"{"type":"closePanel","keepText":false}"#,
            r#"{"type":"assignHotkey","keyCode":49,"modifiers":2,"key":"Space","doubleTap":false}"#,
        ] {
            let out: serde_json::Value = serde_json::from_str(&r.model.handle_command_json(json)).unwrap();
            assert!(out.get("error").is_none(), "{json} did not parse: {out}");
        }
        r.cleanup();
    }

    #[test]
    fn an_error_shows_its_words_and_its_button() {
        let mut r = Rig::new();
        r.cap.0.borrow_mut().has_permission = false;
        r.send(Event::Hotkey);
        let s: serde_json::Value = serde_json::from_str(&r.model.state_json()).unwrap();
        assert_eq!(s["view"]["kind"], "error");
        assert_eq!(s["view"]["value"]["code"], "screenOff");
        assert_eq!(s["view"]["value"]["fix"], annote_core::words::RESET_SCREEN);
        r.cleanup();
    }
}
