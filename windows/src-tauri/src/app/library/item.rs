//! AREA: item. Owner: the item agent. The item page: note as title, star, move, delete with Undo, neighbours, Copy, the quieter facts.
//! The names `State`, `View`, `Cmd`, `item_cmd`, `item_nav` and `fill_item` are the contract with `mod.rs`: keep them.

use serde::{Deserialize, Serialize};

use super::Nav;
use crate::app::model::AppModel;
use annote_core::item::Kind;
use annote_core::note_rules;
use annote_core::words;

/// What this area remembers between commands. Lives in `Library`. Fields may be `pub(crate)`: other areas read, only this area writes.
#[derive(Default)]
pub struct State {
    pub pending_note: Option<(i64, String)>,
    pub dismissed_undo: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Neighbours {
    pub prev: Option<i64>,
    pub next: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MoveTarget {
    pub id: String,
    pub name: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UndoInfo {
    pub text: String,
    pub id: i64,
}

/// What the page draws for this area. Sent inside `LibState` as `{ "item": { .. } }`. Mirror it in `windows/ui/src/library/item/types.ts`.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct View {
    pub undo: Option<UndoInfo>,
    pub neighbours: Neighbours,
    pub move_targets: Vec<MoveTarget>,
    pub linked: Option<String>,
}

/// Page to model. JSON: `{ "area": "item", "op": "camelCaseVariant", ..camelCaseFields }`.
#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum Cmd {
    SetNote { id: i64, text: String },
    DraftNote { id: i64, text: String },
    SetTitle { id: i64, text: String },
    ToggleStar { id: i64 },
    Move { id: i64, project: String },
    Delete { id: i64 },
    Undo,
    DismissUndo,
    Copy { id: i64 },
    CopyImage { id: i64 },
    Reveal { id: i64 },
}

impl AppModel {
    pub fn item_cmd(&mut self, c: Cmd) {
        match c {
            Cmd::SetNote { id, text } => {
                self.library.item.pending_note = None;
                if self.sv.vault.set_note(id, &text).is_ok() {
                    self.refresh();
                }
            }
            Cmd::DraftNote { id, text } => {
                self.library.item.pending_note = Some((id, text));
            }
            Cmd::SetTitle { id, text } => {
                if let Ok(true) = self.sv.vault.set_title(id, &text) {
                    self.refresh();
                }
            }
            Cmd::ToggleStar { id } => {
                if let Some(it) = self.item(id).cloned() {
                    if self.sv.vault.set_starred(id, !it.starred).is_ok() {
                        self.refresh();
                    }
                }
            }
            Cmd::Move { id, project } => {
                if !self.project_exists(&project) {
                    self.lib_notice(words::library::MOVE_ITEM_FAILED);
                    return;
                }
                if self.sv.vault.move_item(id, &project).is_ok() {
                    self.refresh();
                    self.library_select(id, false);
                } else {
                    self.lib_notice(words::library::MOVE_ITEM_FAILED);
                }
            }
            Cmd::Delete { id } => {
                let Some(it) = self.item(id).cloned() else { return };
                if self.delete(id) {
                    self.library.item.dismissed_undo = false;
                    self.library.frame.selected = None;
                    self.library_navigate(Nav::Item);
                } else {
                    self.lib_notice(words::library::DELETE_FAILED);
                }
                let _ = it;
            }
            Cmd::Undo => {
                if let Some(id) = self.undo_delete() {
                    self.library.item.dismissed_undo = false;
                    self.library_select(id, false);
                } else {
                    self.lib_notice(words::library::UNDO_FAILED);
                }
            }
            Cmd::DismissUndo => {
                self.library.item.dismissed_undo = true;
            }
            Cmd::Copy { id } => {
                if let Some(it) = self.item(id).cloned() {
                    let text = self.comment(&it);
                    self.sv.clipboard.write_text(&text);
                }
            }
            Cmd::CopyImage { id } => {
                if let Some(it) = self.item(id).cloned() {
                    if matches!(it.kind, Kind::Frame | Kind::Image) {
                        if let Some(png) = self.sv.vault.shown_image_path(&it).and_then(|p| std::fs::read(p).ok()) {
                            self.sv.clipboard.write_png(&png, None);
                        }
                    }
                }
            }
            Cmd::Reveal { id } => {
                if let Some(it) = self.item(id).cloned() {
                    let path = self
                        .sv
                        .vault
                        .shown_image_path(&it)
                        .unwrap_or_else(|| self.sv.vault.root().join(&it.project).join("items").join(&it.file_name));
                    if !self.sv.files.reveal(&path) {
                        self.lib_notice(words::library::SAVE_FOLDER_MISSING);
                    }
                }
            }
        }
    }

    /// The shell moved: the project, the selected item, the mode, the page, or the window closed. Reset what belongs to the old place.
    pub fn item_nav(&mut self, n: Nav) {
        match n {
            Nav::Item | Nav::Page | Nav::Project | Nav::Closed => {
                if let Some((id, text)) = self.library.item.pending_note.take() {
                    if self.sv.vault.set_note(id, &text).is_ok() {
                        self.refresh();
                    }
                }
            }
            _ => {}
        }
    }

    pub fn fill_item(&self) -> View {
        let now = self.now();
        let undo = if !self.library.item.dismissed_undo
            && !self.card.deleted.is_empty()
            && (now - self.card.deleted_at <= note_rules::UNDO_SECONDS as i64)
        {
            self.card.deleted.last().map(|d| UndoInfo {
                text: words::library::deleted(&d.item),
                id: d.item.id,
            })
        } else {
            None
        };

        let selected_id = self.library.frame.selected;
        let selected_item = selected_id.and_then(|id| self.item(id));

        let (neighbours, move_targets, linked) = if let Some(it) = selected_item {
            let strip: Vec<&annote_core::item::Item> = self
                .items
                .iter()
                .filter(|i| i.project == it.project)
                .collect();
            let idx = strip.iter().position(|i| i.id == it.id);
            let prev = idx.and_then(|i| if i > 0 { Some(strip[i - 1].id) } else { None });
            let next = idx.and_then(|i| if i + 1 < strip.len() { Some(strip[i + 1].id) } else { None });

            let targets: Vec<MoveTarget> = self
                .projects
                .iter()
                .filter(|p| p.id != it.project)
                .map(|p| MoveTarget {
                    id: p.id.clone(),
                    name: p.name.clone(),
                })
                .collect();

            let linked = it
                .props
                .file
                .as_deref()
                .filter(|f| !f.trim().is_empty())
                .map(words::linked_to);

            (Neighbours { prev, next }, targets, linked)
        } else {
            (Neighbours::default(), vec![], None)
        };

        View {
            undo,
            neighbours,
            move_targets,
            linked,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::app::fakes::Rig;
    use annote_core::item::{Kind, Props};

    fn state(r: &mut Rig, json: &str) -> serde_json::Value {
        serde_json::from_str(&r.model.library_command_json(json)).expect("state is JSON")
    }

    #[test]
    fn set_note_updates_stored_note_and_empty_note_stays_no_note() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let it = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Note title", Props::default(), None, "initial note", &p, 1_797_681_600)
            .unwrap();
        r.model.refresh();

        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let s = state(
            &mut r,
            &format!(r#"{{"area":"item","op":"setNote","id":{},"text":"updated note text"}}"#, it.id),
        );
        let item_view = s["items"].as_array().unwrap().iter().find(|i| i["id"] == it.id).unwrap();
        assert_eq!(item_view["note"], "updated note text");
        assert_eq!(item_view["hasNote"], true);

        // Blank/empty note keeps the item and marks it as having no note
        let s = state(
            &mut r,
            &format!(r#"{{"area":"item","op":"setNote","id":{},"text":"   "}}"#, it.id),
        );
        let item_view = s["items"].as_array().unwrap().iter().find(|i| i["id"] == it.id).unwrap();
        assert_eq!(item_view["note"], "");
        assert_eq!(item_view["hasNote"], false);

        r.cleanup();
    }

    #[test]
    fn a_note_typed_then_the_page_left_is_saved() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let it1 = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Title 1", Props::default(), None, "old 1", &p, 1_797_681_600)
            .unwrap();
        let it2 = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Title 2", Props::default(), None, "old 2", &p, 1_797_681_601)
            .unwrap();
        r.model.refresh();

        state(&mut r, &format!(r#"{{"area":"frame","op":"open","item":{}}}"#, it1.id));
        state(
            &mut r,
            &format!(r#"{{"area":"item","op":"draftNote","id":{},"text":"typed draft on 1"}}"#, it1.id),
        );

        // Leave page by navigating to item 2
        let s = state(
            &mut r,
            &format!(r#"{{"area":"frame","op":"selectItem","id":{}}}"#, it2.id),
        );
        let item1 = s["items"].as_array().unwrap().iter().find(|i| i["id"] == it1.id).unwrap();
        assert_eq!(item1["note"], "typed draft on 1");

        r.cleanup();
    }

    #[test]
    fn set_title_renames_item_title() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let it = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Original Title", Props::default(), None, "note", &p, 1_797_681_600)
            .unwrap();
        r.model.refresh();

        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let s = state(
            &mut r,
            &format!(r#"{{"area":"item","op":"setTitle","id":{},"text":"Renamed Title"}}"#, it.id),
        );
        let item_view = s["items"].as_array().unwrap().iter().find(|i| i["id"] == it.id).unwrap();
        assert_eq!(item_view["title"], "Renamed Title");

        r.cleanup();
    }

    #[test]
    fn toggle_star_flips_starred_state() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let it = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Star Note", Props::default(), None, "note", &p, 1_797_681_600)
            .unwrap();
        r.model.refresh();

        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let s = state(
            &mut r,
            &format!(r#"{{"area":"item","op":"toggleStar","id":{}}}"#, it.id),
        );
        let item_view = s["items"].as_array().unwrap().iter().find(|i| i["id"] == it.id).unwrap();
        assert_eq!(item_view["starred"], true);

        let s = state(
            &mut r,
            &format!(r#"{{"area":"item","op":"toggleStar","id":{}}}"#, it.id),
        );
        let item_view = s["items"].as_array().unwrap().iter().find(|i| i["id"] == it.id).unwrap();
        assert_eq!(item_view["starred"], false);

        r.cleanup();
    }

    #[test]
    fn move_changes_the_project_and_the_frame_follows() {
        let mut r = Rig::new();
        let p1 = r.model.projects[0].id.clone();
        let p2 = r.model.sv.vault.create_project("Project Two").unwrap().id;
        r.model.refresh();

        let it = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Move Note", Props::default(), None, "note", &p1, 1_797_681_600)
            .unwrap();
        r.model.refresh();

        state(&mut r, &format!(r#"{{"area":"frame","op":"open","item":{}}}"#, it.id));
        let s = state(
            &mut r,
            &format!(r#"{{"area":"item","op":"move","id":{},"project":"{}"}}"#, it.id, p2),
        );

        assert_eq!(s["frame"]["project"], p2);
        assert_eq!(s["frame"]["selected"], it.id);
        let item_view = s["items"].as_array().unwrap().iter().find(|i| i["id"] == it.id).unwrap();
        assert_eq!(item_view["project"], p2);

        r.cleanup();
    }

    #[test]
    fn delete_then_undo_returns_the_same_id_with_its_note_and_star() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let it = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Delete Note", Props::default(), None, "my preserved note", &p, 1_797_681_600)
            .unwrap();
        r.model.sv.vault.set_starred(it.id, true).unwrap();
        r.model.refresh();

        state(&mut r, &format!(r#"{{"area":"frame","op":"open","item":{}}}"#, it.id));
        let s = state(&mut r, &format!(r#"{{"area":"item","op":"delete","id":{}}}"#, it.id));
        assert_eq!(s["frame"]["selected"], serde_json::Value::Null);
        assert_eq!(s["item"]["undo"]["id"], it.id);
        assert_eq!(s["item"]["undo"]["text"], words::NOTE_DELETED);

        // Undo restores it and frame selects it
        let s = state(&mut r, r#"{"area":"item","op":"undo"}"#);
        assert_eq!(s["frame"]["selected"], it.id);
        let item_view = s["items"].as_array().unwrap().iter().find(|i| i["id"] == it.id).unwrap();
        assert_eq!(item_view["note"], "my preserved note");
        assert_eq!(item_view["starred"], true);

        r.cleanup();
    }

    #[test]
    fn undo_after_6_s_is_gone() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let it = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Note to delete", Props::default(), None, "note", &p, 1_797_681_600)
            .unwrap();
        r.model.refresh();

        state(&mut r, &format!(r#"{{"area":"frame","op":"open","item":{}}}"#, it.id));
        let s = state(&mut r, &format!(r#"{{"area":"item","op":"delete","id":{}}}"#, it.id));
        assert_eq!(s["item"]["undo"]["id"], it.id);

        // Advance clock past 6 seconds
        r.clock.0.set(r.clock.0.get() + (note_rules::UNDO_SECONDS as i64) + 1);

        let s = state(&mut r, r#"{"area":"frame","op":"setSidebar","visible":true}"#);
        assert_eq!(s["item"]["undo"], serde_json::Value::Null);

        // Calling undo when expired gives notice
        let s = state(&mut r, r#"{"area":"item","op":"undo"}"#);
        assert_eq!(s["frame"]["notice"], words::library::UNDO_FAILED);

        r.cleanup();
    }

    #[test]
    fn dismiss_undo_hides_the_undo_bar() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let it = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Note", Props::default(), None, "", &p, 1_797_681_600)
            .unwrap();
        r.model.refresh();

        state(&mut r, &format!(r#"{{"area":"frame","op":"open","item":{}}}"#, it.id));
        let s = state(&mut r, &format!(r#"{{"area":"item","op":"delete","id":{}}}"#, it.id));
        assert_eq!(s["item"]["undo"]["id"], it.id);

        let s = state(&mut r, r#"{"area":"item","op":"dismissUndo"}"#);
        assert_eq!(s["item"]["undo"], serde_json::Value::Null);

        r.cleanup();
    }

    #[test]
    fn neighbours_at_both_ends_and_middle() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        // Add three items (created timestamps ascending, vault stores newest first)
        let it1 = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Oldest", Props::default(), None, "1", &p, 1_797_681_000)
            .unwrap();
        let it2 = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Middle", Props::default(), None, "2", &p, 1_797_682_000)
            .unwrap();
        let it3 = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Newest", Props::default(), None, "3", &p, 1_797_683_000)
            .unwrap();
        r.model.refresh();

        // Items in timeline order (newest first): [it3, it2, it1]
        // Open newest (it3)
        let s = state(&mut r, &format!(r#"{{"area":"frame","op":"open","item":{}}}"#, it3.id));
        assert_eq!(s["item"]["neighbours"]["prev"], serde_json::Value::Null);
        assert_eq!(s["item"]["neighbours"]["next"], it2.id);

        // Open middle (it2)
        let s = state(&mut r, &format!(r#"{{"area":"frame","op":"open","item":{}}}"#, it2.id));
        assert_eq!(s["item"]["neighbours"]["prev"], it3.id);
        assert_eq!(s["item"]["neighbours"]["next"], it1.id);

        // Open oldest (it1)
        let s = state(&mut r, &format!(r#"{{"area":"frame","op":"open","item":{}}}"#, it1.id));
        assert_eq!(s["item"]["neighbours"]["prev"], it2.id);
        assert_eq!(s["item"]["neighbours"]["next"], serde_json::Value::Null);

        r.cleanup();
    }

    #[test]
    fn copy_and_copy_image_write_to_clipboard() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let it = r
            .model
            .sv
            .vault
            .add(Kind::Note, "Note for copy", Props::default(), None, "decision note", &p, 1_797_681_600)
            .unwrap();
        r.model.refresh();

        state(&mut r, &format!(r#"{{"area":"item","op":"copy","id":{}}}"#, it.id));
        let clip_text = r.clip.0.borrow().writes.last().cloned().unwrap_or_default();
        assert!(clip_text.contains("decision note"));

        // CopyImage on a Note does nothing, but on an Image with a PNG writes PNG
        let img_bytes = b"fake-png-data";
        let img = r
            .model
            .sv
            .vault
            .add(Kind::Image, "Screenshot", Props::default(), Some(img_bytes), "image note", &p, 1_797_681_700)
            .unwrap();
        r.model.refresh();

        state(&mut r, &format!(r#"{{"area":"item","op":"copyImage","id":{}}}"#, img.id));
        assert!(!r.clip.0.borrow().pngs.is_empty());

        r.cleanup();
    }

    #[test]
    fn linked_and_move_targets_are_provided_in_view() {
        let mut r = Rig::new();
        let p1 = r.model.projects[0].id.clone();
        let p2 = r.model.sv.vault.create_project("Target Project").unwrap().id;
        r.model.refresh();

        let props = Props {
            file: Some("src/App.tsx".to_string()),
            ..Props::default()
        };
        let it = r
            .model
            .sv
            .vault
            .add(Kind::Frame, "Figma Frame", props, None, "frame note", &p1, 1_797_681_600)
            .unwrap();
        r.model.refresh();

        let s = state(&mut r, &format!(r#"{{"area":"frame","op":"open","item":{}}}"#, it.id));
        assert_eq!(s["item"]["linked"], words::linked_to("src/App.tsx"));

        let targets = s["item"]["moveTargets"].as_array().unwrap();
        assert_eq!(targets.len(), 1);
        assert_eq!(targets[0]["id"], p2);

        r.cleanup();
    }
}
