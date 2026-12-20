//! AREA: handoff. Owner: the handoff agent. Hand off: scope, folder, prompt and targets, from the core handoff module.
//! Ported from `HandoffController.swift` (what the section does), `HandoffBuilder.swift` (in `annote_core::handoff`) and `LibraryProjectSettings.swift`.
//! The names `State`, `View`, `Cmd`, `handoff_cmd`, `handoff_nav` and `fill_handoff` are the contract with `mod.rs`: keep them.
//!
//! Like the Mac, the scope and the status line live only while the project's settings page is in view: every visit starts on Everything.
//! The list of programs is kept in the preferences, under the Mac's keys `handoffTargets` and `handoffTarget`, as JSON
//! `[{"name": .., "path": ..}]` and the chosen path. Windows has no `.app`: a program is the path of any `.exe` the page sends.

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::fs;

use annote_core::handoff::{is_absolute, Builder, Built, Error, Scope, TargetList};
use annote_core::item::Item;
use annote_core::story::{self, Story};
use annote_core::words::{self, library as lw};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::{Nav, Page};
use crate::app::model::AppModel;

const TARGETS_KEY: &str = "handoffTargets";
const CHOSEN_KEY: &str = "handoffTarget";

/// What this area remembers between commands. Lives in `Library`. Fields may be `pub(crate)`: other areas read, only this area writes.
#[derive(Default)]
pub struct State {
    pub(crate) scope: Scope,
    /// The words under the buttons. Empty is "say nothing" (or "Add an app" when the list is empty: `View` decides).
    pub(crate) status: String,
    /// What the last Build wrote: the folder and how many items are in it. Dropped when the scope changes.
    pub(crate) result: Option<(PathBuf, usize)>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Counts {
    pub everything: usize,
    pub this_week: usize,
    pub story: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct TargetView {
    pub name: String,
    pub path: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ResultView {
    pub folder: String,
    pub count: usize,
}

/// What the page draws for this area. Sent inside `LibState` as `{ "handoff": { .. } }`. Mirror it in `windows/ui/src/library/handoff/types.ts`.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct View {
    /// The project the section is for. None when no project is in view: the rest is empty.
    pub project: Option<String>,
    /// `everything`, `thisWeek` or `story`.
    pub scope: String,
    pub counts: Counts,
    /// Where Build writes for the chosen scope.
    pub folder_path: String,
    /// The text Copy the prompt and Open put on the clipboard, built without writing the folder.
    pub prompt: String,
    pub targets: Vec<TargetView>,
    /// The path of the chosen program. None when the list is empty.
    pub selected: Option<String>,
    pub selected_name: Option<String>,
    /// Words only. Empty says nothing.
    pub status: String,
    /// Only a failure to save or to open is drawn as an error.
    pub status_is_error: bool,
    pub result: Option<ResultView>,
}

impl Default for View {
    fn default() -> Self {
        View {
            project: None,
            scope: Scope::Everything.as_str().to_string(),
            counts: Counts::default(),
            folder_path: String::new(),
            prompt: String::new(),
            targets: vec![],
            selected: None,
            selected_name: None,
            status: String::new(),
            status_is_error: false,
            result: None,
        }
    }
}

#[derive(Debug, Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ScopeName {
    Everything,
    ThisWeek,
    Story,
}

impl ScopeName {
    fn scope(self) -> Scope {
        match self {
            ScopeName::Everything => Scope::Everything,
            ScopeName::ThisWeek => Scope::ThisWeek,
            ScopeName::Story => Scope::Story,
        }
    }
}

/// Page to model. JSON: `{ "area": "handoff", "op": "camelCaseVariant", ..camelCaseFields }`.
#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum Cmd {
    /// Refused when the scope has nothing in it.
    SetScope { scope: ScopeName },
    /// Writes the folder for the chosen scope.
    Build,
    /// Writes the folder, then puts the prompt on the clipboard.
    CopyPrompt,
    /// Writes the folder, copies the prompt, opens the folder in the chosen program.
    Open,
    /// Writes the folder, then shows HANDOFF.md in Explorer.
    Reveal,
    /// `path` is the full path of a program. `name` may be empty: the file's name is used.
    AddTarget { name: String, path: String },
    RemoveTarget { path: String },
    SelectTarget { path: String },
}

/// The story as the Library shows it: numbers whose item is gone are left out. None when the project has no readable story.
fn story_of(root: &Path, project: &str, items: &[&Item]) -> Option<Story> {
    let text = fs::read_to_string(root.join(story::relative_path(project, story::SLUG))).ok()?;
    let ids: HashSet<i64> = items.iter().map(|i| i.id).collect();
    story::decode(&text).map(|s| s.present(&ids))
}

fn read_targets(raw: Option<String>, chosen: Option<String>) -> TargetList {
    let list: Vec<(String, String)> = raw
        .and_then(|t| serde_json::from_str::<Vec<Value>>(&t).ok())
        .unwrap_or_default()
        .iter()
        .map(|e| (e["name"].as_str().unwrap_or("").to_string(), e["path"].as_str().unwrap_or("").to_string()))
        .collect();
    TargetList::load(&list, chosen)
}

impl AppModel {
    fn handoff_targets(&self) -> TargetList {
        read_targets(self.sv.store.get(TARGETS_KEY), self.sv.store.get(CHOSEN_KEY))
    }

    fn handoff_save_targets(&mut self, list: &TargetList) {
        let all: Vec<Value> = list.targets.iter().map(|t| serde_json::json!({ "name": t.name, "path": t.path })).collect();
        self.sv.store.set(TARGETS_KEY, &Value::Array(all).to_string());
        match &list.chosen {
            Some(c) => self.sv.store.set(CHOSEN_KEY, c),
            None => self.sv.store.remove(CHOSEN_KEY),
        }
    }

    /// The project the section is for, with what the folder needs: id, name and the About text.
    fn handoff_project(&self) -> Option<(String, String, String)> {
        let id = self.library.frame.project.clone()?;
        let p = self.projects.iter().find(|p| p.id == id)?;
        Some((id, p.name.clone(), p.about.clone()))
    }

    fn handoff_builder(&self) -> Builder {
        Builder::new(self.sv.vault.root(), self.now(), self.sv.clock.utc_offset())
    }

    fn handoff_items(&self, project: &str) -> Vec<&Item> {
        self.items.iter().filter(|i| i.project == project).collect()
    }

    fn handoff_count(&self, project: &str, scope: Scope) -> usize {
        let mine: Vec<Item> = self.handoff_items(project).into_iter().cloned().collect();
        let story = (scope == Scope::Story).then(|| story_of(self.sv.vault.root(), project, &self.handoff_items(project))).flatten();
        self.handoff_builder().scoped(&mine, scope, story.as_ref()).len()
    }

    /// Writes the folder for the chosen scope. On failure says why in the status and returns None. Nothing else happens.
    fn handoff_prepare(&mut self) -> Option<Built> {
        let (id, name, about) = self.handoff_project()?;
        let scope = self.library.handoff.scope;
        let story = (scope == Scope::Story).then(|| story_of(self.sv.vault.root(), &id, &self.handoff_items(&id))).flatten();
        match self.handoff_builder().build(&id, &name, &about, &self.items, scope, story.as_ref()) {
            Ok(b) => {
                self.library.handoff.result = Some((b.folder.clone(), b.count));
                Some(b)
            }
            Err(e) => {
                self.library.handoff.result = None;
                let text = if matches!(e, Error::NothingToShare) { words::NOTHING_YET } else { words::SAVE_FAILED };
                self.library.handoff.status = text.to_string();
                if text == words::SAVE_FAILED {
                    self.lib_notice(text);
                }
                None
            }
        }
    }

    fn handoff_reset(&mut self) {
        self.library.handoff = State::default();
    }

    pub fn handoff_cmd(&mut self, c: Cmd) {
        let Some((project, _, _)) = self.handoff_project() else { return };
        match c {
            Cmd::SetScope { scope } => {
                let s = scope.scope();
                if self.handoff_count(&project, s) > 0 {
                    self.library.handoff.scope = s;
                    self.library.handoff.status.clear();
                    self.library.handoff.result = None;
                }
            }
            Cmd::Build => {
                if self.handoff_prepare().is_some() {
                    self.library.handoff.status = lw::FOLDER_READY.to_string();
                }
            }
            Cmd::Reveal => {
                if let Some(b) = self.handoff_prepare() {
                    // The Mac ignores the answer: the folder was written either way.
                    self.sv.files.reveal(&b.folder.join("HANDOFF.md"));
                    self.library.handoff.status = lw::FOLDER_READY.to_string();
                }
            }
            Cmd::CopyPrompt => {
                if let Some(b) = self.handoff_prepare() {
                    self.sv.clipboard.write_text(&b.prompt);
                    self.library.handoff.status = format!("{} {}", lw::FOLDER_READY, lw::PROMPT_COPIED);
                }
            }
            Cmd::Open => {
                let list = self.handoff_targets();
                let Some(target) = list.selected().cloned() else { return };
                let Some(b) = self.handoff_prepare() else { return };
                self.sv.clipboard.write_text(&b.prompt);
                let ready = format!("{} {}", lw::FOLDER_READY, lw::PROMPT_COPIED);
                if self.sv.files.open_with(Path::new(&target.path), &b.folder) {
                    self.library.handoff.status = format!("{ready} {} {}", lw::opened_in(&target.name), lw::PASTE_THERE);
                } else {
                    self.library.handoff.status = lw::APP_GONE.to_string();
                    self.lib_notice(lw::APP_GONE);
                }
            }
            Cmd::AddTarget { name, path } => {
                let path = path.trim().to_string();
                // A path that is not absolute would not come back when the list is read again.
                if !is_absolute(&path) {
                    self.library.handoff.status = lw::APP_GONE.to_string();
                    self.lib_notice(lw::APP_GONE);
                    return;
                }
                let mut list = self.handoff_targets();
                if list.add(&name, &path) {
                    self.library.handoff.status.clear();
                } else {
                    list.select(&path);
                    self.library.handoff.status = lw::ALREADY_LISTED.to_string();
                }
                self.handoff_save_targets(&list);
            }
            Cmd::RemoveTarget { path } => {
                let mut list = self.handoff_targets();
                list.remove(&path);
                self.handoff_save_targets(&list);
                self.library.handoff.status = if list.targets.is_empty() { lw::ADD_APP_FIRST.to_string() } else { String::new() };
            }
            Cmd::SelectTarget { path } => {
                let mut list = self.handoff_targets();
                list.select(&path);
                self.handoff_save_targets(&list);
                self.library.handoff.status.clear();
            }
        }
    }

    /// The shell moved: the project, the selected item, the mode, the page, or the window closed. Reset what belongs to the old place.
    /// The Mac drops the controller when the settings page closes or another project is shown, so each visit starts on Everything.
    pub fn handoff_nav(&mut self, n: Nav) {
        if matches!(n, Nav::Project | Nav::Page | Nav::Closed) {
            self.handoff_reset();
        }
    }

    pub fn fill_handoff(&self) -> View {
        if self.library.frame.page != Page::Project {
            return View::default();
        }
        let Some((id, name, _)) = self.handoff_project() else { return View::default() };
        let b = self.handoff_builder();
        let scope = self.library.handoff.scope;
        let mine: Vec<Item> = self.handoff_items(&id).into_iter().cloned().collect();
        let story = story_of(self.sv.vault.root(), &id, &self.handoff_items(&id));
        let count = |s: Scope| b.scoped(&mine, s, story.as_ref()).len();
        let counts = Counts { everything: count(Scope::Everything), this_week: count(Scope::ThisWeek), story: count(Scope::Story) };
        let chosen = b.scoped(&mine, scope, story.as_ref());
        let folder = b.folder_url(&id, scope);
        let list = self.handoff_targets();
        let status = if self.library.handoff.status.is_empty() && list.targets.is_empty() { lw::ADD_APP_FIRST.to_string() } else { self.library.handoff.status.clone() };
        View {
            project: Some(id),
            scope: scope.as_str().to_string(),
            counts,
            folder_path: folder.to_string_lossy().into_owned(),
            prompt: b.prompt(&name, &folder, &chosen),
            targets: list.targets.iter().map(|t| TargetView { name: t.name.clone(), path: t.path.clone() }).collect(),
            selected: list.selected().map(|t| t.path.clone()),
            selected_name: list.selected().map(|t| t.name.clone()),
            status_is_error: status == lw::APP_GONE || status == words::SAVE_FAILED,
            status,
            result: self.library.handoff.result.as_ref().map(|(f, n)| ResultView { folder: f.to_string_lossy().into_owned(), count: *n }),
        }
    }
}

#[cfg(test)]
mod tests {
    use annote_core::item::Kind;
    use annote_core::story::{self, Story, StoryEntry};
    use serde_json::Value;

    use crate::app::fakes::Rig;
    use crate::app::services::Store;

    const T0: i64 = 1_797_681_600;
    const DAY: i64 = 86_400;
    const PROGRAM: &str = r"C:\Tools\Code.exe";

    fn run(r: &mut Rig, json: &str) -> Value {
        serde_json::from_str(&r.model.library_command_json(json)).expect("state is JSON")
    }
    fn hand(r: &mut Rig, op: &str) -> Value {
        run(r, &format!(r#"{{"area":"handoff","op":"{op}"}}"#))
    }
    fn hand_with(r: &mut Rig, op: &str, fields: &str) -> Value {
        run(r, &format!(r#"{{"area":"handoff","op":"{op}",{fields}}}"#))
    }
    fn scope(r: &mut Rig, name: &str) -> Value {
        hand_with(r, "setScope", &format!(r#""scope":"{name}""#))
    }
    fn add_target(r: &mut Rig, name: &str, path: &str) -> Value {
        let path = path.replace('\\', "\\\\");
        hand_with(r, "addTarget", &format!(r#""name":"{name}","path":"{path}""#))
    }

    /// The first project holds `ages` notes, each saved that many days before the clock. The project's settings page is open.
    fn setup(ages: &[i64]) -> (Rig, String, Vec<i64>) {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let ids = ages
            .iter()
            .enumerate()
            .map(|(k, d)| r.model.sv.vault.add(Kind::Note, &format!("Item {k}"), Default::default(), None, "because", &p, T0 - d * DAY).unwrap().id)
            .collect();
        r.model.refresh();
        show(&mut r, &p);
        (r, p, ids)
    }
    fn show(r: &mut Rig, p: &str) -> Value {
        run(r, r#"{"area":"frame","op":"open","item":null}"#);
        run(r, &format!(r#"{{"area":"frame","op":"selectProject","project":"{p}"}}"#));
        run(r, r#"{"area":"frame","op":"showProjectSettings"}"#)
    }
    fn view(s: &Value) -> &Value {
        &s["handoff"]
    }
    fn write_story(r: &Rig, p: &str, entries: Vec<StoryEntry>) {
        let path = r.root.join(story::relative_path(p, story::SLUG));
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, story::encode(&Story::new("Story", entries))).unwrap();
    }

    #[test]
    fn nothing_is_drawn_without_a_project_or_off_the_settings_page() {
        let mut r = Rig::new();
        let s = run(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        assert!(view(&s)["project"].is_null());
        let p = r.model.projects[0].id.clone();
        let s = run(&mut r, &format!(r#"{{"area":"frame","op":"selectProject","project":"{p}"}}"#));
        assert!(view(&s)["project"].is_null(), "the section is for the settings page");
        let s = hand(&mut r, "build");
        assert!(view(&s)["project"].is_null());
        r.cleanup();
    }

    #[test]
    fn each_scope_counts_its_items() {
        // Two this week (today, three days ago), one a month ago.
        let (mut r, p, ids) = setup(&[0, 3, 30]);
        let s = run(&mut r, r#"{"area":"frame","op":"showProjectSettings"}"#);
        let c = &view(&s)["counts"];
        assert_eq!((c["everything"].as_u64(), c["thisWeek"].as_u64(), c["story"].as_u64()), (Some(3), Some(2), Some(0)));
        assert_eq!(view(&s)["project"], p.as_str());
        // The story names two items and one that is gone.
        write_story(&r, &p, vec![StoryEntry::Item(ids[2]), StoryEntry::Section("Why".into()), StoryEntry::Item(ids[0]), StoryEntry::Item(9999)]);
        let s = scope(&mut r, "story");
        assert_eq!(view(&s)["counts"]["story"], 2);
        assert_eq!(view(&s)["scope"], "story");
        r.cleanup();
    }

    #[test]
    fn the_folder_is_named_for_the_scope() {
        let (mut r, p, ids) = setup(&[0, 3, 30]);
        let all = r.root.join(&p).join("handoff").join("all").to_string_lossy().into_owned();
        let s = hand(&mut r, "build");
        assert_eq!(view(&s)["folderPath"], all.as_str());
        assert_eq!(view(&s)["result"]["count"], 3);
        assert!(r.root.join(&p).join("handoff/all/HANDOFF.md").exists());
        let s = scope(&mut r, "thisWeek");
        assert!(view(&s)["folderPath"].as_str().unwrap().ends_with("week-51"), "{}", view(&s)["folderPath"]);
        let s = hand(&mut r, "build");
        assert_eq!(view(&s)["result"]["count"], 2);
        assert_eq!(std::fs::read_dir(r.root.join(&p).join("handoff/week-51/items")).unwrap().count(), 2);
        write_story(&r, &p, vec![StoryEntry::Item(ids[1]), StoryEntry::Item(ids[0])]);
        scope(&mut r, "story");
        let s = hand(&mut r, "build");
        assert!(view(&s)["folderPath"].as_str().unwrap().ends_with("story"));
        assert_eq!(view(&s)["result"]["count"], 2);
        let log = std::fs::read_to_string(r.root.join(&p).join("handoff/story/HANDOFF.md")).unwrap();
        assert!(log.contains("In story order."), "{log}");
        let at = |id: i64| log.find(&format!("#{id} ")).unwrap_or_else(|| panic!("#{id} is in the log: {log}"));
        assert!(at(ids[1]) < at(ids[0]), "the story's order, not the date's: {log}");
        r.cleanup();
    }

    #[test]
    fn a_scope_with_nothing_in_it_cannot_be_chosen() {
        let (mut r, _, _) = setup(&[30]);
        let s = scope(&mut r, "thisWeek");
        assert_eq!(view(&s)["scope"], "everything");
        let s = scope(&mut r, "story");
        assert_eq!(view(&s)["scope"], "everything");
        r.cleanup();
    }

    #[test]
    fn an_empty_project_has_nothing_to_share() {
        let (mut r, p, _) = setup(&[]);
        let s = hand(&mut r, "build");
        assert_eq!(view(&s)["status"], annote_core::words::NOTHING_YET);
        assert_eq!(view(&s)["statusIsError"], false);
        assert!(view(&s)["result"].is_null());
        assert!(!r.root.join(&p).join("handoff").exists(), "nothing was written");
        hand(&mut r, "copyPrompt");
        assert!(r.clip.0.borrow().writes.is_empty(), "nothing was copied");
        r.cleanup();
    }

    #[test]
    fn the_prompt_never_passes_560_characters() {
        let (mut r, p, _) = setup(&[0, 1]);
        let long = "n".repeat(120);
        let id = r.model.sv.vault.rename_project(&p, &long, &[]).unwrap();
        r.model.refresh();
        show(&mut r, &id);
        let s = run(&mut r, r#"{"area":"frame","op":"showProjectSettings"}"#);
        let prompt = view(&s)["prompt"].as_str().unwrap().to_string();
        assert!(annote_core::text::count(&prompt) <= 560, "{prompt}");
        assert!(prompt.contains("Read HANDOFF.md"), "{prompt}");
        hand(&mut r, "copyPrompt");
        let copied = r.clip.0.borrow().text.clone().unwrap();
        assert!(annote_core::text::count(&copied) <= 560);
        assert_eq!(copied, prompt, "the preview is what is copied");
        r.cleanup();
    }

    #[test]
    fn copy_the_prompt_writes_the_folder_and_the_clipboard() {
        let (mut r, p, _) = setup(&[0]);
        let s = hand(&mut r, "copyPrompt");
        let copied = r.clip.0.borrow().text.clone().unwrap();
        assert!(copied.starts_with("Read HANDOFF.md in this folder first."), "{copied}");
        assert!(copied.contains(&r.root.join(&p).join("handoff").join("all").to_string_lossy().into_owned()));
        assert_eq!(view(&s)["status"], format!("{} {}", annote_core::words::library::FOLDER_READY, annote_core::words::library::PROMPT_COPIED));
        assert!(r.root.join(&p).join("handoff/all/HANDOFF.md").exists());
        r.cleanup();
    }

    #[test]
    fn show_in_folder_reveals_the_log() {
        let (mut r, p, _) = setup(&[0]);
        hand(&mut r, "reveal");
        let revealed = r.files.0.borrow().revealed.clone();
        assert_eq!(revealed, vec![r.root.join(&p).join("handoff/all/HANDOFF.md")]);
        r.cleanup();
    }

    #[test]
    fn open_copies_then_opens_in_the_chosen_program() {
        let (mut r, p, _) = setup(&[0]);
        add_target(&mut r, "Code", PROGRAM);
        let s = hand(&mut r, "open");
        let folder = r.root.join(&p).join("handoff").join("all");
        assert_eq!(r.files.0.borrow().opened, vec![(PROGRAM.into(), folder)]);
        assert!(r.clip.0.borrow().text.is_some());
        let w = annote_core::words::library::PASTE_THERE;
        assert!(view(&s)["status"].as_str().unwrap().contains("Opened in Code."), "{}", view(&s)["status"]);
        assert!(view(&s)["status"].as_str().unwrap().ends_with(w));
        assert_eq!(view(&s)["statusIsError"], false);
        r.cleanup();
    }

    #[test]
    fn open_without_a_program_does_nothing() {
        let (mut r, p, _) = setup(&[0]);
        let s = hand(&mut r, "open");
        assert!(r.files.0.borrow().opened.is_empty());
        assert!(!r.root.join(&p).join("handoff").exists());
        assert_eq!(view(&s)["status"], annote_core::words::library::ADD_APP_FIRST);
        r.cleanup();
    }

    #[test]
    fn a_refused_open_says_so() {
        let (mut r, _, _) = setup(&[0]);
        add_target(&mut r, "Code", PROGRAM);
        r.files.0.borrow_mut().refuse = true;
        let s = hand(&mut r, "open");
        assert_eq!(s["frame"]["notice"], annote_core::words::library::APP_GONE);
        assert_eq!(view(&s)["status"], annote_core::words::library::APP_GONE);
        assert_eq!(view(&s)["statusIsError"], true);
        r.cleanup();
    }

    #[test]
    fn programs_are_kept_chosen_and_removed() {
        let (mut r, _, _) = setup(&[0]);
        let s = hand(&mut r, "build");
        assert_eq!(view(&s)["targets"].as_array().unwrap().len(), 0);
        let s = add_target(&mut r, "", r"C:\Tools\Code.exe");
        assert_eq!(view(&s)["targets"][0]["name"], "Code", "a blank name is taken from the file");
        add_target(&mut r, "Notes", r"D:\Notes\Notes.exe");
        let s = hand_with(&mut r, "selectTarget", r#""path":"C:\\Tools\\Code.exe""#);
        assert_eq!(view(&s)["selected"], PROGRAM);
        let s = add_target(&mut r, "Again", r"c:/tools/code.exe");
        assert_eq!(view(&s)["status"], annote_core::words::library::ALREADY_LISTED);
        assert_eq!(view(&s)["targets"].as_array().unwrap().len(), 2);
        let s = hand_with(&mut r, "removeTarget", r#""path":"C:\\Tools\\Code.exe""#);
        assert_eq!(view(&s)["targets"].as_array().unwrap().len(), 1);
        assert_eq!(view(&s)["selected"], r"D:\Notes\Notes.exe", "the first one counts when the choice is gone");
        let s = hand_with(&mut r, "removeTarget", r#""path":"D:\\Notes\\Notes.exe""#);
        assert_eq!(view(&s)["status"], annote_core::words::library::ADD_APP_FIRST);
        assert!(view(&s)["selected"].is_null());
        r.cleanup();
    }

    #[test]
    fn a_path_that_is_not_absolute_is_refused() {
        let (mut r, _, _) = setup(&[0]);
        let s = add_target(&mut r, "Code", "code.exe");
        assert_eq!(view(&s)["targets"].as_array().unwrap().len(), 0);
        assert_eq!(s["frame"]["notice"], annote_core::words::library::APP_GONE);
        assert!(r.store.get("handoffTargets").is_none());
        r.cleanup();
    }

    #[test]
    fn programs_are_still_there_after_a_relaunch() {
        let (mut r, p, _) = setup(&[0]);
        add_target(&mut r, "Code", PROGRAM);
        add_target(&mut r, "Notes", r"D:\Notes\Notes.exe");
        hand_with(&mut r, "selectTarget", r#""path":"D:\\Notes\\Notes.exe""#);
        let stored = r.store.get("handoffTargets").expect("stored under the Mac's key");
        assert!(stored.contains("Code") && stored.contains("Notes"), "{stored}");
        let mut again = r.relaunch();
        let s = show(&mut again, &p);
        assert_eq!(view(&s)["targets"].as_array().unwrap().len(), 2);
        assert_eq!(view(&s)["selected"], r"D:\Notes\Notes.exe");
        assert_eq!(view(&s)["scope"], "everything", "the scope is not kept, like the Mac");
        again.cleanup();
    }

    #[test]
    fn each_visit_starts_on_everything_with_nothing_said() {
        let (mut r, _, _) = setup(&[0, 40]);
        scope(&mut r, "thisWeek");
        hand(&mut r, "build");
        run(&mut r, r#"{"area":"frame","op":"leaveProjectSettings"}"#);
        let s = run(&mut r, r#"{"area":"frame","op":"showProjectSettings"}"#);
        assert_eq!(view(&s)["scope"], "everything");
        assert!(view(&s)["result"].is_null());
        assert_ne!(view(&s)["status"], annote_core::words::library::FOLDER_READY);
        r.cleanup();
    }

    #[test]
    fn a_folder_that_cannot_be_written_says_the_save_failed() {
        let (mut r, p, _) = setup(&[0]);
        // A file where the handoff folder should go.
        std::fs::write(r.root.join(&p).join("handoff"), b"x").unwrap();
        let s = hand(&mut r, "build");
        assert_eq!(view(&s)["status"], annote_core::words::SAVE_FAILED);
        assert_eq!(view(&s)["statusIsError"], true);
        assert_eq!(s["frame"]["notice"], annote_core::words::SAVE_FAILED);
        r.cleanup();
    }
}
