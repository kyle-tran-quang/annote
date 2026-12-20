//! Plain data shared by the state machine, the services and the UI surface. Lead-owned: do not edit without asking the lead.
//! Ported from the top of `Sources/AnnoteApp/App/AppModel.swift` and `Services.swift`.

use annote_core::hot_corner::Corner;
use annote_core::item::{Item, Project};
use annote_core::vault::Vault;
use annote_core::words;
use serde::ser::SerializeStruct;
use serde::{Serialize, Serializer};

/// `undo` is the message after a delete, with an Undo button. It lasts as long as the delete can be undone (`note_rules::UNDO_SECONDS`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Default)]
#[serde(tag = "kind", content = "value", rename_all = "camelCase")]
pub enum IslandView {
    #[default]
    Collapsed,
    Peek,
    Selecting,
    Card,
    Panel,
    Error(IslandError),
    Confirm(String),
    Nudge(i64),
    Undo(String),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PanelTab {
    #[default]
    Timeline,
    Summary,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum IslandError {
    ScreenOff,
    CaptureFailed,
    SaveFailed,
    DeleteFailed,
    UndoFailed,
    Paused,
    FolderMissing,
    CornerTaken { corner: Corner, action: String },
}

impl IslandError {
    pub fn text(&self) -> String {
        match self {
            IslandError::ScreenOff => words::SCREEN_OFF.into(),
            IslandError::CaptureFailed => words::CAPTURE_FAILED.into(),
            IslandError::SaveFailed => words::SAVE_FAILED.into(),
            IslandError::DeleteFailed => words::library::DELETE_FAILED.into(),
            IslandError::UndoFailed => words::library::UNDO_FAILED.into(),
            IslandError::Paused => words::PAUSED.into(),
            IslandError::FolderMissing => words::library::SAVE_FOLDER_MISSING.into(),
            IslandError::CornerTaken { corner, action } => words::corner_taken(corner.title(), action),
        }
    }
    /// The label of the error's own button, if it has one.
    pub fn fix(&self) -> Option<&'static str> {
        match self {
            IslandError::ScreenOff => Some(words::RESET_SCREEN),
            IslandError::FolderMissing => Some(words::OPEN_SETTINGS),
            _ => None,
        }
    }
}

/// The UI gets `{ code, text, fix }`. `fix` is the label of the error's own button, if it has one.
impl Serialize for IslandError {
    fn serialize<S: Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        let code = match self {
            IslandError::ScreenOff => "screenOff",
            IslandError::CaptureFailed => "captureFailed",
            IslandError::SaveFailed => "saveFailed",
            IslandError::DeleteFailed => "deleteFailed",
            IslandError::UndoFailed => "undoFailed",
            IslandError::Paused => "paused",
            IslandError::FolderMissing => "folderMissing",
            IslandError::CornerTaken { .. } => "cornerTaken",
        };
        let mut st = s.serialize_struct("IslandError", 3)?;
        st.serialize_field("code", code)?;
        st.serialize_field("text", &self.text())?;
        st.serialize_field("fix", &self.fix())?;
        st.end()
    }
}

/// Settings, Display. Kept for parity with the Mac settings file. Windows has no notch, so `Notch` behaves as `Island`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum DisplayStyle {
    #[default]
    Automatic,
    Notch,
    Island,
    Off,
}

impl DisplayStyle {
    pub fn raw(self) -> &'static str {
        match self {
            DisplayStyle::Automatic => "automatic",
            DisplayStyle::Notch => "notch",
            DisplayStyle::Island => "island",
            DisplayStyle::Off => "off",
        }
    }
    pub fn from_raw(s: &str) -> Option<DisplayStyle> {
        [DisplayStyle::Automatic, DisplayStyle::Notch, DisplayStyle::Island, DisplayStyle::Off].into_iter().find(|d| d.raw() == s)
    }
}

/// What the hotkey was pressed over. A drag takes app and window from here (PRD 5.3 point 5).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SelectionRequest {
    pub front_app: String,
    pub front_window: String,
    /// False for a hot corner that fired within 2 s of the user typing. The selection still works with the pointer.
    pub takes_keyboard: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Shot {
    pub png: Vec<u8>,
    pub app: String,
    pub window: String,
    /// "640 x 420"
    pub size: String,
    /// True when the person switched app or desktop before choosing. App, window and any Figma link then describe what was
    /// in front when the selection began, not what is in the shot.
    pub left_front_app: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CaptureOutcome {
    Saved(Shot),
    /// Esc, a click on nothing, or a click on Annote's own window. Saves nothing.
    Cancelled,
    NoPermission,
    Failed,
}

/// The timers the model asks the shell for. A real scheduler sends `Event::Timer(t)` when one runs out.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Timer {
    /// An empty card hands the keyboard back.
    Idle,
    /// The "Saved" confirm and the Undo message.
    Toast,
    /// The nudge going away by itself.
    Error,
    /// "Copied" on the card.
    CardStatus,
    /// The minute tick of the nudge.
    Nudge,
}

/// What the island window needs to know to place and focus itself. The controller builds it after every event.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Presentation {
    pub view: IslandView,
    pub card_has_keyboard: bool,
    /// The resting island is not drawn (autohide). Only ever true when `view` is `Collapsed`.
    pub hidden: bool,
}

/// An item as the UI sees it. No business rules in the UI: everything it shows is here.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ItemView {
    pub id: i64,
    pub kind: String,
    pub title: String,
    /// Whole seconds since 1970.
    pub created: i64,
    pub note: String,
    pub has_note: bool,
    pub project: String,
    /// Absolute path of the picture the Library shows (the styled one if there is one), if any.
    pub image_path: Option<String>,
    pub starred: bool,
}

impl ItemView {
    pub fn new(vault: &Vault, i: &Item) -> ItemView {
        ItemView {
            id: i.id,
            kind: i.kind.as_str().to_string(),
            title: i.title.clone(),
            created: i.created,
            note: i.note.clone(),
            has_note: i.has_note(),
            project: i.project.clone(),
            image_path: vault.shown_image_path(i).map(|p| p.to_string_lossy().into_owned()),
            starred: i.starred,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProjectView {
    pub id: String,
    pub name: String,
}

impl From<&Project> for ProjectView {
    fn from(p: &Project) -> ProjectView {
        ProjectView { id: p.id.clone(), name: p.name.clone() }
    }
}
