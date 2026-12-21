//! The controller thread, the island window, the tray, the Tauri command surface, and the small services
//! (preferences file, clock, timers). Owns the wiring in `lib.rs`.
//!
//! Names the page and the other windows can rely on:
//! - commands: `app_command(json) -> String`, `app_state() -> String`
//! - events (all emitted to every window): `app://state` (payload: the `UiState` JSON, only when it changed),
//!   `app://open-settings` (payload: null), `app://open-library` (payload: item id or null)
//! - the island window label: `island` (page route `index.html#island`)
//!
//! Threads: the controller thread owns the model and every service. The page, the tray and the services talk to it only
//! through the `Inbox`. Nothing here blocks the main thread: the commands are async, and the tray handlers that need a
//! reply wait on a helper thread. Windows are built on their own thread (a synchronous build deadlocks on Windows).

use std::collections::{BTreeMap, HashMap};
use std::mem::{discriminant, Discriminant};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver};
use std::sync::{Arc, Condvar, Mutex, RwLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use annote_core::hot_corner::Corner;
use annote_core::hotkey::SystemShortcut;
use annote_core::vault::{random_hex, Vault};
use annote_core::words;
use tauri::image::Image;
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Emitter, Manager, WebviewUrl, WebviewWindowBuilder};

use super::input::{HotkeyWin, IdleWin, PointerWin};
use super::net::NetWin;
use super::system::{CaptureWin, ClipboardWin, FrontWin};
use crate::app::api::{Effect, Event, Inbox, Msg};
use crate::app::model::AppModel;
use crate::app::services::{Clock, CornerReader, Files, Scheduler, Services, Store, SystemShortcutReader};
use crate::app::types::{IslandView, Presentation, Timer};
use crate::proto::island::{logical_to_physical, top_centre, Rect, PILL_HEIGHT_LOGICAL, PILL_TOP_MARGIN_LOGICAL, PILL_WIDTH_LOGICAL};

pub const EVT_STATE: &str = "app://state";
pub const EVT_OPEN_SETTINGS: &str = "app://open-settings";
pub const EVT_OPEN_LIBRARY: &str = "app://open-library";
pub const EVT_LIBRARY: &str = "app://library";
pub const ISLAND_LABEL: &str = "island";
pub const LIBRARY_LABEL: &str = "library";
/// Minimum sensible island size in logical pixels.
pub const SIZE_MIN: f64 = 1.0;
/// Maximum sensible island size in logical pixels. A page cannot make a window larger than this.
pub const SIZE_MAX: f64 = 900.0;
const TRAY_ID: &str = "annote";
const MENU_ID_OPEN: &str = "open";
const MENU_ID_SETTINGS: &str = "settings";
const MENU_ID_GESTURES: &str = "gestures";
const MENU_ID_QUIT: &str = "quit";

// ---------------------------------------------------------------------------------------------------------------------------
// Preferences file
// ---------------------------------------------------------------------------------------------------------------------------

/// Preferences in one JSON file, written atomically on every `set`. A missing or unreadable file is an empty store.
pub struct FileStore {
    path: PathBuf,
    map: BTreeMap<String, String>,
}

impl FileStore {
    pub fn open(path: &Path) -> FileStore {
        let map = std::fs::read_to_string(path)
            .ok()
            .and_then(|text| serde_json::from_str::<BTreeMap<String, String>>(&text).ok())
            .unwrap_or_default();
        FileStore { path: path.to_path_buf(), map }
    }

    /// Writes a temporary file next to the real one and renames it over it, so a reader never sees half a file.
    /// A failed write is dropped: the value stays in memory for this run, and the trait has no way to say more.
    fn save(&self) {
        let Ok(bytes) = serde_json::to_vec_pretty(&self.map) else { return };
        if let Some(dir) = self.path.parent() {
            if std::fs::create_dir_all(dir).is_err() {
                return;
            }
        }
        let tmp = self.path.with_extension(format!("{}.tmp", random_hex(8)));
        if std::fs::write(&tmp, bytes).is_err() {
            let _ = std::fs::remove_file(&tmp);
            return;
        }
        if std::fs::rename(&tmp, &self.path).is_err() {
            let _ = std::fs::remove_file(&tmp);
        }
    }
}

impl Store for FileStore {
    fn get(&self, key: &str) -> Option<String> {
        self.map.get(key).cloned()
    }
    fn set(&mut self, key: &str, value: &str) {
        self.map.insert(key.to_string(), value.to_string());
        self.save();
    }
    fn remove(&mut self, key: &str) {
        if self.map.remove(key).is_some() {
            self.save();
        }
    }
}

// ---------------------------------------------------------------------------------------------------------------------------
// Clock
// ---------------------------------------------------------------------------------------------------------------------------

pub struct SystemClock;

impl Clock for SystemClock {
    fn now(&self) -> i64 {
        SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0)
    }
    fn utc_offset(&self) -> i64 {
        os_utc_offset()
    }
}

/// A calendar time as the OS gives it. Only used to take the difference between local time and UTC.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(not(windows), allow(dead_code))]
struct Civil {
    year: i64,
    month: i64,
    day: i64,
    hour: i64,
    minute: i64,
    second: i64,
}

#[cfg_attr(not(windows), allow(dead_code))]
impl Civil {
    /// Seconds since 1970 if this calendar time were UTC (days from civil, Howard Hinnant's algorithm).
    fn seconds(&self) -> i64 {
        let y = if self.month <= 2 { self.year - 1 } else { self.year };
        let era = y.div_euclid(400);
        let yoe = y - era * 400;
        let mp = (self.month + 9) % 12;
        let doy = (153 * mp + 2) / 5 + self.day - 1;
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
        let days = era * 146_097 + doe - 719_468;
        days * 86_400 + self.hour * 3600 + self.minute * 60 + self.second
    }
}

/// Seconds east of UTC from the same instant read as local and as UTC. The two reads are not one call, so a second may
/// separate them: the answer is rounded to a whole minute (every real zone is).
#[cfg_attr(not(windows), allow(dead_code))]
fn utc_offset_between(local: Civil, utc: Civil) -> i64 {
    let diff = local.seconds() - utc.seconds();
    (diff as f64 / 60.0).round() as i64 * 60
}

#[cfg(windows)]
fn os_utc_offset() -> i64 {
    use windows::Win32::Foundation::SYSTEMTIME;
    use windows::Win32::System::SystemInformation::{GetLocalTime, GetSystemTime};
    fn civil(t: SYSTEMTIME) -> Civil {
        Civil {
            year: i64::from(t.wYear),
            month: i64::from(t.wMonth),
            day: i64::from(t.wDay),
            hour: i64::from(t.wHour),
            minute: i64::from(t.wMinute),
            second: i64::from(t.wSecond),
        }
    }
    // SAFETY: both calls only fill and return a plain struct.
    let (local, utc) = unsafe { (GetLocalTime(), GetSystemTime()) };
    utc_offset_between(civil(local), civil(utc))
}

/// Not Windows: only the Windows build is shipped, 0 keeps the crate usable (and the tests deterministic) on a Mac.
#[cfg(not(windows))]
fn os_utc_offset() -> i64 {
    0
}

// ---------------------------------------------------------------------------------------------------------------------------
// Timers
// ---------------------------------------------------------------------------------------------------------------------------

struct TimerState {
    due: HashMap<Timer, Instant>,
    stop: bool,
}

type TimerShared = Arc<(Mutex<TimerState>, Condvar)>;

/// One-shot timers. When one runs out it posts `Msg::Event(Event::Timer(t))`. `after` on a pending timer replaces it.
/// One helper thread sleeps until the nearest deadline and is woken whenever a deadline changes.
pub struct TimerScheduler {
    shared: TimerShared,
}

impl TimerScheduler {
    pub fn new(inbox: Inbox) -> TimerScheduler {
        let shared: TimerShared = Arc::new((Mutex::new(TimerState { due: HashMap::new(), stop: false }), Condvar::new()));
        let for_thread = Arc::clone(&shared);
        let spawned = std::thread::Builder::new().name("annote-timers".into()).spawn(move || timer_thread(for_thread, inbox));
        if spawned.is_err() {
            eprintln!("annote: the timer thread did not start");
        }
        TimerScheduler { shared }
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, TimerState> {
        self.shared.0.lock().unwrap_or_else(|e| e.into_inner())
    }
}

fn timer_thread(shared: TimerShared, inbox: Inbox) {
    let (lock, cv) = &*shared;
    let mut g = lock.lock().unwrap_or_else(|e| e.into_inner());
    loop {
        if g.stop {
            return;
        }
        let now = Instant::now();
        let ready: Vec<Timer> = g.due.iter().filter(|(_, at)| **at <= now).map(|(t, _)| *t).collect();
        for t in ready {
            g.due.remove(&t);
            if inbox.send(Msg::Event(Event::Timer(t))).is_err() {
                return;
            }
        }
        let next = g.due.values().min().copied();
        g = match next {
            Some(at) => cv.wait_timeout(g, at.saturating_duration_since(Instant::now())).unwrap_or_else(|e| e.into_inner()).0,
            None => cv.wait(g).unwrap_or_else(|e| e.into_inner()),
        };
    }
}

impl Scheduler for TimerScheduler {
    fn after(&mut self, seconds: f64, t: Timer) {
        // A year is more than any timer the model asks for. The clamp keeps `from_secs_f64` from panicking on NaN or infinity.
        let secs = if seconds.is_nan() { 0.0 } else { seconds.clamp(0.0, 31_536_000.0) };
        self.lock().due.insert(t, Instant::now() + Duration::from_secs_f64(secs));
        self.shared.1.notify_all();
    }
    fn cancel(&mut self, t: Timer) {
        self.lock().due.remove(&t);
        self.shared.1.notify_all();
    }
}

impl Drop for TimerScheduler {
    fn drop(&mut self) {
        self.lock().stop = true;
        self.shared.1.notify_all();
    }
}

// ---------------------------------------------------------------------------------------------------------------------------
// Readers Windows has nothing for
// ---------------------------------------------------------------------------------------------------------------------------

/// Windows has no list of shortcuts the OS holds (`SystemShortcutReader`): always empty.
pub struct NoSystemShortcuts;
impl SystemShortcutReader for NoSystemShortcuts {
    fn read(&mut self) -> Vec<SystemShortcut> {
        Vec::new()
    }
}

/// Downloads, Explorer and other programs, through `std` only. ASSUMED, not run on Windows: `USERPROFILE\\Downloads` is the Downloads
/// folder (a person can move it, and the real answer is `SHGetKnownFolderPath(FOLDERID_Downloads)`), and `explorer /select,<path>`
/// opens Explorer on the file.
pub struct FilesWin {
    home: PathBuf,
}
impl FilesWin {
    pub fn new(home: PathBuf) -> FilesWin {
        FilesWin { home }
    }
}
impl Files for FilesWin {
    fn downloads_dir(&self) -> PathBuf {
        self.home.join("Downloads")
    }
    fn reveal(&mut self, path: &Path) -> bool {
        let mut cmd = std::process::Command::new("explorer");
        if path.is_dir() {
            cmd.arg(path);
        } else {
            cmd.arg(format!("/select,{}", path.display()));
        }
        cmd.spawn().is_ok()
    }
    fn open_with(&mut self, app: &Path, folder: &Path) -> bool {
        std::process::Command::new(app).arg(folder).spawn().is_ok()
    }
}

/// Windows has no hot corner actions (`CornerReader`): an empty map means every corner is free.
pub struct NoCorners;
impl CornerReader for NoCorners {
    fn read(&mut self) -> HashMap<Corner, i64> {
        HashMap::new()
    }
}

// ---------------------------------------------------------------------------------------------------------------------------
// The controller loop (no Tauri in here, so it is tested with the fakes)
// ---------------------------------------------------------------------------------------------------------------------------

/// Where the controller sends what the model produced. The real one talks to Tauri, the test one records.
pub trait Host {
    /// An `Effect` the model asked for (open Settings, open the Library).
    fn effect(&mut self, e: Effect);
    /// What the island window must look like now. Called after every message, even when nothing changed: the host
    /// ignores a repeat.
    fn present(&mut self, p: &Presentation);
    /// The new `UiState` JSON. Only called when it differs from the last one.
    fn state(&mut self, json: &str);
    /// The new `LibState` JSON, while the Library is open. Only called when it differs from the last one.
    fn library_state(&mut self, _json: &str) {}
}

/// Runs until `Msg::Quit` (or until every sender is gone). The model must already be started. After the model has seen
/// the screen has no notch (always true on Windows) and after every message the effects are drained, the presentation is
/// handed to the host, and the state is published when it changed.
pub fn run_controller(model: &mut AppModel, rx: Receiver<Msg>, host: &mut dyn Host) {
    let mut last_state: Option<String> = None;
    let mut last_library: Option<String> = None;
    model.handle_event(Event::ScreenChanged { notch: false });
    after_message(model, host, &mut last_state, &mut last_library);
    while let Ok(msg) = rx.recv() {
        match msg {
            Msg::Event(e) => model.handle_event(e),
            Msg::Command(json, reply) => {
                let out = model.handle_command_json(&json);
                let _ = reply.send(out);
            }
            Msg::Snapshot(reply) => {
                let _ = reply.send(model.state_json());
            }
            Msg::Library(json, reply) => {
                let out = model.library_command_json(&json);
                let _ = reply.send(out);
            }
            Msg::LibrarySnapshot(reply) => {
                let _ = reply.send(model.library_state_json());
            }
            Msg::Quit => break,
        }
        after_message(model, host, &mut last_state, &mut last_library);
    }
}

fn after_message(model: &mut AppModel, host: &mut dyn Host, last_state: &mut Option<String>, last_library: &mut Option<String>) {
    model.library_settle();
    for e in model.take_effects() {
        host.effect(e);
    }
    host.present(&model.presentation());
    let json = model.state_json();
    if last_state.as_deref() != Some(json.as_str()) {
        host.state(&json);
        *last_state = Some(json);
    }
    if model.library_is_open() {
        let lib = model.library_state_json();
        if last_library.as_deref() != Some(lib.as_str()) {
            host.library_state(&lib);
            *last_library = Some(lib);
        }
    } else {
        *last_library = None;
    }
}

// ---------------------------------------------------------------------------------------------------------------------------
// Island window placement (pure)
// ---------------------------------------------------------------------------------------------------------------------------

/// The size of the island window for a view, in logical pixels. The page draws inside it (the window is transparent), so these are
/// room for the content, not the content. ASSUMED from `IslandLayout.swift`: the page does not report its size yet.
pub fn island_size(view: &IslandView) -> (f64, f64) {
    match view {
        IslandView::Collapsed => (PILL_WIDTH_LOGICAL, PILL_HEIGHT_LOGICAL),
        IslandView::Peek => (460.0, 84.0),
        IslandView::Selecting => (280.0, 40.0),
        IslandView::Card => (440.0, 380.0),
        IslandView::Panel => (500.0, 430.0),
        IslandView::Error(_) | IslandView::Nudge(_) => (380.0, 120.0),
        IslandView::Confirm(_) => (200.0, 36.0),
        IslandView::Undo(_) => (320.0, 40.0),
    }
}

/// Top centre of `monitor` (physical pixels) for a window of `size` logical pixels at `dpi`.
pub fn island_rect(monitor: Rect, dpi: u32, size: (f64, f64)) -> Rect {
    top_centre(
        monitor,
        logical_to_physical(size.0, dpi),
        logical_to_physical(size.1, dpi),
        logical_to_physical(PILL_TOP_MARGIN_LOGICAL, dpi),
    )
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum KeyboardMove {
    Take,
    Give,
}

/// The island takes the keyboard only when `card_has_keyboard` turns true and gives it back only when it turns false.
fn keyboard_move(before: bool, now: bool) -> Option<KeyboardMove> {
    match (before, now) {
        (false, true) => Some(KeyboardMove::Take),
        (true, false) => Some(KeyboardMove::Give),
        _ => None,
    }
}

/// Everything about the window that a repeat call must not redo.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Applied {
    hidden: bool,
    rect: Rect,
    keyboard: bool,
}

// ---------------------------------------------------------------------------------------------------------------------------
// Island window (Tauri)
// ---------------------------------------------------------------------------------------------------------------------------

/// Whether the island has the keyboard right now. The tray reads it so Quit never happens mid-note (AGENTS.md).
static ISLAND_HAS_KEYBOARD: AtomicBool = AtomicBool::new(false);

fn quit_allowed(island_has_keyboard: bool) -> bool {
    !island_has_keyboard
}

// ---------------------------------------------------------------------------------------------------------------------------
// Reported sizes from the page
// ---------------------------------------------------------------------------------------------------------------------------

/// Sizes (w, h) in logical pixels reported by the page via `island_size_report`, keyed by view discriminant.
/// Shared between the controller thread (which reads) and the Tauri command (which writes).
pub type SizeReports = Arc<RwLock<HashMap<Discriminant<IslandView>, (f64, f64)>>>;

/// Clamps a page-reported logical size to sane bounds so a bad page cannot make a huge window.
/// Returns `None` if either dimension is zero or less (treat as "not reported"), so an unlaid-out page never stores a 1px size.
pub fn clamp_reported_size(w: f64, h: f64) -> Option<(f64, f64)> {
    if !w.is_finite() || !h.is_finite() || w <= 0.0 || h <= 0.0 {
        return None;
    }
    let cw = w.clamp(SIZE_MIN, SIZE_MAX);
    let ch = h.clamp(SIZE_MIN, SIZE_MAX);
    Some((cw, ch))
}

// ---------------------------------------------------------------------------------------------------------------------------
// Island window
// ---------------------------------------------------------------------------------------------------------------------------

struct IslandWindow {
    app: AppHandle,
    inbox: Inbox,
    building: bool,
    last: Option<Applied>,
    /// The monitor the island sits on and its scale. Picked when the view kind changes, so a card does not follow the pointer.
    monitor: Option<(Rect, f64)>,
    last_kind: Option<Discriminant<IslandView>>,
    /// The foreground window when the island took the keyboard, given back when it is released. 0 for none.
    previous_foreground: isize,
    /// Sizes reported by the page via `island_size_report`, read on every `apply`.
    reported: SizeReports,
}

impl IslandWindow {
    fn new(app: AppHandle, inbox: Inbox, reported: SizeReports) -> IslandWindow {
        IslandWindow { app, inbox, building: false, last: None, monitor: None, last_kind: None, previous_foreground: 0, reported }
    }

    /// `WebviewWindowBuilder::build` deadlocks inside a synchronous command on Windows, so the window is built on its own thread.
    /// When it exists the model hears `ScreenChanged` (harmless: always notchless) which makes the controller place it.
    fn ensure_built(&mut self) {
        if self.building {
            return;
        }
        self.building = true;
        let app = self.app.clone();
        let inbox = self.inbox.clone();
        let spawned = std::thread::Builder::new().name("annote-island-build".into()).spawn(move || match build_island(&app) {
            Ok(()) => {
                let _ = inbox.send(Msg::Event(Event::ScreenChanged { notch: false }));
            }
            Err(e) => eprintln!("annote: the island window was not built: {e}"),
        });
        if spawned.is_err() {
            eprintln!("annote: the island build thread did not start");
        }
    }

    fn apply(&mut self, p: &Presentation) {
        let Some(win) = self.app.get_webview_window(ISLAND_LABEL) else {
            self.ensure_built();
            return;
        };
        let kind = discriminant(&p.view);
        if self.monitor.is_none() || self.last_kind != Some(kind) {
            self.monitor = pick_monitor(&self.app);
            self.last_kind = Some(kind);
        }
        let Some((monitor, scale)) = self.monitor else { return };
        let dpi = (scale * 96.0).round() as u32;
        // Prefer the page-reported size for the current view kind, fall back to the estimate.
        // A report is keyed by view discriminant so a size reported for `Card` does not apply when the view is `Panel`.
        let size = {
            let key = discriminant(&p.view);
            self.reported.read().ok().and_then(|m| m.get(&key).copied()).and_then(|(w, h)| clamp_reported_size(w, h)).unwrap_or_else(|| island_size(&p.view))
        };
        let now = Applied { hidden: p.hidden, rect: island_rect(monitor, dpi, size), keyboard: p.card_has_keyboard };
        if self.last == Some(now) {
            return;
        }
        let mv = keyboard_move(self.last.map(|a| a.keyboard).unwrap_or(false), now.keyboard);
        self.last = Some(now);
        if mv == Some(KeyboardMove::Take) {
            self.previous_foreground = foreground_window();
        }
        let give_back_to = if mv == Some(KeyboardMove::Give) { std::mem::take(&mut self.previous_foreground) } else { 0 };
        // One closure on the main thread, so tao's flag changes (which rewrite the extended style) and our toolwindow bit are applied in order.
        let queued = self.app.run_on_main_thread(move || {
            if now.hidden {
                let _ = win.hide();
            } else {
                let _ = win.set_size(tauri::PhysicalSize::new(now.rect.width().max(1) as u32, now.rect.height().max(1) as u32));
                let _ = win.set_position(tauri::PhysicalPosition::new(now.rect.left, now.rect.top));
                let _ = win.show();
            }
            match mv {
                Some(KeyboardMove::Take) => {
                    let _ = win.set_focusable(true);
                    let _ = win.set_focus();
                }
                Some(KeyboardMove::Give) => {
                    hand_back(&win, give_back_to);
                    let _ = win.set_focusable(false);
                }
                None => {}
            }
            ensure_toolwindow(&win);
        });
        if queued.is_err() {
            // The app is going away. Forget what was applied so a later call tries again.
            self.last = None;
        }
    }
}

fn build_island(app: &AppHandle) -> tauri::Result<()> {
    WebviewWindowBuilder::new(app, ISLAND_LABEL, WebviewUrl::App("index.html#island".into()))
        .title(words::APP_NAME)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .resizable(false)
        .always_on_top(true)
        .skip_taskbar(true)
        // Non-activating until the model asks for the keyboard: it never takes focus unprompted.
        .focusable(false)
        .focused(false)
        .visible(false)
        .inner_size(PILL_WIDTH_LOGICAL, PILL_HEIGHT_LOGICAL)
        .build()?;
    Ok(())
}

// ---------------------------------------------------------------------------------------------------------------------------
// The Library window (sub-task 8)
// ---------------------------------------------------------------------------------------------------------------------------

/// Shows the Library, building it the first time. It is an ordinary window with a taskbar button. Closing it hides it (Annote lives in
/// the tray) and tells the model, so a note being typed is settled and the editor ends. Built on its own thread: a synchronous build
/// deadlocks on Windows.
pub(crate) fn show_library(app: &AppHandle, inbox: Inbox) {
    if let Some(win) = app.get_webview_window(LIBRARY_LABEL) {
        let app2 = app.clone();
        let _ = app.run_on_main_thread(move || {
            let _ = win.unminimize();
            let _ = win.show();
            let _ = win.set_focus();
            drop(app2);
        });
        return;
    }
    let app = app.clone();
    let spawned = std::thread::Builder::new().name("annote-library-build".into()).spawn(move || match build_library(&app, inbox) {
        Ok(()) => {}
        Err(e) => eprintln!("annote: the library window was not built: {e}"),
    });
    if spawned.is_err() {
        eprintln!("annote: the library build thread did not start");
    }
}

fn build_library(app: &AppHandle, inbox: Inbox) -> tauri::Result<()> {
    let win = WebviewWindowBuilder::new(app, LIBRARY_LABEL, WebviewUrl::App("index.html#library".into()))
        .title(words::library::LIBRARY_TITLE)
        .inner_size(1100.0, 760.0)
        .min_inner_size(640.0, 420.0)
        .resizable(true)
        // ASSUMED, not run on Windows: Tauri's own drop handler swallows HTML5 file drops on Windows, and the page's Add by drop needs them.
        .disable_drag_drop_handler()
        .visible(true)
        .focused(true)
        .build()?;
    let handle = win.clone();
    win.on_window_event(move |ev| {
        if let tauri::WindowEvent::CloseRequested { api, .. } = ev {
            api.prevent_close();
            let _ = handle.hide();
            let _ = inbox.send(Msg::Library(r#"{"area":"frame","op":"close"}"#.to_string(), mpsc::channel().0));
        }
    });
    Ok(())
}

/// Opens the native Windows folder picker dialog and returns the selected folder path, or None if cancelled.
#[tauri::command]
pub async fn pick_folder() -> Option<String> {
    tauri::async_runtime::spawn_blocking(pick_folder_sync).await.ok().flatten()
}

#[cfg(windows)]
fn pick_folder_sync() -> Option<String> {
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoTaskMemFree, CoUninitialize, CLSCTX_INPROC_SERVER,
        COINIT_APARTMENTTHREADED,
    };
    use windows::Win32::UI::Shell::{
        FileOpenDialog, IFileOpenDialog, FOS_PICKFOLDERS, SIGDN_FILESYSPATH,
    };

    unsafe {
        let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
        let dialog: IFileOpenDialog =
            CoCreateInstance(&FileOpenDialog, None, CLSCTX_INPROC_SERVER).ok()?;
        if let Ok(options) = dialog.GetOptions() {
            let _ = dialog.SetOptions(options | FOS_PICKFOLDERS);
        }
        if dialog.Show(None).is_err() {
            CoUninitialize();
            return None;
        }
        let item = dialog.GetResult().ok()?;
        let path_pwstr = item.GetDisplayName(SIGDN_FILESYSPATH).ok()?;
        let path_str = path_pwstr.to_string().ok()?;
        CoTaskMemFree(Some(path_pwstr.as_ptr() as _));
        CoUninitialize();
        Some(path_str)
    }
}

#[cfg(not(windows))]
fn pick_folder_sync() -> Option<String> {
    None
}

/// The JSON of a `LibCommand` in, the new `LibState` JSON out (`{"error": ".."}` when it does not parse).
#[tauri::command]
pub async fn library_command(app: AppHandle, json: String) -> String {
    ask_controller(app, move |tx| Msg::Library(json, tx)).await
}

/// The current `LibState` JSON, changing nothing.
#[tauri::command]
pub async fn library_state(app: AppHandle) -> String {
    ask_controller(app, Msg::LibrarySnapshot).await
}

/// The monitor under the pointer, else the primary one: its physical rect and scale factor.
fn pick_monitor(app: &AppHandle) -> Option<(Rect, f64)> {
    let under_pointer = app.cursor_position().ok().and_then(|c| app.monitor_from_point(c.x, c.y).ok().flatten());
    let monitor = under_pointer.or_else(|| app.primary_monitor().ok().flatten())?;
    let (p, s) = (monitor.position(), monitor.size());
    Some((Rect::new(p.x, p.y, p.x + s.width as i32, p.y + s.height as i32), monitor.scale_factor()))
}

#[cfg(windows)]
fn foreground_window() -> isize {
    // SAFETY: a plain query.
    unsafe { windows::Win32::UI::WindowsAndMessaging::GetForegroundWindow().0 as isize }
}
#[cfg(not(windows))]
fn foreground_window() -> isize {
    0
}

/// Gives the foreground back to the window the person was in, but only while the island still has it: if they clicked
/// somewhere else the keyboard is theirs already, and it is not taken back.
#[cfg(windows)]
fn hand_back(win: &tauri::WebviewWindow, previous: isize) {
    use std::ffi::c_void;
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{GetForegroundWindow, IsWindow, SetForegroundWindow};
    if previous == 0 {
        return;
    }
    let Ok(mine) = win.hwnd() else { return };
    let target = HWND(previous as *mut c_void);
    // SAFETY: plain queries and one request to the shell; a stale handle is checked with `IsWindow` first.
    unsafe {
        if GetForegroundWindow().0 == mine.0 && IsWindow(Some(target)).as_bool() {
            let _ = SetForegroundWindow(target);
        }
    }
}
#[cfg(not(windows))]
fn hand_back(_win: &tauri::WebviewWindow, _previous: isize) {}

/// `WS_EX_TOOLWINDOW` keeps the island out of the taskbar and Alt+Tab for good. tao's `skip_taskbar` only hides the button, and
/// tao rewrites the extended style whenever a window flag changes, so this runs after every change.
#[cfg(windows)]
fn ensure_toolwindow(win: &tauri::WebviewWindow) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{GetWindowLongPtrW, SetWindowLongPtrW, GWL_EXSTYLE, WS_EX_TOOLWINDOW};
    let Ok(tauri_hwnd) = win.hwnd() else { return };
    // Tauri's `hwnd()` is a `windows` 0.62 type and this crate uses 0.61: same pointer, rebuilt from the raw value.
    let hwnd = HWND(tauri_hwnd.0);
    // SAFETY: plain style read and write on a window of ours.
    unsafe {
        let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
        let want = ex | WS_EX_TOOLWINDOW.0 as isize;
        if want != ex {
            SetWindowLongPtrW(hwnd, GWL_EXSTYLE, want);
        }
    }
}
#[cfg(not(windows))]
fn ensure_toolwindow(_win: &tauri::WebviewWindow) {}

// ---------------------------------------------------------------------------------------------------------------------------
// The real host and the controller thread
// ---------------------------------------------------------------------------------------------------------------------------

struct TauriHost {
    app: AppHandle,
    inbox: Inbox,
    island: IslandWindow,
    gestures_label_on: Option<bool>,
}

impl Host for TauriHost {
    fn effect(&mut self, e: Effect) {
        if let Effect::OpenLibrary { .. } = e {
            show_library(&self.app, self.inbox.clone());
        }
        emit_effect(&self.app, &e);
    }

    fn library_state(&mut self, json: &str) {
        let _ = self.app.emit_str(EVT_LIBRARY, json.to_string());
    }

    fn present(&mut self, p: &Presentation) {
        ISLAND_HAS_KEYBOARD.store(p.card_has_keyboard, Ordering::SeqCst);
        self.island.apply(p);
    }

    fn state(&mut self, json: &str) {
        let _ = self.app.emit_str(EVT_STATE, json.to_string());
        // Keeps "Disable Notch gestures" / "Enable Notch gestures" in step with the setting.
        if let (Some(on), Some(item)) = (notch_gestures_in(json), self.app.try_state::<TrayGestures>()) {
            if self.gestures_label_on != Some(on) && item.0.set_text(gestures_label(on)).is_ok() {
                self.gestures_label_on = Some(on);
            }
        }
    }
}

fn emit_effect(app: &AppHandle, e: &Effect) {
    let _ = match e {
        Effect::OpenSettings => app.emit(EVT_OPEN_SETTINGS, ()),
        Effect::OpenLibrary { item } => app.emit(EVT_OPEN_LIBRARY, *item),
        // The installer has started and is waiting for this process to end (`Net::start_installer`).
        Effect::Exit => {
            app.exit(0);
            Ok(())
        }
    };
}

fn user_home(app: &AppHandle) -> PathBuf {
    app
        .path()
        .home_dir()
        .ok()
        .or_else(|| std::env::var_os("USERPROFILE").or_else(|| std::env::var_os("HOME")).map(PathBuf::from))
        .unwrap_or_else(std::env::temp_dir)
}

fn vault_root(app: &AppHandle) -> PathBuf {
    user_home(app).join("Annote")
}

fn store_path(app: &AppHandle) -> PathBuf {
    app.path().app_data_dir().unwrap_or_else(|_| std::env::temp_dir().join("Annote")).join("settings.json")
}

#[cfg(windows)]
fn win_trasher() -> annote_core::vault::Trasher {
    Box::new(|path: &Path| {
        use std::os::windows::ffi::OsStrExt;
        use windows::Win32::UI::Shell::{
            SHFileOperationW, FO_DELETE, FOF_ALLOWUNDO, FOF_NOCONFIRMATION, FOF_NOERRORUI,
            FOF_SILENT, SHFILEOPSTRUCTW,
        };
        use windows::core::PCWSTR;

        if !path.exists() {
            return Ok(None);
        }

        // SHFileOperationW requires double-null terminated string
        let mut wide: Vec<u16> = path.as_os_str().encode_wide().collect();
        wide.push(0);
        wide.push(0);

        let mut op = SHFILEOPSTRUCTW {
            hwnd: Default::default(),
            wFunc: FO_DELETE,
            pFrom: PCWSTR::from_raw(wide.as_ptr()),
            pTo: PCWSTR::null(),
            fFlags: (FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_SILENT | FOF_NOERRORUI).0 as u16,
            fAnyOperationsAborted: Default::default(),
            hNameMappings: Default::default(),
            lpszProgressTitle: PCWSTR::null(),
        };

        let res = unsafe { SHFileOperationW(&mut op) };
        if res == 0 && !op.fAnyOperationsAborted.as_bool() {
            Ok(Some(path.to_path_buf()))
        } else {
            if path.is_dir() {
                std::fs::remove_dir_all(path)?;
            } else if path.exists() {
                std::fs::remove_file(path)?;
            }
            Ok(None)
        }
    })
}

#[cfg(not(windows))]
fn win_trasher() -> annote_core::vault::Trasher {
    Vault::removing()
}

/// Builds every service. Runs on the controller thread, because the model and core's `Vault` are not `Send`.
fn build_services(app: &AppHandle, inbox: &Inbox) -> Services {
    let clock = SystemClock;
    let mut vault = Vault::new(vault_root(app));
    vault.trasher = win_trasher();
    vault.utc_offset = clock.utc_offset();
    Services {
        vault,
        clipboard: Box::new(ClipboardWin::new()),
        front: Box::new(FrontWin::new()),
        capture: Box::new(CaptureWin::new(inbox.clone())),
        hotkeys: Box::new(HotkeyWin::new(inbox.clone())),
        system_shortcuts: Box::new(NoSystemShortcuts),
        corners: Box::new(NoCorners),
        scheduler: Box::new(TimerScheduler::new(inbox.clone())),
        store: Box::new(FileStore::open(&store_path(app))),
        clock: Box::new(clock),
        idle: Box::new(IdleWin::new()),
        pointer: Box::new(PointerWin::new(inbox.clone())),
        files: Box::new(FilesWin::new(user_home(app))),
        net: Box::new(NetWin::new(inbox.clone())),
        app_version: env!("CARGO_PKG_VERSION").to_string(),
    }
}

/// Starts the controller thread and returns the way in. Everything that is not `Send` is built inside the thread.
/// Returns the inbox and a shared size-report map (managed in app state so `island_size_report` can write to it).
pub fn spawn_controller(app: AppHandle) -> (Inbox, SizeReports) {
    let reported: SizeReports = Arc::new(RwLock::new(HashMap::new()));
    let reported_for_host = Arc::clone(&reported);
    let (tx, rx) = mpsc::channel::<Msg>();
    let inbox = tx.clone();
    let spawned = std::thread::Builder::new().name("annote-controller".into()).spawn(move || {
        let mut model = AppModel::new(build_services(&app, &inbox));
        model.start();
        let mut host = TauriHost { island: IslandWindow::new(app.clone(), inbox.clone(), reported_for_host), app, inbox, gestures_label_on: None };
        run_controller(&mut model, rx, &mut host);
    });
    if spawned.is_err() {
        eprintln!("annote: the controller thread did not start");
    }
    (tx, reported)
}

// ---------------------------------------------------------------------------------------------------------------------------
// Tauri commands (the page holds no business rules)
// ---------------------------------------------------------------------------------------------------------------------------

fn controller_gone() -> String {
    r#"{"error":"the controller is not running"}"#.to_string()
}

/// Sends one message and waits for its reply. Blocks, so never call it on the main thread.
fn ask(inbox: &Inbox, make: impl FnOnce(mpsc::Sender<String>) -> Msg) -> String {
    let (tx, rx) = mpsc::channel();
    if inbox.send(make(tx)).is_err() {
        return controller_gone();
    }
    rx.recv().unwrap_or_else(|_| controller_gone())
}

/// Async so it runs off the main thread: the controller sometimes needs the main thread (window calls) while it handles a command.
async fn ask_controller(app: AppHandle, make: impl FnOnce(mpsc::Sender<String>) -> Msg + Send + 'static) -> String {
    let Some(inbox) = app.try_state::<Inbox>().map(|s| s.inner().clone()) else { return controller_gone() };
    tauri::async_runtime::spawn_blocking(move || ask(&inbox, make)).await.unwrap_or_else(|_| controller_gone())
}

/// The JSON of a `Command` in, the new `UiState` JSON out (`{"error": ".."}` when it does not parse).
#[tauri::command]
pub async fn app_command(app: AppHandle, json: String) -> String {
    ask_controller(app, move |tx| Msg::Command(json, tx)).await
}

/// The current `UiState` JSON, changing nothing.
#[tauri::command]
pub async fn app_state(app: AppHandle) -> String {
    ask_controller(app, Msg::Snapshot).await
}

/// Called by the page with the measured logical size of its content. The controller uses this size in place of the
/// static estimate in `island_size` for the current view, so the window is resized after the page lays out.
///
/// The size is keyed by the view kind the page says it measured (`view`, the `kind` of `UiState.view` it was drawing), via
/// `Discriminant<IslandView>`, so a report for a `Card` is not applied when the view is `Panel`, even when it arrives after
/// the view changed. Without `view` (an older page) the kind is read from the live state at arrival time. The island's `last`
/// cache is not cleared here: the next `present` call from the controller re-evaluates the size and re-places the window if it changed.
#[tauri::command]
pub async fn island_size_report(app: AppHandle, width: f64, height: f64, view: Option<String>) {
    if let Some(state) = app.try_state::<SizeReports>() {
        // An explicit kind from the page wins. Otherwise read the current one from the live state JSON.
        let inbox = app.try_state::<Inbox>().map(|s| s.inner().clone());
        let view_kind: Option<Discriminant<IslandView>> = view.as_deref().and_then(known_view_kind).or_else(|| inbox.and_then(|ib| {
            let (tx, rx) = mpsc::channel::<String>();
            if ib.send(Msg::Snapshot(tx)).is_ok() {
                rx.recv().ok().and_then(|json| {
                    // Extract "kind" from the "view" object in the state JSON.
                    serde_json::from_str::<serde_json::Value>(&json)
                        .ok()
                        .and_then(|v| v.get("view")?.get("kind")?.as_str().map(view_kind_from_str))
                })
            } else {
                None
            }
        }));
        if let (Some(kind), Some(size)) = (view_kind, clamp_reported_size(width, height)) {
            if let Ok(mut map) = state.write() {
                map.insert(kind, size);
            }
        }
    }
}

/// The kind a page names, or `None` when it is not one of the nine view kinds (so a bad name never lands in the Collapsed slot).
fn known_view_kind(kind: &str) -> Option<Discriminant<IslandView>> {
    const KINDS: [&str; 9] = ["collapsed", "peek", "selecting", "card", "panel", "error", "confirm", "nudge", "undo"];
    KINDS.contains(&kind).then(|| view_kind_from_str(kind))
}

/// Maps the `kind` string from `UiState.view` to the `Discriminant<IslandView>` we key sizes by.
/// Unknown kinds are ignored (returns a discriminant that will never match a live view).
fn view_kind_from_str(kind: &str) -> Discriminant<IslandView> {
    match kind {
        "collapsed" => discriminant(&IslandView::Collapsed),
        "peek" => discriminant(&IslandView::Peek),
        "selecting" => discriminant(&IslandView::Selecting),
        "card" => discriminant(&IslandView::Card),
        "panel" => discriminant(&IslandView::Panel),
        "error" => discriminant(&IslandView::Error(crate::app::types::IslandError::Paused)),
        "confirm" => discriminant(&IslandView::Confirm(String::new())),
        "nudge" => discriminant(&IslandView::Nudge(0)),
        "undo" => discriminant(&IslandView::Undo(String::new())),
        _ => discriminant(&IslandView::Collapsed), // unknown: will only match a collapsed view, which the page never reports
    }
}

// ---------------------------------------------------------------------------------------------------------------------------
// Tray
// ---------------------------------------------------------------------------------------------------------------------------

/// Kept in managed state so the controller can re-title the item when the setting changes.
pub struct TrayGestures(pub MenuItem<tauri::Wry>);

/// The item says what choosing it does.
fn gestures_label(gestures_on: bool) -> &'static str {
    if gestures_on {
        words::MENU_GESTURES_OFF
    } else {
        words::MENU_GESTURES_ON
    }
}

fn notch_gestures_in(state_json: &str) -> Option<bool> {
    serde_json::from_str::<serde_json::Value>(state_json).ok()?.get("notchGestures")?.as_bool()
}

fn gestures_command(on: bool) -> String {
    serde_json::json!({ "type": "setNotchGestures", "on": on }).to_string()
}

fn tray_image(app: &AppHandle) -> Image<'static> {
    match app.default_window_icon() {
        Some(i) => i.clone().to_owned(),
        None => Image::new_owned([0x0f, 0x62, 0xfe, 0xff].repeat(16 * 16), 16, 16),
    }
}

/// Needs a reply from the controller, so it runs on a helper thread: a menu handler runs on the main thread.
fn on_helper_thread(job: impl FnOnce() + Send + 'static) {
    if std::thread::Builder::new().name("annote-tray".into()).spawn(job).is_err() {
        eprintln!("annote: a tray helper thread did not start");
    }
}

fn toggle_gestures(inbox: Inbox) {
    on_helper_thread(move || {
        let current = notch_gestures_in(&ask(&inbox, Msg::Snapshot)).unwrap_or(true);
        ask(&inbox, |tx| Msg::Command(gestures_command(!current), tx));
    });
}

/// The model owns whether the Library is open, so the tray asks it: it opens the frame, then the host shows the window.
fn open_library_from_tray(inbox: &Inbox) {
    let inbox = inbox.clone();
    on_helper_thread(move || {
        ask(&inbox, |tx| Msg::Library(r#"{"area":"frame","op":"open","item":null}"#.to_string(), tx));
    });
}

/// Quitting never happens while the island has the keyboard.
fn quit(app: &AppHandle, inbox: &Inbox) {
    if !quit_allowed(ISLAND_HAS_KEYBOARD.load(Ordering::SeqCst)) {
        return;
    }
    let _ = inbox.send(Msg::Quit);
    app.exit(0);
}

/// Open Annote (the Library), Settings, a Notch gestures toggle, Quit. The order of the Mac menu (`MenuBar.swift`).
/// Left click on the icon opens the Library, right click shows the menu.
pub fn install_tray(app: &AppHandle, inbox: Inbox) -> tauri::Result<()> {
    let open = MenuItem::with_id(app, MENU_ID_OPEN, words::MENU_OPEN, true, None::<&str>)?;
    let settings = MenuItem::with_id(app, MENU_ID_SETTINGS, words::MENU_SETTINGS, true, None::<&str>)?;
    let gestures = MenuItem::with_id(app, MENU_ID_GESTURES, gestures_label(true), true, None::<&str>)?;
    let quit_item = MenuItem::with_id(app, MENU_ID_QUIT, words::MENU_QUIT, true, None::<&str>)?;
    let (sep_a, sep_b) = (PredefinedMenuItem::separator(app)?, PredefinedMenuItem::separator(app)?);
    let menu = Menu::with_items(app, &[&open, &settings, &sep_a, &gestures, &sep_b, &quit_item])?;

    let menu_inbox = inbox.clone();
    TrayIconBuilder::with_id(TRAY_ID)
        .icon(tray_image(app))
        .tooltip(words::APP_NAME)
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_menu_event(move |app, ev| match ev.id().as_ref() {
            MENU_ID_OPEN => open_library_from_tray(&menu_inbox),
            MENU_ID_SETTINGS => emit_effect(app, &Effect::OpenSettings),
            MENU_ID_GESTURES => toggle_gestures(menu_inbox.clone()),
            MENU_ID_QUIT => quit(app, &menu_inbox),
            _ => {}
        })
        .on_tray_icon_event(move |tray, ev| {
            if let TrayIconEvent::Click { button: MouseButton::Left, button_state: MouseButtonState::Up, .. } = ev {
                if let Some(inbox) = tray.app_handle().try_state::<Inbox>() {
                    open_library_from_tray(inbox.inner());
                }
            }
        })
        .build(app)?;

    app.manage(TrayGestures(gestures.clone()));
    // The controller may have published its first state before the item existed: set the title from the current one.
    on_helper_thread(move || {
        if let Some(on) = notch_gestures_in(&ask(&inbox, Msg::Snapshot)) {
            let _ = gestures.set_text(gestures_label(on));
        }
    });
    Ok(())
}

// ---------------------------------------------------------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use std::sync::mpsc::RecvTimeoutError;

    use super::*;
    use crate::app::api::Command;

    use crate::app::fakes::Rig;
    use crate::proto::island::pill_rect;

    fn temp_dir() -> PathBuf {
        std::env::temp_dir().join(format!("annote-store-{}", random_hex(12)))
    }

    // ---- FileStore ----

    #[test]
    fn file_store_round_trips_values_across_a_reopen() {
        let dir = temp_dir();
        let path = dir.join("settings.json");
        let mut s = FileStore::open(&path);
        s.set("hotkey", "{\"key\":\"A\"}");
        s.set_bool("paused", true);
        let again = FileStore::open(&path);
        assert_eq!(again.get("hotkey").as_deref(), Some("{\"key\":\"A\"}"));
        assert_eq!(again.get_bool("paused"), Some(true));
        assert_eq!(again.get("missing"), None);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn file_store_remove_is_written_and_a_second_remove_changes_nothing() {
        let dir = temp_dir();
        let path = dir.join("settings.json");
        let mut s = FileStore::open(&path);
        s.set("a", "1");
        s.set("b", "2");
        s.remove("a");
        s.remove("a");
        let again = FileStore::open(&path);
        assert_eq!(again.get("a"), None);
        assert_eq!(again.get("b").as_deref(), Some("2"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn file_store_writes_atomically_and_leaves_no_temporary_file() {
        let dir = temp_dir();
        let path = dir.join("nested").join("settings.json");
        let mut s = FileStore::open(&path);
        for i in 0..5 {
            s.set("n", &i.to_string());
        }
        let names: Vec<String> =
            std::fs::read_dir(path.parent().unwrap()).unwrap().map(|e| e.unwrap().file_name().to_string_lossy().into_owned()).collect();
        assert_eq!(names, vec!["settings.json".to_string()], "only the real file is left behind");
        let text = std::fs::read_to_string(&path).unwrap();
        assert!(serde_json::from_str::<BTreeMap<String, String>>(&text).is_ok(), "the file is whole JSON");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn file_store_treats_a_missing_file_as_empty() {
        let s = FileStore::open(&temp_dir().join("never-written.json"));
        assert_eq!(s.get("anything"), None);
    }

    #[test]
    fn file_store_treats_a_corrupt_file_as_empty_and_replaces_it_on_the_next_set() {
        let dir = temp_dir();
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("settings.json");
        std::fs::write(&path, "{ this is not json").unwrap();
        let mut s = FileStore::open(&path);
        assert_eq!(s.get("hotkey"), None);
        s.set("hotkey", "x");
        assert_eq!(FileStore::open(&path).get("hotkey").as_deref(), Some("x"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn file_store_treats_json_of_the_wrong_shape_as_empty() {
        let dir = temp_dir();
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("settings.json");
        std::fs::write(&path, "[1, 2, 3]").unwrap();
        assert_eq!(FileStore::open(&path).get("1"), None);
        let _ = std::fs::remove_dir_all(&dir);
    }

    // ---- Clock ----

    #[test]
    fn system_clock_now_is_unix_seconds() {
        let now = SystemClock.now();
        assert!(now > 1_700_000_000, "after November 2023");
    }

    #[test]
    fn utc_offset_is_the_local_calendar_minus_the_utc_calendar() {
        let civil = |year, month, day, hour, minute, second| Civil { year, month, day, hour, minute, second };
        // India, +5:30.
        assert_eq!(utc_offset_between(civil(2024, 1, 1, 5, 30, 0), civil(2024, 1, 1, 0, 0, 0)), 19_800);
        // Across midnight and a month end: +5:30 again.
        assert_eq!(utc_offset_between(civil(2024, 3, 1, 0, 30, 0), civil(2024, 2, 29, 19, 0, 0)), 19_800);
        // Behind UTC, across the new year.
        assert_eq!(utc_offset_between(civil(2023, 12, 31, 19, 0, 0), civil(2024, 1, 1, 0, 0, 0)), -18_000);
        // The two reads were a second apart.
        assert_eq!(utc_offset_between(civil(2024, 6, 1, 12, 0, 1), civil(2024, 6, 1, 10, 0, 0)), 7200);
        assert_eq!(utc_offset_between(civil(2024, 6, 1, 12, 0, 0), civil(2024, 6, 1, 10, 0, 0)), 7200);
    }

    #[test]
    fn civil_seconds_matches_known_unix_times() {
        assert_eq!(Civil { year: 1970, month: 1, day: 1, hour: 0, minute: 0, second: 0 }.seconds(), 0);
        assert_eq!(Civil { year: 2000, month: 3, day: 1, hour: 0, minute: 0, second: 0 }.seconds(), 951_868_800);
        assert_eq!(Civil { year: 2024, month: 2, day: 29, hour: 12, minute: 0, second: 0 }.seconds(), 1_709_208_000);
    }

    // ---- TimerScheduler ----

    fn scheduler() -> (TimerScheduler, Receiver<Msg>) {
        let (tx, rx) = mpsc::channel();
        (TimerScheduler::new(tx), rx)
    }

    fn timer_of(m: Msg) -> Timer {
        match m {
            Msg::Event(Event::Timer(t)) => t,
            other => panic!("expected a timer event, got {other:?}"),
        }
    }

    #[test]
    fn a_timer_fires_once_with_its_own_name() {
        let (mut s, rx) = scheduler();
        s.after(0.03, Timer::Toast);
        let first = rx.recv_timeout(Duration::from_secs(2)).expect("the timer fired");
        assert_eq!(timer_of(first), Timer::Toast);
        assert_eq!(rx.recv_timeout(Duration::from_millis(200)).err(), Some(RecvTimeoutError::Timeout), "one shot only");
    }

    #[test]
    fn after_on_a_pending_timer_replaces_it() {
        let (mut s, rx) = scheduler();
        s.after(0.05, Timer::Idle);
        s.after(0.35, Timer::Idle);
        assert_eq!(rx.recv_timeout(Duration::from_millis(200)).err(), Some(RecvTimeoutError::Timeout), "the first deadline is gone");
        assert_eq!(timer_of(rx.recv_timeout(Duration::from_secs(2)).expect("the second deadline fires")), Timer::Idle);
        assert_eq!(rx.recv_timeout(Duration::from_millis(200)).err(), Some(RecvTimeoutError::Timeout), "and only once");
    }

    #[test]
    fn cancel_removes_a_pending_timer() {
        let (mut s, rx) = scheduler();
        s.after(0.05, Timer::Error);
        s.cancel(Timer::Error);
        assert_eq!(rx.recv_timeout(Duration::from_millis(300)).err(), Some(RecvTimeoutError::Timeout));
    }

    #[test]
    fn cancelling_one_timer_leaves_the_others() {
        let (mut s, rx) = scheduler();
        s.after(0.05, Timer::Error);
        s.after(0.05, Timer::Nudge);
        s.cancel(Timer::Error);
        assert_eq!(timer_of(rx.recv_timeout(Duration::from_secs(2)).unwrap()), Timer::Nudge);
        assert_eq!(rx.recv_timeout(Duration::from_millis(200)).err(), Some(RecvTimeoutError::Timeout));
    }

    #[test]
    fn timers_fire_in_deadline_order() {
        let (mut s, rx) = scheduler();
        s.after(0.15, Timer::Nudge);
        s.after(0.02, Timer::CardStatus);
        assert_eq!(timer_of(rx.recv_timeout(Duration::from_secs(2)).unwrap()), Timer::CardStatus);
        assert_eq!(timer_of(rx.recv_timeout(Duration::from_secs(2)).unwrap()), Timer::Nudge);
    }

    #[test]
    fn a_negative_or_not_a_number_delay_fires_at_once() {
        let (mut s, rx) = scheduler();
        s.after(-5.0, Timer::Toast);
        s.after(f64::NAN, Timer::Idle);
        let mut got = vec![timer_of(rx.recv_timeout(Duration::from_secs(2)).unwrap()), timer_of(rx.recv_timeout(Duration::from_secs(2)).unwrap())];
        got.sort_by_key(|t| format!("{t:?}"));
        assert_eq!(got, vec![Timer::Idle, Timer::Toast]);
    }

    #[test]
    fn dropping_the_scheduler_stops_its_timers() {
        let (mut s, rx) = scheduler();
        s.after(0.05, Timer::Toast);
        drop(s);
        assert!(rx.recv_timeout(Duration::from_millis(300)).is_err(), "nothing fires after the drop");
    }

    // ---- the controller loop ----

    #[derive(Default)]
    struct RecHost {
        effects: Vec<Effect>,
        presented: Vec<Presentation>,
        states: Vec<String>,
    }
    impl Host for RecHost {
        fn effect(&mut self, e: Effect) {
            self.effects.push(e);
        }
        fn present(&mut self, p: &Presentation) {
            self.presented.push(p.clone());
        }
        fn state(&mut self, json: &str) {
            self.states.push(json.to_string());
        }
    }

    fn run_with(rig: &mut Rig, msgs: Vec<Msg>) -> RecHost {
        let (tx, rx) = mpsc::channel();
        for m in msgs {
            tx.send(m).unwrap();
        }
        let mut host = RecHost::default();
        run_controller(&mut rig.model, rx, &mut host);
        host
    }

    #[test]
    fn the_loop_publishes_the_first_state_before_any_message() {
        let mut rig = Rig::new();
        let host = run_with(&mut rig, vec![Msg::Quit]);
        assert_eq!(host.states.len(), 1);
        assert_eq!(host.presented.len(), 1);
        assert_eq!(host.states[0], rig.model.state_json());
        rig.cleanup();
    }

    #[test]
    fn quit_ends_the_loop_and_nothing_after_it_is_handled() {
        let mut rig = Rig::new();
        let (reply, answered) = mpsc::channel();
        let host = run_with(&mut rig, vec![Msg::Quit, Msg::Snapshot(reply)]);
        assert!(answered.try_recv().is_err(), "a snapshot behind Quit gets no reply");
        assert_eq!(host.states.len(), 1);
        rig.cleanup();
    }

    #[test]
    fn the_loop_ends_when_every_sender_is_gone() {
        let mut rig = Rig::new();
        let (tx, rx) = mpsc::channel::<Msg>();
        drop(tx);
        let mut host = RecHost::default();
        run_controller(&mut rig.model, rx, &mut host);
        assert_eq!(host.states.len(), 1);
        rig.cleanup();
    }

    #[test]
    fn a_command_is_answered_with_the_new_state_and_the_state_is_published() {
        let mut rig = Rig::new();
        let (reply, answered) = mpsc::channel();
        let json = r#"{"type":"setNotchGestures","on":false}"#.to_string();
        let host = run_with(&mut rig, vec![Msg::Command(json, reply), Msg::Quit]);
        let answer = answered.try_recv().expect("the command was answered");
        assert_eq!(notch_gestures_in(&answer), Some(false));
        assert_eq!(host.states.len(), 2, "first state, then the changed one");
        assert_eq!(host.states.last().unwrap(), &answer);
        rig.cleanup();
    }

    #[test]
    fn a_command_that_does_not_parse_gets_an_error_and_publishes_nothing() {
        let mut rig = Rig::new();
        let (reply, answered) = mpsc::channel();
        let host = run_with(&mut rig, vec![Msg::Command("not json".into(), reply), Msg::Quit]);
        let answer = answered.try_recv().unwrap();
        assert!(serde_json::from_str::<serde_json::Value>(&answer).unwrap().get("error").is_some());
        assert_eq!(host.states.len(), 1);
        rig.cleanup();
    }

    #[test]
    fn a_snapshot_replies_with_the_state_and_changes_nothing() {
        let mut rig = Rig::new();
        let (reply, answered) = mpsc::channel();
        let host = run_with(&mut rig, vec![Msg::Snapshot(reply), Msg::Quit]);
        assert_eq!(answered.try_recv().unwrap(), rig.model.state_json());
        assert_eq!(host.states.len(), 1, "an unchanged state is not published again");
        rig.cleanup();
    }

    #[test]
    fn the_same_state_is_published_once_however_many_messages_arrive() {
        let mut rig = Rig::new();
        let (a, _ra) = mpsc::channel();
        let (b, _rb) = mpsc::channel();
        let host = run_with(
            &mut rig,
            vec![Msg::Snapshot(a), Msg::Event(Event::ScreenChanged { notch: false }), Msg::Snapshot(b), Msg::Quit],
        );
        assert_eq!(host.states.len(), 1);
        assert_eq!(host.presented.len(), 4, "the host hears the presentation after every message and ignores repeats itself");
        rig.cleanup();
    }

    #[test]
    fn an_opened_panel_reaches_the_host_as_state_and_presentation() {
        let mut rig = Rig::new();
        let (reply, _answered) = mpsc::channel();
        let json = r#"{"type":"openPanel","tab":"timeline"}"#.to_string();
        let host = run_with(&mut rig, vec![Msg::Command(json, reply), Msg::Quit]);
        assert_eq!(host.presented.last().unwrap().view, IslandView::Panel);
        assert!(host.states.last().unwrap().contains(r#""kind":"panel""#));
        rig.cleanup();
    }

    #[test]
    fn effects_are_drained_once_and_in_order() {
        let mut rig = Rig::new();
        rig.model.push_effect(Effect::OpenSettings);
        rig.model.push_effect(Effect::OpenLibrary { item: Some(3) });
        let (reply, _answered) = mpsc::channel();
        let host = run_with(&mut rig, vec![Msg::Snapshot(reply), Msg::Quit]);
        assert_eq!(host.effects, vec![Effect::OpenSettings, Effect::OpenLibrary { item: Some(3) }]);
        assert!(rig.model.take_effects().is_empty());
        rig.cleanup();
    }

    #[test]
    fn a_timer_event_posted_by_the_scheduler_is_handled_like_any_event() {
        let mut rig = Rig::new();
        let host = run_with(&mut rig, vec![Msg::Event(Event::Timer(Timer::Toast)), Msg::Quit]);
        assert_eq!(host.presented.len(), 2);
        rig.cleanup();
    }

    // ---- island placement ----

    #[test]
    fn the_collapsed_island_is_the_prototype_pill() {
        let monitor = Rect::new(0, 0, 1920, 1080);
        for dpi in [96, 144, 192] {
            assert_eq!(island_rect(monitor, dpi, island_size(&IslandView::Collapsed)), pill_rect(monitor, dpi));
        }
    }

    #[test]
    fn the_island_sits_at_the_top_centre_of_a_monitor_left_of_the_primary() {
        let monitor = Rect::new(-2560, 0, 0, 1440);
        let r = island_rect(monitor, 144, island_size(&IslandView::Card));
        assert_eq!(r.width(), 660);
        assert_eq!(r.left, -2560 + (2560 - 660) / 2);
        assert_eq!(r.top, 0);
    }

    #[test]
    fn every_view_has_a_window_size_and_the_card_and_panel_are_bigger_than_the_pill() {
        let views = [
            IslandView::Collapsed,
            IslandView::Peek,
            IslandView::Selecting,
            IslandView::Card,
            IslandView::Panel,
            IslandView::Error(crate::app::types::IslandError::Paused),
            IslandView::Confirm("Saved".into()),
            IslandView::Nudge(5),
            IslandView::Undo("Deleted".into()),
        ];
        for v in &views {
            let (w, h) = island_size(v);
            assert!(w > 0.0 && h > 0.0, "{v:?}");
        }
        assert!(island_size(&IslandView::Card).0 > PILL_WIDTH_LOGICAL);
        assert!(island_size(&IslandView::Panel).1 > island_size(&IslandView::Card).1 - 1.0);
    }

    #[test]
    fn the_keyboard_is_taken_only_when_it_turns_true_and_given_back_only_when_it_turns_false() {
        assert_eq!(keyboard_move(false, true), Some(KeyboardMove::Take));
        assert_eq!(keyboard_move(true, false), Some(KeyboardMove::Give));
        assert_eq!(keyboard_move(false, false), None);
        assert_eq!(keyboard_move(true, true), None);
    }

    // ---- tray ----

    #[test]
    fn quit_is_refused_while_the_island_has_the_keyboard() {
        assert!(!quit_allowed(true));
        assert!(quit_allowed(false));
    }

    #[test]
    fn the_gestures_item_says_what_choosing_it_does() {
        assert_eq!(gestures_label(true), words::MENU_GESTURES_OFF);
        assert_eq!(gestures_label(false), words::MENU_GESTURES_ON);
    }

    #[test]
    fn the_gestures_toggle_sends_a_command_the_model_understands() {
        let c: Command = serde_json::from_str(&gestures_command(false)).unwrap();
        assert_eq!(c, Command::SetNotchGestures { on: false });
    }

    #[test]
    fn the_setting_is_read_from_the_state_json() {
        assert_eq!(notch_gestures_in(r#"{"notchGestures":true}"#), Some(true));
        assert_eq!(notch_gestures_in(r#"{"other":1}"#), None);
        assert_eq!(notch_gestures_in("nope"), None);
    }

    // ---- island_size_report: clamping ----

    #[test]
    fn clamp_keeps_values_within_bounds() {
        assert_eq!(clamp_reported_size(440.0, 330.0), Some((440.0, 330.0)));
        assert_eq!(clamp_reported_size(500.0, 430.0), Some((500.0, 430.0)));
    }

    #[test]
    fn clamp_raises_values_between_zero_and_one() {
        assert_eq!(clamp_reported_size(0.5, 50.0), Some((1.0, 50.0)));
        assert_eq!(clamp_reported_size(50.0, 0.25), Some((50.0, 1.0)));
    }

    #[test]
    fn clamp_ignores_zero_and_negative_sizes() {
        assert_eq!(clamp_reported_size(0.0, 50.0), None);
        assert_eq!(clamp_reported_size(50.0, 0.0), None);
        assert_eq!(clamp_reported_size(-10.0, -10.0), None);
    }

    #[test]
    fn known_view_kind_rejects_unknown_names() {
        assert_eq!(known_view_kind("card"), Some(discriminant(&IslandView::Card)));
        assert_eq!(known_view_kind("nonsense"), None);
        assert_eq!(known_view_kind(""), None);
    }

    #[test]
    fn clamp_caps_values_above_900() {
        assert_eq!(clamp_reported_size(1000.0, 500.0), Some((900.0, 500.0)));
        assert_eq!(clamp_reported_size(500.0, 1000.0), Some((500.0, 900.0)));
        assert_eq!(clamp_reported_size(2000.0, 2000.0), Some((900.0, 900.0)));
    }

    #[test]
    fn clamp_rejects_non_finite_values() {
        assert_eq!(clamp_reported_size(f64::NAN, 100.0), None);
        assert_eq!(clamp_reported_size(100.0, f64::NAN), None);
        assert_eq!(clamp_reported_size(f64::INFINITY, 100.0), None);
        assert_eq!(clamp_reported_size(100.0, f64::NEG_INFINITY), None);
    }

    // ---- island_size_report: keying by view kind ----

    #[test]
    fn reported_size_is_keyed_by_view_discriminant_not_view_value() {
        // Two different Error variants must share the same discriminant slot.
        let d1 = discriminant(&IslandView::Error(crate::app::types::IslandError::Paused));
        let d2 = discriminant(&IslandView::Error(crate::app::types::IslandError::SaveFailed));
        assert_eq!(d1, d2, "both are Error variants: same discriminant");

        // Card and Panel must be different slots.
        let dc = discriminant(&IslandView::Card);
        let dp = discriminant(&IslandView::Panel);
        assert_ne!(dc, dp, "Card and Panel have different discriminants");
    }

    #[test]
    fn view_kind_from_str_round_trips_all_known_kinds() {
        let pairs: &[(&str, IslandView)] = &[
            ("collapsed", IslandView::Collapsed),
            ("peek", IslandView::Peek),
            ("selecting", IslandView::Selecting),
            ("card", IslandView::Card),
            ("panel", IslandView::Panel),
            ("error", IslandView::Error(crate::app::types::IslandError::Paused)),
            ("confirm", IslandView::Confirm(String::new())),
            ("nudge", IslandView::Nudge(0)),
            ("undo", IslandView::Undo(String::new())),
        ];
        for (kind_str, view) in pairs {
            assert_eq!(view_kind_from_str(kind_str), discriminant(view), "kind_str={kind_str}");
        }
    }

    // ---- island_size_report: fallback to estimate ----

    #[test]
    fn island_size_falls_back_to_estimate_when_no_report_is_stored() {
        let reported: SizeReports = Arc::new(RwLock::new(HashMap::new()));
        // No entry for Card: should return the static estimate.
        let key = discriminant(&IslandView::Card);
        let stored = reported.read().unwrap().get(&key).copied().and_then(|(w, h)| clamp_reported_size(w, h));
        let size = stored.unwrap_or_else(|| island_size(&IslandView::Card));
        assert_eq!(size, island_size(&IslandView::Card));
    }

    #[test]
    fn island_size_uses_reported_size_when_present_and_in_bounds() {
        let reported: SizeReports = Arc::new(RwLock::new(HashMap::new()));
        let key = discriminant(&IslandView::Card);
        reported.write().unwrap().insert(key, (350.0, 280.0));
        let stored = reported.read().unwrap().get(&key).copied().and_then(|(w, h)| clamp_reported_size(w, h));
        let size = stored.unwrap_or_else(|| island_size(&IslandView::Card));
        assert_eq!(size, (350.0, 280.0));
    }

    #[test]
    fn reported_size_for_card_does_not_affect_panel_lookup() {
        let reported: SizeReports = Arc::new(RwLock::new(HashMap::new()));
        // Store a report under Card.
        reported.write().unwrap().insert(discriminant(&IslandView::Card), (350.0, 280.0));
        // Looking up Panel should still use the estimate.
        let key = discriminant(&IslandView::Panel);
        let stored = reported.read().unwrap().get(&key).copied().and_then(|(w, h)| clamp_reported_size(w, h));
        let size = stored.unwrap_or_else(|| island_size(&IslandView::Panel));
        assert_eq!(size, island_size(&IslandView::Panel));
    }
}
