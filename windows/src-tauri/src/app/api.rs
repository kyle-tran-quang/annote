//! The three ways in and out of the state machine. Lead-owned: do not edit without asking the lead.
//!
//! - `Event`: the shell (Rust) tells the model something happened. Never comes from the web page.
//! - `Command`: the web page asks for something. JSON, `{ "type": "closeCard", ... }`. The page holds no business rules.
//! - `Effect`: the model asks the shell to do something that is not window placement (`Presentation` covers that).
//! - `UiState`: everything the page draws, as one JSON value. Sent after every event and command.

use annote_core::hotkey::Hotkey;
use annote_core::note_rules::CloseMode;
use serde::{Deserialize, Serialize};

use super::types::*;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Event {
    /// The save shortcut, whether a key combination or a double tap.
    Hotkey,
    /// The pointer rested in the chosen corner (dwell, cooldown and held-button rules are the shell's, see `PointerWatch`).
    CornerFired,
    /// The pointer rested in the autohide strip, or left it.
    RevealEnter,
    RevealLeave,
    /// The screenshot selection ended.
    CaptureDone(CaptureOutcome),
    Timer(Timer),
    /// The island window moved to a screen with or without a notch. Windows: always `false`.
    ScreenChanged { notch: bool },
    /// `Net::fetch_latest` finished: GitHub's latest-release JSON, or why not.
    UpdateFetched(Result<String, String>),
    /// `Net::download_update` finished: the path of the file that passed the size and SHA-256 checks, or why not.
    UpdateDownloaded(Result<std::path::PathBuf, String>),
    /// `Net::post_feedback` finished: the HTTP status, or why not.
    FeedbackPosted(Result<u16, String>),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum CloseKind {
    Save,
    Skip,
    Idle,
}

impl CloseKind {
    pub fn mode(self) -> CloseMode {
        match self {
            CloseKind::Save => CloseMode::Save,
            CloseKind::Skip => CloseMode::Skip,
            CloseKind::Idle => CloseMode::Idle,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(tag = "type", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum Command {
    // island
    PointerEntered,
    PointerLeft,
    /// A click on the collapsed island. Does nothing when notch gestures are off.
    ClickIsland,
    DismissError,
    /// The error's own button: `ScreenOff` resets screen access, `FolderMissing` opens Settings.
    ErrorFix,
    DismissNudge,
    UndoFromIsland,

    // card
    CardClicked,
    SetDraft { text: String },
    CloseCard { mode: CloseKind },
    SaveAndCopyCard,
    CopyCardOnly,
    CopyCardImage,
    DeleteCardItem,
    MoveCardItem { project: String },

    // panel
    OpenPanel { tab: PanelTab },
    ClosePanel { keep_text: bool },
    SetPanelDraft { text: String },
    /// Return in the panel's top field.
    SubmitPanelNote,
    StartEdit { id: i64 },
    SetEditDraft { text: String },
    SubmitEdit,
    CopyItem { id: i64 },
    CopySummary,
    SetWeekOffset { offset: i64 },
    /// A click on a note in the panel: closes the panel keeping text, then asks the shell to open the item in the Library.
    OpenItem { id: i64 },

    // projects
    SetActive { project: String },
    BeginNewProject,
    SetProjectDraft { text: String },
    SubmitNewProject,
    CancelNewProject,

    // settings
    SetDisplay { display: String },
    SetNotchGestures { on: bool },
    SetPaused { on: bool },
    SetHideWhenIdle { on: bool },
    SetNudge { on: bool },
    /// `double_tap` with `modifiers` set to one of the four modifier bits is a double tap.
    AssignHotkey { key_code: u32, modifiers: u32, key: String, double_tap: bool },
    ResetHotkey,
    CloseHotkeyNotice,
    /// `corner` is `tl`, `tr`, `bl`, `br` or null for off.
    SetCorner { corner: Option<String> },
    ResetScreenAccess,
}

impl Command {
    /// Builds the model's `Hotkey` from an `AssignHotkey`.
    pub fn hotkey(key_code: u32, modifiers: u32, key: &str, double_tap: bool) -> Option<Hotkey> {
        if double_tap {
            Hotkey::double_tap(modifiers)
        } else {
            Some(Hotkey::new(key_code, modifiers, key))
        }
    }
}

/// What the controller thread receives. Services hold a clone of the sender and post `Event`s. The page's commands arrive as JSON.
#[derive(Debug)]
pub enum Msg {
    Event(Event),
    /// The JSON of a `Command`. The reply is the new `UiState` as JSON, or `{"error": "..."}` for a command that did not parse.
    Command(String, std::sync::mpsc::Sender<String>),
    /// The page asks for the current state without changing anything.
    Snapshot(std::sync::mpsc::Sender<String>),
    /// The JSON of a `LibCommand` (`app::library`). The reply is the new `LibState` as JSON, or `{"error": "..."}`.
    Library(String, std::sync::mpsc::Sender<String>),
    /// The Library page asks for its state without changing anything.
    LibrarySnapshot(std::sync::mpsc::Sender<String>),
    Quit,
}

pub type Inbox = std::sync::mpsc::Sender<Msg>;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Effect {
    /// Show the Settings window.
    OpenSettings,
    /// Show the Library window, on this item's page when given.
    OpenLibrary { item: Option<i64> },
    /// Quit the app now (after `Net::start_installer` succeeded). Only ever follows a press of Restart in Settings, so it never
    /// closes the app mid-note: the island does not have the keyboard while the Library is in use.
    Exit,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CornerView {
    /// `tl`, `tr`, `bl`, `br`
    pub corner: String,
    pub title: String,
    pub free: bool,
    /// What the OS holds this corner for, when it is taken.
    pub taken_by: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct UiState {
    pub view: IslandView,
    pub hidden: bool,
    pub card_has_keyboard: bool,
    pub card_status: Option<String>,
    pub card_item: Option<ItemView>,
    pub draft: String,

    pub tab: PanelTab,
    pub panel_draft: String,
    pub editing_id: Option<i64>,
    pub edit_draft: String,
    pub week_offset: i64,
    /// `Week 51`
    pub week_label: String,
    pub summary_text: String,
    /// The active project's items, newest first.
    pub timeline: Vec<ItemView>,

    pub projects: Vec<ProjectView>,
    pub active_project: String,
    pub active_name: String,
    pub naming_project: bool,
    pub project_draft: String,

    /// What the hover state says the hotkey will save. Names the app, never the clipboard.
    pub does_now: String,

    pub hotkey: String,
    pub hotkey_caps: Vec<String>,
    /// The words for a shortcut that cannot work, or null.
    pub hotkey_problem: Option<String>,
    pub hotkey_notice: Option<String>,
    pub corner: Option<String>,
    pub corners: Vec<CornerView>,
    pub display: String,
    pub paused: bool,
    pub notch_gestures: bool,
    pub hide_when_idle: bool,
    pub nudge_on: bool,
    pub screen_access: bool,
}
