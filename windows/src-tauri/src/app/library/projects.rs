//! AREA: projects. Owner: the projects agent. Project grid, the first tile that makes a project, the project settings page (name, About, thumbnail, delete), the Add menu and drops.
//! Ported from `LibraryState.swift` (project name, About, thumbnail, delete, Add, drops) and the project functions of `AppModel.swift`.
//! The names `State`, `View`, `Cmd`, `projects_cmd`, `projects_nav` and `fill_projects` are the contract with `mod.rs`: keep them.
//!
//! Where the person is stays the frame's business. When this area must move the frame (a new project, a renamed folder) it sends the
//! frame its own command (`frame_cmd`), the same one a click on the sidebar sends.

use std::collections::BTreeMap;
use std::path::PathBuf;

use annote_core::item::{Kind, Project, Props};
use annote_core::note_rules::{self, CloseMode};
use annote_core::{date, image_import, text, words};
use serde::{Deserialize, Serialize};

use super::{b64_decode, FrameCmd, Mode, Nav, Page};
use crate::app::model::AppModel;

/// A project that was just deleted and can still come back (`Vault::restore_project`). Only kept when the trasher said where the folder went.
#[derive(Debug, Clone)]
pub struct DeletedProject {
    pub id: String,
    pub name: String,
    pub trashed: PathBuf,
    /// Whole seconds, from `self.now()`.
    pub at: i64,
}

/// What this area remembers between commands. Lives in `Library`. Fields may be `pub(crate)`: other areas read, only this area writes.
#[derive(Default)]
pub struct State {
    /// The project whose delete the person was asked about. The second step (`deleteProject`) only works for it.
    pub(crate) confirming: Option<String>,
    pub(crate) deleted: Option<DeletedProject>,
}

/// What the page draws for this area. Sent inside `LibState` as `{ "projects": { .. } }`. Mirror it in `windows/ui/src/library/projects/types.ts`.
#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct View {
    /// Delete is off on the only project (PRD 5.18).
    pub can_delete: bool,
    /// The project in view is being asked about: the page shows the ask and the two buttons.
    pub confirming_delete: bool,
    /// `Delete {name} and {n} items?` for the project in view.
    pub delete_ask: Option<String>,
    /// `Saves will go to {name}.` when the project in view is the active one and another would take over.
    pub saves_will_go: Option<String>,
    /// `{n} items, {from} to {to}` for the project in view.
    pub summary: Option<String>,
    /// `{n} of {total}` notes for the project in view.
    pub with_note: Option<String>,
    /// `3 Image, 2 Note` for the project in view. None when it has no items.
    pub kinds: Option<String>,
    /// The project in view's items that have a picture, newest first. The thumbnail picker offers these.
    pub pictures: Vec<i64>,
    /// The item whose picture is the chosen thumbnail of the project in view.
    pub chosen_thumbnail: Option<i64>,
    /// A thumbnail was chosen (an item's picture or an image file), so Automatic has something to undo.
    pub has_chosen_thumbnail: bool,
    /// Every project's newest item date as `Dec 8` or `Dec 8, 2025`, for the grid tiles. A project with no items has no entry.
    pub newest_dates: BTreeMap<String, String>,
    /// A Note or an Image can be added here: a project in view, the Library page, Timeline or Arrange.
    pub can_add: bool,
    /// Paste screenshot is on: `can_add` and saving is not paused.
    pub can_paste: bool,
    /// Screenshot is on. Always false for now: the capture flow saves into the active project and opens the island's card (see the report).
    pub can_screenshot: bool,
    /// `Deleted {name}.` while Undo is still possible.
    pub undo_project: Option<String>,
}

/// One file the page read: its name and its bytes as base64.
#[derive(Debug, Clone, Deserialize)]
pub struct PickedFile {
    pub name: String,
    pub data: String,
}

/// Page to model. JSON: `{ "area": "projects", "op": "camelCaseVariant", ..camelCaseFields }`.
#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum Cmd {
    /// The grid's first tile and the sidebar's New project. An empty name makes nothing. The new project becomes the active one and is shown.
    CreateProject { name: String },
    /// The settings page's name field, saved on Return or leaving the field.
    RenameProject { project: String, name: String },
    /// The settings page's About field: on leaving it and after a pause in typing.
    SetAbout { project: String, text: String },
    /// One of the project's own pictures, or None for automatic.
    SetThumbnail { project: String, item: Option<i64> },
    /// An image file as the thumbnail.
    SetThumbnailImage { project: String, file: PickedFile },
    /// Step one of a delete: the page shows the ask.
    AskDeleteProject { project: String },
    CancelDeleteProject,
    /// Step two. Only works for the project that was asked about.
    DeleteProject { project: String },
    UndoDeleteProject,
    DismissProjectUndo,
    /// Saves go to this project from now on.
    SetActive { project: String },
    /// Show the project's folder in the file manager.
    ShowFolder { project: String },
    AddImages { files: Vec<PickedFile> },
    /// An empty Note item in the project in view, its note field focused.
    AddNote,
    PasteScreenshot,
    Screenshot,
}

const MONTHS: [&str; 12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

/// "W x H" from a PNG's header, the way the island writes a shot's size.
fn png_size(png: &[u8]) -> Option<String> {
    if png.len() < 24 || png[..8] != [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] {
        return None;
    }
    let w = u32::from_be_bytes([png[16], png[17], png[18], png[19]]);
    let h = u32::from_be_bytes([png[20], png[21], png[22], png[23]]);
    Some(format!("{w} x {h}"))
}

impl AppModel {
    pub fn projects_cmd(&mut self, c: Cmd) {
        match c {
            Cmd::CreateProject { name } => self.lib_create_project(&name),
            Cmd::RenameProject { project, name } => self.lib_rename_project(&project, &name),
            Cmd::SetAbout { project, text } => self.lib_set_about(&project, &text),
            Cmd::SetThumbnail { project, item } => self.lib_set_thumbnail(&project, item),
            Cmd::SetThumbnailImage { project, file } => self.lib_set_thumbnail_image(&project, &file),
            Cmd::AskDeleteProject { project } => {
                if self.project_exists(&project) && self.projects.len() > 1 {
                    self.library.projects.confirming = Some(project);
                }
            }
            Cmd::CancelDeleteProject => self.library.projects.confirming = None,
            Cmd::DeleteProject { project } => self.lib_delete_project(&project),
            Cmd::UndoDeleteProject => self.lib_undo_delete_project(),
            Cmd::DismissProjectUndo => self.library.projects.deleted = None,
            Cmd::SetActive { project } => self.set_active(&project),
            Cmd::ShowFolder { project } => {
                if self.project_exists(&project) {
                    let dir = self.sv.vault.root().join(&project);
                    self.sv.files.reveal(&dir);
                }
            }
            Cmd::AddImages { files } => self.lib_add_images(&files),
            Cmd::AddNote => self.lib_add_note(),
            Cmd::PasteScreenshot => self.lib_paste_screenshot(),
            Cmd::Screenshot => self.lib_screenshot(),
        }
    }

    /// The shell moved: the project, the selected item, the mode, the page, or the window closed. Reset what belongs to the old place.
    pub fn projects_nav(&mut self, n: Nav) {
        match n {
            // The ask belongs to the project and the page it was opened on.
            Nav::Project | Nav::Page => self.library.projects.confirming = None,
            // The Undo of a deleted project outlives the page (the delete leaves it) but not the window.
            Nav::Closed => {
                self.library.projects.confirming = None;
                self.library.projects.deleted = None;
            }
            Nav::Mode | Nav::Item | Nav::Query => {}
        }
    }

    // MARK: make, rename

    fn lib_create_project(&mut self, raw: &str) {
        let name = text::trim_ws(raw).to_string();
        if name.is_empty() {
            return;
        }
        let before: Vec<String> = self.projects.iter().map(|p| p.id.clone()).collect();
        self.new_project(&name);
        match self.projects.iter().find(|p| !before.contains(&p.id)).map(|p| p.id.clone()) {
            Some(id) => self.frame_cmd(FrameCmd::SelectProject { project: Some(id) }),
            None => self.lib_notice(words::SAVE_FAILED),
        }
    }

    /// Swift `rename(project:to:)` and `commitProjectName`: an empty or unchanged name keeps the old one, a name another project has
    /// (any case) is refused, and the folder moves with the name, so the id may change and everything that holds it follows.
    fn lib_rename_project(&mut self, id: &str, raw: &str) {
        let Some(old) = self.projects.iter().find(|p| p.id == id).cloned() else { return };
        let name = text::trim_ws(raw).to_string();
        if name.is_empty() || name == old.name {
            return;
        }
        let lower = text::lowercased(&name);
        if self.projects.iter().any(|p| p.id != id && text::lowercased(&p.name) == lower) {
            self.lib_notice(words::library::NAME_TAKEN);
            return;
        }
        // A project deleted in the last seconds keeps its folder name for Undo, which refuses to restore over a folder that is there.
        let reserved: Vec<String> = self.live_deleted_project().map(|d| d.id.clone()).into_iter().collect();
        let reserved: Vec<&str> = reserved.iter().map(String::as_str).collect();
        match self.sv.vault.rename_project(id, &name, &reserved) {
            Ok(now) => {
                self.refresh();
                if now != id {
                    self.lib_follow_rename(id, &now);
                }
            }
            Err(_) => self.lib_notice(words::library::RENAME_FAILED),
        }
    }

    /// Everything that holds the folder name moves to the new one. Swift `follow(renamed:to:)`.
    fn lib_follow_rename(&mut self, old: &str, new: &str) {
        if self.active_project == old {
            self.set_active(new);
        }
        for d in self.card.deleted.iter_mut().filter(|d| d.item.project == old) {
            d.item.project = new.to_string();
        }
        if self.library.frame.project.as_deref() == Some(old) {
            let on_settings = self.library.frame.page == Page::Project;
            self.frame_cmd(FrameCmd::SelectProject { project: Some(new.to_string()) });
            if on_settings {
                self.frame_cmd(FrameCmd::ShowProjectSettings);
            }
        }
    }

    // MARK: About, thumbnail

    /// Only `projects` is refreshed: the items did not change.
    fn lib_set_about(&mut self, id: &str, text: &str) {
        if !self.project_exists(id) {
            return;
        }
        match self.sv.vault.set_about(id, text) {
            Ok(()) => self.projects = self.sv.vault.projects().to_vec(),
            Err(_) => self.lib_notice(words::SAVE_FAILED),
        }
    }

    fn lib_set_thumbnail(&mut self, id: &str, item: Option<i64>) {
        if !self.project_exists(id) {
            return;
        }
        let image = match item {
            None => None,
            // Only one of the project's own pictures can be the thumbnail.
            Some(i) => match self.item(i).filter(|it| it.project == id).and_then(|it| it.image.clone()) {
                Some(path) => Some(path),
                None => {
                    self.lib_notice(words::library::THUMBNAIL_FAILED);
                    return;
                }
            },
        };
        match self.sv.vault.set_cover(id, image.as_deref()) {
            Ok(()) => self.projects = self.sv.vault.projects().to_vec(),
            Err(_) => self.lib_notice(words::library::THUMBNAIL_FAILED),
        }
    }

    fn lib_set_thumbnail_image(&mut self, id: &str, file: &PickedFile) {
        if !self.project_exists(id) {
            return;
        }
        let Some(png) = b64_decode(&file.data).and_then(|b| image_import::png_from_bytes(&b)) else {
            self.lib_notice(words::library::THUMBNAIL_REFUSED);
            return;
        };
        match self.sv.vault.set_cover_image(id, &png) {
            Ok(()) => self.projects = self.sv.vault.projects().to_vec(),
            Err(_) => self.lib_notice(words::library::THUMBNAIL_FAILED),
        }
    }

    // MARK: delete and its Undo

    /// The project that would take over saving if `id` were deleted while it is active: the one holding the newest item, else the first.
    /// Swift `replacementProject(afterDeleting:)`.
    fn lib_replacement_project(&self, id: &str) -> Option<&Project> {
        let rest: Vec<&Project> = self.projects.iter().filter(|p| p.id != id).collect();
        let newest = self.items.iter().filter(|i| i.project != id).max_by_key(|i| (i.created, i.id));
        newest.and_then(|n| rest.iter().find(|p| p.id == n.project)).or(rest.first()).copied()
    }

    /// The Undo slot while it is still alive. It is not dropped here (this is also called from `fill_projects`), only ignored when old.
    fn live_deleted_project(&self) -> Option<&DeletedProject> {
        let d = self.library.projects.deleted.as_ref()?;
        (self.now() - d.at <= note_rules::UNDO_SECONDS as i64).then_some(d)
    }

    /// Swift `deleteProject`. The project's folder goes to the trasher in one move. A card on one of its items is saved and closed first,
    /// pending item Undos of the project go, and if it was the active project saving goes to the replacement.
    fn lib_delete_project(&mut self, id: &str) {
        if self.library.projects.confirming.as_deref() != Some(id) {
            return;
        }
        self.library.projects.confirming = None;
        let Some(p) = self.projects.iter().find(|p| p.id == id).cloned() else { return };
        if self.projects.len() < 2 {
            return;
        }
        if self.card_item().is_some_and(|c| c.project == id) {
            self.close_card(CloseMode::Save, false, false);
        }
        let next = if self.active_project == id { self.lib_replacement_project(id).map(|p| p.id.clone()) } else { None };
        let place = match self.sv.vault.delete_project(id) {
            Ok(place) => place,
            Err(_) => {
                self.lib_notice(words::library::DELETE_PROJECT_FAILED);
                return;
            }
        };
        self.card.deleted.retain(|d| d.item.project != id);
        self.refresh();
        if let Some(n) = next {
            self.set_active(&n);
        }
        let at = self.now();
        // No place means the trasher deleted for good (the Windows shell has no Recycle Bin trasher yet): nothing to bring back.
        self.library.projects.deleted = place.map(|trashed| DeletedProject { id: id.to_string(), name: p.name, trashed, at });
    }

    fn lib_undo_delete_project(&mut self) {
        let Some(d) = self.live_deleted_project().cloned() else {
            self.library.projects.deleted = None;
            return;
        };
        match self.sv.vault.restore_project(&d.id, &d.trashed) {
            Ok(()) => {
                self.library.projects.deleted = None;
                self.refresh();
            }
            Err(_) => self.lib_notice(words::library::UNDO_FAILED),
        }
    }

    // MARK: Add (PRD 5.16)

    /// Add is for one project's Timeline and for Arrange. Swift `canAddImages`.
    fn lib_can_add(&self) -> bool {
        let f = &self.library.frame;
        f.project.as_ref().is_some_and(|p| self.project_exists(p)) && f.page == Page::Library && matches!(f.mode, Mode::Timeline | Mode::Arrange)
    }

    /// A search must not hide what was just added.
    pub(crate) fn lib_clear_query(&mut self) {
        if !self.library.frame.query.is_empty() {
            self.frame_cmd(FrameCmd::SetQuery { text: String::new() });
        }
    }

    /// Adds each file as an Image item in the project in view. Files that are not a whole image are refused by their content, never by
    /// their name. Exactly one file added: its note field opens. Swift `addImages`.
    fn lib_add_images(&mut self, files: &[PickedFile]) {
        let Some(project) = self.library.frame.project.clone().filter(|_| self.lib_can_add() && !files.is_empty()) else { return };
        let (mut added, mut refused, mut failed) = (Vec::new(), 0usize, 0usize);
        for f in files {
            let Some(png) = b64_decode(&f.data).and_then(|b| image_import::png_from_bytes(&b)) else {
                refused += 1;
                continue;
            };
            let props = Props { dropped: Some(f.name.clone()), ..Props::default() };
            let now = self.now();
            match self.sv.vault.add(Kind::Image, &image_import::title_for_file_name(&f.name), props, Some(&png), "", &project, now) {
                Ok(it) => added.push(it.id),
                Err(_) => failed += 1,
            }
        }
        self.refresh();
        if failed > 0 {
            self.lib_notice(words::SAVE_FAILED);
        } else if refused > 0 {
            self.lib_notice(words::library::IMAGES_REFUSED);
        }
        if added.is_empty() {
            return;
        }
        self.lib_clear_query();
        for id in &added {
            self.arrange_place(*id);
        }
        if files.len() == 1 && added.len() == 1 {
            self.library_select(added[0], true);
        }
    }

    /// An empty Note item, then the page puts the keyboard in its note field.
    fn lib_add_note(&mut self) {
        let Some(project) = self.library.frame.project.clone().filter(|_| self.lib_can_add()) else { return };
        let now = self.now();
        match self.sv.vault.add(Kind::Note, "", Props::default(), None, "", &project, now) {
            Ok(it) => {
                self.refresh();
                self.lib_clear_query();
                self.arrange_place(it.id);
                self.library_select(it.id, true);
            }
            Err(_) => self.lib_notice(words::SAVE_FAILED),
        }
    }

    /// Swift `addScreenshotFromClipboard`: an Image item from what is on the clipboard, titled Screenshot, app Clipboard.
    fn lib_paste_screenshot(&mut self) {
        let Some(project) = self.library.frame.project.clone().filter(|_| self.lib_can_add() && !self.is_paused()) else { return };
        let Some(png) = self.sv.clipboard.read_image().and_then(|b| image_import::png_from_bytes(&b)) else {
            self.lib_notice(words::library::NO_IMAGE_ON_CLIPBOARD);
            return;
        };
        let props = Props { app: Some("Clipboard".to_string()), size: png_size(&png), ..Props::default() };
        let now = self.now();
        match self.sv.vault.add(Kind::Image, words::SCREENSHOT, props, Some(&png), "", &project, now) {
            Ok(it) => {
                self.refresh();
                self.lib_clear_query();
                self.arrange_place(it.id);
                self.library_select(it.id, true);
            }
            Err(_) => self.lib_notice(words::SAVE_FAILED),
        }
    }

    /// Swift `libraryScreenshot`: initiates screenshot selection and saves into the current project.
    fn lib_screenshot(&mut self) {
        if !self.lib_can_add() {
            return;
        }
        if self.is_paused() {
            self.lib_notice(words::PAUSED);
        } else if !self.sv.capture.has_permission() {
            self.lib_notice(words::SCREEN_OFF);
        } else if let Some(p) = self.library.frame.project.clone() {
            self.library_capture_target = Some(p);
            let front = self.sv.front.read();
            let req = crate::app::SelectionRequest { front_app: front.name, front_window: front.window_title, takes_keyboard: false };
            self.card.link = None;
            self.card.keyboard = false;
            self.show(crate::app::IslandView::Selecting);
            self.sv.capture.begin(&req);
        }
    }

    // MARK: what the page draws

    /// Swift `LibraryGrouping.shortDate`: `Dec 8`, or `Dec 8, 2025` when the year is not this year.
    fn lib_short_date(&self, secs: i64) -> String {
        let off = self.sv.clock.utc_offset();
        let (y, m, d, ..) = date::civil(secs + off);
        let this_year = date::civil(self.now() + off).0;
        let mut s = format!("{} {d}", MONTHS[(m.clamp(1, 12) - 1) as usize]);
        if y != this_year {
            s.push_str(&format!(", {y}"));
        }
        s
    }

    pub fn fill_projects(&self) -> View {
        let f = &self.library.frame;
        let can_add = self.lib_can_add();
        let mut v = View {
            can_delete: self.projects.len() > 1,
            can_add,
            can_paste: can_add && !self.is_paused(),
            can_screenshot: can_add && !self.is_paused() && self.sv.capture.has_permission(),
            undo_project: self.live_deleted_project().map(|d| words::library::deleted_project(&d.name)),
            ..View::default()
        };
        for p in &self.projects {
            if let Some(newest) = self.items.iter().filter(|i| i.project == p.id).map(|i| i.created).max() {
                v.newest_dates.insert(p.id.clone(), self.lib_short_date(newest));
            }
        }
        let Some(p) = f.project.as_ref().and_then(|id| self.projects.iter().find(|p| &p.id == id)) else { return v };
        let mine: Vec<_> = self.items.iter().filter(|i| i.project == p.id).collect();
        let count = mine.len() as i64;
        v.confirming_delete = self.library.projects.confirming.as_deref() == Some(p.id.as_str());
        v.delete_ask = Some(words::library::delete_project_ask(&p.name, count));
        v.saves_will_go = (self.active_project == p.id).then(|| self.lib_replacement_project(&p.id)).flatten().map(|n| words::library::saves_will_go(&n.name));
        v.summary = Some(match (mine.iter().map(|i| i.created).min(), mine.iter().map(|i| i.created).max()) {
            (Some(a), Some(b)) => words::library::items_summary(count, &self.lib_short_date(a), &self.lib_short_date(b)),
            _ => words::library::item_count(0),
        });
        v.with_note = Some(words::library::with_note_count(mine.iter().filter(|i| i.has_note()).count() as i64, count));
        let kinds: Vec<String> =
            Kind::ALL.iter().filter_map(|k| Some(mine.iter().filter(|i| i.kind == *k).count()).filter(|n| *n > 0).map(|n| format!("{n} {}", k.as_str()))).collect();
        v.kinds = (!kinds.is_empty()).then(|| kinds.join(", "));
        // The same order the Mac picker has: newest first.
        v.pictures = self.items.iter().filter(|i| i.project == p.id && i.image.is_some()).map(|i| i.id).collect();
        v.has_chosen_thumbnail = p.cover.is_some();
        v.chosen_thumbnail = p.cover.as_ref().and_then(|c| mine.iter().find(|i| i.image.as_ref() == Some(c))).map(|i| i.id);
        v
    }
}

#[cfg(test)]
mod tests {
    use std::path::Path;

    use annote_core::bitmap::Bitmap;

    use super::super::b64_encode;
    use crate::app::fakes::Rig;

    fn state(r: &mut Rig, json: &str) -> serde_json::Value {
        serde_json::from_str(&r.model.library_command_json(json)).expect("state is JSON")
    }

    fn png() -> Vec<u8> {
        Bitmap::filled(3, 2, [200, 40, 40, 255]).to_png().expect("a PNG")
    }

    fn file(name: &str, bytes: &[u8]) -> String {
        format!(r#"{{"name":"{name}","data":"{}"}}"#, b64_encode(bytes))
    }

    fn open(r: &mut Rig) {
        state(r, r#"{"area":"frame","op":"open","item":null}"#);
    }

    fn select(r: &mut Rig, project: &str) -> serde_json::Value {
        state(r, &format!(r#"{{"area":"frame","op":"selectProject","project":"{project}"}}"#))
    }

    fn first_project(r: &Rig) -> String {
        r.model.projects[0].id.clone()
    }

    fn add_note(r: &mut Rig, project: &str, title: &str, created: i64) -> i64 {
        let it = r.model.sv.vault.add(annote_core::item::Kind::Note, title, Default::default(), None, "", project, created).unwrap();
        r.model.refresh();
        it.id
    }

    fn add_picture(r: &mut Rig, project: &str, created: i64) -> i64 {
        let it = r.model.sv.vault.add(annote_core::item::Kind::Image, "Pic", Default::default(), Some(&png()), "", project, created).unwrap();
        r.model.refresh();
        it.id
    }

    /// A trasher that moves the folder aside, so Undo has somewhere to bring it back from. Returns the folder to remove afterwards.
    fn trash_aside(r: &mut Rig) -> std::path::PathBuf {
        let dir = std::env::temp_dir().join(format!("annote-trash-{}", annote_core::vault::random_hex(10)));
        let to = dir.clone();
        r.model.sv.vault.trasher = Box::new(move |p: &Path| {
            std::fs::create_dir_all(&to)?;
            let dest = to.join(p.file_name().expect("a folder name"));
            std::fs::rename(p, &dest)?;
            Ok(Some(dest))
        });
        dir
    }

    #[test]
    fn create_project_makes_it_active_and_shows_it() {
        let mut r = Rig::new();
        open(&mut r);
        let s = state(&mut r, r#"{"area":"projects","op":"createProject","name":"  Harbor  "}"#);
        assert_eq!(s["projects"].as_array().unwrap().len(), 2);
        assert_eq!(s["frame"]["project"], "harbor");
        assert_eq!(s["frame"]["page"], "library");
        let harbor = s["projects"].as_array().unwrap().iter().find(|p| p["id"] == "harbor").unwrap().clone();
        assert_eq!(harbor["name"], "Harbor");
        assert_eq!(harbor["active"], true, "making a project makes it the active one");
        r.cleanup();
    }

    #[test]
    fn create_project_from_settings_leaves_the_settings_page() {
        let mut r = Rig::new();
        open(&mut r);
        state(&mut r, r#"{"area":"frame","op":"showSettings"}"#);
        let s = state(&mut r, r#"{"area":"projects","op":"createProject","name":"Atlas"}"#);
        assert_eq!(s["frame"]["page"], "library");
        assert_eq!(s["frame"]["project"], "atlas");
        r.cleanup();
    }

    #[test]
    fn an_empty_project_name_makes_nothing() {
        let mut r = Rig::new();
        open(&mut r);
        for name in ["", "   "] {
            let s = state(&mut r, &format!(r#"{{"area":"projects","op":"createProject","name":"{name}"}}"#));
            assert_eq!(s["projects"].as_array().unwrap().len(), 1, "{name:?}");
            assert_eq!(s["frame"]["project"], serde_json::Value::Null);
        }
        r.cleanup();
    }

    #[test]
    fn rename_saves_the_name_and_everything_follows_the_new_folder() {
        let mut r = Rig::new();
        open(&mut r);
        let old = first_project(&r);
        select(&mut r, &old);
        state(&mut r, r#"{"area":"frame","op":"showProjectSettings"}"#);
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"renameProject","project":"{old}","name":" Harbor "}}"#));
        assert_eq!(s["projects"][0]["name"], "Harbor");
        assert_eq!(s["projects"][0]["id"], "harbor", "the folder moved with the name");
        assert_eq!(s["frame"]["project"], "harbor", "the frame follows the new id");
        assert_eq!(s["frame"]["page"], "project", "and stays on the settings page");
        assert_eq!(r.model.active_project, "harbor");
        assert_eq!(r.store.0.borrow().get("active").cloned().unwrap_or_default(), "harbor");
        assert_eq!(s["frame"]["notice"], serde_json::Value::Null);
        r.cleanup();
    }

    #[test]
    fn rename_to_an_empty_or_the_same_name_changes_nothing() {
        let mut r = Rig::new();
        open(&mut r);
        let id = first_project(&r);
        let name = r.model.projects[0].name.clone();
        for new in ["", "   ", name.as_str()] {
            let s = state(&mut r, &format!(r#"{{"area":"projects","op":"renameProject","project":"{id}","name":"{new}"}}"#));
            assert_eq!(s["projects"][0]["name"], name.as_str());
            assert_eq!(s["projects"][0]["id"], id.as_str());
            assert_eq!(s["frame"]["notice"], serde_json::Value::Null);
        }
        r.cleanup();
    }

    #[test]
    fn rename_to_a_name_another_project_has_is_refused_in_any_case() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.new_project("Harbor");
        let id = r.model.projects.iter().find(|p| p.name != "Harbor").unwrap().id.clone();
        for clash in ["Harbor", "harbor", " HARBOR "] {
            let s = state(&mut r, &format!(r#"{{"area":"projects","op":"renameProject","project":"{id}","name":"{clash}"}}"#));
            assert_eq!(s["frame"]["notice"], annote_core::words::library::NAME_TAKEN, "{clash:?}");
            assert!(s["projects"].as_array().unwrap().iter().any(|p| p["id"] == id.as_str()), "the project kept its folder");
        }
        r.cleanup();
    }

    #[test]
    fn set_about_is_written_and_read_back() {
        let mut r = Rig::new();
        let id = first_project(&r);
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"setAbout","project":"{id}","text":"  Why this project exists  "}}"#));
        assert_eq!(s["projects"][0]["about"], "Why this project exists");
        let again = r.relaunch();
        assert_eq!(again.model.projects[0].about, "Why this project exists", "it is on disk");
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"setAbout","project":"{id}","text":""}}"#));
        assert_eq!(s["projects"][0]["about"], "");
        again.cleanup();
    }

    #[test]
    fn the_thumbnail_is_one_of_the_projects_own_pictures_or_automatic() {
        let mut r = Rig::new();
        open(&mut r);
        let p = first_project(&r);
        let older = add_picture(&mut r, &p, 1_797_681_000);
        let newer = add_picture(&mut r, &p, 1_797_681_500);
        select(&mut r, &p);
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"setThumbnail","project":"{p}","item":{older}}}"#));
        assert!(s["projects"][0]["coverPath"].as_str().unwrap().ends_with(&format!("{older}.png")));
        assert_eq!(s["projectsArea"]["chosenThumbnail"], older);
        assert_eq!(s["projectsArea"]["hasChosenThumbnail"], true);
        assert_eq!(s["projectsArea"]["pictures"], serde_json::json!([newer, older]), "the picker lists newest first");
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"setThumbnail","project":"{p}","item":null}}"#));
        assert_eq!(s["projects"][0]["coverPath"], serde_json::Value::Null);
        assert_eq!(s["projectsArea"]["hasChosenThumbnail"], false);
        r.cleanup();
    }

    #[test]
    fn a_thumbnail_from_another_project_or_an_item_without_a_picture_is_refused() {
        let mut r = Rig::new();
        r.model.new_project("Harbor");
        let (a, b) = (r.model.projects[0].id.clone(), r.model.projects[1].id.clone());
        let other = add_picture(&mut r, &b, 1_797_681_000);
        let note = add_note(&mut r, &a, "No picture", 1_797_681_001);
        for item in [other, note, 9999] {
            let s = state(&mut r, &format!(r#"{{"area":"projects","op":"setThumbnail","project":"{a}","item":{item}}}"#));
            assert_eq!(s["frame"]["notice"], annote_core::words::library::THUMBNAIL_FAILED, "{item}");
            assert_eq!(s["projects"].as_array().unwrap().iter().find(|p| p["id"] == a.as_str()).unwrap()["coverPath"], serde_json::Value::Null);
        }
        r.cleanup();
    }

    #[test]
    fn an_image_file_can_be_the_thumbnail_and_a_text_file_named_png_cannot() {
        let mut r = Rig::new();
        let p = first_project(&r);
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"setThumbnailImage","project":"{p}","file":{}}}"#, file("cover.png", b"this is not a picture")));
        assert_eq!(s["frame"]["notice"], annote_core::words::library::THUMBNAIL_REFUSED);
        assert_eq!(s["projects"][0]["coverPath"], serde_json::Value::Null);
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"setThumbnailImage","project":"{p}","file":{}}}"#, file("cover.png", &png())));
        assert_eq!(s["frame"]["notice"], serde_json::Value::Null);
        assert!(s["projects"][0]["coverPath"].as_str().unwrap().contains("cover-"));
        assert_eq!(s["projectsArea"]["hasChosenThumbnail"], false, "no project in view, so nothing about one");
        r.cleanup();
    }

    #[test]
    fn set_active_changes_where_saves_go_and_ignores_an_unknown_project() {
        let mut r = Rig::new();
        r.model.new_project("Harbor");
        let first = r.model.projects.iter().find(|p| p.name != "Harbor").unwrap().id.clone();
        assert_eq!(r.model.active_project, "harbor");
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"setActive","project":"{first}"}}"#));
        assert_eq!(r.model.active_project, first);
        assert_eq!(s["projects"].as_array().unwrap().iter().filter(|p| p["active"] == true).count(), 1);
        state(&mut r, r#"{"area":"projects","op":"setActive","project":"nope"}"#);
        assert_eq!(r.model.active_project, first);
        r.cleanup();
    }

    #[test]
    fn delete_needs_the_ask_first_and_is_off_on_the_only_project() {
        let mut r = Rig::new();
        open(&mut r);
        let only = first_project(&r);
        select(&mut r, &only);
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"askDeleteProject","project":"{only}"}}"#));
        assert_eq!(s["projectsArea"]["canDelete"], false);
        assert_eq!(s["projectsArea"]["confirmingDelete"], false, "the only project cannot be asked about");
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"deleteProject","project":"{only}"}}"#));
        assert_eq!(s["projects"].as_array().unwrap().len(), 1);

        r.model.new_project("Harbor");
        select(&mut r, "harbor");
        let s = state(&mut r, r#"{"area":"projects","op":"deleteProject","project":"harbor"}"#);
        assert_eq!(s["projects"].as_array().unwrap().len(), 2, "no ask, no delete");
        let s = state(&mut r, r#"{"area":"projects","op":"askDeleteProject","project":"harbor"}"#);
        assert_eq!(s["projectsArea"]["confirmingDelete"], true);
        let s = state(&mut r, r#"{"area":"projects","op":"cancelDeleteProject"}"#);
        assert_eq!(s["projectsArea"]["confirmingDelete"], false);
        let s = state(&mut r, r#"{"area":"projects","op":"deleteProject","project":"harbor"}"#);
        assert_eq!(s["projects"].as_array().unwrap().len(), 2, "a cancelled ask does not delete");
        r.cleanup();
    }

    #[test]
    fn a_project_with_items_is_deleted_with_its_confirm_and_the_next_project_takes_over_saving() {
        let mut r = Rig::new();
        open(&mut r);
        let first = first_project(&r);
        add_note(&mut r, &first, "Elsewhere", 1_797_681_100);
        r.model.new_project("Harbor");
        add_note(&mut r, "harbor", "One", 1_797_681_200);
        add_note(&mut r, "harbor", "Two", 1_797_681_300);
        select(&mut r, "harbor");
        state(&mut r, r#"{"area":"frame","op":"showProjectSettings"}"#);
        let s = state(&mut r, r#"{"area":"projects","op":"askDeleteProject","project":"harbor"}"#);
        assert_eq!(s["projectsArea"]["deleteAsk"], "Delete Harbor and 2 items?");
        assert_eq!(s["projectsArea"]["savesWillGo"], format!("Saves will go to {}.", r.model.name_of(&first)));
        let s = state(&mut r, r#"{"area":"projects","op":"deleteProject","project":"harbor"}"#);
        assert_eq!(s["projects"].as_array().unwrap().len(), 1);
        assert_eq!(s["items"].as_array().unwrap().len(), 1, "its items went with it");
        assert_eq!(s["frame"]["project"], serde_json::Value::Null, "the Library shows All projects");
        assert_eq!(s["frame"]["page"], "library");
        assert_eq!(r.model.active_project, first, "saving went to the replacement");
        assert_eq!(s["projectsArea"]["undoProject"], serde_json::Value::Null, "this trasher deletes for good, so there is nothing to undo");
        assert!(!r.root.join("harbor").exists());
        r.cleanup();
    }

    #[test]
    fn undo_brings_back_the_project_and_its_items_while_the_trasher_kept_them() {
        let mut r = Rig::new();
        let trash = trash_aside(&mut r);
        open(&mut r);
        r.model.new_project("Harbor");
        add_note(&mut r, "harbor", "One", 1_797_681_200);
        add_picture(&mut r, "harbor", 1_797_681_300);
        select(&mut r, "harbor");
        state(&mut r, r#"{"area":"projects","op":"askDeleteProject","project":"harbor"}"#);
        let s = state(&mut r, r#"{"area":"projects","op":"deleteProject","project":"harbor"}"#);
        assert_eq!(s["projectsArea"]["undoProject"], "Deleted Harbor.");
        assert_eq!(s["projects"].as_array().unwrap().len(), 1);
        let s = state(&mut r, r#"{"area":"projects","op":"undoDeleteProject"}"#);
        assert_eq!(s["projects"].as_array().unwrap().len(), 2);
        assert_eq!(s["items"].as_array().unwrap().len(), 2, "its items came back");
        assert_eq!(s["projectsArea"]["undoProject"], serde_json::Value::Null);
        assert!(r.root.join("harbor").join("project.json").exists());
        let _ = std::fs::remove_dir_all(trash);
        r.cleanup();
    }

    #[test]
    fn undo_runs_out_after_six_seconds_and_can_be_dismissed() {
        let mut r = Rig::new();
        let trash = trash_aside(&mut r);
        open(&mut r);
        r.model.new_project("Harbor");
        state(&mut r, r#"{"area":"projects","op":"askDeleteProject","project":"harbor"}"#);
        state(&mut r, r#"{"area":"projects","op":"deleteProject","project":"harbor"}"#);
        r.clock.0.set(r.clock.0.get() + 7);
        let s = state(&mut r, r#"{"area":"projects","op":"undoDeleteProject"}"#);
        assert_eq!(s["projects"].as_array().unwrap().len(), 1, "too late");
        assert_eq!(s["projectsArea"]["undoProject"], serde_json::Value::Null);

        r.model.new_project("Atlas");
        state(&mut r, r#"{"area":"projects","op":"askDeleteProject","project":"atlas"}"#);
        let s = state(&mut r, r#"{"area":"projects","op":"deleteProject","project":"atlas"}"#);
        assert_eq!(s["projectsArea"]["undoProject"], "Deleted Atlas.");
        let s = state(&mut r, r#"{"area":"projects","op":"dismissProjectUndo"}"#);
        assert_eq!(s["projectsArea"]["undoProject"], serde_json::Value::Null);
        let _ = std::fs::remove_dir_all(trash);
        r.cleanup();
    }

    #[test]
    fn leaving_the_page_drops_the_ask() {
        let mut r = Rig::new();
        open(&mut r);
        r.model.new_project("Harbor");
        select(&mut r, "harbor");
        let s = state(&mut r, r#"{"area":"projects","op":"askDeleteProject","project":"harbor"}"#);
        assert_eq!(s["projectsArea"]["confirmingDelete"], true);
        state(&mut r, r#"{"area":"frame","op":"showProjectSettings"}"#);
        let s = state(&mut r, r#"{"area":"frame","op":"leaveProjectSettings"}"#);
        assert_eq!(s["projectsArea"]["confirmingDelete"], false);
        r.cleanup();
    }

    #[test]
    fn the_facts_for_the_settings_page_come_from_the_items() {
        let mut r = Rig::new();
        open(&mut r);
        let p = first_project(&r);
        let a = add_note(&mut r, &p, "A", 1_797_681_000);
        r.model.sv.vault.set_note(a, "why").unwrap();
        add_picture(&mut r, &p, 1_797_768_000);
        r.model.refresh();
        let s = select(&mut r, &p);
        let v = &s["projectsArea"];
        assert_eq!(v["withNote"], "1 of 2");
        assert_eq!(v["kinds"], "1 Image, 1 Note");
        assert_eq!(v["summary"], "2 items, Dec 19 to Dec 20");
        assert_eq!(v["newestDates"][p.as_str()], "Dec 20");
        let s = state(&mut r, r#"{"area":"frame","op":"selectProject","project":null}"#);
        assert_eq!(s["projectsArea"]["summary"], serde_json::Value::Null);
        r.cleanup();
    }

    #[test]
    fn add_images_makes_image_items_and_one_file_opens_its_note() {
        let mut r = Rig::new();
        open(&mut r);
        let p = first_project(&r);
        select(&mut r, &p);
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"addImages","files":[{}]}}"#, file("Mock up v2.final.png", &png())));
        let items = s["items"].as_array().unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0]["kind"], "Image");
        assert_eq!(items[0]["title"], "Mock up v2.final");
        assert_eq!(items[0]["props"]["dropped"], "Mock up v2.final.png");
        assert!(items[0]["imagePath"].is_string());
        let id = items[0]["id"].clone();
        assert_eq!(s["frame"]["selected"], id, "one file added opens it");
        assert_eq!(s["frame"]["focusNote"], id, "with its note field focused");
        assert_eq!(s["frame"]["notice"], serde_json::Value::Null);

        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"addImages","files":[{},{}]}}"#, file("a.png", &png()), file("b.png", &png())));
        assert_eq!(s["items"].as_array().unwrap().len(), 3);
        assert_eq!(s["frame"]["selected"], id, "several files leave the selection alone");
        assert_eq!(s["frame"]["focusNote"], serde_json::Value::Null, "and focus no note");
        r.cleanup();
    }

    #[test]
    fn a_text_file_named_png_is_refused_by_its_content() {
        let mut r = Rig::new();
        open(&mut r);
        let p = first_project(&r);
        select(&mut r, &p);
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"addImages","files":[{}]}}"#, file("notes.png", b"this is not a picture")));
        assert_eq!(s["items"].as_array().unwrap().len(), 0);
        assert_eq!(s["frame"]["notice"], annote_core::words::library::IMAGES_REFUSED);
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"addImages","files":[{},{}]}}"#, file("notes.png", b"text"), file("ok.jpg", &png())));
        assert_eq!(s["items"].as_array().unwrap().len(), 1, "the real image still goes in");
        assert_eq!(s["frame"]["notice"], annote_core::words::library::IMAGES_REFUSED, "and the refusal is told once");
        let s = state(&mut r, r#"{"area":"projects","op":"addImages","files":[{"name":"x.png","data":"!!not base64"}]}"#);
        assert_eq!(s["frame"]["notice"], annote_core::words::library::IMAGES_REFUSED);
        r.cleanup();
    }

    #[test]
    fn add_is_only_for_a_projects_timeline_or_arrange() {
        let mut r = Rig::new();
        open(&mut r);
        let p = first_project(&r);
        let add = format!(r#"{{"area":"projects","op":"addImages","files":[{}]}}"#, file("a.png", &png()));
        let s = state(&mut r, &add);
        assert_eq!(s["items"].as_array().unwrap().len(), 0, "not on All projects");
        assert_eq!(s["projectsArea"]["canAdd"], false);
        select(&mut r, &p);
        state(&mut r, r#"{"area":"frame","op":"setMode","mode":"themes"}"#);
        let s = state(&mut r, &add);
        assert_eq!(s["items"].as_array().unwrap().len(), 0, "not in Themes");
        assert_eq!(s["projectsArea"]["canAdd"], false);
        state(&mut r, r#"{"area":"frame","op":"setMode","mode":"arrange"}"#);
        let s = state(&mut r, &add);
        assert_eq!(s["items"].as_array().unwrap().len(), 1, "Arrange takes it");
        assert_eq!(s["projectsArea"]["canAdd"], true);
        state(&mut r, r#"{"area":"frame","op":"showProjectSettings"}"#);
        let s = state(&mut r, &add);
        assert_eq!(s["items"].as_array().unwrap().len(), 1, "not on the settings page");
        assert_eq!(s["projectsArea"]["canAdd"], false);
        r.cleanup();
    }

    #[test]
    fn add_note_makes_an_empty_note_and_opens_it_with_its_field_focused() {
        let mut r = Rig::new();
        open(&mut r);
        let p = first_project(&r);
        select(&mut r, &p);
        let s = state(&mut r, r#"{"area":"projects","op":"addNote"}"#);
        let items = s["items"].as_array().unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0]["kind"], "Note");
        assert_eq!(items[0]["note"], "");
        assert_eq!(s["frame"]["selected"], items[0]["id"]);
        assert_eq!(s["frame"]["focusNote"], items[0]["id"]);
        assert_eq!(r.model.sv.vault.items().len(), 1);
        let again = r.relaunch();
        assert_eq!(again.model.items.len(), 1, "it is on disk and reads back");
        again.cleanup();
        // Nowhere to add on All projects.
        state(&mut r, r#"{"area":"frame","op":"selectProject","project":null}"#);
        let s = state(&mut r, r#"{"area":"projects","op":"addNote"}"#);
        assert_eq!(s["items"].as_array().unwrap().len(), 1);
        r.cleanup();
    }

    #[test]
    fn an_add_while_arranging_places_the_new_item_in_the_story() {
        let mut r = Rig::new();
        open(&mut r);
        let p = first_project(&r);
        select(&mut r, &p);
        state(&mut r, r#"{"area":"frame","op":"setMode","mode":"arrange"}"#);
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"addImages","files":[{}]}}"#, file("a.png", &png())));
        let id = s["items"][0]["id"].clone();
        // The frame opened the item (Timeline), and the story already holds it: switch back and look.
        state(&mut r, r#"{"area":"frame","op":"selectItem","id":null}"#);
        let s = state(&mut r, r#"{"area":"frame","op":"setMode","mode":"arrange"}"#);
        let rows = s["arrange"]["rows"].as_array().unwrap();
        assert!(rows.iter().any(|row| row.to_string().contains(&id.to_string())), "the story holds the new item: {rows:?}");
        assert!(s["arrange"]["notPlaced"].as_array().unwrap().is_empty(), "it is not in Not placed");
        r.cleanup();
    }

    #[test]
    fn a_search_does_not_hide_what_was_just_added() {
        let mut r = Rig::new();
        open(&mut r);
        let p = first_project(&r);
        select(&mut r, &p);
        state(&mut r, r#"{"area":"frame","op":"setQuery","text":"nav"}"#);
        let s = state(&mut r, &format!(r#"{{"area":"projects","op":"addImages","files":[{},{}]}}"#, file("a.png", &png()), file("b.png", &png())));
        assert_eq!(s["frame"]["query"], "");
        r.cleanup();
    }

    #[test]
    fn paste_screenshot_adds_an_image_from_the_clipboard_and_says_when_there_is_none() {
        let mut r = Rig::new();
        open(&mut r);
        let p = first_project(&r);
        select(&mut r, &p);
        let s = state(&mut r, r#"{"area":"projects","op":"pasteScreenshot"}"#);
        assert_eq!(s["frame"]["notice"], annote_core::words::library::NO_IMAGE_ON_CLIPBOARD);
        assert_eq!(s["items"].as_array().unwrap().len(), 0);
        r.clip.0.borrow_mut().image = Some(b"not an image".to_vec());
        let s = state(&mut r, r#"{"area":"projects","op":"pasteScreenshot"}"#);
        assert_eq!(s["frame"]["notice"], annote_core::words::library::NO_IMAGE_ON_CLIPBOARD, "bytes that are not a picture count as none");

        r.clip.0.borrow_mut().image = Some(png());
        let s = state(&mut r, r#"{"area":"projects","op":"pasteScreenshot"}"#);
        let items = s["items"].as_array().unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0]["title"], annote_core::words::SCREENSHOT);
        assert_eq!(items[0]["kind"], "Image");
        assert_eq!(items[0]["props"]["app"], "Clipboard");
        assert_eq!(items[0]["props"]["size"], "3 x 2");
        assert_eq!(s["frame"]["selected"], items[0]["id"]);
        assert_eq!(s["frame"]["focusNote"], items[0]["id"]);
        r.cleanup();
    }

    #[test]
    fn paste_is_off_while_saving_is_paused() {
        let mut r = Rig::new();
        open(&mut r);
        let p = first_project(&r);
        select(&mut r, &p);
        r.clip.0.borrow_mut().image = Some(png());
        r.model.set_paused(true);
        let s = state(&mut r, r#"{"area":"projects","op":"pasteScreenshot"}"#);
        assert_eq!(s["items"].as_array().unwrap().len(), 0);
        assert_eq!(s["projectsArea"]["canPaste"], false);
        assert_eq!(s["projectsArea"]["canAdd"], true, "Note and Image still work");
        r.cleanup();
    }

    #[test]
    fn screenshot_says_why_it_cannot_start_and_never_saves_into_the_wrong_project() {
        let mut r = Rig::new();
        open(&mut r);
        let p = first_project(&r);
        select(&mut r, &p);
        r.model.set_paused(true);
        let s = state(&mut r, r#"{"area":"projects","op":"screenshot"}"#);
        assert_eq!(s["frame"]["notice"], annote_core::words::PAUSED);
        r.model.set_paused(false);
        r.cap.0.borrow_mut().has_permission = false;
        let s = state(&mut r, r#"{"area":"projects","op":"screenshot"}"#);
        assert_eq!(s["frame"]["notice"], annote_core::words::SCREEN_OFF);
        r.cap.0.borrow_mut().has_permission = true;
        let s = state(&mut r, r#"{"area":"projects","op":"screenshot"}"#);
        assert_eq!(s["projectsArea"]["canScreenshot"], true);
        assert_eq!(r.cap.0.borrow().begins.len(), 1, "selection was started");
        r.send(crate::app::api::Event::CaptureDone(Rig::shot()));
        let s = select(&mut r, &p);
        assert_eq!(s["items"].as_array().unwrap().len(), 1);
        r.cleanup();
    }

    #[test]
    fn show_folder_reveals_the_projects_folder() {
        let mut r = Rig::new();
        let p = first_project(&r);
        state(&mut r, &format!(r#"{{"area":"projects","op":"showFolder","project":"{p}"}}"#));
        assert_eq!(r.files.0.borrow().revealed, vec![r.root.join(&p)]);
        state(&mut r, r#"{"area":"projects","op":"showFolder","project":"nope"}"#);
        assert_eq!(r.files.0.borrow().revealed.len(), 1);
        r.cleanup();
    }

    #[test]
    fn a_command_the_page_got_wrong_is_an_error_and_changes_nothing() {
        let mut r = Rig::new();
        let before = r.model.library_state_json();
        for bad in [r#"{"area":"projects","op":"nope"}"#, r#"{"area":"projects","op":"createProject"}"#, r#"{"area":"projects","op":"addImages","files":[{"name":"a"}]}"#] {
            let out: serde_json::Value = serde_json::from_str(&r.model.library_command_json(bad)).unwrap();
            assert!(out["error"].is_string(), "{bad}");
        }
        assert_eq!(before, r.model.library_state_json());
        r.cleanup();
    }
}
