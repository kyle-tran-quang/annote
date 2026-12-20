//! The Library window's state machine (sub-task 8). Ported from `Sources/AnnoteApp/Library/LibraryState.swift`, split by area.
//! Lead-owned: this file. Each area file is owned by one agent (see `README.md` in this folder).
//!
//! Two channels, both separate from the island's `UiState`:
//! - `Msg::Library(json, reply)`: the page's `LibCommand` in, the new `LibState` JSON out (`{"error": ".."}` when it does not parse).
//! - `app://library` (event) and `library_state` (command): the `LibState` JSON, only while the window is open.
//!
//! The page holds no rules. It draws `LibState` and sends `LibCommand`s. Binary data (a picture to import, a rendered preview) travels
//! as base64 inside the JSON (`b64_encode`, `b64_decode` below), so every channel stays one string.

use std::collections::BTreeMap;

use annote_core::item::{Item, Project};
use serde::{Deserialize, Serialize};

use super::api::Effect;
use super::model::AppModel;
use super::types::ItemView;

pub mod arrange;
pub mod editor;
pub mod handoff;
pub mod item;
pub mod projects;
pub mod settings;
pub mod themes;
pub mod timeline;

// MARK: frame state (lead-owned)

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum Page {
    /// The project grid, or a project's Timeline, Themes or Arrange, or one item.
    #[default]
    Library,
    /// One project's settings page. Needs a project.
    Project,
    /// The app's Settings page. Sub-task 9 fills it: the frame only shows a placeholder.
    Settings,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum Mode {
    #[default]
    Timeline,
    Themes,
    Arrange,
}

/// What the frame owns: where the person is. The areas read it (`self.library.frame`) and never write it.
#[derive(Debug, Clone, PartialEq)]
pub struct Frame {
    pub open: bool,
    pub page: Page,
    pub mode: Mode,
    /// None is "All projects". Looking at a project does not make it the active one (PRD 5.6).
    pub project: Option<String>,
    pub selected: Option<i64>,
    pub query: String,
    pub sidebar: bool,
    /// An item whose note field the page focuses once (a fresh paste or Add). Cleared on the next command.
    pub focus_note: Option<i64>,
}

impl Default for Frame {
    fn default() -> Self {
        Frame { open: false, page: Page::Library, mode: Mode::Timeline, project: None, selected: None, query: String::new(), sidebar: true, focus_note: None }
    }
}

impl Frame {
    pub fn is_searching(&self) -> bool {
        !self.query.trim().is_empty()
    }
    /// Plain All projects is the grid. A search on All projects shows the Timeline (Swift `showsProjectGrid`).
    pub fn shows_project_grid(&self) -> bool {
        self.project.is_none() && !self.is_searching()
    }
}

/// Something the frame moved. Every area gets it in `<area>_nav` and resets what belongs to the old place.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Nav {
    /// The project in view changed (including to or from All projects).
    Project,
    /// Library, project settings or Settings.
    Page,
    /// Timeline, Themes or Arrange.
    Mode,
    /// The selected item changed (an item opened, closed, or moved to a neighbour).
    Item,
    /// The search text changed.
    Query,
    /// The window closed.
    Closed,
}

#[derive(Default)]
pub struct Library {
    pub frame: Frame,
    pub projects: projects::State,
    pub timeline: timeline::State,
    pub item: item::State,
    pub themes: themes::State,
    pub arrange: arrange::State,
    pub handoff: handoff::State,
    pub editor: editor::State,
    pub settings: settings::State,
}

// MARK: what the page sends

#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum FrameCmd {
    /// The tray, a panel row, or the page's own link. `item` opens that item's page.
    Open { item: Option<i64> },
    /// The window was closed (hidden). Ends the editor, settles notes, drops picks.
    Close,
    SelectProject { project: Option<String> },
    SetMode { mode: Mode },
    ShowProjectSettings,
    LeaveProjectSettings,
    ShowSettings,
    LeaveSettings,
    /// None goes back to the project's list.
    SelectItem { id: Option<i64> },
    SetQuery { text: String },
    SetSidebar { visible: bool },
}

#[derive(Debug, Clone)]
pub enum LibCommand {
    Frame(FrameCmd),
    Projects(projects::Cmd),
    Timeline(timeline::Cmd),
    Item(item::Cmd),
    Themes(themes::Cmd),
    Arrange(arrange::Cmd),
    Handoff(handoff::Cmd),
    Editor(editor::Cmd),
    Settings(settings::Cmd),
}

impl LibCommand {
    /// `{ "area": "timeline", "op": "setZoom", ..fields }`. The area picks the enum, the op picks the variant.
    pub fn parse(json: &str) -> Result<LibCommand, String> {
        let v: serde_json::Value = serde_json::from_str(json).map_err(|e| e.to_string())?;
        let area = v.get("area").and_then(|a| a.as_str()).ok_or("missing area")?.to_string();
        let bad = |e: serde_json::Error| format!("{area}: {e}");
        Ok(match area.as_str() {
            "frame" => LibCommand::Frame(serde_json::from_value(v).map_err(bad)?),
            "projects" => LibCommand::Projects(serde_json::from_value(v).map_err(bad)?),
            "timeline" => LibCommand::Timeline(serde_json::from_value(v).map_err(bad)?),
            "item" => LibCommand::Item(serde_json::from_value(v).map_err(bad)?),
            "themes" => LibCommand::Themes(serde_json::from_value(v).map_err(bad)?),
            "arrange" => LibCommand::Arrange(serde_json::from_value(v).map_err(bad)?),
            "handoff" => LibCommand::Handoff(serde_json::from_value(v).map_err(bad)?),
            "editor" => LibCommand::Editor(serde_json::from_value(v).map_err(bad)?),
            "settings" => LibCommand::Settings(serde_json::from_value(v).map_err(bad)?),
            other => return Err(format!("unknown area {other}")),
        })
    }
}

// MARK: what the page draws

/// An item as the Library draws it: the island's `ItemView` plus what the item page and the facts need.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LibItem {
    #[serde(flatten)]
    pub base: ItemView,
    /// The picture as it was saved, never styled. The editor and Hand off use this one. `base.image_path` is the styled one if any.
    pub saved_image_path: Option<String>,
    pub edited: bool,
    /// `link, file, repo, branch, site, quote, app, window, size, dropped`, only those the item has.
    pub props: BTreeMap<String, String>,
    pub files: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LibProject {
    pub id: String,
    pub name: String,
    pub about: String,
    /// Absolute path of the thumbnail the person chose, if any (`Vault::cover_path`).
    pub cover_path: Option<String>,
    pub item_count: usize,
    /// Newest item's `created`, whole seconds.
    pub newest: Option<i64>,
    /// The Timeline's custom headings by group key.
    pub headings: BTreeMap<String, String>,
    /// Saves go here (the island's active project).
    pub active: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FrameView {
    pub page: Page,
    pub mode: Mode,
    pub project: Option<String>,
    pub selected: Option<i64>,
    pub query: String,
    pub sidebar: bool,
    pub shows_project_grid: bool,
    /// The page puts the keyboard in this item's note field, once.
    pub focus_note: Option<i64>,
    /// A short refusal or failure to show in the toolbar for a few seconds. Areas set it with `lib_notice`.
    pub notice: Option<String>,
}

/// Everything the Library page draws, as one JSON value. Each area fills its own field.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LibState {
    pub open: bool,
    pub frame: FrameView,
    pub projects: Vec<LibProject>,
    /// Every item in the vault, newest first. An area keeps ids and the page looks them up here.
    pub items: Vec<LibItem>,
    #[serde(rename = "projectsArea")]
    pub projects_area: projects::View,
    pub timeline: timeline::View,
    pub item: item::View,
    pub themes: themes::View,
    pub arrange: arrange::View,
    pub handoff: handoff::View,
    pub editor: editor::View,
    pub settings: settings::View,
}

// MARK: the model's side

impl AppModel {
    pub fn library_is_open(&self) -> bool {
        self.library.frame.open
    }

    /// Opens the window (the shell builds it on `Effect::OpenLibrary`) on an item's page when given. Swift `LibraryState.open(item:)`.
    pub fn library_open(&mut self, item: Option<i64>) {
        let was_open = self.library.frame.open;
        self.library.frame.open = true;
        if let Some(it) = item.and_then(|id| self.item(id).cloned()) {
            self.library.frame.page = Page::Library;
            self.library.frame.mode = Mode::Timeline;
            self.library.frame.query.clear();
            self.library.frame.project = Some(it.project.clone());
            self.library.frame.selected = Some(it.id);
            self.library_navigate_all();
        } else if !was_open {
            self.library_navigate(Nav::Page);
        }
        self.push_effect(Effect::OpenLibrary { item: item.filter(|id| self.item(*id).is_some()) });
    }

    pub fn library_close(&mut self) {
        if !self.library.frame.open {
            return;
        }
        self.library_navigate(Nav::Closed);
        self.library.frame = Frame { sidebar: self.library.frame.sidebar, ..Frame::default() };
    }

    fn library_navigate_all(&mut self) {
        for n in [Nav::Project, Nav::Page, Nav::Mode, Nav::Item, Nav::Query] {
            self.library_navigate(n);
        }
    }

    /// Tells every area. Order is fixed so a check can rely on it.
    pub fn library_navigate(&mut self, n: Nav) {
        self.projects_nav(n);
        self.timeline_nav(n);
        self.item_nav(n);
        self.themes_nav(n);
        self.arrange_nav(n);
        self.handoff_nav(n);
        self.editor_nav(n);
        self.settings_nav(n);
    }

    /// Drops what points at something that no longer exists (a deleted item or project). Called after every event and command.
    pub fn library_settle(&mut self) {
        let f = &self.library.frame;
        if !f.open {
            return;
        }
        let gone_project = f.project.as_ref().is_some_and(|p| !self.project_exists(p));
        let gone_item = f.selected.is_some_and(|id| self.item(id).is_none());
        if gone_project {
            self.library.frame.project = None;
            self.library.frame.selected = None;
            if self.library.frame.page == Page::Project {
                self.library.frame.page = Page::Library;
            }
            self.library.frame.mode = Mode::Timeline;
            self.library_navigate(Nav::Project);
        } else if gone_item {
            self.library.frame.selected = None;
            self.library_navigate(Nav::Item);
        }
    }

    pub fn library_command_json(&mut self, json: &str) -> String {
        self.library_notice = None;
        self.library.frame.focus_note = None;
        match LibCommand::parse(json) {
            Ok(c) => {
                self.library_command(c);
                self.library_settle();
                self.library_state_json()
            }
            Err(e) => serde_json::json!({ "error": e }).to_string(),
        }
    }

    pub fn library_command(&mut self, c: LibCommand) {
        match c {
            LibCommand::Frame(f) => self.frame_cmd(f),
            LibCommand::Projects(c) => self.projects_cmd(c),
            LibCommand::Timeline(c) => self.timeline_cmd(c),
            LibCommand::Item(c) => self.item_cmd(c),
            LibCommand::Themes(c) => self.themes_cmd(c),
            LibCommand::Arrange(c) => self.arrange_cmd(c),
            LibCommand::Handoff(c) => self.handoff_cmd(c),
            LibCommand::Editor(c) => self.editor_cmd(c),
            LibCommand::Settings(c) => self.settings_cmd(c),
        }
    }

    fn frame_cmd(&mut self, c: FrameCmd) {
        match c {
            FrameCmd::Open { item } => self.library_open(item),
            FrameCmd::Close => self.library_close(),
            FrameCmd::SelectProject { project } => {
                let project = project.filter(|p| self.project_exists(p));
                self.library.frame.page = Page::Library;
                self.library.frame.selected = None;
                self.library.frame.project = project;
                if self.library.frame.project.is_none() {
                    self.library.frame.mode = Mode::Timeline;
                }
                self.library_navigate(Nav::Page);
                self.library_navigate(Nav::Project);
            }
            FrameCmd::SetMode { mode } => {
                if self.library.frame.project.is_none() && mode != Mode::Timeline {
                    return;
                }
                self.library.frame.mode = mode;
                self.library.frame.selected = None;
                self.library_navigate(Nav::Mode);
            }
            FrameCmd::ShowProjectSettings => {
                if self.library.frame.project.is_some() && self.library.frame.page != Page::Settings {
                    self.library.frame.page = Page::Project;
                    self.library.frame.selected = None;
                    self.library_navigate(Nav::Page);
                }
            }
            FrameCmd::LeaveProjectSettings => {
                if self.library.frame.page == Page::Project {
                    self.library.frame.page = Page::Library;
                    self.library_navigate(Nav::Page);
                }
            }
            FrameCmd::ShowSettings => {
                if self.library.frame.page != Page::Settings {
                    self.library.frame.page = Page::Settings;
                    self.library.frame.selected = None;
                    self.library_navigate(Nav::Page);
                }
            }
            FrameCmd::LeaveSettings => {
                if self.library.frame.page == Page::Settings {
                    self.library.frame.page = Page::Library;
                    self.library_navigate(Nav::Page);
                }
            }
            FrameCmd::SelectItem { id } => {
                let id = id.filter(|i| self.item(*i).is_some());
                self.library.frame.selected = id;
                if let Some(p) = id.and_then(|i| self.item(i)).map(|i| i.project.clone()) {
                    if self.library.frame.project.is_none() {
                        // A search on All projects: the item opens in its own project.
                        self.library.frame.project = Some(p);
                    }
                }
                self.library_navigate(Nav::Item);
            }
            FrameCmd::SetQuery { text } => {
                self.library.frame.query = text;
                self.library_navigate(Nav::Query);
            }
            FrameCmd::SetSidebar { visible } => {
                self.library.frame.sidebar = visible;
                self.sv.store.set_bool("librarySidebar", visible);
            }
        }
    }

    /// For areas: opens `id` on its page, in its own project, as a click on it would. With `focus_note` the page puts the keyboard in
    /// its note field (a fresh Add or paste). The Timeline mode is shown. Swift `selectedID = id; focusNoteID = id`.
    pub fn library_select(&mut self, id: i64, focus_note: bool) {
        let Some(p) = self.item(id).map(|i| i.project.clone()) else { return };
        let f = &mut self.library.frame;
        f.page = Page::Library;
        f.mode = Mode::Timeline;
        f.query.clear();
        f.project = Some(p);
        f.selected = Some(id);
        f.focus_note = focus_note.then_some(id);
        self.library_navigate_all();
    }

    /// A short line for the toolbar (a refusal, a failed save). It goes away by itself on the next command.
    pub fn lib_notice(&mut self, text: &str) {
        self.library_notice = Some(text.to_string());
    }

    pub fn library_state(&self) -> LibState {
        let f = &self.library.frame;
        let vault = &self.sv.vault;
        let items: Vec<LibItem> = self.items.iter().map(|i| lib_item(vault, i)).collect();
        let projects: Vec<LibProject> = self.projects.iter().map(|p| self.lib_project(p)).collect();
        LibState {
            open: f.open,
            frame: FrameView {
                page: f.page,
                mode: f.mode,
                project: f.project.clone(),
                selected: f.selected,
                query: f.query.clone(),
                sidebar: f.sidebar,
                shows_project_grid: f.shows_project_grid(),
                focus_note: f.focus_note,
                notice: self.library_notice.clone(),
            },
            projects,
            items,
            projects_area: self.fill_projects(),
            timeline: self.fill_timeline(),
            item: self.fill_item(),
            themes: self.fill_themes(),
            arrange: self.fill_arrange(),
            handoff: self.fill_handoff(),
            editor: self.fill_editor(),
            settings: self.fill_settings_view(),
        }
    }

    pub fn library_state_json(&self) -> String {
        serde_json::to_string(&self.library_state()).unwrap_or_else(|_| "{}".into())
    }

    fn lib_project(&self, p: &Project) -> LibProject {
        let mine = || self.items.iter().filter(|i| i.project == p.id);
        LibProject {
            id: p.id.clone(),
            name: p.name.clone(),
            about: p.about.clone(),
            cover_path: self.sv.vault.cover_path(p).map(|c| c.to_string_lossy().into_owned()),
            item_count: mine().count(),
            newest: mine().map(|i| i.created).max(),
            headings: p.timeline_headings.clone(),
            active: p.id == self.active_project,
        }
    }
}

fn lib_item(vault: &annote_core::vault::Vault, i: &Item) -> LibItem {
    let p = &i.props;
    let mut props = BTreeMap::new();
    for (k, v) in [
        ("link", &p.link),
        ("file", &p.file),
        ("repo", &p.repo),
        ("branch", &p.branch),
        ("site", &p.site),
        ("quote", &p.quote),
        ("app", &p.app),
        ("window", &p.window),
        ("size", &p.size),
        ("dropped", &p.dropped),
    ] {
        if let Some(v) = v {
            props.insert(k.to_string(), v.clone());
        }
    }
    LibItem {
        base: ItemView::new(vault, i),
        saved_image_path: vault.image_path(i).map(|p| p.to_string_lossy().into_owned()),
        edited: i.edited.is_some(),
        props,
        files: p.files.clone().unwrap_or_default(),
    }
}

// MARK: base64 (no crate: a picture crosses the JSON channel as text)

const B64: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

pub fn b64_encode(data: &[u8]) -> String {
    let mut out = String::with_capacity(data.len().div_ceil(3) * 4);
    for c in data.chunks(3) {
        let n = (c[0] as u32) << 16 | (*c.get(1).unwrap_or(&0) as u32) << 8 | *c.get(2).unwrap_or(&0) as u32;
        out.push(B64[(n >> 18) as usize & 63] as char);
        out.push(B64[(n >> 12) as usize & 63] as char);
        out.push(if c.len() > 1 { B64[(n >> 6) as usize & 63] as char } else { '=' });
        out.push(if c.len() > 2 { B64[n as usize & 63] as char } else { '=' });
    }
    out
}

/// Plain base64, with or without padding. A `data:` URL prefix is skipped. None for anything else.
pub fn b64_decode(text: &str) -> Option<Vec<u8>> {
    let body = text.split_once(',').filter(|(h, _)| h.starts_with("data:")).map_or(text, |(_, b)| b);
    let mut out = Vec::with_capacity(body.len() / 4 * 3);
    let (mut acc, mut bits) = (0u32, 0u32);
    for ch in body.bytes().filter(|b| !b.is_ascii_whitespace()) {
        if ch == b'=' {
            break;
        }
        let v = B64.iter().position(|&b| b == ch)? as u32;
        acc = acc << 6 | v;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((acc >> bits) as u8);
            acc &= (1 << bits) - 1;
        }
    }
    Some(out)
}

/// `data:image/png;base64,...` for a PNG the page shows in an `<img>`.
pub fn png_data_url(png: &[u8]) -> String {
    format!("data:image/png;base64,{}", b64_encode(png))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::app::fakes::Rig;

    fn state(r: &mut Rig, json: &str) -> serde_json::Value {
        serde_json::from_str(&r.model.library_command_json(json)).expect("state is JSON")
    }

    #[test]
    fn base64_round_trips_every_length() {
        for n in 0..40usize {
            let data: Vec<u8> = (0..n as u32).map(|i| (i * 37 + 11) as u8).collect();
            assert_eq!(b64_decode(&b64_encode(&data)).as_deref(), Some(data.as_slice()), "length {n}");
        }
        assert_eq!(b64_encode(b"Man"), "TWFu");
        assert_eq!(b64_encode(b"Ma"), "TWE=");
        assert_eq!(b64_decode("data:image/png;base64,TWFu").as_deref(), Some(&b"Man"[..]));
        assert_eq!(b64_decode("TW!u"), None, "a character outside the alphabet is refused");
    }

    #[test]
    fn a_bad_library_command_says_so_and_changes_nothing() {
        let mut r = Rig::new();
        let before = r.model.library_state_json();
        for bad in ["not json", r#"{"op":"close"}"#, r#"{"area":"nope","op":"x"}"#, r#"{"area":"frame","op":"nope"}"#] {
            let out: serde_json::Value = serde_json::from_str(&r.model.library_command_json(bad)).unwrap();
            assert!(out["error"].is_string(), "{bad}");
        }
        assert_eq!(before, r.model.library_state_json());
        r.cleanup();
    }

    #[test]
    fn open_and_close_follow_the_frame_ops_and_ask_the_shell_for_the_window() {
        let mut r = Rig::new();
        assert_eq!(state(&mut r, r#"{"area":"frame","op":"open","item":null}"#)["open"], true);
        assert!(r.model.take_effects().contains(&Effect::OpenLibrary { item: None }));
        assert_eq!(state(&mut r, r#"{"area":"frame","op":"close"}"#)["open"], false);
        r.cleanup();
    }

    #[test]
    fn opening_an_item_shows_its_project_and_its_page() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let it = r.model.sv.vault.add(annote_core::item::Kind::Note, "A note", Default::default(), None, "why", &p, 1_797_681_600).unwrap();
        r.model.refresh();
        let s = state(&mut r, &format!(r#"{{"area":"frame","op":"open","item":{}}}"#, it.id));
        assert_eq!(s["frame"]["selected"], it.id);
        assert_eq!(s["frame"]["project"], p);
        assert_eq!(s["frame"]["showsProjectGrid"], false);
        assert_eq!(s["items"][0]["note"], "why");
        assert!(r.model.take_effects().contains(&Effect::OpenLibrary { item: Some(it.id) }));
        r.cleanup();
    }

    #[test]
    fn a_click_on_a_panel_note_opens_the_library_on_that_item() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let it = r.model.sv.vault.add(annote_core::item::Kind::Note, "A note", Default::default(), None, "why", &p, 1_797_681_600).unwrap();
        r.model.refresh();
        r.cmd(crate::app::Command::OpenItem { id: it.id });
        assert!(r.model.library_is_open());
        assert_eq!(r.model.library.frame.selected, Some(it.id));
        r.cleanup();
    }

    #[test]
    fn all_projects_has_only_the_timeline_and_a_search_leaves_the_grid() {
        let mut r = Rig::new();
        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let s = state(&mut r, r#"{"area":"frame","op":"setMode","mode":"themes"}"#);
        assert_eq!(s["frame"]["mode"], "timeline", "Themes needs a project");
        assert_eq!(s["frame"]["showsProjectGrid"], true);
        let s = state(&mut r, r#"{"area":"frame","op":"setQuery","text":"nav"}"#);
        assert_eq!(s["frame"]["showsProjectGrid"], false);
        r.cleanup();
    }

    #[test]
    fn a_deleted_selection_is_dropped_by_the_settle_step() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let it = r.model.sv.vault.add(annote_core::item::Kind::Note, "A note", Default::default(), None, "", &p, 1_797_681_600).unwrap();
        r.model.refresh();
        state(&mut r, &format!(r#"{{"area":"frame","op":"open","item":{}}}"#, it.id));
        assert!(r.model.delete(it.id));
        let s = state(&mut r, r#"{"area":"frame","op":"setSidebar","visible":true}"#);
        assert_eq!(s["frame"]["selected"], serde_json::Value::Null);
        r.cleanup();
    }

    #[test]
    fn the_island_state_is_not_touched_by_the_library() {
        let mut r = Rig::new();
        let before = r.model.state_json();
        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        assert_eq!(before, r.model.state_json());
        r.cleanup();
    }
}
