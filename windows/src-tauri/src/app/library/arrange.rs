//! AREA: arrange. Owner: the arrange agent. Arrange: the story of sections and items, from core story and story_rows.
//! Ported from `ArrangeState` (`Sources/AnnoteApp/Library/AskState.swift`) and `LibraryArrangeView.swift`. The story file is
//! `<save folder>/<project>/stories/story.md`, written like `StoryStore.save` (atomic, an empty story removes it, a file written by a
//! newer build is shown and never rewritten). Every edit starts from the story as the person sees it (deleted items left out) and is saved
//! at once. A write failure leaves the story as it was and says so in the toolbar.
//! The names `State`, `View`, `Cmd`, `arrange_cmd`, `arrange_nav` and `fill_arrange` are the contract with `mod.rs`: keep them.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::{fs, io};

use annote_core::item::Item;
use annote_core::story::{self, Story, StoryEntry};
use annote_core::story_rows::StoryRowId;
use annote_core::vault::random_hex;
use annote_core::words;
use serde::{Deserialize, Serialize};

use super::{Mode, Nav};
use crate::app::model::AppModel;

/// What this area remembers between commands. Lives in `Library`. Fields may be `pub(crate)`: other areas read, only this area writes.
#[derive(Default)]
pub struct State {
    /// The story as the file holds it. It can still name items that were deleted: `shown` leaves them out until the next edit.
    pub(crate) story: Story,
    /// The project `story` was read for. None when no project is in Arrange.
    pub(crate) loaded_for: Option<String>,
    /// The file was written by a newer build: it is shown and never rewritten.
    pub(crate) read_only: bool,
    /// The row the keyboard acts on, as its place in the shown story.
    pub(crate) selected: Option<usize>,
    /// The section whose title is being edited in place.
    pub(crate) editing: Option<usize>,
    /// The "Add section" field is open.
    pub(crate) adding: bool,
    /// Counts refusals of an empty section name, so the field can say so.
    pub(crate) refused: u32,
    /// Counts presses of Copy outline, so the button can say "Copied" for a moment.
    pub(crate) copied: u32,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(tag = "kind", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum Row {
    Section { key: String, index: usize, text: String },
    Item { key: String, index: usize, id: i64 },
}

#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Counts {
    pub sections: usize,
    /// Items in the story.
    pub placed: usize,
    pub not_placed: usize,
}

/// What the page draws for this area. Sent inside `LibState` as `{ "arrange": { .. } }`. Mirror it in `windows/ui/src/library/arrange/types.ts`.
#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct View {
    /// A project is in view and the mode is Arrange. When false the rest is empty.
    pub active: bool,
    pub title: String,
    /// The story in order. An item is drawn from `LibState.items` by its id.
    pub rows: Vec<Row>,
    /// Item ids under "Not placed", newest first.
    pub not_placed: Vec<i64>,
    pub counts: Counts,
    pub selected: Option<usize>,
    pub editing: Option<usize>,
    pub adding: bool,
    pub read_only: bool,
    pub refused: u32,
    pub copied: u32,
}

/// Page to model. JSON: `{ "area": "arrange", "op": "camelCaseVariant", ..camelCaseFields }`.
/// Every index is a place in `View.rows`.
#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum Cmd {
    /// Puts an item in the story at `at` (the end when missing). Moves it if it is already there.
    Place { id: i64, at: Option<i64> },
    /// Moves the row at `from` so it sits at `to` (clamped to the story). A section takes its items with it and lands on a boundary
    /// between sections: moving later puts it after the section that holds row `to`, moving earlier puts it before.
    Move { from: i64, to: i64 },
    /// Drops a section (with its items) on row `row`, on its lower half when `after`: it lands at the start or the end of the section
    /// that row sits under (Swift `ArrangeState.drop`).
    MoveSection { from: i64, row: i64, after: bool },
    AddSection { text: String },
    RenameSection { index: i64, text: String },
    /// An item goes back to Not placed. A section goes and its items stay.
    Remove { index: i64 },
    SetTitle { text: String },
    CopyOutline,
    Select { index: Option<i64> },
    /// Opens (or with None closes) the in-place edit of a section's title.
    Edit { index: Option<i64> },
    /// Opens or closes the "Add section" field.
    Adding { on: bool },
}

fn row_index(i: i64) -> Option<usize> {
    usize::try_from(i).ok()
}

fn story_path(root: &Path, project: &str) -> PathBuf {
    root.join(story::relative_path(project, story::SLUG))
}

/// Atomic. Refuses to overwrite a file written by a newer build. An empty story removes the file (`StoryStore.save`).
fn write_story(path: &Path, s: &Story) -> io::Result<()> {
    if fs::read_to_string(path).is_ok_and(|t| story::is_newer(&t)) {
        return Err(io::Error::new(io::ErrorKind::PermissionDenied, "newer story file"));
    }
    if s.entries.is_empty() {
        let _ = fs::remove_file(path);
        return Ok(());
    }
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension(format!("{}.tmp", random_hex(8)));
    fs::write(&tmp, story::encode(s))?;
    fs::rename(&tmp, path).inspect_err(|_| {
        let _ = fs::remove_file(&tmp);
    })
}

/// Moves an item or a section to place `to` of the story (clamped). Returns where the row is now.
fn move_row(s: &mut Story, from: usize, to: i64) -> usize {
    let len = s.entries.len();
    let to = to.clamp(0, len as i64 - 1) as usize;
    if to == from {
        return from;
    }
    let Some(own) = s.group(from as i64) else {
        let e = s.entries.remove(from);
        s.entries.insert(to, e);
        return to;
    };
    // A section takes its items with it and lands between two groups.
    let boundary = if to < from {
        s.heading_row(to as i64).and_then(|h| s.group(h)).map_or(0, |g| g.start)
    } else if to < own.end {
        // Row `to` is inside its own group: one section later is the end of the next group.
        match s.group(own.end as i64) {
            Some(next) => next.end,
            None => return from,
        }
    } else {
        s.heading_row(to as i64).and_then(|h| s.group(h)).map_or(len, |g| g.end)
    };
    if (own.start..=own.end).contains(&boundary) {
        return from;
    }
    let moved: Vec<StoryEntry> = s.entries.drain(own.clone()).collect();
    let at = if boundary > own.start { boundary - moved.len() } else { boundary };
    for (k, e) in moved.into_iter().enumerate() {
        s.entries.insert(at + k, e);
    }
    at
}

/// Where a dragged section lands: on a boundary between sections, never inside one. Returns where it is now.
fn drop_section(s: &mut Story, from: usize, row: usize, after: bool) -> usize {
    let Some(own) = s.group(from as i64) else { return from };
    let boundary = match s.heading_row(row as i64).and_then(|h| s.group(h)) {
        Some(g) => if after { g.end } else { g.start },
        None if after => (0..s.entries.len()).find(|i| matches!(s.entries[*i], StoryEntry::Section(_))).unwrap_or(s.entries.len()),
        None => 0,
    };
    if (own.start..=own.end).contains(&boundary) {
        return from;
    }
    let moved: Vec<StoryEntry> = s.entries.drain(own.clone()).collect();
    let at = if boundary > own.start { boundary - moved.len() } else { boundary };
    for (k, e) in moved.into_iter().enumerate() {
        s.entries.insert(at + k, e);
    }
    at
}

impl AppModel {
    /// The project in view while the Library shows Arrange.
    fn arrange_project(&self) -> Option<String> {
        let f = &self.library.frame;
        if f.mode == Mode::Arrange {
            f.project.clone()
        } else {
            None
        }
    }

    fn arrange_ids(&self, project: &str) -> HashSet<i64> {
        self.items.iter().filter(|i| i.project == project).map(|i| i.id).collect()
    }

    /// The story the person sees: the file's story without the items that were deleted.
    fn arrange_shown(&self, project: &str) -> Story {
        self.library.arrange.story.present(&self.arrange_ids(project))
    }

    /// Reads the story of the project in view (Swift `ArrangeState.load`). Forgets the selection and every field.
    fn arrange_load(&mut self) {
        let Some(p) = self.arrange_project() else {
            self.library.arrange = State::default();
            return;
        };
        let text = fs::read_to_string(story_path(self.sv.vault.root(), &p)).ok();
        self.library.arrange = State {
            read_only: text.as_deref().is_some_and(story::is_newer),
            story: text.as_deref().and_then(story::decode).unwrap_or_default(),
            loaded_for: Some(p),
            ..State::default()
        };
    }

    fn arrange_ensure_loaded(&mut self, project: &str) {
        if self.library.arrange.loaded_for.as_deref() != Some(project) {
            self.arrange_load();
        }
    }

    /// One edit: `change` gets the shown story and returns where the row it worked on now sits (the selection). Saved at once. When the
    /// file cannot be written the story stays as it was and the toolbar says so.
    fn arrange_commit(&mut self, change: impl FnOnce(&mut Story) -> Option<usize>) -> bool {
        let Some(p) = self.arrange_project() else { return false };
        let a = &self.library.arrange;
        if a.read_only || a.loaded_for.as_deref() != Some(p.as_str()) {
            return false;
        }
        let ids = self.arrange_ids(&p);
        let before = a.story.present(&ids);
        let mut s = before.clone();
        let landed = change(&mut s);
        let s = s.present(&ids);
        let changed = s != before;
        if changed && write_story(&story_path(self.sv.vault.root(), &p), &s).is_err() {
            self.lib_notice(words::SAVE_FAILED);
            return false;
        }
        let a = &mut self.library.arrange;
        if changed {
            a.story = s;
        }
        a.selected = landed;
        a.editing = None;
        true
    }

    fn arrange_place_at(&mut self, id: i64, at: Option<i64>) {
        let Some(p) = self.arrange_project() else { return };
        self.arrange_ensure_loaded(&p);
        if !self.items.iter().any(|i| i.id == id && i.project == p) {
            return;
        }
        self.arrange_commit(|s| {
            s.place(id, at);
            s.entries.iter().position(|e| *e == StoryEntry::Item(id))
        });
    }

    /// For other areas: puts an item at the end of the story of the project in view, while the mode is Arrange (Swift `placeInStory`).
    /// Does nothing in any other mode, or for an item of another project.
    pub fn arrange_place(&mut self, id: i64) {
        self.arrange_place_at(id, None);
    }

    pub fn arrange_cmd(&mut self, c: Cmd) {
        let Some(p) = self.arrange_project() else { return };
        self.arrange_ensure_loaded(&p);
        let read_only = self.library.arrange.read_only;
        let len = self.arrange_shown(&p).entries.len();
        let in_story = |i: i64| row_index(i).filter(|i| *i < len);
        match c {
            Cmd::Place { id, at } => self.arrange_place_at(id, at),
            Cmd::Move { from, to } => {
                if let Some(from) = in_story(from) {
                    self.arrange_commit(|s| Some(move_row(s, from, to)));
                }
            }
            Cmd::MoveSection { from, row, after } => {
                if let (Some(from), Some(row)) = (in_story(from), in_story(row)) {
                    self.arrange_commit(|s| Some(drop_section(s, from, row, after)));
                }
            }
            Cmd::AddSection { text } => {
                if read_only {
                    return;
                }
                if Story::clean_section(&text).is_none() {
                    self.library.arrange.refused += 1;
                } else if self.arrange_commit(|s| {
                    s.add_section(&text, None);
                    Some(s.entries.len() - 1)
                }) {
                    self.library.arrange.adding = false;
                }
            }
            Cmd::RenameSection { index, text } => {
                let Some(row) = in_story(index) else { return };
                if read_only || !matches!(self.arrange_shown(&p).entries[row], StoryEntry::Section(_)) {
                    return;
                }
                if Story::clean_section(&text).is_none() {
                    self.library.arrange.refused += 1;
                } else {
                    self.arrange_commit(|s| {
                        s.rename_section(row as i64, &text);
                        Some(row)
                    });
                }
            }
            Cmd::Remove { index } => {
                let Some(row) = in_story(index) else { return };
                self.arrange_commit(|s| {
                    match s.entries[row].clone() {
                        StoryEntry::Item(id) => s.remove(id),
                        StoryEntry::Section(_) => s.remove_heading_keeping_items(row as i64),
                    }
                    None
                });
            }
            Cmd::SetTitle { text } => {
                if let Some(t) = Story::clean_section(&text) {
                    let keep = self.library.arrange.selected;
                    self.arrange_commit(|s| {
                        s.title = t;
                        keep
                    });
                }
            }
            Cmd::CopyOutline => {
                let shown = self.arrange_shown(&p);
                if shown.entries.is_empty() {
                    return;
                }
                let items: HashMap<i64, Item> = self.items.iter().filter(|i| i.project == p).map(|i| (i.id, i.clone())).collect();
                let text = shown.outline(&items);
                self.sv.clipboard.write_text(&text);
                self.library.arrange.copied += 1;
            }
            Cmd::Select { index } => self.library.arrange.selected = index.and_then(in_story),
            Cmd::Edit { index } => {
                let row = index.and_then(in_story).filter(|r| !read_only && matches!(self.arrange_shown(&p).entries[*r], StoryEntry::Section(_)));
                let a = &mut self.library.arrange;
                a.editing = row;
                if row.is_some() {
                    a.selected = row;
                }
            }
            Cmd::Adding { on } => self.library.arrange.adding = on && !read_only,
        }
    }

    /// The shell moved: the project, the selected item, the mode, the page, or the window closed. Reset what belongs to the old place.
    /// The story is read again on every arrival, so a file changed meanwhile (a sync, another copy of Annote) is what the page shows.
    pub fn arrange_nav(&mut self, n: Nav) {
        match n {
            Nav::Project | Nav::Mode | Nav::Page => self.arrange_load(),
            Nav::Closed => self.library.arrange = State::default(),
            Nav::Item | Nav::Query => {}
        }
    }

    pub fn fill_arrange(&self) -> View {
        let Some(p) = self.arrange_project() else { return View::default() };
        let a = &self.library.arrange;
        if a.loaded_for.as_deref() != Some(p.as_str()) {
            return View::default();
        }
        let shown = self.arrange_shown(&p);
        let rows: Vec<Row> = shown
            .entries
            .iter()
            .zip(shown.row_ids())
            .enumerate()
            .map(|(index, (e, id))| match (e, id) {
                (StoryEntry::Section(text), StoryRowId::Section(_, k)) => Row::Section { key: format!("s{k}:{text}"), index, text: text.clone() },
                (StoryEntry::Item(id), _) => Row::Item { key: format!("i{id}"), index, id: *id },
                (StoryEntry::Section(text), _) => Row::Section { key: format!("s0:{text}"), index, text: text.clone() },
            })
            .collect();
        let mine: Vec<Item> = self.items.iter().filter(|i| i.project == p).cloned().collect();
        let not_placed: Vec<i64> = shown.not_placed(&mine).iter().map(|i| i.id).collect();
        let counts = Counts { sections: rows.len() - shown.item_ids().len(), placed: shown.item_ids().len(), not_placed: not_placed.len() };
        View {
            active: true,
            title: shown.title.clone(),
            rows,
            not_placed,
            counts,
            selected: a.selected.filter(|s| *s < shown.entries.len()),
            editing: a.editing.filter(|s| *s < shown.entries.len()),
            adding: a.adding,
            read_only: a.read_only,
            refused: a.refused,
            copied: a.copied,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::app::fakes::Rig;
    use annote_core::item::Kind;
    use serde_json::Value;

    const T0: i64 = 1_797_681_600;

    fn run(r: &mut Rig, json: &str) -> Value {
        serde_json::from_str(&r.model.library_command_json(json)).expect("state is JSON")
    }
    fn arrange(r: &mut Rig, op: &str) -> Value {
        run(r, &format!(r#"{{"area":"arrange",{op}}}"#))
    }
    /// The story as words: `#12` for an item, `S:Name` for a section.
    fn rows(s: &Value) -> Vec<String> {
        s["arrange"]["rows"]
            .as_array()
            .unwrap()
            .iter()
            .map(|r| match r["kind"].as_str().unwrap() {
                "section" => format!("S:{}", r["text"].as_str().unwrap()),
                _ => format!("#{}", r["id"]),
            })
            .collect()
    }
    fn not_placed(s: &Value) -> Vec<i64> {
        s["arrange"]["notPlaced"].as_array().unwrap().iter().map(|v| v.as_i64().unwrap()).collect()
    }
    fn add_items(r: &mut Rig, project: &str, n: usize) -> Vec<i64> {
        let ids = (0..n)
            .map(|k| r.model.sv.vault.add(Kind::Note, &format!("Item {k}"), Default::default(), None, "why", project, T0 + k as i64).unwrap().id)
            .collect();
        r.model.refresh();
        ids
    }
    fn show(r: &mut Rig, project: &str) -> Value {
        run(r, &format!(r#"{{"area":"frame","op":"selectProject","project":"{project}"}}"#));
        run(r, r#"{"area":"frame","op":"setMode","mode":"arrange"}"#)
    }
    /// A rig with `n` notes in the first project, in Arrange.
    fn setup(n: usize) -> (Rig, String, Vec<i64>) {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let ids = add_items(&mut r, &p, n);
        run(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        show(&mut r, &p);
        (r, p, ids)
    }
    fn tags(ids: &[i64]) -> Vec<String> {
        ids.iter().map(|i| format!("#{i}")).collect()
    }
    fn file(r: &Rig, p: &str) -> PathBuf {
        r.root.join(p).join("stories").join("story.md")
    }

    #[test]
    fn it_has_nothing_to_draw_until_arrange_is_shown() {
        let mut r = Rig::new();
        let s = run(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        assert_eq!(s["arrange"]["active"], false);
        let p = r.model.projects[0].id.clone();
        let ids = add_items(&mut r, &p, 1);
        let s = arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        assert_eq!(s["arrange"]["active"], false, "a command outside Arrange changes nothing");
        assert!(!file(&r, &p).exists());
        let s = show(&mut r, &p);
        assert_eq!(s["arrange"]["active"], true);
        assert_eq!(rows(&s), Vec::<String>::new());
        assert_eq!(not_placed(&s), vec![ids[0]]);
        r.cleanup();
    }

    #[test]
    fn place_appends_and_the_item_leaves_not_placed() {
        let (mut r, p, ids) = setup(3);
        let s = arrange(&mut r, r#""op":"place","id":0"#);
        assert_eq!(rows(&s), Vec::<String>::new(), "an unknown item is ignored");
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[1]));
        let s = arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        assert_eq!(rows(&s), tags(&[ids[1], ids[0]]));
        assert_eq!(not_placed(&s), vec![ids[2]]);
        assert_eq!(s["arrange"]["selected"], 1, "the placed row is selected");
        assert_eq!(s["arrange"]["counts"]["placed"], 2);
        assert_eq!(s["arrange"]["counts"]["notPlaced"], 1);
        let s = arrange(&mut r, &format!(r#""op":"place","id":{},"at":0"#, ids[2]));
        assert_eq!(rows(&s), tags(&[ids[2], ids[1], ids[0]]), "at puts it there");
        let s = arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[2]));
        assert_eq!(rows(&s), tags(&[ids[1], ids[0], ids[2]]), "an item already placed moves to the end, it is in the story once");
        assert!(file(&r, &p).exists());
        r.cleanup();
    }

    #[test]
    fn place_is_refused_for_an_item_of_another_project() {
        let (mut r, _p, _ids) = setup(1);
        let other = r.model.sv.vault.create_project("Other").unwrap().id;
        r.model.refresh();
        let foreign = add_items(&mut r, &other, 1)[0];
        let s = arrange(&mut r, &format!(r#""op":"place","id":{foreign}"#));
        assert_eq!(rows(&s), Vec::<String>::new());
        r.cleanup();
    }

    #[test]
    fn arrange_place_is_the_hook_for_an_add_while_the_mode_is_arrange() {
        let (mut r, _p, ids) = setup(2);
        run(&mut r, r#"{"area":"frame","op":"setMode","mode":"timeline"}"#);
        r.model.arrange_place(ids[0]);
        run(&mut r, r#"{"area":"frame","op":"setMode","mode":"arrange"}"#);
        assert_eq!(rows(&arrange(&mut r, r#""op":"select","index":null"#)), Vec::<String>::new(), "no placing outside Arrange");
        r.model.arrange_place(ids[1]);
        r.model.arrange_place(ids[0]);
        let s: Value = serde_json::from_str(&r.model.library_state_json()).unwrap();
        assert_eq!(rows(&s), tags(&[ids[1], ids[0]]));
        r.cleanup();
    }

    #[test]
    fn move_reorders_and_clamps() {
        let (mut r, _p, ids) = setup(4);
        for id in &ids {
            arrange(&mut r, &format!(r#""op":"place","id":{id}"#));
        }
        let s = arrange(&mut r, r#""op":"move","from":0,"to":2"#);
        assert_eq!(rows(&s), tags(&[ids[1], ids[2], ids[0], ids[3]]));
        assert_eq!(s["arrange"]["selected"], 2, "the selection follows the moved row");
        let s = arrange(&mut r, r#""op":"move","from":2,"to":99"#);
        assert_eq!(rows(&s), tags(&[ids[1], ids[2], ids[3], ids[0]]), "past the end lands last");
        let s = arrange(&mut r, r#""op":"move","from":3,"to":-5"#);
        assert_eq!(rows(&s), tags(&[ids[0], ids[1], ids[2], ids[3]]), "before the start lands first");
        let s = arrange(&mut r, r#""op":"move","from":9,"to":0"#);
        assert_eq!(rows(&s), tags(&ids), "a row that is not there is ignored");
        let s = arrange(&mut r, r#""op":"move","from":0,"to":-1"#);
        assert_eq!(rows(&s), tags(&ids), "a move to its own place changes nothing");
        r.cleanup();
    }

    #[test]
    fn a_section_takes_its_items_with_it() {
        let (mut r, _p, ids) = setup(3);
        arrange(&mut r, r#""op":"addSection","text":"A""#);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[1]));
        arrange(&mut r, r#""op":"addSection","text":"B""#);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[2]));
        let mut want = vec!["S:A".to_string()];
        want.extend(tags(&ids[..2]));
        want.push("S:B".into());
        want.push(format!("#{}", ids[2]));
        assert_eq!(rows(&arrange(&mut r, r#""op":"select","index":null"#)), want);
        // Alt+Up on B: row 3 to row 2.
        let s = arrange(&mut r, r#""op":"move","from":3,"to":2"#);
        let mut up = vec!["S:B".to_string(), format!("#{}", ids[2]), "S:A".to_string()];
        up.extend(tags(&ids[..2]));
        assert_eq!(rows(&s), up);
        assert_eq!(s["arrange"]["selected"], 0);
        // Alt+Down on B: row 0 to row 1 is inside its own group, so it goes past the next section.
        let s = arrange(&mut r, r#""op":"move","from":0,"to":1"#);
        assert_eq!(rows(&s), want);
        assert_eq!(s["arrange"]["selected"], 3);
        // Already last: nothing moves.
        let s = arrange(&mut r, r#""op":"move","from":3,"to":4"#);
        assert_eq!(rows(&s), want);
        r.cleanup();
    }

    #[test]
    fn a_dropped_section_lands_between_sections_and_never_inside_one() {
        let (mut r, _p, ids) = setup(3);
        arrange(&mut r, r#""op":"addSection","text":"A""#);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[1]));
        arrange(&mut r, r#""op":"addSection","text":"B""#);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[2]));
        // B dropped on the upper half of A's first item: before A, whole.
        let s = arrange(&mut r, r#""op":"moveSection","from":3,"row":1,"after":false"#);
        let mut want = vec!["S:B".to_string(), format!("#{}", ids[2]), "S:A".to_string()];
        want.extend(tags(&ids[..2]));
        assert_eq!(rows(&s), want);
        assert_eq!(s["arrange"]["selected"], 0);
        // B dropped on the lower half of A's last item: after A.
        let s = arrange(&mut r, r#""op":"moveSection","from":0,"row":4,"after":true"#);
        let mut back = vec!["S:A".to_string()];
        back.extend(tags(&ids[..2]));
        back.push("S:B".into());
        back.push(format!("#{}", ids[2]));
        assert_eq!(rows(&s), back);
        // Dropped where it already is: no change.
        let s = arrange(&mut r, r#""op":"moveSection","from":3,"row":4,"after":true"#);
        assert_eq!(rows(&s), back);
        let s = arrange(&mut r, r#""op":"moveSection","from":3,"row":2,"after":true"#);
        assert_eq!(rows(&s), back, "an item is not a section: from must be a section");
        r.cleanup();
    }

    #[test]
    fn a_section_is_added_and_renamed_and_an_empty_name_is_refused() {
        let (mut r, _p, ids) = setup(1);
        let s = arrange(&mut r, r#""op":"adding","on":true"#);
        assert_eq!(s["arrange"]["adding"], true);
        let s = arrange(&mut r, r#""op":"addSection","text":"   ""#);
        assert_eq!(rows(&s), Vec::<String>::new());
        assert_eq!(s["arrange"]["refused"], 1);
        assert_eq!(s["arrange"]["adding"], true, "the field stays open");
        let s = arrange(&mut r, r#""op":"addSection","text":"  The   problem ""#);
        assert_eq!(rows(&s), vec!["S:The problem"]);
        assert_eq!(s["arrange"]["adding"], false);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        let s = arrange(&mut r, r#""op":"edit","index":0"#);
        assert_eq!(s["arrange"]["editing"], 0);
        let s = arrange(&mut r, r#""op":"edit","index":1"#);
        assert_eq!(s["arrange"]["editing"], Value::Null, "an item has no title to edit");
        arrange(&mut r, r#""op":"edit","index":0"#);
        let s = arrange(&mut r, r#""op":"renameSection","index":0,"text":"  ""#);
        assert_eq!(s["arrange"]["refused"], 2);
        assert_eq!(s["arrange"]["editing"], 0, "an empty name keeps the field open");
        let s = arrange(&mut r, r#""op":"renameSection","index":0,"text":"Result""#);
        assert_eq!(rows(&s)[0], "S:Result");
        assert_eq!(s["arrange"]["editing"], Value::Null);
        let s = arrange(&mut r, r#""op":"renameSection","index":1,"text":"Nope""#);
        assert_eq!(rows(&s), vec!["S:Result".to_string(), format!("#{}", ids[0])], "an item is not renamed");
        let long = "x".repeat(80);
        let s = arrange(&mut r, &format!(r#""op":"renameSection","index":0,"text":"{long}""#));
        assert_eq!(rows(&s)[0], format!("S:{}", "x".repeat(story::SECTION_MAX)));
        r.cleanup();
    }

    #[test]
    fn removing_an_item_returns_it_to_not_placed_and_a_section_leaves_its_items() {
        let (mut r, _p, ids) = setup(3);
        arrange(&mut r, r#""op":"addSection","text":"A""#);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[1]));
        let s = arrange(&mut r, r#""op":"remove","index":2"#);
        assert_eq!(rows(&s), vec!["S:A".to_string(), format!("#{}", ids[0])]);
        assert_eq!(not_placed(&s), vec![ids[2], ids[1]], "newest first");
        assert_eq!(s["arrange"]["selected"], Value::Null);
        let s = arrange(&mut r, r#""op":"remove","index":0"#);
        assert_eq!(rows(&s), vec![format!("#{}", ids[0])], "the section goes, its item stays");
        let s = arrange(&mut r, r#""op":"remove","index":7"#);
        assert_eq!(rows(&s), vec![format!("#{}", ids[0])]);
        let s = arrange(&mut r, r#""op":"remove","index":0"#);
        assert_eq!(rows(&s), Vec::<String>::new());
        assert_eq!(not_placed(&s).len(), 3);
        r.cleanup();
    }

    #[test]
    fn the_story_survives_a_restart_and_an_empty_story_removes_its_file() {
        let (mut r, p, ids) = setup(2);
        arrange(&mut r, r#""op":"addSection","text":"Intro""#);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[1]));
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        arrange(&mut r, r#""op":"setTitle","text":"Case study""#);
        assert!(file(&r, &p).exists());
        let mut r2 = r.relaunch();
        run(&mut r2, r#"{"area":"frame","op":"open","item":null}"#);
        let s = show(&mut r2, &p);
        assert_eq!(rows(&s), vec!["S:Intro".to_string(), format!("#{}", ids[1]), format!("#{}", ids[0])]);
        assert_eq!(s["arrange"]["title"], "Case study");
        assert_eq!(not_placed(&s), Vec::<i64>::new());
        for _ in 0..3 {
            arrange(&mut r2, r#""op":"remove","index":0"#);
        }
        let s = arrange(&mut r2, r#""op":"remove","index":0"#);
        assert_eq!(rows(&s), Vec::<String>::new());
        assert!(!file(&r2, &p).exists(), "an empty story has no file");
        r.cleanup();
    }

    #[test]
    fn the_title_is_cleaned_and_an_empty_one_is_ignored() {
        let (mut r, _p, ids) = setup(1);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        let s = arrange(&mut r, r#""op":"setTitle","text":"  Weekly   notes ""#);
        assert_eq!(s["arrange"]["title"], "Weekly notes");
        let s = arrange(&mut r, r#""op":"setTitle","text":"   ""#);
        assert_eq!(s["arrange"]["title"], "Weekly notes");
        r.cleanup();
    }

    #[test]
    fn a_write_failure_shows_the_notice_and_keeps_the_story() {
        let (mut r, p, ids) = setup(2);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        // A file where the stories folder should be: the next save cannot create it.
        fs::remove_dir_all(r.root.join(&p).join("stories")).unwrap();
        fs::write(r.root.join(&p).join("stories"), "in the way").unwrap();
        let s = arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[1]));
        assert_eq!(s["frame"]["notice"], words::SAVE_FAILED);
        assert_eq!(rows(&s), tags(&ids[..1]), "the story is as it was");
        let s = run(&mut r, r#"{"area":"frame","op":"setSidebar","visible":true}"#);
        assert_eq!(s["frame"]["notice"], Value::Null, "the notice goes with the next command");
        r.cleanup();
    }

    #[test]
    fn switching_project_loads_that_projects_story() {
        let (mut r, p1, ids1) = setup(2);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids1[0]));
        let p2 = r.model.sv.vault.create_project("Second").unwrap().id;
        r.model.refresh();
        let ids2 = add_items(&mut r, &p2, 2);
        let s = show(&mut r, &p2);
        assert_eq!(rows(&s), Vec::<String>::new());
        assert_eq!(not_placed(&s), vec![ids2[1], ids2[0]]);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids2[1]));
        let s = show(&mut r, &p1);
        assert_eq!(rows(&s), tags(&ids1[..1]));
        assert_eq!(not_placed(&s), vec![ids1[1]]);
        assert_eq!(s["arrange"]["selected"], Value::Null, "the selection belongs to the place left");
        let s = show(&mut r, &p2);
        assert_eq!(rows(&s), tags(&ids2[1..]));
        r.cleanup();
    }

    #[test]
    fn leaving_arrange_clears_it_and_coming_back_reads_the_file() {
        let (mut r, p, ids) = setup(1);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        let s = run(&mut r, r#"{"area":"frame","op":"setMode","mode":"timeline"}"#);
        assert_eq!(s["arrange"]["active"], false);
        fs::write(file(&r, &p), story::encode(&Story::new("Story", vec![StoryEntry::Section("Edited elsewhere".into()), StoryEntry::Item(ids[0])]))).unwrap();
        let s = run(&mut r, r#"{"area":"frame","op":"setMode","mode":"arrange"}"#);
        assert_eq!(rows(&s), vec!["S:Edited elsewhere".to_string(), format!("#{}", ids[0])]);
        r.cleanup();
    }

    #[test]
    fn a_deleted_item_leaves_the_list_and_rows_count_what_is_shown() {
        let (mut r, _p, ids) = setup(3);
        for id in &ids {
            arrange(&mut r, &format!(r#""op":"place","id":{id}"#));
        }
        assert!(r.model.delete(ids[1]));
        let s = arrange(&mut r, r#""op":"select","index":1"#);
        assert_eq!(rows(&s), tags(&[ids[0], ids[2]]));
        assert_eq!(s["arrange"]["selected"], 1);
        // The row a person sees at 1 is the one a move acts on, whatever the file still holds.
        let s = arrange(&mut r, r#""op":"move","from":1,"to":0"#);
        assert_eq!(rows(&s), tags(&[ids[2], ids[0]]));
        r.cleanup();
    }

    #[test]
    fn a_story_from_a_newer_build_is_shown_and_never_rewritten() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let ids = add_items(&mut r, &p, 1);
        let text = "---\nversion: 99\ntitle: \"Story\"\n# \"Future\"\n---\n";
        fs::create_dir_all(r.root.join(&p).join("stories")).unwrap();
        fs::write(file(&r, &p), text).unwrap();
        run(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let s = show(&mut r, &p);
        assert_eq!(s["arrange"]["readOnly"], true);
        let s = arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        assert_eq!(rows(&s), Vec::<String>::new());
        arrange(&mut r, r#""op":"addSection","text":"X""#);
        arrange(&mut r, r#""op":"adding","on":true"#);
        assert_eq!(fs::read_to_string(file(&r, &p)).unwrap(), text);
        assert_eq!(arrange(&mut r, r#""op":"select","index":null"#)["arrange"]["adding"], false);
        r.cleanup();
    }

    #[test]
    fn copy_outline_puts_the_outline_on_the_clipboard_and_an_empty_story_copies_nothing() {
        let (mut r, _p, ids) = setup(2);
        let s = arrange(&mut r, r#""op":"copyOutline""#);
        assert!(r.clip.0.borrow().text.is_none());
        assert_eq!(s["arrange"]["copied"], 0);
        arrange(&mut r, r#""op":"addSection","text":"Intro""#);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[1]));
        let s = arrange(&mut r, r#""op":"copyOutline""#);
        assert_eq!(s["arrange"]["copied"], 1);
        let want = format!("Intro\n#{} Item 1: why", ids[1]);
        assert_eq!(r.clip.0.borrow().text.as_deref(), Some(want.as_str()));
        r.cleanup();
    }

    #[test]
    fn the_view_carries_counts_and_the_stable_row_keys() {
        let (mut r, _p, ids) = setup(2);
        arrange(&mut r, r#""op":"addSection","text":"Same""#);
        arrange(&mut r, &format!(r#""op":"place","id":{}"#, ids[0]));
        let s = arrange(&mut r, r#""op":"addSection","text":"Same""#);
        let keys: Vec<&str> = s["arrange"]["rows"].as_array().unwrap().iter().map(|r| r["key"].as_str().unwrap()).collect();
        assert_eq!(keys, vec!["s0:Same".to_string(), format!("i{}", ids[0]), "s1:Same".to_string()]);
        assert_eq!(s["arrange"]["counts"]["sections"], 2);
        assert_eq!(s["arrange"]["counts"]["placed"], 1);
        assert_eq!(s["arrange"]["counts"]["notPlaced"], 1);
        r.cleanup();
    }
}
