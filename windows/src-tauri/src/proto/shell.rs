//! Prototype: shell. The tray icon, the taskbar button, start with Windows, and one instance only.
//! Mac equivalents: the menu bar item (`Sources/AnnoteApp/App/MenuBar.swift`: Open Annote, Settings, Quit Annote), the Dock icon while
//! Library or Settings is open, a login item, and a second launch of the app.
//!
//! Steps (no argument syntax):
//! - `tray`, `tray_events`, `tray_remove`: create the icon, report the clicks and menu picks received so far, remove it.
//! - `taskbar_button`, `taskbar_button_check`, `taskbar_button_close`: open a normal probe window, read what the shell will do with every
//!   window of this app, close the probe.
//! - `autostart` (write, read, check, delete, restore: leaves nothing behind), `autostart_on` (leaves it ON), `autostart_off`,
//!   `autostart_read`.
//! - `single_instance` (named mutex twice, then holds the product mutex and a message-only window so a second launch can reach this one),
//!   `single_instance_release`.
//!
//! The Tauri command that calls `run` is synchronous and runs on the main thread. `WebviewWindowBuilder::build` deadlocks there on Windows
//! (Tauri's own warning), so the probe window is built on a thread of its own and the step does not wait for it: `taskbar_button_check` reads
//! the result a moment later.
//!
//! Everything that is not a Win32 or Tauri call is a plain function at the top, with tests that run on any host.

use super::Report;
#[cfg(windows)]
use super::Outcome;

pub const STEPS: &[&str] = &[
    "tray",
    "tray_events",
    "tray_remove",
    "taskbar_button",
    "taskbar_button_check",
    "taskbar_button_close",
    "autostart",
    "autostart_on",
    "autostart_off",
    "autostart_read",
    "single_instance",
    "single_instance_release",
];

// ---------------------------------------------------------------------------------------------------------------------------
// Pure logic
// ---------------------------------------------------------------------------------------------------------------------------

/// The registry value name under `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`.
pub const AUTOSTART_VALUE: &str = "Annote";
/// The argument a start-with-Windows launch carries, so the app starts in the tray with no window.
pub const AUTOSTART_ARG: &str = "--hidden";
pub const TRAY_ID: &str = "annote-proto";
pub const PROBE_LABEL: &str = "proto-taskbar-probe";
/// Tray menu text. The Mac menu's own words (`Words.menuOpen`, `menuSettings`, `menuQuit`).
pub const MENU_OPEN: &str = "Open Annote";
pub const MENU_SETTINGS: &str = "Settings";
pub const MENU_QUIT: &str = "Quit Annote";
/// A proposal for the first-run or Settings line, in plain words. Windows has no API to pin a tray icon for the person.
pub const PIN_HINT: &str = "Annote is in the tray. If you can't see it, click the arrow next to the clock and drag the Annote icon out.";

/// What lib.rs needs so the app keeps running in the tray when the last window closes. Read from tauri 2.13.1 `src/app.rs` and
/// `tauri-runtime-wry` 2.14: closing the last window sends `ExitRequested { code: None }`, `app.exit(n)` sends `ExitRequested { code: Some(n) }`.
pub const KEEP_ALIVE_SNIPPET: &str = r#"tauri::Builder::default()
    // ... plugins, handlers, setup (create the tray here) ...
    .build(tauri::generate_context!())
    .expect("error while building Annote")
    .run(|_app, event| {
        if let tauri::RunEvent::ExitRequested { code, api, .. } = event {
            // `None`: the last window closed. Stay in the tray. `Some(_)`: app.exit(..) was called (Quit in the tray menu): let it go.
            if code.is_none() {
                api.prevent_exit();
            }
        }
    });"#;

/// The quoted command a Run value holds: `"C:\path with spaces\annote-windows.exe" --hidden`. The quotes matter: an unquoted path with a
/// space in it is cut at the first space by the shell.
pub fn run_command(exe: &str) -> String {
    format!("\"{exe}\" {AUTOSTART_ARG}")
}

/// A Run value into `(program path, arguments)`. A quoted path may hold spaces. An unquoted value is cut at the first space, which is what
/// the shell does. None for an empty value or an unterminated quote.
pub fn parse_run_command(s: &str) -> Option<(String, Vec<String>)> {
    let s = s.trim();
    if s.is_empty() {
        return None;
    }
    let (path, rest) = if let Some(after) = s.strip_prefix('"') {
        let end = after.find('"')?;
        (after[..end].to_string(), &after[end + 1..])
    } else {
        match s.split_once(' ') {
            Some((p, r)) => (p.to_string(), r),
            None => (s.to_string(), ""),
        }
    };
    Some((path, rest.split_whitespace().map(str::to_string).collect()))
}

/// The file name of a Windows path (either slash).
pub fn file_name_of(path: &str) -> &str {
    path.rsplit(['\\', '/']).next().unwrap_or(path)
}

/// Two Windows paths are the same file, ignoring case and slash direction. Not a real path resolver (no `..`, no 8.3 names).
pub fn same_path(a: &str, b: &str) -> bool {
    let n = |s: &str| s.trim().replace('/', "\\").to_ascii_lowercase();
    n(a) == n(b)
}

/// What `HKCU\...\Explorer\StartupApproved\Run` says about an entry. The value is 12 bytes: a flag byte, three zero bytes, and a FILETIME
/// of the moment it was turned off (zero when on).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Approved {
    /// No StartupApproved value for the name. Windows treats that as enabled.
    Missing,
    Enabled,
    /// The person turned it off in Settings > Apps > Startup or in Task Manager. The Run value is still there but Windows does not launch it.
    DisabledByUser,
}

/// ASSUMED, not documented by Microsoft, from what Settings and Task Manager are seen to write: an even first byte (`02`, `06`) is enabled
/// and an odd one (`03`) is disabled. Needs a check on both Windows versions (checklist 3.6).
pub fn startup_approved(value: Option<&[u8]>) -> Approved {
    match value.and_then(|v| v.first()) {
        None => Approved::Missing,
        Some(b) if b % 2 == 0 => Approved::Enabled,
        Some(_) => Approved::DisabledByUser,
    }
}

/// A kernel object name in the per-session namespace. A name may hold no backslash after the prefix. `Local\` (not `Global\`) so two
/// people signed in on one PC through fast user switching can each run their own Annote.
pub fn mutex_name(suffix: &str) -> String {
    let clean: String = suffix.chars().map(|c| if c.is_ascii_alphanumeric() || c == '.' || c == '-' { c } else { '_' }).collect();
    format!("Local\\Annote.SingleInstance.{clean}")
}

/// What the taskbar does with one top-level window, from Microsoft's documentation of the extended styles: a visible, unowned window gets a
/// button unless it is a tool window or `WS_EX_NOACTIVATE` (no button "by default"), and `WS_EX_APPWINDOW` forces one.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct WindowFlags {
    pub visible: bool,
    pub has_owner: bool,
    pub tool_window: bool,
    pub app_window: bool,
    pub no_activate: bool,
}

pub fn expects_taskbar_button(f: &WindowFlags) -> bool {
    f.visible && (f.app_window || (!f.has_owner && !f.tool_window && !f.no_activate))
}

/// Extended style bits (`WS_EX_*`), so the flags can be built from a number.
pub const WS_EX_TOOLWINDOW_BIT: u32 = 0x0000_0080;
pub const WS_EX_APPWINDOW_BIT: u32 = 0x0004_0000;
pub const WS_EX_NOACTIVATE_BIT: u32 = 0x0800_0000;

pub fn flags_from_ex_style(ex: u32, visible: bool, has_owner: bool) -> WindowFlags {
    WindowFlags {
        visible,
        has_owner,
        tool_window: ex & WS_EX_TOOLWINDOW_BIT != 0,
        app_window: ex & WS_EX_APPWINDOW_BIT != 0,
        no_activate: ex & WS_EX_NOACTIVATE_BIT != 0,
    }
}

/// The clicks and menu picks the tray reported, as counts plus the last few lines with the time since the icon was created.
#[derive(Clone, Debug, Default)]
pub struct EventLog {
    pub counts: std::collections::BTreeMap<String, u32>,
    pub lines: Vec<String>,
}

impl EventLog {
    pub const KEEP_LINES: usize = 40;
    /// Moves the pointer over the icon, which can fire dozens of events a second. They are counted, never listed.
    pub fn is_noise(kind: &str) -> bool {
        matches!(kind, "move" | "enter" | "leave")
    }
    pub fn record(&mut self, at_ms: u64, kind: &str) {
        *self.counts.entry(kind.to_string()).or_insert(0) += 1;
        if !Self::is_noise(kind) {
            self.lines.push(format!("t={at_ms} ms {kind}"));
            if self.lines.len() > Self::KEEP_LINES {
                self.lines.remove(0);
            }
        }
    }
    pub fn count(&self, kind: &str) -> u32 {
        self.counts.get(kind).copied().unwrap_or(0)
    }
}

// ---------------------------------------------------------------------------------------------------------------------------
// Windows
// ---------------------------------------------------------------------------------------------------------------------------

pub fn run(app: &tauri::AppHandle, step: &str) -> Report {
    #[cfg(windows)]
    {
        win::run(app, step)
    }
    #[cfg(not(windows))]
    {
        let _ = app;
        Report::skipped_not_windows("shell", step)
    }
}

/// Registry helpers. `dictation` uses them too.
#[cfg(windows)]
pub mod reg {
    use windows::core::{PCWSTR, PWSTR};
    use windows::Win32::Foundation::{ERROR_NO_MORE_ITEMS, ERROR_SUCCESS};
    use windows::Win32::System::Registry::{
        RegCloseKey, RegDeleteValueW, RegEnumKeyExW, RegOpenKeyExW, RegQueryValueExW, RegSetValueExW, HKEY, KEY_READ, KEY_SET_VALUE,
        REG_BINARY, REG_DWORD, REG_EXPAND_SZ, REG_SAM_FLAGS, REG_SZ, REG_VALUE_TYPE,
    };

    pub fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }

    /// An open key. Closed on drop.
    pub struct Key(HKEY);

    impl Drop for Key {
        fn drop(&mut self) {
            // SAFETY: the key was opened by `open` and is closed once.
            let _ = unsafe { RegCloseKey(self.0) };
        }
    }

    /// `Err` holds the Win32 error code (2 = not found, 5 = access denied).
    pub fn open(root: HKEY, sub: &str, access: REG_SAM_FLAGS) -> Result<Key, u32> {
        let w = wide(sub);
        let mut h = HKEY::default();
        // SAFETY: `w` is NUL terminated and outlives the call; `h` is a local out value.
        let e = unsafe { RegOpenKeyExW(root, PCWSTR(w.as_ptr()), Some(0), access, &mut h) };
        if e == ERROR_SUCCESS {
            Ok(Key(h))
        } else {
            Err(e.0)
        }
    }

    pub fn open_read(root: HKEY, sub: &str) -> Result<Key, u32> {
        open(root, sub, KEY_READ)
    }

    pub fn open_write(root: HKEY, sub: &str) -> Result<Key, u32> {
        open(root, sub, KEY_SET_VALUE)
    }

    fn query(key: &Key, name: &str) -> Option<(REG_VALUE_TYPE, Vec<u8>)> {
        let n = wide(name);
        let mut ty = REG_VALUE_TYPE(0);
        let mut len = 0u32;
        // SAFETY: first call asks only for the size; second fills a buffer of that size. `n` is NUL terminated.
        unsafe {
            if RegQueryValueExW(key.0, PCWSTR(n.as_ptr()), None, Some(&mut ty), None, Some(&mut len)) != ERROR_SUCCESS {
                return None;
            }
            let mut buf = vec![0u8; len as usize];
            if RegQueryValueExW(key.0, PCWSTR(n.as_ptr()), None, Some(&mut ty), Some(buf.as_mut_ptr()), Some(&mut len)) != ERROR_SUCCESS {
                return None;
            }
            buf.truncate(len as usize);
            Some((ty, buf))
        }
    }

    pub fn read_string(key: &Key, name: &str) -> Option<String> {
        let (ty, buf) = query(key, name)?;
        if ty != REG_SZ && ty != REG_EXPAND_SZ {
            return None;
        }
        let units: Vec<u16> = buf.chunks(2).filter_map(|c| <[u8; 2]>::try_from(c).ok()).map(u16::from_le_bytes).take_while(|&u| u != 0).collect();
        Some(String::from_utf16_lossy(&units))
    }

    pub fn read_dword(key: &Key, name: &str) -> Option<u32> {
        let (ty, buf) = query(key, name)?;
        if ty != REG_DWORD || buf.len() < 4 {
            return None;
        }
        Some(u32::from_le_bytes([buf[0], buf[1], buf[2], buf[3]]))
    }

    pub fn read_binary(key: &Key, name: &str) -> Option<Vec<u8>> {
        let (ty, buf) = query(key, name)?;
        (ty == REG_BINARY).then_some(buf)
    }

    pub fn set_string(key: &Key, name: &str, value: &str) -> Result<(), u32> {
        let n = wide(name);
        let bytes: Vec<u8> = wide(value).iter().flat_map(|u| u.to_le_bytes()).collect();
        // SAFETY: `n` is NUL terminated; `bytes` holds the NUL terminated UTF-16 value REG_SZ expects.
        let e = unsafe { RegSetValueExW(key.0, PCWSTR(n.as_ptr()), None, REG_SZ, Some(&bytes)) };
        if e == ERROR_SUCCESS {
            Ok(())
        } else {
            Err(e.0)
        }
    }

    /// Deleting a value that is not there is not an error here.
    pub fn delete_value(key: &Key, name: &str) -> Result<(), u32> {
        let n = wide(name);
        // SAFETY: `n` is NUL terminated.
        let e = unsafe { RegDeleteValueW(key.0, PCWSTR(n.as_ptr())) };
        if e == ERROR_SUCCESS || e.0 == 2 {
            Ok(())
        } else {
            Err(e.0)
        }
    }

    pub fn subkeys(key: &Key) -> Vec<String> {
        let mut out = Vec::new();
        for i in 0..4096u32 {
            let mut buf = [0u16; 512];
            let mut len = buf.len() as u32;
            // SAFETY: `buf` holds `len` units; the optional out values are not asked for.
            let e = unsafe { RegEnumKeyExW(key.0, i, Some(PWSTR(buf.as_mut_ptr())), &mut len, None, None, None, None) };
            if e == ERROR_NO_MORE_ITEMS {
                break;
            }
            if e != ERROR_SUCCESS {
                continue;
            }
            out.push(String::from_utf16_lossy(&buf[..len as usize]));
        }
        out
    }
}

#[cfg(windows)]
mod win {
    use super::*;
    use serde_json::json;
    use std::collections::BTreeMap;
    use std::sync::atomic::{AtomicU32, Ordering};
    use std::sync::Mutex;
    use std::time::{Duration, Instant};
    use tauri::image::Image;
    use tauri::menu::{Menu, MenuItem};
    use tauri::tray::{MouseButton, MouseButtonState, TrayIcon, TrayIconBuilder, TrayIconEvent};
    use tauri::{AppHandle, Manager, WebviewUrl, WebviewWindowBuilder};
    use windows::core::{w, PCWSTR};
    use windows::Win32::Foundation::{CloseHandle, GetLastError, ERROR_ALREADY_EXISTS, HANDLE, HINSTANCE, HWND, LPARAM, LRESULT, WPARAM};
    use windows::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows::Win32::System::Registry::HKEY_CURRENT_USER;
    use windows::Win32::System::Threading::{CreateMutexW, GetCurrentProcessId, GetCurrentThreadId};
    use windows::Win32::UI::WindowsAndMessaging::{
        AllowSetForegroundWindow, CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, FindWindowExW, GetMessageW,
        GetWindow, GetWindowLongPtrW, GetWindowThreadProcessId, IsWindowVisible, PostThreadMessageW, RegisterClassExW,
        SendMessageTimeoutW, TranslateMessage, GWL_EXSTYLE, GW_OWNER, HWND_MESSAGE, MSG, SMTO_ABORTIFHUNG, WINDOW_EX_STYLE,
        WINDOW_STYLE, WM_APP, WM_QUIT, WNDCLASSEXW,
    };

    const REPORT: &str = "shell";

    fn report(step: &str, outcome: Outcome, detail: impl Into<String>, data: serde_json::Value) -> Report {
        Report::new(REPORT, step, outcome, detail).with_data(data)
    }

    fn fail(step: &str, detail: impl Into<String>) -> Report {
        Report::new(REPORT, step, Outcome::Fail, detail)
    }

    pub(super) fn run(app: &AppHandle, step: &str) -> Report {
        match step {
            "tray" => tray(app, step),
            "tray_events" => tray_events(step),
            "tray_remove" => tray_remove(app, step),
            "taskbar_button" => taskbar_button(app, step),
            "taskbar_button_check" => taskbar_button_check(app, step),
            "taskbar_button_close" => taskbar_button_close(app, step),
            "autostart" => autostart_cycle(step),
            "autostart_on" => autostart_on(step),
            "autostart_off" => autostart_off(step),
            "autostart_read" => autostart_read(step),
            "single_instance" => single_instance(step),
            "single_instance_release" => single_instance_release(step),
            _ => Report::new(REPORT, step, Outcome::Skipped, format!("No step called {step}.")),
        }
    }

    // ---- tray -----------------------------------------------------------------------------------------------------------

    struct TrayState {
        icon: Option<TrayIcon>,
        created: Option<Instant>,
        log: EventLog,
    }

    static TRAY: Mutex<TrayState> = Mutex::new(TrayState { icon: None, created: None, log: EventLog { counts: BTreeMap::new(), lines: Vec::new() } });

    fn note(kind: &str) {
        if let Ok(mut s) = TRAY.lock() {
            let at = s.created.map(|t| t.elapsed().as_millis() as u64).unwrap_or(0);
            s.log.record(at, kind);
        }
    }

    fn tray_image(app: &AppHandle) -> Image<'static> {
        match app.default_window_icon() {
            Some(i) => i.clone().to_owned(),
            None => Image::new_owned([0x0f, 0x62, 0xfe, 0xff].repeat(16 * 16), 16, 16),
        }
    }

    fn exe_path() -> Option<String> {
        std::env::current_exe().ok().map(|p| p.to_string_lossy().into_owned())
    }

    /// Windows 11 22H2 and later list every tray icon under `HKCU\Control Panel\NotifyIconSettings\<id>` with the exe path and `IsPromoted`
    /// (1 = shown next to the clock, 0 = in the overflow flyout). ASSUMED from how Settings > Personalization > Taskbar > Other system tray
    /// icons is seen to store its toggles: the layout is not documented by Microsoft. Read only. Annote never writes it.
    fn promoted_state(exe: &str) -> serde_json::Value {
        let Ok(root) = reg::open_read(HKEY_CURRENT_USER, r"Control Panel\NotifyIconSettings") else {
            return json!({ "key_present": false });
        };
        for sub in reg::subkeys(&root) {
            let Ok(k) = reg::open_read(HKEY_CURRENT_USER, &format!(r"Control Panel\NotifyIconSettings\{sub}")) else { continue };
            if reg::read_string(&k, "ExecutablePath").is_some_and(|p| same_path(&p, exe)) {
                return json!({ "key_present": true, "entry_found": true, "is_promoted": reg::read_dword(&k, "IsPromoted") });
            }
        }
        json!({ "key_present": true, "entry_found": false })
    }

    fn tray(app: &AppHandle, step: &str) -> Report {
        let started = Instant::now();
        let already = TRAY.lock().map(|s| s.icon.is_some()).unwrap_or(false);
        if !already {
            let built = (|| -> Result<TrayIcon, String> {
                let open = MenuItem::with_id(app, "open_library", MENU_OPEN, true, None::<&str>).map_err(|e| e.to_string())?;
                let settings = MenuItem::with_id(app, "settings", MENU_SETTINGS, true, None::<&str>).map_err(|e| e.to_string())?;
                let quit = MenuItem::with_id(app, "quit", MENU_QUIT, true, None::<&str>).map_err(|e| e.to_string())?;
                let menu = Menu::with_items(app, &[&open, &settings, &quit]).map_err(|e| e.to_string())?;
                TrayIconBuilder::with_id(TRAY_ID)
                    .icon(tray_image(app))
                    .tooltip("Annote")
                    .menu(&menu)
                    // Left click is ours to handle. Right click shows the menu (Tauri's default for the right button).
                    .show_menu_on_left_click(false)
                    .on_menu_event(|_app, ev| note(&format!("menu:{}", ev.id().as_ref())))
                    .on_tray_icon_event(|_tray, ev| match ev {
                        TrayIconEvent::Click { button, button_state, .. } => {
                            let b = match button {
                                MouseButton::Left => "left",
                                MouseButton::Right => "right",
                                MouseButton::Middle => "middle",
                            };
                            let s = if button_state == MouseButtonState::Up { "up" } else { "down" };
                            note(&format!("click:{b}:{s}"));
                        }
                        TrayIconEvent::DoubleClick { button, .. } => note(&format!("double_click:{button:?}").to_lowercase()),
                        TrayIconEvent::Enter { .. } => note("enter"),
                        TrayIconEvent::Move { .. } => note("move"),
                        TrayIconEvent::Leave { .. } => note("leave"),
                        _ => {}
                    })
                    .build(app)
                    .map_err(|e| e.to_string())
            })();
            match built {
                Ok(icon) => {
                    if let Ok(mut s) = TRAY.lock() {
                        s.icon = Some(icon);
                        s.created = Some(Instant::now());
                        s.log = EventLog::default();
                    }
                }
                Err(e) => return fail(step, format!("The tray icon was not created: {e}")),
            }
        }
        // The shell needs a moment to place a new icon before it can say where it is.
        std::thread::sleep(Duration::from_millis(300));
        let rect = TRAY.lock().ok().and_then(|s| s.icon.as_ref().and_then(|i| i.rect().ok().flatten()));
        let exe = exe_path().unwrap_or_default();
        let data = json!({
            "ms": started.elapsed().as_secs_f64() * 1000.0,
            "created_now": !already,
            "menu": [MENU_OPEN, MENU_SETTINGS, MENU_QUIT],
            "rect_found": rect.is_some(),
            "rect": rect.map(|r| serde_json::to_value(r).unwrap_or_default()),
            "win11_pinned_state": promoted_state(&exe),
            "pin_hint_proposal": PIN_HINT,
            "left_click_events": "Tauri reports Click twice per click (Down, then Up) and DoubleClick after the second. Act on Click Left Up only.",
        });
        report(
            step,
            Outcome::Manual,
            "Tray icon is up. MANUAL: find it, left click it, right click it and pick each item, then run tray_events (checklist 2).",
            data,
        )
    }

    fn tray_events(step: &str) -> Report {
        let Ok(s) = TRAY.lock() else { return fail(step, "The event log is not readable.") };
        if s.icon.is_none() {
            return Report::new(REPORT, step, Outcome::Skipped, "No tray icon yet. Run tray first.");
        }
        let left_up = s.log.count("click:left:up");
        let menu: u32 = s.log.counts.iter().filter(|(k, _)| k.starts_with("menu:")).map(|(_, v)| *v).sum();
        let data = json!({
            "counts": s.log.counts, "last_events": s.log.lines,
            "note": "Quit Annote only records here. The prototype does not exit.",
        });
        if left_up > 0 && menu > 0 {
            report(step, Outcome::Pass, format!("Seen: {left_up} left click(s) and {menu} menu pick(s)."), data)
        } else {
            report(step, Outcome::Manual, "Not everything seen yet. Left click the icon once and pick one menu item, then run this again.", data)
        }
    }

    fn tray_remove(app: &AppHandle, step: &str) -> Report {
        let removed = app.remove_tray_by_id(TRAY_ID);
        if let Ok(mut s) = TRAY.lock() {
            s.icon = None;
            s.created = None;
        }
        let was_there = removed.is_some();
        drop(removed);
        report(
            step,
            Outcome::Pass,
            if was_there { "Tray icon removed. MANUAL: it should be gone from the tray at once, not after a mouse-over." } else { "There was no tray icon." },
            json!({ "was_there": was_there }),
        )
    }

    // ---- taskbar button -------------------------------------------------------------------------------------------------

    static PROBE_ERROR: Mutex<Option<String>> = Mutex::new(None);

    fn taskbar_button(app: &AppHandle, step: &str) -> Report {
        if app.get_webview_window(PROBE_LABEL).is_some() {
            return report(step, Outcome::Manual, "The probe window is already open. Run taskbar_button_check.", json!({}));
        }
        if let Ok(mut e) = PROBE_ERROR.lock() {
            *e = None;
        }
        let app2 = app.clone();
        std::thread::spawn(move || {
            let result = (|| -> Result<(), String> {
                let url = tauri::Url::parse("about:blank").map_err(|e| e.to_string())?;
                WebviewWindowBuilder::new(&app2, PROBE_LABEL, WebviewUrl::External(url))
                    .title("Annote taskbar probe")
                    .inner_size(360.0, 160.0)
                    .skip_taskbar(false)
                    .build()
                    .map(|_| ())
                    .map_err(|e| e.to_string())
            })();
            if let (Err(e), Ok(mut slot)) = (result, PROBE_ERROR.lock()) {
                *slot = Some(e);
            }
        });
        report(
            step,
            Outcome::Manual,
            "Opening a normal window on its own thread (building it here would deadlock on Windows). Wait a second, then run taskbar_button_check.",
            json!({ "label": PROBE_LABEL, "skip_taskbar": false }),
        )
    }

    fn window_flags(hwnd: HWND) -> WindowFlags {
        // SAFETY: plain queries on a handle Tauri gave out; a destroyed handle just returns zero or an error.
        unsafe {
            let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE) as u32;
            let visible = IsWindowVisible(hwnd).as_bool();
            let has_owner = GetWindow(hwnd, GW_OWNER).map(|h| !h.0.is_null()).unwrap_or(false);
            flags_from_ex_style(ex, visible, has_owner)
        }
    }

    fn taskbar_button_check(app: &AppHandle, step: &str) -> Report {
        let mut rows = Vec::new();
        let mut probe_expected = None;
        for (label, win) in app.webview_windows() {
            // Tauri's `hwnd()` is a `windows` 0.62 type and this crate uses 0.61: same pointer, rebuilt from the raw value.
            let Ok(tauri_hwnd) = win.hwnd() else { continue };
            let f = window_flags(HWND(tauri_hwnd.0));
            let expected = expects_taskbar_button(&f);
            if label == PROBE_LABEL {
                probe_expected = Some(expected);
            }
            rows.push(json!({
                "label": label, "visible": f.visible, "owned": f.has_owner, "ws_ex_toolwindow": f.tool_window,
                "ws_ex_appwindow": f.app_window, "ws_ex_noactivate": f.no_activate, "button_expected": expected,
            }));
        }
        let error = PROBE_ERROR.lock().ok().and_then(|e| e.clone());
        let data = json!({
            "windows": rows,
            "probe_error": error,
            "rule": "A visible, unowned window gets a taskbar button unless it has WS_EX_TOOLWINDOW or WS_EX_NOACTIVATE; WS_EX_APPWINDOW forces one (Microsoft, Extended Window Styles).",
            "tauri_skip_taskbar_true": "tao 0.38 implements skip_taskbar(true) with ITaskbarList::DeleteTab, not with WS_EX_TOOLWINDOW. It re-applies it when Explorer restarts. For the island use WS_EX_TOOLWINDOW (agent E's rule) so no button can appear.",
            "keep_alive_snippet_for_lib_rs": KEEP_ALIVE_SNIPPET,
        });
        if let Some(e) = error {
            return report(step, Outcome::Fail, format!("The probe window was not created: {e}"), data);
        }
        match probe_expected {
            None => Report::new(REPORT, step, Outcome::Skipped, "No probe window. Run taskbar_button first and wait a second.").with_data(data),
            Some(false) => report(step, Outcome::Fail, "The probe window should have a taskbar button by the documented rule, and does not.", data),
            Some(true) => report(
                step,
                Outcome::Manual,
                "By the documented rule the probe window gets a button. MANUAL: look at the taskbar. Then run taskbar_button_close and look again.",
                data,
            ),
        }
    }

    fn taskbar_button_close(app: &AppHandle, step: &str) -> Report {
        let Some(win) = app.get_webview_window(PROBE_LABEL) else {
            return Report::new(REPORT, step, Outcome::Skipped, "No probe window is open.");
        };
        if app.webview_windows().len() <= 1 {
            return Report::new(
                REPORT,
                step,
                Outcome::Skipped,
                "The probe is the only window. Closing it would end the app until lib.rs has the ExitRequested snippet (see taskbar_button_check).",
            );
        }
        match win.close() {
            Ok(()) => report(
                step,
                Outcome::Manual,
                "Probe window closed. MANUAL: its taskbar button should be gone and the app still running.",
                json!({ "windows_left": app.webview_windows().len() }),
            ),
            Err(e) => fail(step, format!("close failed: {e}")),
        }
    }

    // ---- autostart ------------------------------------------------------------------------------------------------------

    const RUN_KEY: &str = r"Software\Microsoft\Windows\CurrentVersion\Run";
    const APPROVED_KEY: &str = r"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";

    fn read_run() -> Option<String> {
        let k = reg::open_read(HKEY_CURRENT_USER, RUN_KEY).ok()?;
        reg::read_string(&k, AUTOSTART_VALUE)
    }

    fn write_run(value: &str) -> Result<(), u32> {
        let k = reg::open_write(HKEY_CURRENT_USER, RUN_KEY)?;
        reg::set_string(&k, AUTOSTART_VALUE, value)
    }

    fn delete_run() -> Result<(), u32> {
        let k = reg::open_write(HKEY_CURRENT_USER, RUN_KEY)?;
        reg::delete_value(&k, AUTOSTART_VALUE)
    }

    fn read_approved() -> (Approved, Option<usize>) {
        let bytes = reg::open_read(HKEY_CURRENT_USER, APPROVED_KEY).ok().and_then(|k| reg::read_binary(&k, AUTOSTART_VALUE));
        (startup_approved(bytes.as_deref()), bytes.map(|b| b.len()))
    }

    /// The Run value as a report, without the path (it holds the user name): only whether it is quoted, its file name and its arguments.
    fn describe_run(value: Option<&str>, exe: &str) -> serde_json::Value {
        let Some(v) = value else { return json!({ "present": false }) };
        let parsed = parse_run_command(v);
        json!({
            "present": true,
            "quoted": v.trim_start().starts_with('"'),
            "file_name": parsed.as_ref().map(|(p, _)| file_name_of(p)),
            "arguments": parsed.as_ref().map(|(_, a)| a.clone()),
            "points_at_this_exe": parsed.as_ref().is_some_and(|(p, _)| same_path(p, exe)),
        })
    }

    fn autostart_read(step: &str) -> Report {
        let exe = exe_path().unwrap_or_default();
        let run = read_run();
        let (approved, len) = read_approved();
        report(
            step,
            Outcome::Pass,
            match (run.is_some(), approved) {
                (false, _) => "Start with Windows is off (no Run value).",
                (true, Approved::DisabledByUser) => "The Run value is set but turned off in Windows (Settings > Apps > Startup). It will not start.",
                (true, _) => "The Run value is set and Windows does not hold it back.",
            },
            json!({ "run": describe_run(run.as_deref(), &exe), "startup_approved": format!("{approved:?}"), "startup_approved_bytes": len }),
        )
    }

    fn autostart_on(step: &str) -> Report {
        let Some(exe) = exe_path() else { return fail(step, "This program's own path is not known.") };
        let cmd = run_command(&exe);
        if let Err(e) = write_run(&cmd) {
            return fail(step, format!("The Run value was not written (Win32 error {e})."));
        }
        let back = read_run();
        let (approved, _) = read_approved();
        let equal = back.as_deref() == Some(cmd.as_str());
        let data = json!({ "run": describe_run(back.as_deref(), &exe), "read_back_equal": equal, "startup_approved": format!("{approved:?}") });
        if !equal {
            return report(step, Outcome::Fail, "The value read back is not what was written.", data);
        }
        report(
            step,
            Outcome::Manual,
            "Start with Windows is ON (left set). MANUAL: Task Manager > Startup apps lists Annote as Enabled; sign out and in and it starts with no window. Run autostart_off when done.",
            data,
        )
    }

    fn autostart_off(step: &str) -> Report {
        let exe = exe_path().unwrap_or_default();
        let had = read_run().is_some();
        if let Err(e) = delete_run() {
            return fail(step, format!("The Run value was not deleted (Win32 error {e})."));
        }
        let gone = read_run().is_none();
        let data = json!({ "had_value": had, "gone": gone, "run": describe_run(read_run().as_deref(), &exe) });
        if gone {
            report(step, Outcome::Pass, if had { "Start with Windows is OFF (the Run value was deleted)." } else { "Start with Windows was already off." }, data)
        } else {
            report(step, Outcome::Fail, "The value is still there after the delete.", data)
        }
    }

    /// Write, read, parse, check StartupApproved, delete, confirm gone, and put back whatever was there before.
    fn autostart_cycle(step: &str) -> Report {
        let Some(exe) = exe_path() else { return fail(step, "This program's own path is not known.") };
        let before = read_run();
        let cmd = run_command(&exe);
        let wrote = write_run(&cmd);
        let back = read_run();
        let read_equal = back.as_deref() == Some(cmd.as_str());
        let parsed_ok = back
            .as_deref()
            .and_then(parse_run_command)
            .is_some_and(|(p, a)| same_path(&p, &exe) && a == [AUTOSTART_ARG]);
        let (approved, approved_len) = read_approved();
        let deleted = delete_run();
        let gone = read_run().is_none();
        let restored = match &before {
            Some(v) => write_run(v).is_ok() && read_run().as_deref() == Some(v.as_str()),
            None => gone,
        };
        let ok = wrote.is_ok() && read_equal && parsed_ok && deleted.is_ok() && gone && restored;
        let data = json!({
            "write_ok": wrote.is_ok(), "write_error": wrote.err(), "read_back_equal": read_equal, "parsed_path_and_hidden_arg_ok": parsed_ok,
            "startup_approved_while_set": format!("{approved:?}"), "startup_approved_bytes": approved_len,
            "delete_ok": deleted.is_ok(), "gone_after_delete": gone, "value_before_was_present": before.is_some(), "restored": restored,
            "run": describe_run(back.as_deref(), &exe),
        });
        if ok {
            report(
                step,
                Outcome::Pass,
                if before.is_some() { "Write, read, parse and delete all worked. The value that was there before was put back." } else { "Write, read, parse and delete all worked. Nothing is left set." },
                data,
            )
        } else {
            report(step, Outcome::Fail, "One of write, read, parse, delete or restore did not do what it should. See the data.", data)
        }
    }

    // ---- single instance ------------------------------------------------------------------------------------------------

    /// The message a second launch sends to the first. `WM_APP + 1`.
    const MSG_SHOW: u32 = WM_APP + 1;
    const IPC_CLASS: windows::core::PCWSTR = w!("AnnoteSingleInstance");
    static PINGS: AtomicU32 = AtomicU32::new(0);

    struct Holder {
        mutex: isize,
        thread_id: u32,
        join: std::thread::JoinHandle<()>,
    }

    static HOLDER: Mutex<Option<Holder>> = Mutex::new(None);

    unsafe extern "system" fn ipc_proc(hwnd: HWND, msg: u32, wp: WPARAM, lp: LPARAM) -> LRESULT {
        if msg == MSG_SHOW {
            PINGS.fetch_add(1, Ordering::Relaxed);
            return LRESULT(42);
        }
        DefWindowProcW(hwnd, msg, wp, lp)
    }

    /// Creates a named mutex. `Ok((handle, already_existed))`.
    fn create_mutex(name: &str) -> Result<(HANDLE, bool), String> {
        let n = reg::wide(name);
        // SAFETY: `n` is NUL terminated. GetLastError is read straight after, before anything else can change it.
        unsafe {
            let h = CreateMutexW(None, false, PCWSTR(n.as_ptr())).map_err(|e| e.to_string())?;
            let exists = GetLastError() == ERROR_ALREADY_EXISTS;
            Ok((h, exists))
        }
    }

    fn close(h: HANDLE) {
        // SAFETY: the handle came from CreateMutexW and is closed once.
        let _ = unsafe { CloseHandle(h) };
    }

    /// The listener: a message-only window on its own thread with a message loop. Returns the thread id once the window exists.
    fn start_listener() -> Result<(u32, std::thread::JoinHandle<()>), String> {
        let (tx, rx) = std::sync::mpsc::channel::<Result<u32, String>>();
        let join = std::thread::spawn(move || {
            // SAFETY: the class and window belong to this thread; both are destroyed before it ends.
            unsafe {
                let module = GetModuleHandleW(None).map(|m| HINSTANCE(m.0)).unwrap_or_default();
                let class = WNDCLASSEXW {
                    cbSize: std::mem::size_of::<WNDCLASSEXW>() as u32,
                    lpfnWndProc: Some(ipc_proc),
                    hInstance: module,
                    lpszClassName: IPC_CLASS,
                    ..Default::default()
                };
                // 0 when the class is already registered by an earlier run of this step: the window can still be created.
                RegisterClassExW(&class);
                let hwnd = match CreateWindowExW(
                    WINDOW_EX_STYLE(0),
                    IPC_CLASS,
                    w!("Annote single instance"),
                    WINDOW_STYLE(0),
                    0,
                    0,
                    0,
                    0,
                    Some(HWND_MESSAGE),
                    None,
                    Some(module),
                    None,
                ) {
                    Ok(h) => h,
                    Err(e) => {
                        let _ = tx.send(Err(e.to_string()));
                        return;
                    }
                };
                let _ = tx.send(Ok(GetCurrentThreadId()));
                let mut msg = MSG::default();
                while GetMessageW(&mut msg, None, 0, 0).as_bool() {
                    let _ = TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
                let _ = DestroyWindow(hwnd);
            }
        });
        match rx.recv_timeout(Duration::from_secs(3)) {
            Ok(Ok(id)) => Ok((id, join)),
            Ok(Err(e)) => Err(e),
            Err(_) => Err("the listener thread did not start in 3 seconds".into()),
        }
    }

    fn single_instance(step: &str) -> Report {
        // 1. The in-process check: the same name twice.
        let test_name = mutex_name(&format!("ProtoTest.{}", unsafe { GetCurrentProcessId() }));
        let twice = match (create_mutex(&test_name), create_mutex(&test_name)) {
            (Ok((a, a_exists)), Ok((b, b_exists))) => {
                close(a);
                close(b);
                Ok((a_exists, b_exists))
            }
            (Err(e), _) | (_, Err(e)) => Err(e),
        };
        let (first_existed, second_existed) = match twice {
            Ok(v) => v,
            Err(e) => return fail(step, format!("CreateMutexW failed: {e}")),
        };
        let twice_ok = !first_existed && second_existed;
        let name_for_report = "Local\\Annote.SingleInstance.v1";
        let product = mutex_name("v1");
        debug_assert_eq!(product, name_for_report);

        let mut holder = HOLDER.lock().unwrap_or_else(|p| p.into_inner());
        if holder.is_some() {
            return report(
                step,
                Outcome::Manual,
                "This copy already holds the product mutex and the listener window. Start a second copy of annote-windows.exe and run this step there.",
                json!({
                    "mutex_twice_ok": twice_ok, "pings_received_so_far": PINGS.load(Ordering::Relaxed), "mutex_name": product,
                }),
            );
        }
        let (handle, exists) = match create_mutex(&product) {
            Ok(v) => v,
            Err(e) => return fail(step, format!("CreateMutexW failed for the product mutex: {e}")),
        };
        if exists {
            // A second launch. Tell the first one, and let it take the foreground.
            close(handle);
            // SAFETY: FindWindowExW and the message calls take only handles and a local out value.
            let (found, pid, allowed, reply) = unsafe {
                match FindWindowExW(Some(HWND_MESSAGE), None, IPC_CLASS, PCWSTR::null()) {
                    Ok(hwnd) => {
                        let mut pid = 0u32;
                        GetWindowThreadProcessId(hwnd, Some(&mut pid));
                        let allowed = AllowSetForegroundWindow(pid).is_ok();
                        let mut out = 0usize;
                        let r = SendMessageTimeoutW(hwnd, MSG_SHOW, WPARAM(0), LPARAM(0), SMTO_ABORTIFHUNG, 1000, Some(&mut out));
                        (true, pid, allowed, if r.0 != 0 { Some(out) } else { None })
                    }
                    Err(_) => (false, 0, false, None),
                }
            };
            let data = json!({
                "mutex_twice_ok": twice_ok, "mutex_name": product, "second_launch": true, "first_instance_window_found": found,
                "first_instance_pid_is_not_ours": found && pid != unsafe { GetCurrentProcessId() },
                "allow_set_foreground_ok": allowed, "reply_from_first": reply,
                "what_the_product_does_next": "The second launch exits. The first opens the Library on the message.",
            });
            return if twice_ok && found && reply == Some(42) {
                report(step, Outcome::Pass, "A first instance holds the mutex and answered the message. A second launch can reach it.", data)
            } else {
                report(step, Outcome::Fail, "The mutex exists, but the first instance did not answer the message.", data)
            };
        }
        // First instance: keep the mutex, open the listener window.
        match start_listener() {
            Ok((thread_id, join)) => {
                *holder = Some(Holder { mutex: handle.0 as isize, thread_id, join });
                report(
                    step,
                    Outcome::Manual,
                    "This copy now holds the product mutex and a listener window. MANUAL: start a second copy of annote-windows.exe and run this step there, then run it here again to see the ping count (checklist 4).",
                    json!({ "mutex_twice_ok": twice_ok, "mutex_name": product, "second_launch": false, "pings_received_so_far": PINGS.load(Ordering::Relaxed) }),
                )
            }
            Err(e) => {
                close(handle);
                fail(step, format!("The listener window was not created: {e}"))
            }
        }
    }

    fn single_instance_release(step: &str) -> Report {
        let taken = HOLDER.lock().unwrap_or_else(|p| p.into_inner()).take();
        let Some(h) = taken else { return Report::new(REPORT, step, Outcome::Skipped, "This copy holds nothing.") };
        // SAFETY: the thread id is the listener's own; WM_QUIT ends its message loop and it destroys its window.
        let posted = unsafe { PostThreadMessageW(h.thread_id, WM_QUIT, WPARAM(0), LPARAM(0)).is_ok() };
        let joined = h.join.join().is_ok();
        close(HANDLE(h.mutex as *mut _));
        let pings = PINGS.swap(0, Ordering::Relaxed);
        let ok = posted && joined;
        report(
            step,
            if ok { Outcome::Pass } else { Outcome::Fail },
            if ok { "Mutex and listener window released." } else { "The listener thread did not stop cleanly." },
            json!({ "pings_received": pings }),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_run_command_is_quoted_and_carries_the_hidden_argument() {
        let c = run_command(r"C:\Program Files\Annote\annote-windows.exe");
        assert_eq!(c, "\"C:\\Program Files\\Annote\\annote-windows.exe\" --hidden");
    }

    #[test]
    fn the_run_command_round_trips() {
        for exe in [r"C:\Program Files\Annote\annote-windows.exe", r"D:\a\b.exe", r"C:\Users\Ana María\AppData\Local\Annote\annote.exe"] {
            let (p, a) = parse_run_command(&run_command(exe)).unwrap();
            assert_eq!(p, exe);
            assert_eq!(a, vec!["--hidden".to_string()]);
        }
    }

    #[test]
    fn an_unquoted_value_is_cut_at_the_first_space_like_the_shell_does() {
        let (p, a) = parse_run_command(r"C:\Program Files\Annote\a.exe --hidden").unwrap();
        assert_eq!(p, r"C:\Program");
        assert_eq!(a, vec![r"Files\Annote\a.exe".to_string(), "--hidden".to_string()]);
        assert_eq!(parse_run_command(r"C:\a.exe").unwrap(), (r"C:\a.exe".to_string(), vec![]));
    }

    #[test]
    fn empty_and_broken_run_values_are_none() {
        assert!(parse_run_command("").is_none());
        assert!(parse_run_command("   ").is_none());
        assert!(parse_run_command("\"C:\\a.exe --hidden").is_none());
    }

    #[test]
    fn paths_compare_without_case_or_slash_direction() {
        assert!(same_path(r"C:\Users\A\annote.exe", "c:/users/a/ANNOTE.EXE"));
        assert!(!same_path(r"C:\a.exe", r"C:\b.exe"));
        assert_eq!(file_name_of(r"C:\x\y\z.exe"), "z.exe");
        assert_eq!(file_name_of("z.exe"), "z.exe");
        assert_eq!(file_name_of("C:/x/z.exe"), "z.exe");
    }

    #[test]
    fn startup_approved_flag_byte() {
        assert_eq!(startup_approved(None), Approved::Missing);
        assert_eq!(startup_approved(Some(&[])), Approved::Missing);
        assert_eq!(startup_approved(Some(&[0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])), Approved::Enabled);
        assert_eq!(startup_approved(Some(&[0x06, 0, 0, 0])), Approved::Enabled);
        assert_eq!(startup_approved(Some(&[0x03, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8])), Approved::DisabledByUser);
    }

    #[test]
    fn mutex_names_are_in_the_session_namespace_with_no_stray_backslash() {
        let n = mutex_name("v1");
        assert_eq!(n, "Local\\Annote.SingleInstance.v1");
        let odd = mutex_name("a\\b c/d");
        assert!(odd.starts_with("Local\\"));
        assert!(!odd["Local\\".len()..].contains('\\'));
        assert!(odd.len() < 260);
    }

    #[test]
    fn who_gets_a_taskbar_button() {
        let regular = flags_from_ex_style(0x0000_0100, true, false); // WS_EX_WINDOWEDGE only
        assert!(expects_taskbar_button(&regular));
        // The island: tool window, no activate, topmost (0x8). No button.
        let island = flags_from_ex_style(WS_EX_TOOLWINDOW_BIT | WS_EX_NOACTIVATE_BIT | 0x8, true, false);
        assert!(!expects_taskbar_button(&island));
        // A no-activate window alone: no button by default.
        assert!(!expects_taskbar_button(&flags_from_ex_style(WS_EX_NOACTIVATE_BIT, true, false)));
        // WS_EX_APPWINDOW forces one.
        assert!(expects_taskbar_button(&flags_from_ex_style(WS_EX_TOOLWINDOW_BIT | WS_EX_APPWINDOW_BIT, true, false)));
        // An owned window (a dialog) and a hidden window have none.
        assert!(!expects_taskbar_button(&flags_from_ex_style(0, true, true)));
        assert!(!expects_taskbar_button(&flags_from_ex_style(0, false, false)));
    }

    #[test]
    fn the_event_log_counts_everything_and_lists_only_what_matters() {
        let mut l = EventLog::default();
        l.record(10, "enter");
        for _ in 0..500 {
            l.record(11, "move");
        }
        l.record(20, "click:left:down");
        l.record(25, "click:left:up");
        l.record(900, "menu:quit");
        assert_eq!(l.count("move"), 500);
        assert_eq!(l.count("click:left:up"), 1);
        assert_eq!(l.count("nothing"), 0);
        assert_eq!(l.lines, vec!["t=20 ms click:left:down", "t=25 ms click:left:up", "t=900 ms menu:quit"]);
    }

    #[test]
    fn the_event_log_keeps_only_the_last_lines() {
        let mut l = EventLog::default();
        for i in 0..(EventLog::KEEP_LINES as u64 + 10) {
            l.record(i, "click:right:up");
        }
        assert_eq!(l.lines.len(), EventLog::KEEP_LINES);
        assert_eq!(l.lines[0], "t=10 ms click:right:up");
        assert_eq!(l.count("click:right:up"), EventLog::KEEP_LINES as u32 + 10);
    }

    #[test]
    fn the_menu_words_are_the_mac_menu_words() {
        assert_eq!((MENU_OPEN, MENU_SETTINGS, MENU_QUIT), ("Open Annote", "Settings", "Quit Annote"));
        assert!(PIN_HINT.split_whitespace().count() <= 30);
    }

    #[test]
    fn steps_are_unique() {
        let mut s: Vec<&str> = STEPS.to_vec();
        s.sort_unstable();
        s.dedup();
        assert_eq!(s.len(), STEPS.len());
    }

    #[test]
    fn the_keep_alive_snippet_only_prevents_the_exit_with_no_code() {
        assert!(KEEP_ALIVE_SNIPPET.contains("code.is_none()"));
        assert!(KEEP_ALIVE_SNIPPET.contains("api.prevent_exit()"));
    }
}
