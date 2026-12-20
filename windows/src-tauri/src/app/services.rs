//! What the state machine needs from the system. Every real implementation lives in `crate::win`, every fake in `app::fakes`.
//! Lead-owned: do not edit without asking the lead. Ported from `Services.swift`.
//!
//! The model lives on ONE thread (core's `Vault` is not `Send`), so nothing here is `Send`, and nothing is async.
//! Anything that finishes later (a screenshot selection, a timer, a hotkey press) reports back by sending an
//! `crate::app::api::Event` to the model thread. The model never waits.

use std::collections::HashMap;
use std::path::{Path, PathBuf};

use annote_core::hot_corner::Corner;
use annote_core::hotkey::{Hotkey, HotkeyProblem, SystemShortcut};
use annote_core::update::UpdatePackage;
use annote_core::vault::Vault;

use super::types::{SelectionRequest, Timer};

/// Never poll. `read_*` is only called in response to a hotkey (AGENTS.md).
pub trait Clipboard {
    fn read_string(&mut self) -> Option<String>;
    fn read_image(&mut self) -> Option<Vec<u8>> {
        None
    }
    fn write_text(&mut self, text: &str);
    /// One clipboard item with the PNG and, when given, the text. Written only when the user clicks a choice.
    fn write_png(&mut self, _png: &[u8], _text: Option<&str>) {}
}

#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct FrontInfo {
    /// The frontmost app is Figma (`Figma.exe` on Windows, `com.figma.Desktop` on the Mac). Decides whether the clipboard is read for a link.
    pub is_figma: bool,
    pub name: String,
    pub window_title: String,
}

pub trait FrontApp {
    fn read(&mut self) -> FrontInfo;
}

pub trait ScreenCapture {
    /// Starts the selection (outline on hover, drag to draw) and returns at once. When it ends the shell sends
    /// `Event::CaptureDone(outcome)`. The model has already moved to `IslandView::Selecting`.
    fn begin(&mut self, req: &SelectionRequest);
    fn has_permission(&self) -> bool;
    fn request_permission(&mut self);
    fn reset_permission(&mut self) {
        self.request_permission()
    }
}

pub trait HotkeyRegistrar {
    /// Registers the new combination BEFORE releasing the old one, so a failed attempt never leaves the user without a shortcut.
    /// A press is reported as `Event::Hotkey`. A double tap (`h.double_tap`) is handled by the same registrar.
    fn register(&mut self, h: &Hotkey) -> Option<HotkeyProblem>;
    fn unregister(&mut self);
}

/// Shortcuts the OS holds. Windows has no such list: the real one returns an empty vector.
pub trait SystemShortcutReader {
    fn read(&mut self) -> Vec<SystemShortcut>;
}

/// `wvous-*-corner` values on the Mac. Windows has no hot corner actions: the real one returns an empty map (all free).
pub trait CornerReader {
    fn read(&mut self) -> HashMap<Corner, i64>;
}

/// Starts or restarts a one-shot timer. `after` for a timer already pending replaces it. When it runs out the shell sends `Event::Timer(t)`.
pub trait Scheduler {
    fn after(&mut self, seconds: f64, t: Timer);
    fn cancel(&mut self, t: Timer);
}

/// Preferences (the `UserDefaults` of the Mac app). Values are strings: JSON for anything structured.
/// Keys are the same as the Mac app's, see `app::settings::keys`.
pub trait Store {
    fn get(&self, key: &str) -> Option<String>;
    fn set(&mut self, key: &str, value: &str);
    fn remove(&mut self, key: &str);
    fn get_bool(&self, key: &str) -> Option<bool> {
        self.get(key).and_then(|v| match v.as_str() {
            "true" => Some(true),
            "false" => Some(false),
            _ => None,
        })
    }
    fn set_bool(&mut self, key: &str, value: bool) {
        self.set(key, if value { "true" } else { "false" })
    }
}

pub trait Clock {
    /// Whole seconds since 1970.
    fn now(&self) -> i64;
    /// Seconds east of UTC.
    fn utc_offset(&self) -> i64;
}

/// `CGEventSource.secondsSinceLastEventType`. Needs no permission on the Mac. On Windows: `GetLastInputInfo`, and a key
/// is told from other input by a cheap low level read that sees no key content.
pub trait InputIdle {
    fn seconds_since_key(&self) -> f64;
    fn seconds_since_input(&self) -> f64;
}

/// What the shell watches with the pointer. Called by `AppModel::sync_watchers` after every event, so an implementation must
/// ignore a call that changes nothing. It reports back with `Event::CornerFired`, `Event::RevealEnter` and `Event::RevealLeave`.
pub trait PointerWatch {
    fn configure(&mut self, corner: Option<Corner>, watch_reveal: bool);
}

/// Folders and other programs, for the Library (sub-task 8). A file picker is not here: the page reads the chosen files with
/// `<input type=file>` and sends the bytes, so no dialog crate is needed.
pub trait Files {
    /// The person's Downloads folder (`Save to Downloads` in the picture editor).
    fn downloads_dir(&self) -> PathBuf;
    /// Shows the file or folder in Explorer. False when it could not.
    fn reveal(&mut self, path: &Path) -> bool;
    /// Opens `folder` in the program at `app` (a Hand off target). False when it could not.
    fn open_with(&mut self, app: &Path, folder: &Path) -> bool;
}

/// The only network and "run a program" calls in the app (AGENTS.md "Non-negotiables"): the update check, the update download,
/// the feedback POST and opening the release page. Each `fetch`/`post`/`download` returns at once and reports with an `Event`
/// (`UpdateFetched`, `FeedbackPosted`, `UpdateDownloaded`), because the model thread must never wait on a network.
/// Nothing runs unless the person pressed a button in Settings. The model decides when to call, the real one decides how.
pub trait Net {
    /// GET `annote_core::update::LATEST_URL`. Reports `Event::UpdateFetched(Ok(body))` or `Err(why)`.
    fn fetch_latest(&mut self);
    /// POST `body` (JSON) to `feedback::ENDPOINT`, and to nothing else. Reports `Event::FeedbackPosted(Ok(status code))` or `Err(why)`.
    fn post_feedback(&mut self, body: String);
    /// Downloads `pkg` into a fresh temporary folder, following redirects only to hosts `update::allowed_download` accepts, then checks the
    /// size and the SHA-256 against `pkg`. Reports `Event::UpdateDownloaded(Ok(path of the checked file))`. On any failure nothing is left behind.
    fn download_update(&mut self, pkg: UpdatePackage);
    /// Starts the downloaded installer so that it replaces this app and starts it again, and returns once it has started (not when it is done).
    /// The model then asks the shell to exit with `Effect::Exit`. Err when it could not start: the old app is untouched.
    fn start_installer(&mut self, installer: &Path) -> Result<(), String>;
    /// True when this copy sits where the installer reinstalls (`update::windows_replaceable_place`). False offers Download instead of Update.
    fn can_replace_self(&self) -> bool;
    /// Opens `url` in the default browser. The model passes only a release page it got from `update::result_for`, or `update::RELEASES_PAGE`.
    fn open_page(&mut self, url: &str) -> bool;
}

/// Everything the model owns that touches the world.
pub struct Services {
    pub vault: Vault,
    pub clipboard: Box<dyn Clipboard>,
    pub front: Box<dyn FrontApp>,
    pub capture: Box<dyn ScreenCapture>,
    pub hotkeys: Box<dyn HotkeyRegistrar>,
    pub system_shortcuts: Box<dyn SystemShortcutReader>,
    pub corners: Box<dyn CornerReader>,
    pub scheduler: Box<dyn Scheduler>,
    pub store: Box<dyn Store>,
    pub clock: Box<dyn Clock>,
    pub idle: Box<dyn InputIdle>,
    pub pointer: Box<dyn PointerWatch>,
    pub files: Box<dyn Files>,
    pub net: Box<dyn Net>,
    /// "0.1.0". Screen access is asked once per version of the app.
    pub app_version: String,
}
