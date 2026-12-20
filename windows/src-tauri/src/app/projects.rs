//! AREA: projects. Owner: the panel agent. Which project saves go to, and the "New project" name field.
//! Ported from `AppModel.swift` lines 206, 296 to 326.

use super::model::AppModel;
use super::types::IslandView;

impl AppModel {
    /// Makes `id` the project saves go to. Unknown ids change nothing. Kept in the store under `active`.
    /// Swift `setActive(_:)`.
    pub fn set_active(&mut self, id: &str) {
        if !self.project_exists(id) {
            return;
        }
        self.active_project = id.to_string();
        self.sv.store.set("active", id);
    }

    /// Makes the project and makes it the active one.
    /// Swift `newProject(_:)`.
    pub fn new_project(&mut self, name: &str) {
        if let Ok(p) = self.sv.vault.create_project(name) {
            self.refresh();
            self.set_active(&p.id);
        }
    }

    /// Turns the project's name in the card or panel header into a name field. Only on a card or panel.
    /// Swift `beginNewProject()`.
    pub fn begin_new_project(&mut self) {
        // Only valid when the island is showing a card or panel.
        if self.view != IslandView::Card && self.view != IslandView::Panel {
            return;
        }
        self.panel.project_draft = String::new();
        self.panel.naming_project = true;
        // A card that has not got the keyboard (a corner save): choosing the entry is the click that asks for it.
        // Swift: `if view == .card { cardClicked() }`.
        if self.view == IslandView::Card {
            self.card_clicked();
        }
    }

    pub fn set_project_draft(&mut self, text: &str) {
        self.panel.project_draft = text.to_string();
    }

    /// Makes the project, and from a card moves the item into it. An empty name makes nothing and keeps the field.
    /// Swift `submitNewProject()`.
    pub fn submit_new_project(&mut self) -> bool {
        let name = self.panel.project_draft.trim().to_string();
        if !self.panel.naming_project || name.is_empty() {
            return false;
        }
        // Remember which projects existed before so we can find the new one.
        let before: std::collections::HashSet<String> = self.projects.iter().map(|p| p.id.clone()).collect();
        self.new_project(&name);
        // Find the newly created project.
        let made = self.projects.iter().find(|p| !before.contains(&p.id)).map(|p| p.id.clone());
        // `cancelNewProject` arms the idle timer when it fires from a card (Swift behaviour).
        self.cancel_new_project();
        let Some(new_id) = made else {
            self.tell(super::types::IslandError::SaveFailed);
            return false;
        };
        // From a card the item moves into the new project too.
        if self.view == IslandView::Card {
            self.move_card_item(&new_id);
        }
        true
    }

    /// Closes the name field without making a project.
    /// Swift `cancelNewProject()`: drops the field, then arms the idle timer when that is needed.
    pub fn cancel_new_project(&mut self) {
        let was = self.panel.naming_project;
        self.drop_new_project();
        // Swift: "The idle timer fired once while it was open and did nothing, so an empty card asks for it
        // again now." Re-arm the idle timer so the card can eventually hand the keyboard back.
        if was {
            self.arm_idle(annote_core::note_rules::IDLE_SECONDS);
        }
    }

    /// Called by `show`: any change of the island's view drops the field and what was typed.
    pub fn drop_new_project(&mut self) {
        self.panel.naming_project = false;
        self.panel.project_draft = String::new();
    }
}

// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use crate::app::api::Event;
    use crate::app::fakes::Rig;
    use crate::app::types::{IslandView, PanelTab};

    // --- a new project becomes the active one (ported from ModelChecks) ---
    #[test]
    fn new_project_becomes_active() {
        let mut r = Rig::new();
        r.model.new_project("Harbor");
        assert_eq!(r.model.active_name(), "Harbor", "active name should be Harbor");
        assert_eq!(r.store.0.borrow().get("active").cloned().unwrap_or_default(), "harbor", "store key 'active' should be set");
        r.cleanup();
    }

    // --- set_active rejects unknown ids ---
    #[test]
    fn set_active_unknown_is_ignored() {
        let mut r = Rig::new();
        let before = r.model.active_project.clone();
        r.model.set_active("nope");
        assert_eq!(r.model.active_project, before, "unknown project should not change active");
        r.cleanup();
    }

    // --- beginNewProject does nothing while collapsed ---
    #[test]
    fn begin_new_project_only_on_card_or_panel() {
        let mut r = Rig::new();
        r.model.begin_new_project();
        assert!(!r.model.panel.naming_project, "naming_project should not open while collapsed");
        r.cleanup();
    }

    // --- empty name keeps the field (ported from ModelChecks) ---
    #[test]
    fn submit_empty_name_keeps_field() {
        let mut r = Rig::new();
        let count = r.model.projects.len();
        r.model.open_panel(PanelTab::Timeline);
        r.model.begin_new_project();
        assert!(r.model.panel.naming_project, "field should open");
        let ok = r.model.submit_new_project();
        assert!(!ok, "submit should return false for empty name");
        assert!(r.model.panel.naming_project, "field should stay open");
        assert_eq!(r.model.projects.len(), count, "no new project should be created");
        r.cleanup();
    }

    // --- name of spaces makes nothing ---
    #[test]
    fn submit_whitespace_only_name_makes_nothing() {
        let mut r = Rig::new();
        let count = r.model.projects.len();
        r.model.open_panel(PanelTab::Timeline);
        r.model.begin_new_project();
        r.model.set_project_draft("   ");
        let ok = r.model.submit_new_project();
        assert!(!ok, "whitespace name should fail");
        assert_eq!(r.model.projects.len(), count, "no new project");
        r.cleanup();
    }

    // --- cancelNewProject closes the field without making a project ---
    #[test]
    fn cancel_new_project_closes_field() {
        let mut r = Rig::new();
        let count = r.model.projects.len();
        r.model.open_panel(PanelTab::Timeline);
        r.model.begin_new_project();
        r.model.set_project_draft("half typed");
        r.model.cancel_new_project();
        assert!(!r.model.panel.naming_project, "naming_project should be false");
        assert!(r.model.panel.project_draft.is_empty(), "draft should be cleared");
        assert_eq!(r.model.view, IslandView::Panel, "view should stay Panel");
        assert_eq!(r.model.projects.len(), count, "no project created");
        r.cleanup();
    }

    // --- submitNewProject makes the project and closes the field (panel path) ---
    #[test]
    fn submit_new_project_panel_path() {
        let mut r = Rig::new();
        let first = r.model.active_project.clone();
        let count = r.model.projects.len();
        r.model.open_panel(PanelTab::Timeline);
        r.model.begin_new_project();
        r.model.set_project_draft("  Atlas  ");
        let ok = r.model.submit_new_project();
        assert!(ok, "submit should succeed");
        assert_eq!(r.model.projects.len(), count + 1, "one more project");
        assert_eq!(r.model.active_name(), "Atlas", "Atlas should be active");
        assert_ne!(r.model.active_project, first, "active project should have changed");
        assert!(!r.model.panel.naming_project, "field should close");
        assert!(r.model.panel.project_draft.is_empty(), "draft cleared");
        assert_eq!(r.model.view, IslandView::Panel, "panel should still be open");
        r.cleanup();
    }

    // --- leaving the panel drops the field and the name ---
    #[test]
    fn leaving_panel_drops_new_project_field() {
        let mut r = Rig::new();
        let count = r.model.projects.len();
        r.model.open_panel(PanelTab::Timeline);
        r.model.begin_new_project();
        r.model.set_project_draft("half typed");
        r.model.close_panel(false);
        assert!(!r.model.panel.naming_project, "field should be gone");
        assert!(r.model.panel.project_draft.is_empty(), "draft cleared");
        assert_eq!(r.model.projects.len(), count, "no project created");
        r.cleanup();
    }

    // --- new project from a card: the item moves into it and it becomes active ---
    #[test]
    fn new_project_from_card_moves_item() {
        let mut r = Rig::new();
        // Save a screenshot so there is an item on the card.
        r.send(Event::CaptureDone(crate::app::fakes::Rig::shot()));
        let from = r.model.items.first().map(|i| i.project.clone());
        let count = r.model.projects.len();
        r.model.begin_new_project();
        assert!(r.model.panel.naming_project, "field should open");
        r.model.set_project_draft("Beacon");
        let ok = r.model.submit_new_project();
        assert!(ok, "submit should succeed");
        assert_eq!(r.model.projects.len(), count + 1, "one more project");
        let beacon_id = r.model.projects.iter().find(|p| p.name == "Beacon").map(|p| p.id.clone());
        assert!(beacon_id.is_some(), "Beacon project should exist");
        let bid = beacon_id.unwrap();
        assert_eq!(r.model.active_project, bid, "Beacon should be active");
        // The card's item should have moved.
        if let Some(item) = r.model.items.first() {
            assert_eq!(item.project, bid, "item should be in Beacon");
            assert_ne!(Some(item.project.clone()), from, "item should have moved");
        }
        r.cleanup();
    }

    // --- a changed view drops the new project field ---
    #[test]
    fn view_change_drops_new_project_field() {
        let mut r = Rig::new();
        r.model.open_panel(PanelTab::Timeline);
        r.model.begin_new_project();
        r.model.set_project_draft("half typed");
        // Switching the view (e.g. collapsing via show) must drop the field.
        r.model.show(IslandView::Collapsed);
        assert!(!r.model.panel.naming_project, "field should be dropped on view change");
        assert!(r.model.panel.project_draft.is_empty(), "draft should be cleared");
        r.cleanup();
    }
}
