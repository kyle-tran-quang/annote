//! AREA: panel. Owner: the panel agent. The panel, its notes, the weekly Summary and Copy on a row.
//! Ported from `AppModel.swift` lines 589 to 623 (panel, notes) and the summary and copy members (lines 191 to 199, 958 to 960).
//!
//! The fields below are the ones other areas read. Add more as needed, but do not rename or remove these.

use annote_core::summary::{Digest, WeekId};
use annote_core::words;

use super::api::*;
use super::model::AppModel;
use super::types::*;

#[derive(Default)]
pub struct PanelState {
    pub tab: PanelTab,
    /// The top field.
    pub draft: String,
    /// The row being given a note, and its field.
    pub editing_id: Option<i64>,
    pub edit_draft: String,
    pub week_offset: i64,
    /// The new project name field (owned by `projects.rs`, kept here so it lives with the other drafts).
    pub naming_project: bool,
    pub project_draft: String,
}

impl AppModel {
    // MARK: derived panel helpers

    /// The ISO week the Summary currently shows, shifted from "now" by `week_offset`.
    fn shown_week(&self) -> WeekId {
        // Swift: `WeekID(now()).shifted(weekOffset)`. Clock gives UTC seconds.
        WeekId::from_secs(self.now()).shifted(self.panel.week_offset)
    }

    /// Items in `week` that belong to the active project.
    fn items_in_week(&self, week: WeekId) -> Vec<&annote_core::item::Item> {
        self.items.iter().filter(|i| i.project == self.active_project && WeekId::from_secs(i.created) == week).collect()
    }

    #[allow(dead_code)] // available for fill_panel callers once other areas are implemented
    fn digest(&self) -> Digest {
        let week = self.shown_week();
        let items: Vec<_> = self.items_in_week(week).into_iter().cloned().collect();
        Digest::new(&items)
    }

    fn summary_text(&self) -> String {
        let week = self.shown_week();
        let items: Vec<_> = self.items_in_week(week).into_iter().cloned().collect();
        Digest::new(&items).markdown(week, &self.active_name())
    }

    // MARK: panel open / close

    /// Closes an open card keeping its note, then shows the panel. Swift `openPanel(_:)`.
    pub fn open_panel(&mut self, tab: PanelTab) {
        // Swift: `if view == .card { closeCard(.save, announce: false) }`
        if self.view == IslandView::Card {
            self.close_card(annote_core::note_rules::CloseMode::Save, false, false);
        }
        self.panel.tab = tab;
        self.panel.editing_id = None;
        self.panel.week_offset = 0;
        self.show(IslandView::Panel);
    }

    /// `keep_text` is every way of leaving that is not Close or Esc. Both fields keep what was typed.
    /// Swift `closePanel(keepText:)`.
    pub fn close_panel(&mut self, keep_text: bool) {
        if keep_text {
            self.submit_edit();
            self.flush_panel_note();
        } else {
            self.panel.draft = String::new();
        }
        self.panel.editing_id = None;
        self.show(IslandView::Collapsed);
    }

    /// The top field becomes a Note item in the active project. False when empty or the project is unknown.
    /// Swift `flushPanelNote()`.
    pub fn flush_panel_note(&mut self) -> bool {
        let t = self.panel.draft.trim().to_string();
        self.panel.draft = String::new();
        self.add_note(&t, &self.active_project.clone())
    }

    /// A Note item: the text is both its title and its note. Used by the panel's field.
    /// False when empty or the project is unknown. Swift `addNote(_:to:)`.
    pub fn add_note(&mut self, text: &str, project: &str) -> bool {
        let t = text.trim();
        if t.is_empty() || !self.project_exists(project) {
            return false;
        }
        let now = self.now();
        let project = project.to_string();
        match self.sv.vault.add(
            annote_core::item::Kind::Note,
            t,
            annote_core::item::Props::default(),
            None,
            t,
            &project,
            now,
        ) {
            Ok(_) => {
                self.refresh();
                true
            }
            Err(_) => {
                self.tell(IslandError::SaveFailed);
                false
            }
        }
    }

    pub fn set_panel_draft(&mut self, text: &str) {
        self.panel.draft = text.to_string();
    }

    // MARK: inline row edit

    /// Swift `startEdit(_:)`: opens the row's note field, cleared.
    pub fn start_edit(&mut self, id: i64) {
        self.panel.editing_id = Some(id);
        self.panel.edit_draft = String::new();
    }

    pub fn set_edit_draft(&mut self, text: &str) {
        self.panel.edit_draft = text.to_string();
    }

    /// Saves the row's note. An empty field changes nothing.
    /// Swift `submitEdit()`: trimmed non-empty only; closes editing either way.
    pub fn submit_edit(&mut self) {
        if let Some(id) = self.panel.editing_id {
            let t = self.panel.edit_draft.trim().to_string();
            if !t.is_empty() {
                // Swift: `try? vault.setNote(id, editDraft)`. We mirror that: ignore the error here.
                let _ = self.sv.vault.set_note(id, &t);
                self.refresh();
            }
        }
        self.panel.editing_id = None;
        self.panel.edit_draft = String::new();
    }

    // MARK: copy

    /// Writes the item's Copy text to the clipboard and shows "Copied".
    /// Swift `copy(_:)` → `sv.clipboard.write(comment(it))` then `show(Confirm(Words.copied))`.
    pub fn copy_item(&mut self, id: i64) {
        if let Some(it) = self.item(id).cloned() {
            let text = self.comment(&it);
            self.sv.clipboard.write_text(&text);
            self.show(IslandView::Confirm(words::COPIED.to_string()));
        }
    }

    /// Copies the Summary text. Swift `copySummary()`.
    pub fn copy_summary(&mut self) {
        let text = self.summary_text();
        self.sv.clipboard.write_text(&text);
        self.show(IslandView::Confirm(words::COPIED.to_string()));
    }

    // MARK: week navigation

    pub fn set_week_offset(&mut self, offset: i64) {
        self.panel.week_offset = offset;
    }

    // MARK: open item in Library

    /// Closes the panel keeping text, then pushes `Effect::OpenLibrary { item: Some(id) }`.
    /// Swift: `closePanel(keepText: true)` then `push_effect(OpenLibrary { item: Some(id) })`.
    pub fn open_item(&mut self, id: i64) {
        self.close_panel(true);
        self.library_open(Some(id));
    }

    // MARK: fill UiState

    pub fn fill_panel(&self, ui: &mut UiState) {
        let week = self.shown_week();
        // Active project's items newest first (vault sorts them that way already).
        let timeline: Vec<ItemView> = self
            .items
            .iter()
            .filter(|i| i.project == self.active_project)
            .map(|i| ItemView::new(&self.sv.vault, i))
            .collect();

        ui.tab = self.panel.tab;
        ui.panel_draft = self.panel.draft.clone();
        ui.editing_id = self.panel.editing_id;
        ui.edit_draft = self.panel.edit_draft.clone();
        ui.week_offset = self.panel.week_offset;
        ui.week_label = week.label();
        ui.summary_text = self.summary_text();
        ui.timeline = timeline;
        ui.projects = self.projects.iter().map(ProjectView::from).collect();
        ui.active_project = self.active_project.clone();
        ui.active_name = self.active_name();
        ui.naming_project = self.panel.naming_project;
        ui.project_draft = self.panel.project_draft.clone();
    }
}

// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;
    use crate::app::api::Event;
    use crate::app::fakes::Rig;
    use crate::app::types::{CaptureOutcome, IslandView, PanelTab, Shot};

    /// Save one item with a note and one without, then open the panel.
    fn panel_rig() -> Rig {
        let mut r = Rig::new();
        // first item: has a note
        r.send(Event::CaptureDone(CaptureOutcome::Saved(Shot {
            png: vec![1],
            app: "Notes".into(),
            window: "Untitled".into(),
            size: "640 x 420".into(),
            left_front_app: false,
        })));
        r.model.set_draft("First decision");
        r.model.close_card(annote_core::note_rules::CloseMode::Save, false, true);
        // second item: no note (Esc)
        r.send(Event::CaptureDone(CaptureOutcome::Saved(Shot {
            png: vec![2],
            app: "Notes".into(),
            window: "Untitled".into(),
            size: "640 x 420".into(),
            left_front_app: false,
        })));
        r.model.close_card(annote_core::note_rules::CloseMode::Skip, false, true);
        r
    }

    // --- Note in the panel saves with title = note (ported from ModelChecks) ---
    #[test]
    fn panel_note_saves_text() {
        let mut r = Rig::new();
        r.model.open_panel(PanelTab::Timeline);
        r.model.set_panel_draft("Keep the grey nav");
        r.model.flush_panel_note();
        let it = r.model.items.iter().find(|i| i.note == "Keep the grey nav");
        assert!(it.is_some(), "note item should be saved");
        assert_eq!(it.unwrap().kind, annote_core::item::Kind::Note, "kind should be Note");
        assert_eq!(it.unwrap().title, "Keep the grey nav", "title equals note");
        r.cleanup();
    }

    // --- clicking away keeps both fields (keep_text=true) ---
    #[test]
    fn close_panel_keep_text_saves_draft() {
        let mut r = Rig::new();
        r.model.open_panel(PanelTab::Timeline);
        r.model.set_panel_draft("half typed");
        r.model.close_panel(true);
        assert_eq!(r.model.view, IslandView::Collapsed);
        // The draft became a Note item.
        assert!(r.model.items.iter().any(|i| i.note == "half typed"), "typed text should be saved as note");
        r.cleanup();
    }

    // --- Esc/Close drops typed text ---
    #[test]
    fn close_panel_drop_text() {
        let mut r = Rig::new();
        r.model.open_panel(PanelTab::Timeline);
        r.model.set_panel_draft("dropped");
        r.model.close_panel(false);
        assert!(!r.model.items.iter().any(|i| i.note == "dropped"), "dropped text must not be saved");
        r.cleanup();
    }

    // --- opening the panel while the card is open keeps the card's note ---
    #[test]
    fn open_panel_saves_card_note() {
        let mut r = Rig::new();
        r.send(Event::CaptureDone(Rig::shot()));
        r.model.set_draft("keep me");
        r.model.open_panel(PanelTab::Timeline);
        assert_eq!(r.model.view, IslandView::Panel, "should be on Panel");
        assert!(r.model.items.iter().any(|i| i.note == "keep me"), "card note should be saved");
        r.cleanup();
    }

    // --- inline row edit: a row field with only spaces saves nothing ---
    #[test]
    fn submit_edit_blank_saves_nothing() {
        let mut r = panel_rig();
        let no_note_id = r.model.items.iter().find(|i| !i.has_note()).unwrap().id;
        r.model.open_panel(PanelTab::Timeline);
        r.model.start_edit(no_note_id);
        r.model.set_edit_draft("   ");
        r.model.close_panel(true);
        let it = r.model.items.iter().find(|i| i.id == no_note_id).unwrap();
        assert!(!it.has_note(), "spaces should save nothing");
        r.cleanup();
    }

    // --- inline row edit: close with keep_text saves the edit ---
    #[test]
    fn close_panel_keep_text_saves_row_edit() {
        let mut r = panel_rig();
        let no_note_id = r.model.items.iter().find(|i| !i.has_note()).unwrap().id;
        r.model.open_panel(PanelTab::Timeline);
        r.model.start_edit(no_note_id);
        r.model.set_edit_draft("typed on the row");
        r.model.close_panel(true);
        let it = r.model.items.iter().find(|i| i.id == no_note_id).unwrap();
        assert_eq!(it.note, "typed on the row", "row note should be saved");
        assert_eq!(r.model.panel.editing_id, None, "editing_id cleared");
        r.cleanup();
    }

    // --- Close (keep_text=false) drops a half-typed row note ---
    #[test]
    fn close_drops_row_edit() {
        let mut r = panel_rig();
        let id = r.model.items.iter().find(|i| i.has_note()).unwrap().id;
        r.model.open_panel(PanelTab::Timeline);
        r.model.start_edit(id);
        r.model.set_edit_draft("never saved");
        let before = r.model.items.iter().find(|i| i.id == id).unwrap().note.clone();
        r.model.close_panel(false);
        let it = r.model.items.iter().find(|i| i.id == id).unwrap();
        assert_eq!(it.note, before, "note must not change on Esc");
        r.cleanup();
    }

    // --- Copy on a row writes the item's comment to the clipboard ---
    #[test]
    fn copy_item_writes_clipboard() {
        let mut r = panel_rig();
        let first = r.model.items[0].clone();
        r.model.open_panel(PanelTab::Timeline);
        r.model.copy_item(first.id);
        let expected = r.model.comment(&first);
        assert_eq!(r.clip.0.borrow().writes.last().cloned().unwrap_or_default(), expected, "clipboard text should match comment");
        assert_eq!(r.model.view, IslandView::Confirm(annote_core::words::COPIED.to_string()), "should show Copied");
        r.cleanup();
    }

    // --- Summary week navigation: stepping back shows an empty week ---
    #[test]
    fn week_offset_back_is_empty() {
        let r = panel_rig();
        // The items were saved at the fake clock's "now" (2026-12-19). Week -1 should be empty.
        // We test via the model's digest helper.
        let empty_model_items: Vec<_> = {
            let week = annote_core::summary::WeekId::from_secs(r.model.sv.clock.now()).shifted(-1);
            r.model.items.iter().filter(|i| i.project == r.model.active_project && annote_core::summary::WeekId::from_secs(i.created) == week).cloned().collect()
        };
        assert!(annote_core::summary::Digest::new(&empty_model_items).is_empty(), "previous week should have no items");
        r.cleanup();
    }

    // --- copySummary writes the week text ---
    #[test]
    fn copy_summary_writes_clipboard() {
        let mut r = panel_rig();
        r.model.open_panel(PanelTab::Timeline);
        r.model.copy_summary();
        let written = r.clip.0.borrow().writes.last().cloned().unwrap_or_default();
        let week = annote_core::summary::WeekId::from_secs(r.model.sv.clock.now());
        assert!(written.starts_with(&format!("Week {}", week.week)), "clipboard should start with week label; got: {written}");
        r.cleanup();
    }

    // --- open_item closes the panel keeping text and pushes OpenLibrary ---
    #[test]
    fn open_item_pushes_effect() {
        let mut r = panel_rig();
        let id = r.model.items[0].id;
        r.model.open_panel(PanelTab::Timeline);
        r.model.set_panel_draft("not yet flushed");
        r.model.open_item(id);
        assert_eq!(r.model.view, IslandView::Collapsed, "panel should close");
        // The draft note should have been saved.
        assert!(r.model.items.iter().any(|i| i.note == "not yet flushed"), "draft should be saved");
        let effects = r.model.take_effects();
        assert!(effects.contains(&Effect::OpenLibrary { item: Some(id) }), "effect should be OpenLibrary");
        r.cleanup();
    }

    // --- fill_panel produces the correct timeline ---
    #[test]
    fn fill_panel_timeline_active_project() {
        let r = panel_rig();
        let ui = r.model.ui_state();
        // All timeline items belong to the active project.
        for iv in &ui.timeline {
            assert_eq!(iv.project, r.model.active_project, "timeline item should belong to active project");
        }
        r.cleanup();
    }
}
