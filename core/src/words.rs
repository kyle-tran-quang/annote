//! Every fixed UI string lives here so one check can hold it to the word budgets and the banned list
//! (AGENTS.md "Language", PRD 9). User text (notes, project names, file names) is data and is not counted.
//!
//! Ported from `Words.swift`. `Words.X` is `X` in SCREAMING_SNAKE_CASE, `Words.f(..)` is `f` in snake_case, and
//! `Words.Library` is `library`. The Windows UI draws these strings, so `named_strings()` lists every one with its name.

use crate::item::{Item, Kind};

macro_rules! strings {
    ($($e:expr),* $(,)?) => { vec![$(String::from($e)),*] };
}

// Note card (budget 16)
pub fn saved_to(project: &str) -> String {
    format!("Saved to {project}")
}
pub fn corner_taken_row(action: &str) -> String {
    format!("{action} in macOS")
}
pub fn no_note_list(ids: &str) -> String {
    format!("{NO_NOTE_PREFIX} {ids}")
}
pub fn corner_taken(corner: &str, action: &str) -> String {
    format!("{corner} now runs {action} in macOS. Annote's corner is off.")
}
pub fn hotkey_macos(what: &str) -> String {
    format!("macOS uses this shortcut for {what}. Pick another one.")
}
pub fn guide_copied(agent: &str) -> String {
    format!("Copied for {agent}")
}
pub fn about_available(version: &str) -> String {
    format!("Version {version} is available")
}
pub fn about_ready(version: &str) -> String {
    format!("Version {version} is ready")
}
/// The island line. `ago` is what `Nudge.ago(minutes:)` says: "45 minutes" or "4 hours".
pub fn nudge_line(ago: &str) -> String {
    format!("{ago} of work since your last save.")
}
pub fn linked_to(file: &str) -> String {
    format!("{LINKED_TO_PREFIX} {file}")
}

/// `HotkeyProblem` in Swift, only as far as the notice window needs it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum HotkeyProblem {
    NeedsModifier,
    MacOS(String),
    /// Another app holds it. Only known when registering.
    Taken,
    Failed(i64),
}

pub fn notice_cause(p: &HotkeyProblem) -> String {
    match p {
        HotkeyProblem::MacOS(what) => format!("macOS uses it for {what}."),
        HotkeyProblem::Taken => "Another app uses it.".to_string(),
        HotkeyProblem::Failed(_) => "Annote could not register it.".to_string(),
        HotkeyProblem::NeedsModifier => "It needs Control or Option.".to_string(),
    }
}

/// Swift `Words.count`: the matches of `[A-Za-z0-9#'’]+`, so "Auto-hide" is two words and "Autohide" is one.
pub fn count(s: &str) -> usize {
    let mut n = 0;
    let mut inside = false;
    for c in s.chars() {
        let w = c.is_ascii_alphanumeric() || matches!(c, '#' | '\'' | '\u{2019}');
        if w && !inside {
            n += 1;
        }
        inside = w;
    }
    n
}

pub const BANNED: [&str; 17] = [
    "seamless", "effortless", "powerful", "simply", "just", "ai-powered", "capture", "check out", "!", "—", "·", "✓", "✕", "●", "○", "＋", "▾",
];

/// Spoken for VoiceOver only, never drawn: the key caps are symbols. Same order as the Swift dictionary literal.
pub const SPOKEN_KEYS: [(&str, &str); 4] = [("⌃", "Control"), ("⌥", "Option"), ("⇧", "Shift"), ("⌘", "Command")];

/// Heading and line for each use case, in the order drawn.
pub const WELCOME_USES: [(&str, &str); 3] = [
    ("Weekly updates", "Notes roll up into a Summary."),
    ("Reviews and write-ups", "Start from decisions you already saved."),
    ("Sharing context", "Copy a short comment to paste anywhere."),
];

/// Drawn after the key caps, so the window reads "[⌃][⌥][Space] saves what you're looking at".
pub const NUDGE_DO: &str = FIRST_RUN_LINE;

// Names that live in other Swift files, and that the budgets and `every_string` list. Private copies, so this
// file does not depend on those modules.
/// `AgentSetup.entries.map(\.name)`.
const AGENT_NAMES: [&str; 5] = ["Claude Code", "Codex", "Cursor", "VS Code", "Other"];
/// `AgentSetup.Custom.agents`.
const CUSTOM_AGENTS: [&str; 3] = ["Claude Code", "Cursor", "VS Code"];
/// `PictureBackground.Preset.allCases.map(\.title)`.
const PRESET_TITLES: [&str; 11] = ["Mist", "Paper", "Sand", "Clay", "Sage", "Fog", "Graphite", "Midnight", "Forest", "Umber", "Black"];
/// `AskFollowUps.asUpdate`, `.noNote`, `.why(_)`.
const ASK_AS_UPDATE: &str = "Write it as a weekly update";
const ASK_NO_NOTE: &str = "Which items have no note";
fn ask_why(id: i64) -> String {
    format!("Why did I save #{id}")
}
/// `AskTrace.planText(AskPlan(intent: .find))`, `.readingText(12)`, `.pickText(8, of: 20)`, `.waitingText("Apple Intelligence")`, `.header(.worked, seconds: 33)`.
const TRACE_PLAN_FIND: &str = "Looking for matching items";
const TRACE_READING_12: &str = "Reading words in 12 screenshots";
const TRACE_PICK_8_OF_20: &str = "Choosing 8 of 20 items";
const TRACE_WAITING_APPLE: &str = "Waiting for Apple Intelligence";
const TRACE_WORKED_33: &str = "Worked for 33 seconds";

pub const HINT_EMPTY_CAP: &str = "esc";
pub const HINT_EMPTY: &str = "to dismiss";
pub const HINT_TYPING_CAP: &str = "return";
pub const HINT_TYPING: &str = "to save";
pub const PLACEHOLDER: &str = "Add a note";
pub const SAVED_TO_PREFIX: &str = "Saved to";
pub const COPY: &str = "Copy";
pub const UNDO: &str = "Undo";
pub const COPIED: &str = "Copied";
pub const SAVE: &str = "Save";
pub const DELETE: &str = "Delete";
pub const SAVE_AND_COPY: &str = "Save and copy";
pub const COPY_ONLY: &str = "Copy only";
pub const IMAGE_COPIED: &str = "Image copied";
pub const COPY_IMAGE_LABEL: &str = "Copy image";
pub const SAVE_OPTIONS: &str = "Save options";
pub const SAVED: &str = "Saved";
pub const SAVED_COPIED: &str = "Saved and copied";
pub const DELETED: &str = "Deleted";
pub const TODAY: &str = "Today";
pub const NOTE_DELETED: &str = "Note deleted";
pub const CLICK_TO_TYPE: &str = "Click the note to type.";
pub const NO_NOTE: &str = "No note";
pub const MENU_OPEN: &str = "Open Annote";
pub const MENU_SETTINGS: &str = "Settings";
pub const MENU_GESTURES_OFF: &str = "Disable Notch gestures";
pub const MENU_GESTURES_ON: &str = "Enable Notch gestures";
pub const MENU_QUIT: &str = "Quit Annote";
pub const SET_SHORTCUT: &str = "Save shortcut";
pub const SET_CORNER: &str = "Hot corner";
pub const SET_DISPLAY: &str = "Display";
pub const SET_PROJECT: &str = "Project name";
pub const SET_ACCESS: &str = "Screen Recording";
pub const ON: &str = "On";
pub const OFF: &str = "Off";
pub const AUTOMATIC: &str = "Automatic";
pub const NOTCH: &str = "Notch";
pub const ISLAND: &str = "Island";
pub const RENAME: &str = "Rename";
pub const SAVE_FAILED: &str = "Annote could not save. Check that the Annote folder in your home folder can be written.";
pub const CLICK_TO_OPEN: &str = "Click to open";
pub const SAVES: &str = "saves";
pub const DOES_FIGMA: &str = "a screenshot and the Figma link you copied";
pub const DOES_IMAGE: &str = "a screenshot of what you choose";
pub const SCREENSHOT: &str = "Screenshot";
pub const DRAG_OR_CLICK: &str = "Drag an area or click a window.";
pub const TIMELINE: &str = "Timeline";
pub const SUMMARY: &str = "Summary";
pub const NEWER_WEEK: &str = "Next week";
pub const OLDER_WEEK: &str = "Last week";
pub const WEEK: &str = "Week";
pub const CLOSE: &str = "Close";
pub const NOTHING_YET: &str = "Nothing saved yet.";
pub const ADD_NOTE: &str = "Add note";
pub const SHIPPED: &str = "Shipped";
pub const DECIDED: &str = "Decided";
pub const NO_NOTE_PREFIX: &str = "No note:";
pub const NO_NOTES_YET: &str = "No notes yet.";
pub const CAPTURE_FAILED: &str = "Annote could not take the screenshot. Try again, or check Screen Recording in System Settings.";
pub const SCREEN_OFF: &str = "Screen recording is off, so Annote cannot save. Press the button to reset it and allow it again.";
pub const PAUSED: &str = "Saving is paused, so nothing was saved. Choose Resume from the Annote icon in the menu bar.";
pub const OPEN_SYSTEM_SETTINGS: &str = "Open System Settings";
pub const OPEN_SETTINGS: &str = "Open Settings";
pub const RESET_SCREEN: &str = "Reset and allow";
pub const HOTKEY_LOST: &str = "Another app now uses your save shortcut. Choose a new one in Settings to keep saving.";
pub const DISMISS: &str = "Dismiss";
pub const HOTKEY_NEEDS_MODIFIER: &str = "Add Control or Option to the shortcut. Plain keys would block typing in other apps.";
pub const HOTKEY_TAKEN: &str = "Another app already uses this shortcut. Press a different combination, or press Esc to cancel.";
pub const HOTKEY_FAILED: &str = "Annote could not register this shortcut. Press a different combination, or press Esc to cancel.";
pub const NOTICE_TITLE: &str = "Save shortcut is taken";
pub const NOTICE_FIX: &str = "Pick another shortcut in Settings.";
pub const OPEN_KEYBOARD_SHORTCUTS: &str = "Keyboard Shortcuts";
pub const HOTKEY_RECORDING: &str = "Press the new shortcut";
pub const HOTKEY_RESET: &str = "Use default";
pub const HOTKEY_CHANGE: &str = "Change";
pub const SHOW_IN_FINDER: &str = "Show in Finder";
pub const CANCEL: &str = "Cancel";
pub const APP_NAME: &str = "Annote";
pub const SET_LOGIN: &str = "Open at login";
pub const SET_DOCK: &str = "Show in Dock";
pub const SET_AUTO_HIDE: &str = "Autohide";
pub const AUTO_HIDE_HINT: &str = "The island hides until the pointer rests at the top middle of the screen.";
pub const SET_AGENT: &str = "Figma MCP";
pub const COPY_SETUP: &str = "Copy setup";
pub const SET_GUIDE: &str = "Guide";
pub const GUIDE_TITLE: &str = "Connect an MCP";
pub const GUIDE_FIGMA: &str = "Figma";
pub const GUIDE_OTHER: &str = "Another server";
pub const GUIDE_STEP_COPY: &str = "Copy";
pub const GUIDE_STEP_PASTE: &str = "Paste in";
pub const GUIDE_STEP_SIGN_IN: &str = "Then sign in to Figma.";
pub const GUIDE_NAME: &str = "Name";
pub const GUIDE_ADDRESS: &str = "Address";
pub const GUIDE_BAD_ADDRESS: &str = "Use an address that starts with https. Remove spaces and quotes.";
pub const GUIDE_BAD_NAME: &str = "Use letters, numbers and dashes in the name.";
pub const GUIDE_NO_SHAPE: &str = "No setup is written for this app yet. Use the address in its MCP settings.";
pub const SET_NUDGE: &str = "Nudge";
pub const SEC_SAVING: &str = "Saving";
pub const SEC_APP: &str = "App";
pub const SEC_ACCESS: &str = "Access";
pub const SEC_CONNECTIONS: &str = "Connections";
pub const SEC_ABOUT: &str = "About";
pub const ABOUT_VERSION: &str = "Version";
pub const ABOUT_DEVELOPER: &str = "Developer";
pub const ABOUT_DEVELOPER_VALUE: &str = "Kyle Tran, 2026";
pub const ABOUT_TUTORIAL: &str = "Tutorial";
pub const ABOUT_VIEW_TUTORIAL: &str = "View tutorial";
pub const ABOUT_UPDATES: &str = "Updates";
pub const ABOUT_CHECK: &str = "Check for updates";
pub const ABOUT_CHECKING: &str = "Checking";
pub const ABOUT_UP_TO_DATE: &str = "Up to date";
pub const ABOUT_DOWNLOAD: &str = "Download";
pub const ABOUT_UPDATE: &str = "Update";
pub const ABOUT_DOWNLOADING: &str = "Downloading";
pub const ABOUT_RESTART: &str = "Restart";
pub const ABOUT_RESTARTING: &str = "Restarting";
pub const ABOUT_CHECK_FAILED: &str = "Annote could not check for updates. Check your connection, then try again.";
pub const ABOUT_INSTALL_FAILED: &str = "Annote could not install the update. Download it instead, or try again.";
pub const SEC_FEEDBACK: &str = "Feedback";
pub const FEEDBACK_PLACEHOLDER: &str = "What should change?";
pub const FEEDBACK_EMAIL_PLACEHOLDER: &str = "Email for a reply, optional";
pub const FEEDBACK_SEND: &str = "Send";
pub const FEEDBACK_SENDING: &str = "Sending";
pub const FEEDBACK_SENT: &str = "Sent. Thank you.";
pub const FEEDBACK_SEND_HINT: &str = "Sends this text to the developer over the internet";
pub const FEEDBACK_FAILED: &str = "Annote could not send this. Check your connection, then try again. Your text is still here.";
pub const FEEDBACK_BAD_EMAIL: &str = "That email does not look right. Check it, or clear the field to send without a reply address.";
pub const LOGIN_APPROVE: &str = "macOS needs your approval. Allow Annote under Login Items in System Settings.";
pub const LOGIN_FAILED: &str = "Annote could not change this. Open System Settings, then Login Items, and turn Annote on or off.";
pub const FIRST_RUN_CONTINUE: &str = "Continue";
pub const FIRST_RUN_TRY: &str = "Try it now";
pub const FIRST_RUN_SKIP: &str = "Skip";
pub const FIRST_RUN_ALLOW_TITLE: &str = "Allow access";
pub const FIRST_RUN_ALLOW: &str = "Allow";
pub const FIRST_RUN_MODEL_TITLE: &str = "Choose a model";
pub const FIRST_RUN_MODEL_WHY: &str = "A model lets you ask questions about your saved notes. Optional.";
pub const FIRST_RUN_MODEL_PRIVATE: &str = "The model runs on this Mac. Your notes stay here.";
pub const PERM_SCREEN_WHY: &str = "Saves a screenshot.";
pub const PERM_VOICE: &str = "Dictation";
pub const PERM_VOICE_WHY: &str = "Speak a note. Stays on this Mac.";
pub const DISPLAY_OFF_HINT: &str = "Hovering the island shows nothing. The save shortcut and a click still open it.";
pub const FIRST_RUN_LINE: &str = "saves what you're looking at";
pub const WELCOME_TITLE: &str = "Save the why behind your design";
pub const WELCOME_EXAMPLES: &str = "Example uses";
pub const WELCOME_PRIVATE_HEAD: &str = "Private";
pub const WELCOME_PRIVATE: &str = "Screenshots and notes are plain files on your Mac. No account, no cloud, no analytics. It goes online only for feedback you send and updates you ask for.";
pub const WELCOME_START: &str = "Get started";
pub const WELCOME_VIDEO_LABEL: &str = "Annote demo on a MacBook Pro. The notch opens, a screenshot of a Figma frame is saved with a one line note, it appears in the project timeline, then the Handoff sheet opens the folder in Claude Code with the prompt.";
pub const LINKED_TO_PREFIX: &str = "Linked to";
pub const ISLAND_MIC_IDLE: &str = "Dictate";
pub const ISLAND_MIC_LISTENING: &str = "Stop dictating";
pub const ISLAND_MIC_DENIED: &str = "Microphone is off";
pub const OPEN_ITEM_HINT: &str = "Opens in Annote";
pub const NEW_PROJECT: &str = "New project";

pub mod library {
    use super::*;

    pub fn item_count(n: i64) -> String {
        if n == 1 {
            "1 item".to_string()
        } else {
            format!("{n} items")
        }
    }
    pub fn date_range(a: &str, b: &str) -> String {
        format!("{a} to {b}")
    }
    pub fn deleted_number(id: i64) -> String {
        format!("Deleted #{id}.")
    }
    /// The Undo bar for a Note says what was deleted, in the island's words. Every other kind keeps its number.
    pub fn deleted(item: &Item) -> String {
        if item.kind == Kind::Note {
            NOTE_DELETED.to_string()
        } else {
            deleted_number(item.id)
        }
    }
    pub fn removed_number(id: i64) -> String {
        format!("Removed #{id}.")
    }
    pub fn removed_name(name: &str) -> String {
        format!("Removed {name}.")
    }
    pub fn opened_in(app: &str) -> String {
        format!("Opened in {app}.")
    }
    pub fn deleted_project(name: &str) -> String {
        format!("Deleted {name}.")
    }
    pub fn with_note_count(n: i64, of_total: i64) -> String {
        format!("{n} of {of_total}")
    }
    pub fn items_summary(n: i64, from: &str, to: &str) -> String {
        if from == to {
            format!("{}, {from}", item_count(n))
        } else {
            format!("{}, {}", item_count(n), date_range(from, to))
        }
    }
    pub fn delete_project_ask(name: &str, n: i64) -> String {
        format!("Delete {name} and {}?", item_count(n))
    }
    pub fn saves_will_go(name: &str) -> String {
        format!("Saves will go to {name}.")
    }
    pub fn asking_model(used: i64, total: i64) -> String {
        if used >= total {
            format!("Read {total} of {total} items.")
        } else {
            format!("Read {used} of {total} items.")
        }
    }
    /// What a question read, said under its answer only when it is not everything in the project: the days it named, or a cut for size.
    /// "Read 8 items on December 10." or "Read 8 of 20 items on December 10." `None` when it read everything and named no days.
    pub fn ask_read(used: i64, of_total: i64, days: Option<&str>) -> Option<String> {
        if !(used < of_total || days.is_some()) {
            return None;
        }
        let n = if used >= of_total { item_count(of_total) } else { format!("{used} of {}", item_count(of_total)) };
        Some(format!("Read {n}{}.", days.map(|d| format!(" {d}")).unwrap_or_default()))
    }
    /// "Read 6 of 9 chosen. Left out #123, #124, #125." `None` when all of them went.
    pub fn ask_read_chosen(used: i64, of_total: i64, left: &[i64]) -> Option<String> {
        if used >= of_total {
            return None;
        }
        let shown: Vec<String> = left.iter().take(6).map(|n| format!("#{n}")).collect();
        let more = if left.len() > 6 { format!(" and {} more", left.len() - 6) } else { String::new() };
        Some(format!("Read {used} of {of_total} chosen. Left out {}{more}.", shown.join(", ")))
    }
    /// "Which items have no note" is answered by counting, with no model.
    pub fn no_note_on(n: i64) -> String {
        if n == 0 {
            "Every item has a note.".to_string()
        } else {
            format!("No note on {}.", item_count(n))
        }
    }
    pub fn ask_about(n: i64) -> String {
        if n == 1 {
            "Ask about this".to_string()
        } else {
            format!("Ask about {n} items")
        }
    }
    pub fn selected(n: i64) -> String {
        format!("{n} selected")
    }
    pub fn more_items(n: i64) -> String {
        format!("+{n}")
    }
    pub fn naming(done: i64, of_total: i64) -> String {
        format!("Naming {done} of {of_total}")
    }
    pub fn named_from_picture(name: &str) -> String {
        format!("Named from picture: {name}")
    }
    /// A request that names days with nothing saved on them: "Nothing saved on December 10."
    pub fn nothing_saved(days: Option<&str>) -> String {
        format!("Nothing saved{}.", days.map(|d| format!(" {d}")).unwrap_or_default())
    }
    pub fn remove_ask(name: &str) -> String {
        format!("Remove {name}?")
    }
    pub fn percent_done(p: i64) -> String {
        format!("{p} percent")
    }
    pub fn more_sources(n: i64) -> String {
        format!("{n} more")
    }
    /// What VoiceOver says for a chip: the number, what the note says, and the day.
    pub fn source_spoken(id: i64, note: &str, day: &str) -> String {
        format!("Entry {id}, {note}, {day}")
    }
    /// Said above Move files and Leave them: names the folder that was picked.
    pub fn move_ask_folder(folder: &str) -> String {
        format!("Use {folder}? Move the saved files there?")
    }

    pub const ASK_SUGGESTIONS: [&str; 3] = ["Tell the story of this project", "Where I decided the direction", "Feedback I got"];
    /// The same slot once items are chosen to ask about: three requests about those items, not the project.
    pub const ASK_SUBJECT_SUGGESTIONS: [&str; 3] = ["Tell the story of these", "Why did I save these", "What do these have in common"];

    pub const ALL_PROJECTS: &str = "All projects";
    pub const PROJECTS_HEADING: &str = "Projects";
    pub const NEW_PROJECT: &str = "New project";
    pub const HAND_OFF: &str = "Handoff to agent";
    pub const SEARCH: &str = "Search";
    pub const THEMES: &str = "Themes";
    pub const ABOUT: &str = "About";
    pub const ADD_IMAGES: &str = "Add images";
    pub const ADD: &str = "Add";
    pub const IMAGES_REFUSED: &str = "Only image files can be added. Drop or choose an image file instead.";
    pub const SIDEBAR: &str = "Sidebar";
    pub const ZOOM: &str = "Zoom";
    pub const ZOOM_IN: &str = "Zoom in";
    pub const ZOOM_OUT: &str = "Zoom out";
    pub const CLOSE_UP: &str = "Close-up";
    pub const MEDIUM: &str = "Medium";
    pub const SMALL: &str = "Small";
    pub const BIG_PICTURE: &str = "Big picture";
    pub const BY_DAY: &str = "by day";
    pub const BY_WEEK: &str = "by week";
    pub const BY_MONTH: &str = "by month";
    pub const NO_MATCH: &str = "Nothing matches your search.";
    pub const SAVES_WHAT_YOU_SEE: &str = "saves what you're looking at.";
    pub const SELECT_AN_ITEM: &str = "Select an item.";
    pub const SAVE: &str = "Save";
    pub const LIBRARY_TITLE: &str = "Annote";
    pub const ADD_TO_STORY_END: &str = "End of story";
    pub const COPY_AS_PROMPT: &str = "Copy as prompt for agents";
    pub const EXPANDED: &str = "Expanded";
    pub const COLLAPSED: &str = "Collapsed";
    pub const NO_IMAGE: &str = "No image";
    pub const DELETE: &str = "Delete";
    pub const EDIT_NOTE: &str = "Edit note";
    pub const PROP_FILE: &str = "File";
    pub const PROP_LINK: &str = "Link";
    pub const PROP_REPO: &str = "Repo";
    pub const PROP_BRANCH: &str = "Branch";
    pub const PROP_CHANGED: &str = "Changed";
    pub const PROP_SITE: &str = "Site";
    pub const PROP_QUOTE: &str = "Quote";
    pub const PROP_PROJECT: &str = "Project";
    pub const PROP_WINDOW: &str = "Window";
    pub const NO_THEMES: &str = "No themes yet.";
    pub const NAME_TAKEN: &str = "That name is taken.";
    pub const OTHER_THEME: &str = "Other";
    pub const EVERYTHING: &str = "Everything";
    pub const THIS_WEEK: &str = "This week";
    pub const POINT_AGENT: &str = "Point AI agent to folder with this prompt";
    pub const SHOW_IN_FINDER: &str = "Show in Finder";
    pub const COPY_PROMPT: &str = "Copy the prompt";
    pub const IN_FOLDER: &str = "In the folder";
    pub const FOLDER_LOG: &str = "the log, one comment per item";
    pub const FOLDER_ITEMS: &str = "one file per item";
    pub const FOLDER_IMAGES: &str = "pictures, named by item number";
    pub const OPEN_FOLDER_IN: &str = "Open folder in";
    pub const OPEN: &str = "Open";
    pub const ADD_APP: &str = "Add app";
    pub const REMOVE: &str = "Remove";
    pub const SEND: &str = "Send";
    pub const ADD_APP_FIRST: &str = "Add an app to open the folder in.";
    pub const ALREADY_LISTED: &str = "Already in the list.";
    pub const FOLDER_READY: &str = "Folder ready.";
    pub const PROMPT_COPIED: &str = "Prompt copied.";
    pub const PASTE_THERE: &str = "Paste the prompt there.";
    pub const APP_GONE: &str = "Annote could not open that app. Remove it, then add it again.";
    pub const STAR: &str = "Star";
    pub const UNSTAR: &str = "Remove star";
    pub const RENAME_ITEM: &str = "Rename";
    pub const ADD_TO_PROJECT: &str = "Add to project";
    pub const STARRED_ONLY: &str = "Starred only";
    pub const STARRED_MARK: &str = "Starred";
    pub const MENU_NOTE: &str = "Note";
    pub const MENU_IMAGE: &str = "Image";
    pub const MENU_SCREENSHOT: &str = "Screenshot";
    pub const MENU_PASTE_SCREENSHOT: &str = "Paste screenshot";
    pub const NO_IMAGE_ON_CLIPBOARD: &str = "No screenshot or image is on the clipboard. Copy an image first, then paste.";
    pub const COPY_IMAGE: &str = "Copy image";
    pub const COPY_IMAGE_AND_NOTE: &str = "Copy image and note";
    pub const TITLE_FIELD: &str = "Title";
    pub const MOVE_TO: &str = "Move to project";
    pub const BACK: &str = "Back";
    pub const OTHER_ITEMS: &str = "Other items";
    pub const RENAME_PROJECT: &str = "Rename project";
    pub const THUMBNAIL: &str = "Thumbnail";
    pub const CHOOSE_FROM_PROJECT: &str = "Choose from this project";
    pub const CHOOSE_IMAGE: &str = "Choose image";
    pub const USE_AUTOMATIC: &str = "Automatic";
    pub const THUMBNAIL_FAILED: &str = "Annote could not set the thumbnail. Check that the save folder can be written, then try again.";
    pub const MOVE_ITEM_FAILED: &str = "Annote could not move this item. Check that the save folder can be written, then try again.";
    pub const THUMBNAIL_REFUSED: &str = "Only image files can be a thumbnail. Choose an image file instead.";
    pub const DELETE_FAILED: &str = "Annote could not delete this item. Check that the save folder can be written, then try again.";
    pub const UNDO_FAILED: &str = "Annote could not bring it back. Check that the save folder can be written, then try again.";
    pub const DELETE_PROJECT_FAILED: &str = "Annote could not delete this project. Check that the save folder can be written, then try again.";
    pub const RENAME_FAILED: &str = "Annote could not rename this project. Check that the save folder can be written, then try again.";
    pub const ROW_DATE: &str = "Date";
    pub const ROW_ITEM: &str = "Item";
    pub const EDIT_PICTURE: &str = "Edit picture";
    pub const CUSTOM_COLOR: &str = "Custom color";
    pub const EDIT_TITLE: &str = "Edit";
    pub const BACKGROUND: &str = "Background";
    pub const PICTURE_SECTION: &str = "Picture";
    pub const SIZE_SECTION: &str = "Size";
    pub const PADDING: &str = "Padding";
    pub const CORNERS: &str = "Corners";
    pub const SHADOW: &str = "Shadow";
    pub const SOFTNESS: &str = "Softness";
    pub const DISTANCE: &str = "Distance";
    pub const SIZE_AUTO: &str = "Auto";
    pub const SIZE_16_9: &str = "16:9";
    pub const SIZE_4_3: &str = "4:3";
    pub const SIZE_1_1: &str = "1:1";
    pub const SIZE_CUSTOM: &str = "Custom";
    pub const SIZE_WIDTH: &str = "Width";
    pub const SIZE_HEIGHT: &str = "Height";
    pub const RESET_TO_DEFAULT: &str = "Reset to default";
    pub const SAVE_TO_DOWNLOADS: &str = "Save to Downloads";
    pub const SAVED_TO_DOWNLOADS: &str = "Saved to Downloads";
    pub const PICTURE_SAVE_FAILED: &str = "Annote could not save the picture. Check that the Downloads folder can be written, then try again.";
    pub const PICTURE_NOTE_FAILED: &str = "Annote could not put the picture in the note. Check that the save folder can be written, then try again.";
    pub const USE_ORIGINAL: &str = "Use original picture";
    pub const SAVE_IN_NOTE_HINT: &str = "Puts the picture in the note";
    pub const ADD_BACKGROUND: &str = "Add a picture";
    pub const REMOVE_BACKGROUND: &str = "Remove";
    pub const YOUR_BACKGROUND: &str = "Your picture";
    pub const BACKGROUND_REFUSED: &str = "Annote could not use that file. Choose an image file, and check that the save folder can be written.";
    pub const PROJECT_SETTINGS: &str = "Project settings";
    pub const NAME_LABEL: &str = "Name";
    pub const ABOUT_LABEL: &str = "About";
    pub const WITH_NOTE: &str = "With a note";
    pub const SHOW_PROJECT_FOLDER: &str = "Show project folder";
    pub const DELETE_PROJECT: &str = "Delete project";
    pub const ITEMS_LABEL: &str = "Items";
    pub const COPY_AGENT_LINE: &str = "Copy line for agents";
    pub const AGENT_LINE_COPIED: &str = "Copied";
    pub const ONLY_PROJECT: &str = "Make another project first";
    pub const ASK: &str = "Ask";
    pub const ASK_PLACEHOLDER: &str = "Ask about this project";
    pub const NO_LOCAL_MODEL: &str = "No local model found.";
    pub const SET_UP: &str = "Set up";
    pub const START_TO_ASK: &str = "Start it to ask.";
    pub const START: &str = "Start";
    pub const NO_MODEL_INSTALLED: &str = "No model installed.";
    pub const COPY_COMMAND: &str = "Copy command";
    pub const CANNOT_REACH_MODEL: &str = "Can't reach the model. Start it and try again.";
    pub const TRY_AGAIN: &str = "Try again";
    pub const CHECK_AGAIN: &str = "Check again";
    pub const DOWNLOAD_STEP: &str = "Download the app";
    pub const COMMAND_STEP: &str = "Then paste this in Terminal";
    pub const WORD_MATCH_NOTE: &str = "Matching words. No model.";
    pub const ADD_TO_CHAT: &str = "Add to chat";
    pub const SELECT: &str = "Select";
    pub const DESELECT: &str = "Deselect";
    pub const CLEAR: &str = "Clear";
    pub const ASK_ABOUT_THESE: &str = "Ask about these items";
    pub const DETACH_ITEM: &str = "Remove from chat";
    pub const NAME_FROM_PICTURES: &str = "Name from pictures";
    pub const NAME_FROM_PICTURE: &str = "Name from picture";
    pub const REMOVE_NAME: &str = "Remove name";
    pub const READ_FROM_PICTURE: &str = "Read from the picture";
    pub const PICTURE_SHOWS: &str = "Picture shows";
    pub const STOP_NAMING: &str = "Stop";
    pub const STEP_RUNNING: &str = "Running";
    pub const STEP_DONE: &str = "Done";
    pub const STEP_FAILED: &str = "Failed";
    pub const NO_MATCHING_ITEMS: &str = "No item matches those words.";
    pub const LOCAL_MODEL: &str = "Local model";
    pub const MODEL_CHOICE: &str = "Model";
    pub const MODEL_SOURCE: &str = "Model source";
    pub const SOURCE_APPLE: &str = "Apple Intelligence";
    pub const SOURCE_OLLAMA: &str = "Ollama";
    pub const SOURCE_SERVER: &str = "Other server";
    pub const SOURCE_PORT: &str = "Port";
    pub const GET_MODEL: &str = "Get a model";
    pub const GET: &str = "Get";
    pub const GETTING_MODEL: &str = "Getting";
    pub const MODEL_RECOMMENDED: &str = "Suits this Mac";
    pub const MODEL_TAG_PLACEHOLDER: &str = "Model name";
    pub const MODEL_TAG_HINT: &str = "Any name from ollama.com/library";
    pub const INSTALLED: &str = "Installed";
    pub const APPLE_OFF: &str = "Apple Intelligence is off.";
    pub const APPLE_DOWNLOADING: &str = "Apple Intelligence is getting ready.";
    pub const OPEN_APPLE_SETTINGS: &str = "Open System Settings";
    pub const DOWNLOAD_NOT_FOUND: &str = "No model has that name. Check the spelling on ollama.com/library, then try again.";
    pub const DOWNLOAD_STOPPED: &str = "The download stopped before it finished. Check the connection and that Ollama is running, then try again.";
    pub const NOT_ENOUGH_SPACE: &str = "There is not enough free space on this Mac for that model. Free some space or pick a smaller one.";
    pub const REMOVE_FAILED: &str = "Ollama could not remove that model. Check that Ollama is running, then try again.";
    pub const ASK_INTRO: &str = "Ask in your own words, or try one of these.";
    pub const ASK_FOLLOW_UP: &str = "Ask a follow-up";
    pub const NEW_CHAT: &str = "New chat";
    pub const STOP_ASKING: &str = "Stop";
    pub const STOPPED: &str = "Stopped.";
    pub const SOURCES: &str = "Sources";
    pub const CHOOSE_MODEL: &str = "Choose a model";
    pub const MORE_IN_SETTINGS: &str = "More in Settings";
    pub const STATUS_READY: &str = "Ready";
    pub const STATUS_NOT_INSTALLED: &str = "Not installed";
    pub const STATUS_NOT_RUNNING: &str = "Not running";
    pub const STATUS_NO_MODEL: &str = "No model";
    pub const STATUS_CANT_REACH: &str = "Can't reach it";
    pub const STATUS_GETTING_READY: &str = "Getting ready";
    pub const USE: &str = "Use";
    pub const TURN_ON: &str = "Turn on";
    pub const DOWNLOAD: &str = "Download";
    pub const ARRANGE: &str = "Arrange";
    pub const NOT_PLACED: &str = "Not placed";
    pub const ADD_SECTION: &str = "Add section";
    pub const SECTION_NAME: &str = "Section name";
    pub const MOVE_UP: &str = "Move up";
    pub const MOVE_DOWN: &str = "Move down";
    pub const ADD_TO_STORY: &str = "Add to story";
    pub const REMOVE_FROM_STORY: &str = "Remove from story";
    pub const EMPTY_STORY: &str = "Drag items up to build the story.";
    pub const COPY_OUTLINE: &str = "Copy outline";
    pub const STORY: &str = "Story";
    pub const REMOVE_SECTION: &str = "Remove section";
    pub const ADD_THEME: &str = "Add theme";
    pub const SAVE_FOLDER: &str = "Save folder";
    pub const CHANGE: &str = "Change";
    pub const MOVE_FILES: &str = "Move files";
    pub const LEAVE_THEM: &str = "Leave them";
    pub const SAVE_FOLDER_MISSING: &str = "The save folder is missing. Plug in the drive or choose another folder in Settings.";
    pub const MOVE_ASK: &str = "Move the saved files to the new folder?";
    pub const USE_DEFAULT: &str = "Use default";
    pub const MOVE_FAILED: &str = "Annote could not move the files. They are still in the old folder.";
}

/// One state's fixed strings and its word budget.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Budget {
    pub state: &'static str,
    pub strings: Vec<String>,
    pub max: usize,
}

fn budget(state: &'static str, strings: Vec<String>, max: usize) -> Budget {
    Budget { state, strings, max }
}

pub fn welcome_fixed() -> Vec<String> {
    let mut v = strings![WELCOME_TITLE, WELCOME_EXAMPLES];
    for (head, line) in WELCOME_USES {
        v.push(head.into());
        v.push(line.into());
    }
    v.extend(strings![WELCOME_PRIVATE_HEAD, WELCOME_PRIVATE, WELCOME_START]);
    v
}

/// State name, its fixed strings, and its budget. The longest `does` is used for the hover state.
pub fn budgets() -> Vec<Budget> {
    let mut v = vec![
        budget("note card, empty", strings![saved_to(""), HINT_EMPTY_CAP, HINT_EMPTY, PLACEHOLDER, SAVE, DELETE], 16),
        budget("note card, typing", strings![saved_to(""), HINT_TYPING_CAP, HINT_TYPING, PLACEHOLDER, SAVE, DELETE], 16),
        budget("note card, corner", strings![saved_to(""), CLICK_TO_TYPE, PLACEHOLDER, SAVE, DELETE], 16),
        budget("hover", strings![CLICK_TO_OPEN, ADD_NOTE, SCREENSHOT, "Space"], 22),
        budget("collapsed", vec![], 4),
        budget("confirmation", strings![SAVED_COPIED], 4),
        budget("selecting (ASSUMED: PRD 5.3 gives the sentence, not a budget)", strings![DRAG_OR_CLICK], 7),
        budget("panel title, tabs, footer", strings![format!("{WEEK} 50"), TIMELINE, SUMMARY, OLDER_WEEK, NEWER_WEEK, SCREENSHOT, CLOSE, MENU_OPEN], 24),
    ];
    v.extend(settings_budgets());
    v.extend(island_budgets());
    v.extend(library_budgets());
    v
}

/// The Settings and first-run budgets (`settingsBudgets`).
pub fn settings_budgets() -> Vec<Budget> {
    use library as l;
    let mut settings = strings![SET_SHORTCUT, HOTKEY_CHANGE, HOTKEY_RESET, SET_CORNER, OFF, "Top left", "Top right", "Bottom left", "Bottom right"];
    settings.extend(std::iter::repeat_with(|| corner_taken_row("Put Display to Sleep")).take(4));
    settings.extend(strings![
        SET_DISPLAY, AUTOMATIC, NOTCH, ISLAND, OFF, SET_AUTO_HIDE, SET_ACCESS, OFF, RESET_SCREEN, SET_PROJECT, SHOW_IN_FINDER, SET_LOGIN, SET_DOCK, SET_AGENT, COPY_SETUP,
        SET_GUIDE, SET_NUDGE, MENU_SETTINGS, SEC_SAVING, SEC_APP, SEC_ACCESS, SEC_CONNECTIONS
    ]);
    let about_head = || strings![SEC_ABOUT, ABOUT_VERSION, "0.1", ABOUT_DEVELOPER, ABOUT_DEVELOPER_VALUE, ABOUT_TUTORIAL, ABOUT_VIEW_TUTORIAL, ABOUT_UPDATES];
    let about = |rest: Vec<String>| {
        let mut s = about_head();
        s.extend(rest);
        s
    };
    let mut guide_figma = strings![GUIDE_TITLE, GUIDE_FIGMA, GUIDE_OTHER];
    guide_figma.extend(AGENT_NAMES.map(String::from));
    guide_figma.extend(strings![GUIDE_STEP_COPY, GUIDE_STEP_PASTE, "Terminal", GUIDE_STEP_SIGN_IN, CLOSE]);
    let mut guide_other = strings![GUIDE_TITLE, GUIDE_FIGMA, GUIDE_OTHER, GUIDE_NAME, GUIDE_ADDRESS];
    guide_other.extend(CUSTOM_AGENTS.map(String::from));
    guide_other.extend(strings![GUIDE_STEP_COPY, GUIDE_STEP_PASTE, "Terminal", CLOSE]);
    vec![
        budget("first-run window, welcome (owner, 2026-12-10: limit 70)", welcome_fixed(), 70),
        budget(
            "first-run window, allow access (assumed 24)",
            strings![FIRST_RUN_ALLOW_TITLE, SET_ACCESS, PERM_SCREEN_WHY, RESET_SCREEN, PERM_VOICE, PERM_VOICE_WHY, OPEN_SYSTEM_SETTINGS, FIRST_RUN_CONTINUE],
            24,
        ),
        budget(
            "first-run window, choose a model (assumed 42)",
            strings![
                FIRST_RUN_MODEL_TITLE, FIRST_RUN_MODEL_WHY, FIRST_RUN_MODEL_PRIVATE, l::SOURCE_APPLE, l::STATUS_GETTING_READY, l::SOURCE_OLLAMA, l::STATUS_NOT_INSTALLED,
                l::DOWNLOAD, l::SOURCE_SERVER, l::STATUS_CANT_REACH, l::TRY_AGAIN, FIRST_RUN_SKIP, FIRST_RUN_CONTINUE
            ],
            42,
        ),
        budget("first-run window, try it", strings![FIRST_RUN_TRY, FIRST_RUN_LINE, "Space", FIRST_RUN_SKIP], 14),
        budget("settings", settings, 80),
        budget(
            "settings, About (assumed 24)",
            about(strings![about_available("0.2"), ABOUT_UPDATE, ABOUT_CHECK, ABOUT_DOWNLOAD]),
            24,
        ),
        budget("settings, About, an update is downloading (assumed 24)", about(strings![ABOUT_DOWNLOADING, ABOUT_CHECK]), 24),
        budget("settings, About, an update is ready (assumed 24)", about(strings![about_ready("0.2"), ABOUT_RESTART, ABOUT_CHECK]), 24),
        budget("settings, About, an update is installing (assumed 24)", about(strings![ABOUT_RESTARTING, ABOUT_CHECK]), 24),
        budget(
            "settings, Feedback (assumed 16)",
            strings![SEC_FEEDBACK, FEEDBACK_PLACEHOLDER, FEEDBACK_EMAIL_PLACEHOLDER, FEEDBACK_SEND, FEEDBACK_SENT],
            16,
        ),
        budget("settings, the Figma MCP menu is open (limit 8)", AGENT_NAMES.map(String::from).to_vec(), 8),
        budget("settings, the MCP guide, Figma (assumed 30)", guide_figma, 30),
        budget("settings, the MCP guide, another server (assumed 30)", guide_other, 30),
        budget("nudge, in the island (limit 20)", strings![nudge_line("4 hours"), "Space", NUDGE_DO, DISMISS], 20),
        budget("first-run window, try it, shortcut taken", strings![FIRST_RUN_TRY, HOTKEY_LOST, OPEN_SETTINGS, FIRST_RUN_SKIP], 22),
        budget(
            "shortcut notice window (assumed 32)",
            strings![NOTICE_TITLE, notice_cause(&HotkeyProblem::MacOS("the next input source".into())), NOTICE_FIX, OPEN_KEYBOARD_SHORTCUTS, "Space", OPEN_SETTINGS, CLOSE],
            32,
        ),
    ]
}

/// `settingsStrings`.
pub fn settings_strings() -> Vec<String> {
    let mut v = strings![
        SEC_FEEDBACK, FEEDBACK_PLACEHOLDER, FEEDBACK_EMAIL_PLACEHOLDER, FEEDBACK_SEND, FEEDBACK_SENDING, FEEDBACK_SENT, FEEDBACK_SEND_HINT, SEC_ABOUT, ABOUT_VERSION,
        ABOUT_DEVELOPER, ABOUT_DEVELOPER_VALUE, ABOUT_TUTORIAL, ABOUT_VIEW_TUTORIAL, ABOUT_UPDATES, ABOUT_CHECK, ABOUT_CHECKING, ABOUT_UP_TO_DATE, ABOUT_DOWNLOAD,
        about_available("0.2"), ABOUT_CHECK_FAILED, ABOUT_UPDATE, ABOUT_DOWNLOADING, ABOUT_RESTART, ABOUT_RESTARTING, about_ready("0.2"), ABOUT_INSTALL_FAILED,
        SHOW_IN_FINDER, CANCEL, APP_NAME, WELCOME_VIDEO_LABEL, FIRST_RUN_CONTINUE, FIRST_RUN_TRY, FIRST_RUN_SKIP, FIRST_RUN_ALLOW_TITLE, FIRST_RUN_ALLOW, PERM_SCREEN_WHY,
        PERM_VOICE, PERM_VOICE_WHY, NOTICE_TITLE, NOTICE_FIX, OPEN_KEYBOARD_SHORTCUTS, notice_cause(&HotkeyProblem::MacOS("Spotlight".into())),
        notice_cause(&HotkeyProblem::Taken), notice_cause(&HotkeyProblem::Failed(1)), notice_cause(&HotkeyProblem::NeedsModifier), FIRST_RUN_LINE, DISPLAY_OFF_HINT,
        SET_LOGIN, SET_DOCK, SET_AUTO_HIDE, AUTO_HIDE_HINT, SET_AGENT, COPY_SETUP, SET_GUIDE, SEC_SAVING, SEC_APP, SEC_ACCESS, SEC_CONNECTIONS, GUIDE_TITLE, GUIDE_FIGMA,
        GUIDE_OTHER, GUIDE_STEP_COPY, GUIDE_STEP_PASTE, GUIDE_STEP_SIGN_IN, GUIDE_NAME, GUIDE_ADDRESS, GUIDE_BAD_ADDRESS, GUIDE_BAD_NAME, GUIDE_NO_SHAPE,
        guide_copied("Cursor"), SET_NUDGE, NUDGE_DO, nudge_line("45 minutes")
    ];
    v.extend(SPOKEN_KEYS.iter().map(|(_, name)| name.to_string()));
    v
}

/// `islandStrings`.
pub fn island_strings() -> Vec<String> {
    strings![
        NEW_PROJECT, LINKED_TO_PREFIX, ISLAND_MIC_IDLE, ISLAND_MIC_LISTENING, ISLAND_MIC_DENIED, OPEN_ITEM_HINT, SCREENSHOT, SAVES, DOES_FIGMA, DOES_IMAGE, SAVE, DELETE,
        SAVE_AND_COPY, COPY_ONLY, IMAGE_COPIED, COPY_IMAGE_LABEL, SAVE_OPTIONS
    ]
}

/// `islandBudgets`.
pub fn island_budgets() -> Vec<Budget> {
    let frame = |mid: Vec<&str>, extra: Vec<&str>| {
        let mut s = strings![saved_to("")];
        s.extend(mid.into_iter().map(String::from));
        s.extend(strings![PLACEHOLDER, SAVE, DELETE, LINKED_TO_PREFIX]);
        s.extend(extra.into_iter().map(String::from));
        s
    };
    vec![
        budget("note card, Frame, corner", frame(vec![CLICK_TO_TYPE], vec![]), 16),
        budget("note card, Frame, empty", frame(vec![HINT_EMPTY_CAP, HINT_EMPTY], vec![]), 16),
        budget("note card, Frame, typing", frame(vec![HINT_TYPING_CAP, HINT_TYPING], vec![]), 16),
        budget("note card, Frame, corner, picture hovered", frame(vec![CLICK_TO_TYPE], vec![COPY_IMAGE_LABEL]), 16),
        budget("note card, Frame, status", frame(vec![IMAGE_COPIED], vec![COPY_IMAGE_LABEL]), 16),
        budget("note card, the Save menu is open (assumed limit 8)", strings![SAVE_AND_COPY, COPY_ONLY], 8),
        budget("project menu, New project (assumed limit 4)", strings![NEW_PROJECT], 4),
        budget("confirmation, Saved", strings![SAVED], 4),
        budget("confirmation, Deleted", strings![DELETED], 4),
        budget("confirmation, Image copied", strings![IMAGE_COPIED], 4),
        budget("confirmation, Note deleted with Undo (assumed limit 4)", strings![NOTE_DELETED, UNDO], 4),
        budget("panel row, editing (assumed 24)", strings![library::SAVE, CANCEL, ADD_NOTE, "#101 Image: Screenshot of Slack"], 24),
        budget(
            "panel title, tabs, footer, with esc",
            strings![format!("{WEEK} 50"), TIMELINE, SUMMARY, OLDER_WEEK, NEWER_WEEK, SCREENSHOT, CLOSE, HINT_EMPTY_CAP, "Space", ADD_NOTE, MENU_OPEN],
            24,
        ),
    ]
}

/// `libraryStrings`.
pub fn library_strings() -> Vec<String> {
    use library as l;
    let mut v = strings![
        l::ALL_PROJECTS, l::PROJECTS_HEADING, l::NEW_PROJECT, l::HAND_OFF, l::SEARCH, l::THEMES, l::SIDEBAR, l::ZOOM, l::ZOOM_IN, l::ZOOM_OUT, l::CLOSE_UP, l::MEDIUM,
        l::SMALL, l::BIG_PICTURE, l::BY_DAY, l::BY_WEEK, l::BY_MONTH, l::SAVES_WHAT_YOU_SEE, l::SELECT_AN_ITEM, l::SAVE, l::deleted_number(112), l::PROP_PROJECT,
        l::item_count(2), l::date_range("Oct 1", "Dec 8"), l::NO_MATCH, l::COPY_AS_PROMPT, l::EXPANDED, l::COLLAPSED, l::NO_IMAGE, l::DELETE, l::EDIT_NOTE, l::PROP_FILE,
        l::PROP_LINK, l::PROP_REPO, l::PROP_BRANCH, l::PROP_CHANGED, l::PROP_SITE, l::PROP_QUOTE, l::PROP_WINDOW, l::NO_THEMES, l::OTHER_THEME, l::NAME_TAKEN,
        l::EVERYTHING, l::THIS_WEEK, l::POINT_AGENT, l::SHOW_IN_FINDER, l::COPY_PROMPT, l::IN_FOLDER, l::FOLDER_LOG, l::FOLDER_ITEMS, l::FOLDER_IMAGES, l::OPEN_FOLDER_IN,
        l::OPEN, l::ADD_APP, l::REMOVE, l::SEND, l::ADD_APP_FIRST, l::ALREADY_LISTED, l::FOLDER_READY, l::PROMPT_COPIED, l::PASTE_THERE, l::opened_in("Terminal"),
        l::RENAME_FAILED, l::APP_GONE, l::ABOUT, l::ADD_IMAGES, l::ADD, l::IMAGES_REFUSED
    ];
    v.extend(library_v2_strings());
    v
}

/// `libraryV2Strings`.
pub fn library_v2_strings() -> Vec<String> {
    use library as l;
    let mut v = strings![
        l::STAR, l::UNSTAR, l::RENAME_ITEM, l::ADD_TO_PROJECT, l::STARRED_ONLY, l::STARRED_MARK, l::MENU_NOTE, l::MENU_IMAGE, l::MENU_SCREENSHOT, l::MENU_PASTE_SCREENSHOT,
        l::NO_IMAGE_ON_CLIPBOARD, l::COPY_IMAGE, l::COPY_IMAGE_AND_NOTE, l::TITLE_FIELD, l::DELETE_FAILED, l::UNDO_FAILED, l::DELETE_PROJECT_FAILED,
        l::deleted_project("Harbor"), l::PROJECT_SETTINGS, l::NAME_LABEL, l::ABOUT_LABEL, l::WITH_NOTE, l::SHOW_PROJECT_FOLDER, l::DELETE_PROJECT, l::COPY_AGENT_LINE,
        l::AGENT_LINE_COPIED, l::ITEMS_LABEL, l::with_note_count(3, 4), l::items_summary(4, "Oct 1", "Dec 8"), l::delete_project_ask("Harbor", 9), l::saves_will_go("Studio"),
        l::ONLY_PROJECT, l::ASK, l::ASK_PLACEHOLDER, l::NO_LOCAL_MODEL, l::SET_UP, l::START_TO_ASK, l::START, l::NO_MODEL_INSTALLED, l::COPY_COMMAND, l::CANNOT_REACH_MODEL,
        l::TRY_AGAIN, l::CHECK_AGAIN, l::DOWNLOAD_STEP, l::COMMAND_STEP, l::asking_model(8, 20), l::WORD_MATCH_NOTE, l::NO_MATCHING_ITEMS, l::STEP_RUNNING, l::STEP_DONE,
        l::STEP_FAILED, l::LOCAL_MODEL, l::MODEL_CHOICE, l::MODEL_SOURCE, l::SOURCE_APPLE, l::SOURCE_OLLAMA, l::SOURCE_SERVER, l::SOURCE_PORT, l::GET_MODEL, l::GET,
        l::GETTING_MODEL, l::MODEL_RECOMMENDED, l::INSTALLED, l::MODEL_TAG_PLACEHOLDER, l::MODEL_TAG_HINT, l::APPLE_OFF, l::APPLE_DOWNLOADING, l::OPEN_APPLE_SETTINGS,
        l::DOWNLOAD_NOT_FOUND, l::DOWNLOAD_STOPPED, l::NOT_ENOUGH_SPACE, l::REMOVE_FAILED, l::remove_ask("qwen3.5:4b"), l::percent_done(40), l::ARRANGE, l::NOT_PLACED,
        l::ADD_SECTION, l::SECTION_NAME, l::MOVE_UP, l::MOVE_DOWN, l::ADD_TO_STORY, l::REMOVE_FROM_STORY, l::EMPTY_STORY, l::COPY_OUTLINE, l::STORY, l::REMOVE_SECTION,
        l::ADD_THEME, l::SAVE_FOLDER, l::CHANGE, l::MOVE_FILES, l::LEAVE_THEM, l::SAVE_FOLDER_MISSING, l::MOVE_ASK, l::move_ask_folder("Documents"), l::USE_DEFAULT,
        l::MOVE_FAILED, l::ASK_INTRO, l::ASK_FOLLOW_UP, l::NEW_CHAT, l::STOP_ASKING, l::STOPPED, l::SOURCES, l::more_sources(3), l::no_note_on(0), l::no_note_on(3),
        l::ask_about(1), l::ask_about(3), l::ADD_TO_CHAT, l::ask_read_chosen(6, 9, &[123, 124, 125]).unwrap_or_default(),
        l::ask_read_chosen(1, 9, &[1, 2, 3, 4, 5, 6, 7, 8]).unwrap_or_default(), l::more_items(5), l::SELECT, l::DESELECT, l::CLEAR, l::selected(3), l::ASK_ABOUT_THESE,
        l::DETACH_ITEM, l::NAME_FROM_PICTURES, l::NAME_FROM_PICTURE, l::REMOVE_NAME, l::naming(7, 19), l::READ_FROM_PICTURE, l::PICTURE_SHOWS, l::STOP_NAMING,
        l::named_from_picture("Brave"), l::MOVE_TO, l::BACK, l::OTHER_ITEMS, l::RENAME_PROJECT, l::THUMBNAIL, l::CHOOSE_FROM_PROJECT, l::CHOOSE_IMAGE, l::USE_AUTOMATIC,
        l::THUMBNAIL_FAILED, l::MOVE_ITEM_FAILED, l::THUMBNAIL_REFUSED, l::ROW_DATE, l::ROW_ITEM, l::EDIT_PICTURE, l::CUSTOM_COLOR, l::EDIT_TITLE, l::BACKGROUND,
        l::PICTURE_SECTION, l::SIZE_SECTION, l::PADDING, l::CORNERS, l::SHADOW, l::SOFTNESS, l::DISTANCE, l::SIZE_AUTO, l::SIZE_16_9, l::SIZE_4_3, l::SIZE_1_1, l::SIZE_CUSTOM,
        l::SIZE_WIDTH, l::SIZE_HEIGHT, l::RESET_TO_DEFAULT, l::SAVE_TO_DOWNLOADS, l::SAVED_TO_DOWNLOADS, l::PICTURE_SAVE_FAILED, l::PICTURE_NOTE_FAILED, l::USE_ORIGINAL,
        l::SAVE_IN_NOTE_HINT, l::ADD_BACKGROUND, l::REMOVE_BACKGROUND, l::YOUR_BACKGROUND, l::BACKGROUND_REFUSED, l::CHOOSE_MODEL, l::MORE_IN_SETTINGS, l::STATUS_READY,
        l::STATUS_NOT_INSTALLED, l::STATUS_NOT_RUNNING, l::STATUS_NO_MODEL, l::STATUS_CANT_REACH, l::STATUS_GETTING_READY, l::USE, l::TURN_ON, l::DOWNLOAD
    ];
    v.extend(PRESET_TITLES.map(String::from));
    v.extend(l::ASK_SUGGESTIONS.map(String::from));
    v.extend(l::ASK_SUBJECT_SUGGESTIONS.map(String::from));
    v
}

/// `libraryBudgets`.
pub fn library_budgets() -> Vec<Budget> {
    use library as l;
    let read_8_of_20 = l::ask_read(8, 20, Some("on December 10")).unwrap_or_default();
    let with = |head: Vec<String>, rest: Vec<String>| {
        let mut s = head;
        s.extend(rest);
        s
    };
    let three_buttons = || strings![ASK_AS_UPDATE, ASK_NO_NOTE, ask_why(1234567)];
    let mut ask_ready = strings![l::ASK, l::ASK_PLACEHOLDER, l::ASK_INTRO];
    ask_ready.extend(l::ASK_SUGGESTIONS.map(String::from));
    let mut ask_chosen = strings![l::ASK, l::ASK_ABOUT_THESE, l::ASK_INTRO, l::item_count(9)];
    ask_chosen.extend(l::ASK_SUBJECT_SUGGESTIONS.map(String::from));
    vec![
        budget(
            "library, a project with an item selected (assumed 30)",
            strings![
                l::ALL_PROJECTS, l::PROJECTS_HEADING, l::NEW_PROJECT, l::CLOSE_UP, l::BIG_PICTURE, l::SEARCH, TIMELINE, l::THEMES, "items", PLACEHOLDER, l::SAVE,
                l::COPY_AS_PROMPT, l::PROP_REPO, l::PROP_BRANCH, l::PROP_CHANGED, MENU_SETTINGS, l::ARRANGE
            ],
            30,
        ),
        budget("library, empty project", strings![NOTHING_YET, l::SAVES_WHAT_YOU_SEE], 10),
        budget(
            "library, the Add menu is open (PRD 5.16, limit 6)",
            strings![l::MENU_NOTE, l::MENU_IMAGE, l::MENU_SCREENSHOT, l::MENU_PASTE_SCREENSHOT],
            6,
        ),
        budget("library, the picture's right-click menu is open (PRD 5.17, limit 8)", strings![l::COPY_IMAGE, l::COPY_IMAGE_AND_NOTE], 8),
        budget("library, the Undo bar (PRD 5.17, limit 4)", strings![l::deleted_number(112), UNDO], 4),
        budget("library, the Undo bar after a Note (limit 4)", strings![NOTE_DELETED, UNDO], 4),
        budget(
            "library, the delete project alert (PRD 5.18, limit 12)",
            strings![l::delete_project_ask("Harbor", 9), CANCEL, l::DELETE, l::saves_will_go("Studio")],
            12,
        ),
        budget(
            "library, project settings page (PRD 5.18, limit 47)",
            strings![
                l::NAME_LABEL, l::ABOUT_LABEL, l::WITH_NOTE, l::ITEMS_LABEL, l::HAND_OFF, l::SHOW_PROJECT_FOLDER, l::DELETE_PROJECT, l::BACK, l::NAME_TAKEN, l::EVERYTHING,
                l::THIS_WEEK, l::STORY, l::POINT_AGENT, l::SHOW_IN_FINDER, l::COPY_PROMPT, l::IN_FOLDER, l::OPEN_FOLDER_IN, l::OPEN, l::ADD_APP, l::REMOVE
            ],
            47,
        ),
        budget(
            "library, Arrange (assumed 24)",
            strings![l::ADD_SECTION, l::ADD_THEME, l::COPY_OUTLINE, l::NOT_PLACED, l::EMPTY_STORY],
            24,
        ),
        budget("library, Themes (assumed 12)", strings![l::THEMES, l::NO_THEMES, l::OTHER_THEME, l::item_count(3)], 12),
        budget(
            "library, Ask pane, choose a model, Apple off and Ollama missing (assumed 30)",
            strings![
                l::ASK, l::ASK_PLACEHOLDER, l::CHOOSE_MODEL, l::SOURCE_APPLE, OFF, l::TURN_ON, l::SOURCE_OLLAMA, l::STATUS_NOT_INSTALLED, l::DOWNLOAD, l::MORE_IN_SETTINGS,
                l::CHECK_AGAIN
            ],
            30,
        ),
        budget(
            "library, Ask pane, choose a model, three rows at their longest (assumed 35, owner to confirm)",
            strings![
                l::ASK, l::ASK_PLACEHOLDER, l::CHOOSE_MODEL, l::SOURCE_APPLE, OFF, l::TURN_ON, l::SOURCE_OLLAMA, l::STATUS_CANT_REACH, l::TRY_AGAIN, l::SOURCE_SERVER,
                l::STATUS_CANT_REACH, l::TRY_AGAIN, l::MORE_IN_SETTINGS, l::CHECK_AGAIN
            ],
            35,
        ),
        budget(
            "library, Ask pane, a question failed (assumed 30)",
            strings![l::ASK, l::ASK_PLACEHOLDER, l::CANNOT_REACH_MODEL, l::TRY_AGAIN, l::WORD_MATCH_NOTE],
            30,
        ),
        budget("library, Ask pane, ready and empty (assumed 30)", ask_ready, 30),
        budget("library, Ask pane, ready and empty, items chosen (assumed 33, owner to confirm)", ask_chosen, 33),
        budget(
            "library, Ask pane, ready with an answer (assumed 12)",
            strings![l::ASK, l::ASK_FOLLOW_UP, l::ask_read(8, 8, Some("on December 10")).unwrap_or_default()],
            12,
        ),
        budget(
            "library, Ask pane, an answer with its sources (assumed 16, owner to confirm)",
            strings![l::ASK, l::ASK_FOLLOW_UP, read_8_of_20.clone(), l::SOURCES, l::more_sources(3)],
            16,
        ),
        budget(
            "library, Ask pane, an answer with its sources and three buttons (assumed 32, owner to confirm)",
            with(strings![l::ASK, l::ASK_FOLLOW_UP, read_8_of_20.clone(), l::SOURCES, l::more_sources(3)], three_buttons()),
            32,
        ),
        budget(
            "library, Ask pane, a request being worked on (assumed 24, owner to confirm)",
            strings![l::ASK, l::ASK_FOLLOW_UP, TRACE_PLAN_FIND, TRACE_READING_12, TRACE_PICK_8_OF_20, TRACE_WAITING_APPLE],
            24,
        ),
        budget(
            "library, Ask pane, an answer with its sources, three buttons and the chain closed (assumed 36, owner to confirm)",
            with(strings![l::ASK, l::ASK_FOLLOW_UP, TRACE_WORKED_33, read_8_of_20, l::SOURCES, l::more_sources(3)], three_buttons()),
            36,
        ),
    ]
}

/// The messages the Settings and Library show as errors, by name (`errors`). Each is 12 to 20 words.
pub fn errors() -> Vec<(&'static str, String)> {
    let l = |s: &str| s.to_string();
    vec![
        ("screenOff", l(SCREEN_OFF)),
        ("captureFailed", l(CAPTURE_FAILED)),
        ("paused", l(PAUSED)),
        ("hotkeyLost", l(HOTKEY_LOST)),
        ("cornerTaken", corner_taken("Bottom left", "Mission Control")),
        ("hotkeyNeedsModifier", l(HOTKEY_NEEDS_MODIFIER)),
        ("hotkeyMacOS", hotkey_macos("the next input source")),
        ("hotkeyTaken", l(HOTKEY_TAKEN)),
        ("hotkeyFailed", l(HOTKEY_FAILED)),
        ("saveFailed", l(SAVE_FAILED)),
        ("loginApprove", l(LOGIN_APPROVE)),
        ("loginFailed", l(LOGIN_FAILED)),
        ("imagesRefused", l(library::IMAGES_REFUSED)),
        ("noImageOnClipboard", l(library::NO_IMAGE_ON_CLIPBOARD)),
        ("deleteFailed", l(library::DELETE_FAILED)),
        ("undoFailed", l(library::UNDO_FAILED)),
        ("deleteProjectFailed", l(library::DELETE_PROJECT_FAILED)),
        ("renameFailed", l(library::RENAME_FAILED)),
        ("saveFolderMissing", l(library::SAVE_FOLDER_MISSING)),
        ("moveFailed", l(library::MOVE_FAILED)),
        ("pictureSaveFailed", l(library::PICTURE_SAVE_FAILED)),
        ("pictureNoteFailed", l(library::PICTURE_NOTE_FAILED)),
        ("backgroundRefused", l(library::BACKGROUND_REFUSED)),
        ("aboutCheckFailed", l(ABOUT_CHECK_FAILED)),
        ("aboutInstallFailed", l(ABOUT_INSTALL_FAILED)),
        ("feedbackFailed", l(FEEDBACK_FAILED)),
        ("feedbackBadEmail", l(FEEDBACK_BAD_EMAIL)),
    ]
}

/// Every fixed string, in the order Swift builds the list (`everyString`). It has repeats.
pub fn every_string() -> Vec<String> {
    let mut v: Vec<String> = budgets().into_iter().flat_map(|b| b.strings).collect();
    v.extend(errors().into_iter().map(|(_, s)| s));
    v.extend(strings![
        NOTHING_YET, ADD_NOTE, SHIPPED, DECIDED, NO_NOTES_YET, NO_NOTE, DRAG_OR_CLICK, SAVED, SAVED_COPIED, DELETED, TODAY, SAVED_TO_PREFIX, MENU_OPEN, MENU_SETTINGS,
        MENU_GESTURES_OFF, MENU_GESTURES_ON, MENU_QUIT, SET_SHORTCUT, SET_CORNER, SET_DISPLAY, SET_PROJECT, SET_ACCESS, ON, OFF, AUTOMATIC, NOTCH, ISLAND, RENAME,
        corner_taken_row("Quick Note"), OPEN_SYSTEM_SETTINGS, RESET_SCREEN, OPEN_SETTINGS, DISMISS, HOTKEY_RECORDING, HOTKEY_RESET, HOTKEY_CHANGE, COPIED
    ]);
    v.extend(settings_strings());
    v.extend(island_strings());
    v.extend(library_strings());
    v
}

/// What the golden file `words/every-string.json` holds: `every_string` without repeats, sorted by scalar value.
pub fn every_string_sorted() -> Vec<String> {
    let mut v = every_string();
    v.sort();
    v.dedup();
    v
}

/// Every fixed string by name, for the Windows UI to draw. The name is the Swift name, `library.` before the Library ones.
pub fn named_strings() -> Vec<(&'static str, &'static str)> {
    let mut v: Vec<(&'static str, &'static str)> = vec![
        ("hint_empty_cap", HINT_EMPTY_CAP),
        ("hint_empty", HINT_EMPTY),
        ("hint_typing_cap", HINT_TYPING_CAP),
        ("hint_typing", HINT_TYPING),
        ("placeholder", PLACEHOLDER),
        ("saved_to_prefix", SAVED_TO_PREFIX),
        ("copy", COPY),
        ("undo", UNDO),
        ("copied", COPIED),
        ("save", SAVE),
        ("delete", DELETE),
        ("save_and_copy", SAVE_AND_COPY),
        ("copy_only", COPY_ONLY),
        ("image_copied", IMAGE_COPIED),
        ("copy_image_label", COPY_IMAGE_LABEL),
        ("save_options", SAVE_OPTIONS),
        ("saved", SAVED),
        ("saved_copied", SAVED_COPIED),
        ("deleted", DELETED),
        ("today", TODAY),
        ("note_deleted", NOTE_DELETED),
        ("click_to_type", CLICK_TO_TYPE),
        ("no_note", NO_NOTE),
        ("menu_open", MENU_OPEN),
        ("menu_settings", MENU_SETTINGS),
        ("menu_gestures_off", MENU_GESTURES_OFF),
        ("menu_gestures_on", MENU_GESTURES_ON),
        ("menu_quit", MENU_QUIT),
        ("set_shortcut", SET_SHORTCUT),
        ("set_corner", SET_CORNER),
        ("set_display", SET_DISPLAY),
        ("set_project", SET_PROJECT),
        ("set_access", SET_ACCESS),
        ("on", ON),
        ("off", OFF),
        ("automatic", AUTOMATIC),
        ("notch", NOTCH),
        ("island", ISLAND),
        ("rename", RENAME),
        ("save_failed", SAVE_FAILED),
        ("click_to_open", CLICK_TO_OPEN),
        ("saves", SAVES),
        ("does_figma", DOES_FIGMA),
        ("does_image", DOES_IMAGE),
        ("screenshot", SCREENSHOT),
        ("drag_or_click", DRAG_OR_CLICK),
        ("timeline", TIMELINE),
        ("summary", SUMMARY),
        ("newer_week", NEWER_WEEK),
        ("older_week", OLDER_WEEK),
        ("week", WEEK),
        ("close", CLOSE),
        ("nothing_yet", NOTHING_YET),
        ("add_note", ADD_NOTE),
        ("shipped", SHIPPED),
        ("decided", DECIDED),
        ("no_note_prefix", NO_NOTE_PREFIX),
        ("no_notes_yet", NO_NOTES_YET),
        ("capture_failed", CAPTURE_FAILED),
        ("screen_off", SCREEN_OFF),
        ("paused", PAUSED),
        ("open_system_settings", OPEN_SYSTEM_SETTINGS),
        ("open_settings", OPEN_SETTINGS),
        ("reset_screen", RESET_SCREEN),
        ("hotkey_lost", HOTKEY_LOST),
        ("dismiss", DISMISS),
        ("hotkey_needs_modifier", HOTKEY_NEEDS_MODIFIER),
        ("hotkey_taken", HOTKEY_TAKEN),
        ("hotkey_failed", HOTKEY_FAILED),
        ("notice_title", NOTICE_TITLE),
        ("notice_fix", NOTICE_FIX),
        ("open_keyboard_shortcuts", OPEN_KEYBOARD_SHORTCUTS),
        ("hotkey_recording", HOTKEY_RECORDING),
        ("hotkey_reset", HOTKEY_RESET),
        ("hotkey_change", HOTKEY_CHANGE),
        ("show_in_finder", SHOW_IN_FINDER),
        ("cancel", CANCEL),
        ("app_name", APP_NAME),
        ("set_login", SET_LOGIN),
        ("set_dock", SET_DOCK),
        ("set_auto_hide", SET_AUTO_HIDE),
        ("auto_hide_hint", AUTO_HIDE_HINT),
        ("set_agent", SET_AGENT),
        ("copy_setup", COPY_SETUP),
        ("set_guide", SET_GUIDE),
        ("guide_title", GUIDE_TITLE),
        ("guide_figma", GUIDE_FIGMA),
        ("guide_other", GUIDE_OTHER),
        ("guide_step_copy", GUIDE_STEP_COPY),
        ("guide_step_paste", GUIDE_STEP_PASTE),
        ("guide_step_sign_in", GUIDE_STEP_SIGN_IN),
        ("guide_name", GUIDE_NAME),
        ("guide_address", GUIDE_ADDRESS),
        ("guide_bad_address", GUIDE_BAD_ADDRESS),
        ("guide_bad_name", GUIDE_BAD_NAME),
        ("guide_no_shape", GUIDE_NO_SHAPE),
        ("set_nudge", SET_NUDGE),
        ("sec_saving", SEC_SAVING),
        ("sec_app", SEC_APP),
        ("sec_access", SEC_ACCESS),
        ("sec_connections", SEC_CONNECTIONS),
        ("sec_about", SEC_ABOUT),
        ("about_version", ABOUT_VERSION),
        ("about_developer", ABOUT_DEVELOPER),
        ("about_developer_value", ABOUT_DEVELOPER_VALUE),
        ("about_tutorial", ABOUT_TUTORIAL),
        ("about_view_tutorial", ABOUT_VIEW_TUTORIAL),
        ("about_updates", ABOUT_UPDATES),
        ("about_check", ABOUT_CHECK),
        ("about_checking", ABOUT_CHECKING),
        ("about_up_to_date", ABOUT_UP_TO_DATE),
        ("about_download", ABOUT_DOWNLOAD),
        ("about_update", ABOUT_UPDATE),
        ("about_downloading", ABOUT_DOWNLOADING),
        ("about_restart", ABOUT_RESTART),
        ("about_restarting", ABOUT_RESTARTING),
        ("about_check_failed", ABOUT_CHECK_FAILED),
        ("about_install_failed", ABOUT_INSTALL_FAILED),
        ("sec_feedback", SEC_FEEDBACK),
        ("feedback_placeholder", FEEDBACK_PLACEHOLDER),
        ("feedback_email_placeholder", FEEDBACK_EMAIL_PLACEHOLDER),
        ("feedback_send", FEEDBACK_SEND),
        ("feedback_sending", FEEDBACK_SENDING),
        ("feedback_sent", FEEDBACK_SENT),
        ("feedback_send_hint", FEEDBACK_SEND_HINT),
        ("feedback_failed", FEEDBACK_FAILED),
        ("feedback_bad_email", FEEDBACK_BAD_EMAIL),
        ("login_approve", LOGIN_APPROVE),
        ("login_failed", LOGIN_FAILED),
        ("first_run_continue", FIRST_RUN_CONTINUE),
        ("first_run_try", FIRST_RUN_TRY),
        ("first_run_skip", FIRST_RUN_SKIP),
        ("first_run_allow_title", FIRST_RUN_ALLOW_TITLE),
        ("first_run_allow", FIRST_RUN_ALLOW),
        ("first_run_model_title", FIRST_RUN_MODEL_TITLE),
        ("first_run_model_why", FIRST_RUN_MODEL_WHY),
        ("first_run_model_private", FIRST_RUN_MODEL_PRIVATE),
        ("perm_screen_why", PERM_SCREEN_WHY),
        ("perm_voice", PERM_VOICE),
        ("perm_voice_why", PERM_VOICE_WHY),
        ("display_off_hint", DISPLAY_OFF_HINT),
        ("first_run_line", FIRST_RUN_LINE),
        ("welcome_title", WELCOME_TITLE),
        ("welcome_examples", WELCOME_EXAMPLES),
        ("welcome_private_head", WELCOME_PRIVATE_HEAD),
        ("welcome_private", WELCOME_PRIVATE),
        ("welcome_start", WELCOME_START),
        ("welcome_video_label", WELCOME_VIDEO_LABEL),
        ("linked_to_prefix", LINKED_TO_PREFIX),
        ("island_mic_idle", ISLAND_MIC_IDLE),
        ("island_mic_listening", ISLAND_MIC_LISTENING),
        ("island_mic_denied", ISLAND_MIC_DENIED),
        ("open_item_hint", OPEN_ITEM_HINT),
        ("new_project", NEW_PROJECT),
        ("nudge_do", NUDGE_DO),
        ("library.all_projects", library::ALL_PROJECTS),
        ("library.projects_heading", library::PROJECTS_HEADING),
        ("library.new_project", library::NEW_PROJECT),
        ("library.hand_off", library::HAND_OFF),
        ("library.search", library::SEARCH),
        ("library.themes", library::THEMES),
        ("library.about", library::ABOUT),
        ("library.add_images", library::ADD_IMAGES),
        ("library.add", library::ADD),
        ("library.images_refused", library::IMAGES_REFUSED),
        ("library.sidebar", library::SIDEBAR),
        ("library.zoom", library::ZOOM),
        ("library.zoom_in", library::ZOOM_IN),
        ("library.zoom_out", library::ZOOM_OUT),
        ("library.close_up", library::CLOSE_UP),
        ("library.medium", library::MEDIUM),
        ("library.small", library::SMALL),
        ("library.big_picture", library::BIG_PICTURE),
        ("library.by_day", library::BY_DAY),
        ("library.by_week", library::BY_WEEK),
        ("library.by_month", library::BY_MONTH),
        ("library.no_match", library::NO_MATCH),
        ("library.saves_what_you_see", library::SAVES_WHAT_YOU_SEE),
        ("library.select_an_item", library::SELECT_AN_ITEM),
        ("library.save", library::SAVE),
        ("library.library_title", library::LIBRARY_TITLE),
        ("library.add_to_story_end", library::ADD_TO_STORY_END),
        ("library.copy_as_prompt", library::COPY_AS_PROMPT),
        ("library.expanded", library::EXPANDED),
        ("library.collapsed", library::COLLAPSED),
        ("library.no_image", library::NO_IMAGE),
        ("library.delete", library::DELETE),
        ("library.edit_note", library::EDIT_NOTE),
        ("library.prop_file", library::PROP_FILE),
        ("library.prop_link", library::PROP_LINK),
        ("library.prop_repo", library::PROP_REPO),
        ("library.prop_branch", library::PROP_BRANCH),
        ("library.prop_changed", library::PROP_CHANGED),
        ("library.prop_site", library::PROP_SITE),
        ("library.prop_quote", library::PROP_QUOTE),
        ("library.prop_project", library::PROP_PROJECT),
        ("library.prop_window", library::PROP_WINDOW),
        ("library.no_themes", library::NO_THEMES),
        ("library.name_taken", library::NAME_TAKEN),
        ("library.other_theme", library::OTHER_THEME),
        ("library.everything", library::EVERYTHING),
        ("library.this_week", library::THIS_WEEK),
        ("library.point_agent", library::POINT_AGENT),
        ("library.show_in_finder", library::SHOW_IN_FINDER),
        ("library.copy_prompt", library::COPY_PROMPT),
        ("library.in_folder", library::IN_FOLDER),
        ("library.folder_log", library::FOLDER_LOG),
        ("library.folder_items", library::FOLDER_ITEMS),
        ("library.folder_images", library::FOLDER_IMAGES),
        ("library.open_folder_in", library::OPEN_FOLDER_IN),
        ("library.open", library::OPEN),
        ("library.add_app", library::ADD_APP),
        ("library.remove", library::REMOVE),
        ("library.send", library::SEND),
        ("library.add_app_first", library::ADD_APP_FIRST),
        ("library.already_listed", library::ALREADY_LISTED),
        ("library.folder_ready", library::FOLDER_READY),
        ("library.prompt_copied", library::PROMPT_COPIED),
        ("library.paste_there", library::PASTE_THERE),
        ("library.app_gone", library::APP_GONE),
        ("library.star", library::STAR),
        ("library.unstar", library::UNSTAR),
        ("library.rename_item", library::RENAME_ITEM),
        ("library.add_to_project", library::ADD_TO_PROJECT),
        ("library.starred_only", library::STARRED_ONLY),
        ("library.starred_mark", library::STARRED_MARK),
        ("library.menu_note", library::MENU_NOTE),
        ("library.menu_image", library::MENU_IMAGE),
        ("library.menu_screenshot", library::MENU_SCREENSHOT),
        ("library.menu_paste_screenshot", library::MENU_PASTE_SCREENSHOT),
        ("library.no_image_on_clipboard", library::NO_IMAGE_ON_CLIPBOARD),
        ("library.copy_image", library::COPY_IMAGE),
        ("library.copy_image_and_note", library::COPY_IMAGE_AND_NOTE),
        ("library.title_field", library::TITLE_FIELD),
        ("library.move_to", library::MOVE_TO),
        ("library.back", library::BACK),
        ("library.other_items", library::OTHER_ITEMS),
        ("library.rename_project", library::RENAME_PROJECT),
        ("library.thumbnail", library::THUMBNAIL),
        ("library.choose_from_project", library::CHOOSE_FROM_PROJECT),
        ("library.choose_image", library::CHOOSE_IMAGE),
        ("library.use_automatic", library::USE_AUTOMATIC),
        ("library.thumbnail_failed", library::THUMBNAIL_FAILED),
        ("library.move_item_failed", library::MOVE_ITEM_FAILED),
        ("library.thumbnail_refused", library::THUMBNAIL_REFUSED),
        ("library.delete_failed", library::DELETE_FAILED),
        ("library.undo_failed", library::UNDO_FAILED),
        ("library.delete_project_failed", library::DELETE_PROJECT_FAILED),
        ("library.rename_failed", library::RENAME_FAILED),
        ("library.row_date", library::ROW_DATE),
        ("library.row_item", library::ROW_ITEM),
        ("library.edit_picture", library::EDIT_PICTURE),
        ("library.custom_color", library::CUSTOM_COLOR),
        ("library.edit_title", library::EDIT_TITLE),
        ("library.background", library::BACKGROUND),
        ("library.picture_section", library::PICTURE_SECTION),
        ("library.size_section", library::SIZE_SECTION),
        ("library.padding", library::PADDING),
        ("library.corners", library::CORNERS),
        ("library.shadow", library::SHADOW),
        ("library.softness", library::SOFTNESS),
        ("library.distance", library::DISTANCE),
        ("library.size_auto", library::SIZE_AUTO),
        ("library.size_16_9", library::SIZE_16_9),
        ("library.size_4_3", library::SIZE_4_3),
        ("library.size_1_1", library::SIZE_1_1),
        ("library.size_custom", library::SIZE_CUSTOM),
        ("library.size_width", library::SIZE_WIDTH),
        ("library.size_height", library::SIZE_HEIGHT),
        ("library.reset_to_default", library::RESET_TO_DEFAULT),
        ("library.save_to_downloads", library::SAVE_TO_DOWNLOADS),
        ("library.saved_to_downloads", library::SAVED_TO_DOWNLOADS),
        ("library.picture_save_failed", library::PICTURE_SAVE_FAILED),
        ("library.picture_note_failed", library::PICTURE_NOTE_FAILED),
        ("library.use_original", library::USE_ORIGINAL),
        ("library.save_in_note_hint", library::SAVE_IN_NOTE_HINT),
        ("library.add_background", library::ADD_BACKGROUND),
        ("library.remove_background", library::REMOVE_BACKGROUND),
        ("library.your_background", library::YOUR_BACKGROUND),
        ("library.background_refused", library::BACKGROUND_REFUSED),
        ("library.project_settings", library::PROJECT_SETTINGS),
        ("library.name_label", library::NAME_LABEL),
        ("library.about_label", library::ABOUT_LABEL),
        ("library.with_note", library::WITH_NOTE),
        ("library.show_project_folder", library::SHOW_PROJECT_FOLDER),
        ("library.delete_project", library::DELETE_PROJECT),
        ("library.items_label", library::ITEMS_LABEL),
        ("library.copy_agent_line", library::COPY_AGENT_LINE),
        ("library.agent_line_copied", library::AGENT_LINE_COPIED),
        ("library.only_project", library::ONLY_PROJECT),
        ("library.ask", library::ASK),
        ("library.ask_placeholder", library::ASK_PLACEHOLDER),
        ("library.no_local_model", library::NO_LOCAL_MODEL),
        ("library.set_up", library::SET_UP),
        ("library.start_to_ask", library::START_TO_ASK),
        ("library.start", library::START),
        ("library.no_model_installed", library::NO_MODEL_INSTALLED),
        ("library.copy_command", library::COPY_COMMAND),
        ("library.cannot_reach_model", library::CANNOT_REACH_MODEL),
        ("library.try_again", library::TRY_AGAIN),
        ("library.check_again", library::CHECK_AGAIN),
        ("library.download_step", library::DOWNLOAD_STEP),
        ("library.command_step", library::COMMAND_STEP),
        ("library.word_match_note", library::WORD_MATCH_NOTE),
        ("library.add_to_chat", library::ADD_TO_CHAT),
        ("library.select", library::SELECT),
        ("library.deselect", library::DESELECT),
        ("library.clear", library::CLEAR),
        ("library.ask_about_these", library::ASK_ABOUT_THESE),
        ("library.detach_item", library::DETACH_ITEM),
        ("library.name_from_pictures", library::NAME_FROM_PICTURES),
        ("library.name_from_picture", library::NAME_FROM_PICTURE),
        ("library.remove_name", library::REMOVE_NAME),
        ("library.read_from_picture", library::READ_FROM_PICTURE),
        ("library.picture_shows", library::PICTURE_SHOWS),
        ("library.stop_naming", library::STOP_NAMING),
        ("library.step_running", library::STEP_RUNNING),
        ("library.step_done", library::STEP_DONE),
        ("library.step_failed", library::STEP_FAILED),
        ("library.no_matching_items", library::NO_MATCHING_ITEMS),
        ("library.local_model", library::LOCAL_MODEL),
        ("library.model_choice", library::MODEL_CHOICE),
        ("library.model_source", library::MODEL_SOURCE),
        ("library.source_apple", library::SOURCE_APPLE),
        ("library.source_ollama", library::SOURCE_OLLAMA),
        ("library.source_server", library::SOURCE_SERVER),
        ("library.source_port", library::SOURCE_PORT),
        ("library.get_model", library::GET_MODEL),
        ("library.get", library::GET),
        ("library.getting_model", library::GETTING_MODEL),
        ("library.model_recommended", library::MODEL_RECOMMENDED),
        ("library.model_tag_placeholder", library::MODEL_TAG_PLACEHOLDER),
        ("library.model_tag_hint", library::MODEL_TAG_HINT),
        ("library.installed", library::INSTALLED),
        ("library.apple_off", library::APPLE_OFF),
        ("library.apple_downloading", library::APPLE_DOWNLOADING),
        ("library.open_apple_settings", library::OPEN_APPLE_SETTINGS),
        ("library.download_not_found", library::DOWNLOAD_NOT_FOUND),
        ("library.download_stopped", library::DOWNLOAD_STOPPED),
        ("library.not_enough_space", library::NOT_ENOUGH_SPACE),
        ("library.remove_failed", library::REMOVE_FAILED),
        ("library.ask_intro", library::ASK_INTRO),
        ("library.ask_follow_up", library::ASK_FOLLOW_UP),
        ("library.new_chat", library::NEW_CHAT),
        ("library.stop_asking", library::STOP_ASKING),
        ("library.stopped", library::STOPPED),
        ("library.sources", library::SOURCES),
        ("library.choose_model", library::CHOOSE_MODEL),
        ("library.more_in_settings", library::MORE_IN_SETTINGS),
        ("library.status_ready", library::STATUS_READY),
        ("library.status_not_installed", library::STATUS_NOT_INSTALLED),
        ("library.status_not_running", library::STATUS_NOT_RUNNING),
        ("library.status_no_model", library::STATUS_NO_MODEL),
        ("library.status_cant_reach", library::STATUS_CANT_REACH),
        ("library.status_getting_ready", library::STATUS_GETTING_READY),
        ("library.use", library::USE),
        ("library.turn_on", library::TURN_ON),
        ("library.download", library::DOWNLOAD),
        ("library.arrange", library::ARRANGE),
        ("library.not_placed", library::NOT_PLACED),
        ("library.add_section", library::ADD_SECTION),
        ("library.section_name", library::SECTION_NAME),
        ("library.move_up", library::MOVE_UP),
        ("library.move_down", library::MOVE_DOWN),
        ("library.add_to_story", library::ADD_TO_STORY),
        ("library.remove_from_story", library::REMOVE_FROM_STORY),
        ("library.empty_story", library::EMPTY_STORY),
        ("library.copy_outline", library::COPY_OUTLINE),
        ("library.story", library::STORY),
        ("library.remove_section", library::REMOVE_SECTION),
        ("library.add_theme", library::ADD_THEME),
        ("library.save_folder", library::SAVE_FOLDER),
        ("library.change", library::CHANGE),
        ("library.move_files", library::MOVE_FILES),
        ("library.leave_them", library::LEAVE_THEM),
        ("library.save_folder_missing", library::SAVE_FOLDER_MISSING),
        ("library.move_ask", library::MOVE_ASK),
        ("library.use_default", library::USE_DEFAULT),
        ("library.move_failed", library::MOVE_FAILED),
    ];
    for (i, s) in library::ASK_SUGGESTIONS.iter().enumerate() {
        v.push((["library.ask_suggestions.0", "library.ask_suggestions.1", "library.ask_suggestions.2"][i], s));
    }
    for (i, s) in library::ASK_SUBJECT_SUGGESTIONS.iter().enumerate() {
        v.push((["library.ask_subject_suggestions.0", "library.ask_subject_suggestions.1", "library.ask_subject_suggestions.2"][i], s));
    }
    for (i, (head, line)) in WELCOME_USES.iter().enumerate() {
        v.push((["welcome_uses.0.head", "welcome_uses.1.head", "welcome_uses.2.head"][i], head));
        v.push((["welcome_uses.0.line", "welcome_uses.1.line", "welcome_uses.2.line"][i], line));
    }
    v
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;

    fn strs(v: &serde_json::Value) -> Vec<String> {
        v.as_array().unwrap().iter().map(|s| s.as_str().unwrap().to_string()).collect()
    }

    #[test]
    fn every_string_matches_fixture() {
        let f = load("words/every-string.json");
        let want = strs(&f["strings"]);
        assert_eq!(want.len() as u64, f["count"].as_u64().unwrap());
        assert_eq!(want.len(), 445);
        let got = every_string_sorted();
        assert_eq!(got.len(), 445);
        assert_eq!(got, want);
    }

    #[test]
    fn banned_matches_fixture_and_no_string_holds_one() {
        let f = load("words/every-string.json");
        assert_eq!(BANNED.to_vec(), strs(&f["banned"]));
        for s in every_string() {
            let low = s.to_lowercase();
            for b in BANNED {
                assert!(!low.contains(b), "{s:?} holds banned {b:?}");
            }
        }
    }

    #[test]
    fn budgets_match_fixture() {
        let f = load("words/budgets.json");
        let want = f["states"].as_array().unwrap();
        let got = budgets();
        assert_eq!(got.len(), want.len());
        for (g, w) in got.iter().zip(want) {
            assert_eq!(g.state, w["state"].as_str().unwrap());
            assert_eq!(g.max as u64, w["max"].as_u64().unwrap(), "{}", g.state);
            assert_eq!(g.strings, strs(&w["strings"]), "{}", g.state);
        }
    }

    #[test]
    fn every_state_is_inside_its_budget() {
        for b in budgets() {
            let n: usize = b.strings.iter().map(|s| count(s)).sum();
            assert!(n <= b.max, "{}: {n} words, budget {}", b.state, b.max);
        }
    }

    #[test]
    fn errors_are_twelve_to_twenty_words() {
        assert_eq!(errors().len(), 27);
        for (name, s) in errors() {
            let n = count(&s);
            assert!((12..=20).contains(&n), "{name}: {n} words");
        }
    }

    #[test]
    fn functions_match_fixture() {
        let all = cases("words/functions.json");
        assert_eq!(all.len(), 6);
        for c in &all {
            let i = &c["input"];
            let s = |k: &str| i[k].as_str().unwrap().to_string();
            let got = match name(c).as_str() {
                "savedTo" | "savedTo empty" => saved_to(&s("project")),
                "noNoteList" => no_note_list(&s("ids")),
                "hotkeyMacOS" => hotkey_macos(&s("what")),
                "cornerTakenRow" => corner_taken_row(&s("action")),
                "cornerTaken" => corner_taken(&s("corner"), &s("action")),
                other => panic!("unknown case {other}"),
            };
            assert_eq!(got, c["expected"].as_str().unwrap(), "{}", name(c));
        }
    }

    #[test]
    fn word_count_follows_the_swift_regex() {
        assert_eq!(count(""), 0);
        assert_eq!(count("Autohide"), 1);
        assert_eq!(count("Auto-hide"), 2);
        assert_eq!(count("Can't reach it"), 3);
        assert_eq!(count("Can\u{2019}t"), 1);
        assert_eq!(count("#101 Image: Screenshot of Slack"), 5);
        assert_eq!(count("café au"), 2); // é is not in [A-Za-z0-9], so "caf" is one match
        assert_eq!(count("16:9"), 2);
    }

    #[test]
    fn needed_names_have_the_swift_text() {
        assert_eq!(SHIPPED, "Shipped");
        assert_eq!(DECIDED, "Decided");
        assert_eq!(library::OTHER_THEME, "Other");
        assert_eq!(nudge_line("45 minutes"), "45 minutes of work since your last save.");
        assert_eq!(NUDGE_DO, FIRST_RUN_LINE);
        assert_eq!(library::deleted_number(112), "Deleted #112.");
        assert_eq!(library::ask_read(8, 8, None), None);
        assert_eq!(library::ask_read(8, 20, None).as_deref(), Some("Read 8 of 20 items."));
        assert_eq!(library::nothing_saved(None), "Nothing saved.");
        assert_eq!(library::nothing_saved(Some("on May 1")), "Nothing saved on May 1.");
        assert_eq!(library::ask_read_chosen(9, 9, &[]), None);
    }

    #[test]
    fn named_strings_are_unique_and_cover_the_consts() {
        let n = named_strings();
        let mut names: Vec<&str> = n.iter().map(|(k, _)| *k).collect();
        names.sort();
        let len = names.len();
        names.dedup();
        assert_eq!(names.len(), len, "duplicate names");
        assert!(n.contains(&("shipped", "Shipped")));
        assert!(n.contains(&("library.other_theme", "Other")));
        assert!(len > 380);
    }
}
