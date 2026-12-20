//! Prototype: frontmost. What a save reads from the app in front: its name, its window title length, the highlighted text length and
//! the browser address. Mac equivalents: `NSWorkspace.frontmostApplication`, Accessibility `AXSelectedText`, Automation for the URL.
//!
//! Privacy: the highlighted text is never put in a report, only its length. A web address is reduced to its host. A window title is
//! reduced to its length (a title can hold a document name or a page title, and a report may be pasted into a chat). An exe path is
//! reduced to the file name.
//!
//! Step arguments: `foreground:SECONDS`, `selected_text:SECONDS`, `browser_url:SECONDS`, `bundle:SECONDS`. When Annote itself is in
//! front (the Proto Lab button was just pressed) the step waits up to SECONDS (default 5, max 60) for another app to come to the
//! front, so the owner can Alt+Tab to the app under test. It reads 150 ms after that app is in front. NOTE: the Tauri command that
//! calls `run` is not async, so the Proto Lab window is not responsive while it waits. From a terminal, `--proto frontmost
//! selected_text:20` is more comfortable.
//!
//! Everything that is not a Win32 call is a plain function at the top, with tests that run on any host.

use super::{Outcome, Report};
#[cfg(windows)]
use serde_json::json;

pub const STEPS: &[&str] = &["foreground", "selected_text", "browser_url", "bundle"];

/// The "saves in under 2 seconds" budget (AGENTS.md) leaves 500 ms for these reads. The screenshot is budgeted in `capture`.
pub const READS_BUDGET_MS: f64 = 500.0;
/// How long a step waits for another app to come to the front when Annote is in front.
pub const DEFAULT_WAIT_MS: u64 = 5_000;
pub const MAX_WAIT_MS: u64 = 60_000;
/// `GetText` is asked for at most this many UTF-16 units, so a selected 50 MB document cannot stall a save.
pub const MAX_SELECTION_UNITS: i32 = 200_000;

// ---------------------------------------------------------------------------------------------------------------------------
// Pure logic
// ---------------------------------------------------------------------------------------------------------------------------

/// `"region:1,2,3,4"` into `("region", Some("1,2,3,4"))`.
pub fn split_step(step: &str) -> (&str, Option<&str>) {
    match step.split_once(':') {
        Some((name, arg)) => (name.trim(), Some(arg.trim())),
        None => (step.trim(), None),
    }
}

/// Seconds in the step argument to milliseconds. Missing or not a number: the default. Clamped to 0..=60 s.
pub fn wait_ms_from_arg(arg: Option<&str>) -> u64 {
    match arg.and_then(|a| a.parse::<f64>().ok()) {
        Some(s) if s.is_finite() => ((s.max(0.0) * 1000.0) as u64).min(MAX_WAIT_MS),
        _ => DEFAULT_WAIT_MS,
    }
}

/// The reads (not the screenshot) fit the budget.
pub fn reads_within_budget(ms: f64) -> bool {
    ms < READS_BUDGET_MS
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Family {
    Chromium,
    Gecko,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Browser {
    pub label: &'static str,
    pub family: Family,
}

/// A browser from its exe file name. Case does not matter.
pub fn browser_from_exe(exe_name: &str) -> Option<Browser> {
    let (label, family) = match exe_name.to_ascii_lowercase().as_str() {
        "chrome.exe" => ("Chrome", Family::Chromium),
        "msedge.exe" => ("Edge", Family::Chromium),
        "brave.exe" => ("Brave", Family::Chromium),
        "vivaldi.exe" => ("Vivaldi", Family::Chromium),
        "opera.exe" => ("Opera", Family::Chromium),
        "firefox.exe" => ("Firefox", Family::Gecko),
        _ => return None,
    };
    Some(Browser { label, family })
}

/// The file name of a Windows path (`C:\Program Files\X\x.exe` gives `x.exe`). Done by hand because `std::path` on a Mac host does
/// not split on a backslash.
pub fn exe_file_name(path: &str) -> &str {
    path.rsplit(['\\', '/']).next().unwrap_or(path)
}

/// What Task Manager would call the app: the file description, else the product name, else the exe name without `.exe`.
pub fn friendly_name(description: Option<&str>, product: Option<&str>, exe_name: &str) -> String {
    let pick = |s: Option<&str>| s.map(str::trim).filter(|s| !s.is_empty()).map(str::to_string);
    pick(description)
        .or_else(|| pick(product))
        .unwrap_or_else(|| exe_name.strip_suffix(".exe").or_else(|| exe_name.strip_suffix(".EXE")).unwrap_or(exe_name).to_string())
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Elevation {
    Elevated,
    Normal,
    /// The token could not be opened. For a process in front that is usually an elevated one (a lower-integrity caller cannot open it).
    Unknown,
}

impl Elevation {
    pub fn as_str(self) -> &'static str {
        match self {
            Elevation::Elevated => "elevated",
            Elevation::Normal => "normal",
            Elevation::Unknown => "unknown",
        }
    }
}

/// UI Automation control type ids to names, for the ones this prototype meets. Anything else is `"other"`.
pub fn control_type_name(id: i32) -> &'static str {
    match id {
        50000 => "button",
        50002 => "checkbox",
        50003 => "combobox",
        50004 => "edit",
        50005 => "hyperlink",
        50020 => "text",
        50025 => "custom",
        50026 => "group",
        50030 => "document",
        50032 => "window",
        50033 => "pane",
        _ => "other",
    }
}

/// How likely an element is the address bar of a browser. 0 means no. Chromium names the edit class `OmniboxViewViews`, Firefox
/// uses the automation id `urlbar-input`. The name check ("Address and search bar") is localised, so it is the weakest.
pub fn address_bar_score(name: &str, class: &str, automation_id: &str) -> u32 {
    if class.contains("OmniboxView") || automation_id == "urlbar-input" {
        100
    } else if name.to_ascii_lowercase().contains("address") {
        60
    } else {
        0
    }
}

/// Whether a window title says the browser window is private. A hint only: the title is localised and a page can set its own.
pub fn private_window_hint(title: &str) -> bool {
    let t = title.to_ascii_lowercase();
    ["incognito", "inprivate", "private browsing", "private window"].iter().any(|m| t.contains(m))
}

/// The host of what a browser address bar holds, or None when it does not hold a web address. Chromium hides `https://` and shows
/// `example.com/path`, so a scheme is optional. Userinfo, port, path, query and fragment are dropped. Text with a space is a search.
/// A scheme-less single word (`hello`) is a search too, so a dot, `localhost` or an IP is required then.
pub fn host_from_address(text: &str) -> Option<String> {
    let t = text.trim();
    if t.is_empty() || t.chars().any(char::is_whitespace) {
        return None;
    }
    let (rest, had_scheme) = match t.split_once("://") {
        Some((scheme, rest)) => {
            let s = scheme.to_ascii_lowercase();
            if !matches!(s.as_str(), "http" | "https" | "ftp" | "ws" | "wss") {
                return None;
            }
            (rest, true)
        }
        None => {
            // `chrome:`, `about:`, `javascript:`, `mailto:` and the like have a colon but no host. `localhost:3000` has a port.
            if let Some((before, after)) = t.split_once(':') {
                let port_like = !after.is_empty() && after.chars().take_while(|c| *c != '/').all(|c| c.is_ascii_digit());
                if !port_like && !before.contains('[') && !before.is_empty() && !before.contains('.') {
                    return None;
                }
            }
            (t, false)
        }
    };
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    let authority = authority.rsplit('@').next().unwrap_or(authority);
    let host = if let Some(inner) = authority.strip_prefix('[') {
        inner.split(']').next().unwrap_or("")
    } else {
        match authority.rsplit_once(':') {
            Some((h, port)) if port.chars().all(|c| c.is_ascii_digit()) => h,
            _ => authority,
        }
    };
    let host = host.trim_end_matches('.').to_ascii_lowercase();
    if host.is_empty() {
        return None;
    }
    let ok_chars = host.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '.' | '_' | ':'));
    if !ok_chars {
        return None;
    }
    let looks_like_host = host.contains('.') || host == "localhost" || host.contains(':');
    if !had_scheme && !looks_like_host {
        return None;
    }
    Some(host)
}

// ---------------------------------------------------------------------------------------------------------------------------
// Entry point
// ---------------------------------------------------------------------------------------------------------------------------

pub fn run(_app: &tauri::AppHandle, step: &str) -> Report {
    #[cfg(windows)]
    {
        win::run(step)
    }
    #[cfg(not(windows))]
    {
        Report::skipped_not_windows("frontmost", step)
    }
}

#[allow(dead_code)]
fn report(step: &str, parts: (Outcome, String, serde_json::Value)) -> Report {
    Report::new("frontmost", step, parts.0, parts.1).with_data(parts.2)
}

#[allow(dead_code)]
fn unknown_step(step: &str) -> Report {
    Report::new("frontmost", step, Outcome::Skipped, format!("No step called {step}. Steps: {}.", STEPS.join(", ")))
}

// ---------------------------------------------------------------------------------------------------------------------------
// Windows
// ---------------------------------------------------------------------------------------------------------------------------

/// Shared with `capture.rs`: COM guard, worker thread, window facts, wait for another app to come to the front.
#[cfg(windows)]
pub(crate) mod win {
    use super::*;
    use std::ffi::c_void;
    use std::time::{Duration, Instant};
    use windows::core::{w, BOOL, PCWSTR, PWSTR};
    use windows::Win32::Foundation::{CloseHandle, HANDLE, HWND, LPARAM, RECT};
    use windows::Win32::Graphics::Dwm::{DwmGetWindowAttribute, DWMWA_CLOAKED};
    use windows::Win32::Security::{GetTokenInformation, TokenElevation, TOKEN_ELEVATION, TOKEN_QUERY};
    use windows::Win32::Storage::FileSystem::{GetFileVersionInfoSizeW, GetFileVersionInfoW, VerQueryValueW};
    use windows::Win32::System::Com::{CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_INPROC_SERVER, COINIT_MULTITHREADED};
    use windows::Win32::System::Threading::{
        GetCurrentProcessId, OpenProcess, OpenProcessToken, QueryFullProcessImageNameW, PROCESS_NAME_WIN32,
        PROCESS_QUERY_LIMITED_INFORMATION,
    };
    use windows::Win32::System::Variant::VARIANT;
    use windows::Win32::UI::Accessibility::{
        CUIAutomation8, IUIAutomation, IUIAutomationElement, IUIAutomationTextPattern, IUIAutomationTextPattern2,
        IUIAutomationValuePattern, PropertyConditionFlags, PropertyConditionFlags_IgnoreCase, PropertyConditionFlags_MatchSubstring, TreeScope_Descendants,
        UIA_AutomationIdPropertyId, UIA_ClassNamePropertyId, UIA_ControlTypePropertyId, UIA_EditControlTypeId, UIA_NamePropertyId,
        UIA_TextPattern2Id, UIA_TextPatternId, UIA_ValuePatternId,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        EnumChildWindows, EnumWindows, GetClassNameW, GetForegroundWindow, GetWindowLongPtrW, GetWindowRect, GetWindowTextLengthW,
        GetWindowTextW, GetWindowThreadProcessId, IsIconic, IsWindowVisible, GWL_EXSTYLE, WS_EX_TOOLWINDOW,
    };

    // ---- plumbing ---------------------------------------------------------------------------------------------------------

    /// COM (MTA) on this thread. Released on drop. A Tauri command runs on the main thread, which is already an STA, so every step
    /// does its work on a thread of its own (`on_thread`) where MTA can be chosen.
    pub struct Com;

    impl Com {
        pub fn init() -> Result<Com, String> {
            // S_OK and S_FALSE (already initialised on this thread, same mode) both need a CoUninitialize.
            let hr = unsafe { CoInitializeEx(None, COINIT_MULTITHREADED) };
            if hr.is_ok() {
                Ok(Com)
            } else {
                Err(format!("CoInitializeEx failed ({:#010x})", hr.0))
            }
        }
    }

    impl Drop for Com {
        fn drop(&mut self) {
            unsafe { CoUninitialize() }
        }
    }

    /// Runs `f` on a new thread and waits for it. A panic becomes an error, not a dead Proto Lab.
    pub fn on_thread<T: Send + 'static>(f: impl FnOnce() -> T + Send + 'static) -> Result<T, String> {
        std::thread::Builder::new()
            .name("annote-proto".into())
            .spawn(f)
            .map_err(|e| format!("could not start a worker thread: {e}"))?
            .join()
            .map_err(|_| "the probe panicked".to_string())
    }

    struct Handle(HANDLE);

    impl Drop for Handle {
        fn drop(&mut self) {
            unsafe {
                let _ = CloseHandle(self.0);
            }
        }
    }

    pub fn hwnd_from_raw(raw: isize) -> HWND {
        HWND(raw as *mut c_void)
    }

    pub fn own_pid() -> u32 {
        unsafe { GetCurrentProcessId() }
    }

    pub fn window_pid(hwnd: HWND) -> u32 {
        let mut pid = 0u32;
        unsafe {
            GetWindowThreadProcessId(hwnd, Some(&mut pid));
        }
        pid
    }

    pub fn to_wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }

    pub fn class_name(hwnd: HWND) -> String {
        let mut buf = [0u16; 256];
        let n = unsafe { GetClassNameW(hwnd, &mut buf) };
        String::from_utf16_lossy(&buf[..n.max(0) as usize])
    }

    pub fn title_len(hwnd: HWND) -> usize {
        unsafe { GetWindowTextLengthW(hwnd).max(0) as usize }
    }

    /// The title text. Only for local checks (the private-window hint). Never put it in a report.
    fn title_text(hwnd: HWND) -> String {
        let len = title_len(hwnd);
        if len == 0 {
            return String::new();
        }
        let mut buf = vec![0u16; len + 1];
        let n = unsafe { GetWindowTextW(hwnd, &mut buf) };
        String::from_utf16_lossy(&buf[..n.max(0) as usize])
    }

    pub fn exe_path(pid: u32) -> Option<String> {
        unsafe {
            let h = Handle(OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid).ok()?);
            let mut buf = vec![0u16; 1024];
            let mut len = buf.len() as u32;
            QueryFullProcessImageNameW(h.0, PROCESS_NAME_WIN32, PWSTR(buf.as_mut_ptr()), &mut len).ok()?;
            Some(String::from_utf16_lossy(&buf[..len as usize]))
        }
    }

    /// `(FileDescription, ProductName)` from the exe's version resource. Needs `Win32_Storage_FileSystem` (already in the feature list).
    pub fn version_strings(path: &str) -> (Option<String>, Option<String>) {
        let wide = to_wide(path);
        unsafe {
            let size = GetFileVersionInfoSizeW(PCWSTR(wide.as_ptr()), None);
            if size == 0 {
                return (None, None);
            }
            let mut buf = vec![0u8; size as usize];
            if GetFileVersionInfoW(PCWSTR(wide.as_ptr()), None, size, buf.as_mut_ptr() as *mut c_void).is_err() {
                return (None, None);
            }
            let mut p: *mut c_void = std::ptr::null_mut();
            let mut len = 0u32;
            let ok = VerQueryValueW(buf.as_ptr() as *const c_void, w!("\\VarFileInfo\\Translation"), &mut p, &mut len).as_bool();
            let (lang, code_page) = if ok && len >= 4 && !p.is_null() {
                let w = p as *const u16;
                (*w, *w.add(1))
            } else {
                (0x0409u16, 0x04b0u16)
            };
            let query = |name: &str| -> Option<String> {
                let key = to_wide(&format!("\\StringFileInfo\\{lang:04x}{code_page:04x}\\{name}"));
                let mut p: *mut c_void = std::ptr::null_mut();
                let mut len = 0u32;
                if !VerQueryValueW(buf.as_ptr() as *const c_void, PCWSTR(key.as_ptr()), &mut p, &mut len).as_bool() || p.is_null() || len == 0 {
                    return None;
                }
                let units = std::slice::from_raw_parts(p as *const u16, len as usize);
                let s = String::from_utf16_lossy(units).trim_end_matches('\0').trim().to_string();
                (!s.is_empty()).then_some(s)
            };
            (query("FileDescription"), query("ProductName"))
        }
    }

    pub fn elevation(pid: u32) -> Elevation {
        unsafe {
            let Ok(process) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) else {
                return Elevation::Unknown;
            };
            let process = Handle(process);
            let mut token = HANDLE::default();
            if OpenProcessToken(process.0, TOKEN_QUERY, &mut token).is_err() {
                return Elevation::Unknown;
            }
            let token = Handle(token);
            let mut info = TOKEN_ELEVATION::default();
            let mut returned = 0u32;
            let read = GetTokenInformation(
                token.0,
                TokenElevation,
                Some(&mut info as *mut TOKEN_ELEVATION as *mut c_void),
                std::mem::size_of::<TOKEN_ELEVATION>() as u32,
                &mut returned,
            );
            match read {
                Ok(()) if info.TokenIsElevated != 0 => Elevation::Elevated,
                Ok(()) => Elevation::Normal,
                Err(_) => Elevation::Unknown,
            }
        }
    }

    // ---- the foreground app -----------------------------------------------------------------------------------------------

    #[derive(Clone, Debug)]
    pub struct Snapshot {
        pub hwnd: isize,
        pub app_pid: u32,
        pub is_own: bool,
        pub exe_name: Option<String>,
        pub description: Option<String>,
        pub product: Option<String>,
        pub class: String,
        pub title_len: usize,
        pub private_hint: bool,
        pub elevation: Elevation,
        /// True when the top-level window belongs to `ApplicationFrameHost.exe` and the app is the child window's process.
        pub hosted_app: bool,
    }

    impl Snapshot {
        pub fn friendly(&self) -> String {
            friendly_name(self.description.as_deref(), self.product.as_deref(), self.exe_name.as_deref().unwrap_or(""))
        }
        pub fn browser(&self) -> Option<Browser> {
            self.exe_name.as_deref().and_then(browser_from_exe)
        }
    }

    struct ChildSearch {
        host_pid: u32,
        found: u32,
    }

    unsafe extern "system" fn enum_child(child: HWND, lparam: LPARAM) -> BOOL {
        let s = &mut *(lparam.0 as *mut ChildSearch);
        let pid = window_pid(child);
        if pid != 0 && pid != s.host_pid {
            s.found = pid;
            return BOOL(0);
        }
        BOOL(1)
    }

    /// UWP and some Store apps draw inside `ApplicationFrameHost.exe`. The real app is the process of a child window.
    fn resolve_app_pid(hwnd: HWND, top_pid: u32, exe_name: Option<&str>) -> (u32, bool) {
        if exe_name.is_some_and(|n| n.eq_ignore_ascii_case("ApplicationFrameHost.exe")) {
            let mut s = ChildSearch { host_pid: top_pid, found: 0 };
            unsafe {
                let _ = EnumChildWindows(Some(hwnd), Some(enum_child), LPARAM(&mut s as *mut ChildSearch as isize));
            }
            if s.found != 0 {
                return (s.found, true);
            }
        }
        (top_pid, false)
    }

    pub fn snapshot(raw: isize) -> Option<Snapshot> {
        let hwnd = hwnd_from_raw(raw);
        if raw == 0 {
            return None;
        }
        let top_pid = window_pid(hwnd);
        if top_pid == 0 {
            return None;
        }
        let top_exe = exe_path(top_pid).map(|p| exe_file_name(&p).to_string());
        let (app_pid, hosted_app) = resolve_app_pid(hwnd, top_pid, top_exe.as_deref());
        let path = if hosted_app { exe_path(app_pid) } else { exe_path(top_pid) };
        let exe_name = path.as_deref().map(|p| exe_file_name(p).to_string()).or(top_exe);
        let (description, product) = path.as_deref().map(version_strings).unwrap_or((None, None));
        let title = title_text(hwnd);
        Some(Snapshot {
            hwnd: raw,
            app_pid,
            is_own: top_pid == own_pid(),
            exe_name,
            description,
            product,
            class: class_name(hwnd),
            title_len: title.chars().count(),
            private_hint: private_window_hint(&title),
            elevation: elevation(app_pid),
            hosted_app,
        })
    }

    /// Waits up to `max_ms` for a window that is not Annote's to be in front. Returns `(hwnd, is_other_app, waited_ms)`. Reads 150 ms
    /// after it came to the front so focus has settled. Polls `GetForegroundWindow` only, never the clipboard, and only during a
    /// prototype step.
    pub fn wait_for_other_foreground(max_ms: u64) -> (isize, bool, u64) {
        let start = Instant::now();
        let me = own_pid();
        loop {
            let fg = unsafe { GetForegroundWindow() };
            let other = !fg.0.is_null() && window_pid(fg) != me;
            if other {
                if start.elapsed().as_millis() as u64 > 0 {
                    std::thread::sleep(Duration::from_millis(150));
                }
                let again = unsafe { GetForegroundWindow() };
                return (again.0 as isize, !again.0.is_null() && window_pid(again) != me, start.elapsed().as_millis() as u64);
            }
            if start.elapsed() >= Duration::from_millis(max_ms) {
                return (fg.0 as isize, false, start.elapsed().as_millis() as u64);
            }
            std::thread::sleep(Duration::from_millis(50));
        }
    }

    // ---- window to capture when Annote is in front ----------------------------------------------------------------------

    /// Facts about one top-level window, enough to decide whether it is the app behind Annote.
    pub struct Candidate<'a> {
        pub visible: bool,
        pub minimized: bool,
        pub own: bool,
        pub title_len: usize,
        pub tool_window: bool,
        pub cloaked: bool,
        pub class: &'a str,
        pub width: i32,
        pub height: i32,
    }

    pub fn eligible(c: &Candidate) -> bool {
        super::eligible_for_capture(
            c.visible, c.minimized, c.own, c.title_len, c.tool_window, c.cloaked, c.class, c.width, c.height,
        )
    }

    unsafe extern "system" fn enum_top(hwnd: HWND, lparam: LPARAM) -> BOOL {
        let slot = &mut *(lparam.0 as *mut Option<isize>);
        let class = class_name(hwnd);
        let mut rect = RECT::default();
        let _ = GetWindowRect(hwnd, &mut rect);
        let mut cloaked = 0u32;
        let _ = DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &mut cloaked as *mut u32 as *mut c_void, 4);
        let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
        let c = Candidate {
            visible: IsWindowVisible(hwnd).as_bool(),
            minimized: IsIconic(hwnd).as_bool(),
            own: window_pid(hwnd) == own_pid(),
            title_len: title_len(hwnd),
            tool_window: ex & (WS_EX_TOOLWINDOW.0 as isize) != 0,
            cloaked: cloaked != 0,
            class: &class,
            width: rect.right - rect.left,
            height: rect.bottom - rect.top,
        };
        if eligible(&c) {
            *slot = Some(hwnd.0 as isize);
            return BOOL(0);
        }
        BOOL(1)
    }

    /// The topmost ordinary window that is not Annote's (EnumWindows runs in Z order). The stand-in for "the app that was in front
    /// before Annote's own window took the click".
    pub fn first_other_window_in_z_order() -> Option<isize> {
        let mut slot: Option<isize> = None;
        unsafe {
            let _ = EnumWindows(Some(enum_top), LPARAM(&mut slot as *mut Option<isize> as isize));
        }
        slot
    }

    // ---- UI Automation ----------------------------------------------------------------------------------------------------

    fn make_uia() -> Result<IUIAutomation, String> {
        unsafe {
            CoCreateInstance::<_, IUIAutomation>(&CUIAutomation8, None::<&windows::core::IUnknown>, CLSCTX_INPROC_SERVER)
                .map_err(|e| format!("could not start UI Automation: {e}"))
        }
    }

    type Parts = (Outcome, String, serde_json::Value);

    fn elapsed_ms(t: Instant) -> f64 {
        (t.elapsed().as_secs_f64() * 1000.0 * 10.0).round() / 10.0
    }

    /// Length of the highlighted text of the element that has the keyboard, or of one of its three parents (Chromium puts the text
    /// pattern on the document, not on the inner element that has focus).
    fn read_selection(uia: &IUIAutomation, app_pid: u32) -> Parts {
        let t0 = Instant::now();
        let mut attempts = 0u32;
        loop {
            attempts += 1;
            unsafe {
                let focused = match uia.GetFocusedElement() {
                    Ok(e) => e,
                    Err(e) => {
                        return (Outcome::Fail, format!("UI Automation reports no focused element ({e})."), json!({ "attempts": attempts }));
                    }
                };
                let focused_type = control_type_name(focused.CurrentControlType().map(|t| t.0).unwrap_or(0));
                let focused_class = focused.CurrentClassName().map(|b| b.to_string()).unwrap_or_default();
                let same_process = focused.CurrentProcessId().map(|p| p as u32 == app_pid).unwrap_or(false);
                let walker = uia.ControlViewWalker().ok();
                let mut el: IUIAutomationElement = focused.clone();
                for depth in 0..=3u32 {
                    if el.CurrentIsPassword().map(|b| b.as_bool()).unwrap_or(false) {
                        return (
                            Outcome::Manual,
                            "The focused field is a password field. It is skipped on purpose and nothing was read.".to_string(),
                            json!({ "password_field": true, "attempts": attempts }),
                        );
                    }
                    if let Ok(pattern) = el.GetCurrentPatternAs::<IUIAutomationTextPattern>(UIA_TextPatternId) {
                        let has_text2 = el.GetCurrentPatternAs::<IUIAutomationTextPattern2>(UIA_TextPattern2Id).is_ok();
                        let has_value = el.GetCurrentPatternAs::<IUIAutomationValuePattern>(UIA_ValuePatternId).is_ok();
                        let mut units = 0usize;
                        let mut ranges_n = 0i32;
                        if let Ok(ranges) = pattern.GetSelection() {
                            ranges_n = ranges.Length().unwrap_or(0);
                            for i in 0..ranges_n {
                                if let Ok(range) = ranges.GetElement(i) {
                                    if let Ok(text) = range.GetText(MAX_SELECTION_UNITS) {
                                        units += text.len();
                                    }
                                }
                            }
                        }
                        let data = json!({
                            "pattern": "TextPattern", "has_text_pattern2": has_text2, "has_value_pattern": has_value,
                            "found_on": if depth == 0 { "focused element" } else { "parent of the focused element" }, "parent_depth": depth,
                            "control_type": control_type_name(el.CurrentControlType().map(|t| t.0).unwrap_or(0)),
                            "class": el.CurrentClassName().map(|b| b.to_string()).unwrap_or_default(),
                            "focused_control_type": focused_type, "focused_class": focused_class, "same_process": same_process,
                            "selection_ranges": ranges_n, "selected_len": units, "capped": units >= MAX_SELECTION_UNITS as usize,
                            "attempts": attempts, "ms": elapsed_ms(t0),
                        });
                        return if units > 0 {
                            (Outcome::Pass, format!("TextPattern answered: {units} UTF-16 units highlighted (text not shown)."), data)
                        } else {
                            (
                                Outcome::Manual,
                                "TextPattern answered with an empty selection. Highlight text in the app and run it again.".to_string(),
                                data,
                            )
                        };
                    }
                    match walker.as_ref().and_then(|w| w.GetParentElement(&el).ok()) {
                        Some(parent) => el = parent,
                        None => break,
                    }
                }
                if attempts >= 2 {
                    let has_value = focused.GetCurrentPatternAs::<IUIAutomationValuePattern>(UIA_ValuePatternId).is_ok();
                    return (
                        Outcome::Manual,
                        "No TextPattern on the focused element or its three parents. This app needs the clipboard fallback (Ctrl+C, read, restore)."
                            .to_string(),
                        json!({
                            "pattern": "none", "focused_control_type": focused_type, "focused_class": focused_class,
                            "has_value_pattern": has_value, "same_process": same_process, "attempts": attempts, "ms": elapsed_ms(t0),
                            "note": "A ValuePattern holds the whole field, not the highlighted part, so it is not a fallback for the selection.",
                        }),
                    );
                }
            }
            // Chromium builds its accessibility tree on the first UI Automation call. One more try after a short wait.
            std::thread::sleep(Duration::from_millis(150));
        }
    }

    /// The host of the foreground browser's address bar.
    fn read_browser_url(uia: &IUIAutomation, snap: &Snapshot, browser: Browser) -> Parts {
        let t0 = Instant::now();
        unsafe {
            let root = match uia.ElementFromHandle(hwnd_from_raw(snap.hwnd)) {
                Ok(r) => r,
                Err(e) => return (Outcome::Fail, format!("UI Automation could not open the browser window ({e})."), json!({})),
            };
            let by_class = uia.CreatePropertyCondition(UIA_ClassNamePropertyId, &VARIANT::from("OmniboxViewViews"));
            let by_id = uia.CreatePropertyCondition(UIA_AutomationIdPropertyId, &VARIANT::from("urlbar-input"));
            let by_name = uia
                .CreatePropertyConditionEx(
                    UIA_NamePropertyId,
                    &VARIANT::from("address"),
                    PropertyConditionFlags(PropertyConditionFlags_MatchSubstring.0 | PropertyConditionFlags_IgnoreCase.0),
                )
                .and_then(|n| uia.CreatePropertyCondition(UIA_ControlTypePropertyId, &VARIANT::from(UIA_EditControlTypeId.0)).and_then(|c| uia.CreateAndCondition(&c, &n)));
            let tries: Vec<(&str, windows::core::Result<_>)> = match browser.family {
                Family::Chromium => vec![("class OmniboxViewViews", by_class), ("name contains \"address\"", by_name)],
                Family::Gecko => vec![("automation id urlbar-input", by_id), ("name contains \"address\"", by_name)],
            };
            let mut tried = Vec::new();
            for (how, cond) in tries {
                let Ok(cond) = cond else { continue };
                let t = Instant::now();
                let found = root.FindFirst(TreeScope_Descendants, &cond);
                tried.push(json!({ "how": how, "ms": elapsed_ms(t), "found": found.is_ok() }));
                let Ok(bar) = found else { continue };
                let class = bar.CurrentClassName().map(|b| b.to_string()).unwrap_or_default();
                let name = bar.CurrentName().map(|b| b.to_string()).unwrap_or_default();
                let id = bar.CurrentAutomationId().map(|b| b.to_string()).unwrap_or_default();
                let score = address_bar_score(&name, &class, &id);
                let value = bar
                    .GetCurrentPatternAs::<IUIAutomationValuePattern>(UIA_ValuePatternId)
                    .and_then(|p| p.CurrentValue())
                    .map(|b| b.to_string());
                let Ok(value) = value else {
                    return (
                        Outcome::Fail,
                        "The address bar was found but it has no readable value.".to_string(),
                        json!({ "browser": browser.label, "found_via": how, "score": score, "tried": tried }),
                    );
                };
                let host = host_from_address(&value);
                let data = json!({
                    "browser": browser.label, "found_via": how, "score": score, "bar_class": class, "bar_automation_id": id,
                    "value_len": value.chars().count(), "host": host, "private_hint": snap.private_hint, "tried": tried, "ms": elapsed_ms(t0),
                });
                return match host {
                    Some(h) => (Outcome::Pass, format!("{} address bar read, host {h}.", browser.label), data),
                    None => (
                        Outcome::Manual,
                        format!("{} address bar read, but it holds no web address (typing, a new tab, or an internal page).", browser.label),
                        data,
                    ),
                };
            }
            (
                Outcome::Fail,
                format!(
                    "No address bar found in {}. It is hidden in full screen, in an app window (a PWA) and in kiosk mode, so no URL is read there.",
                    browser.label
                ),
                json!({ "browser": browser.label, "tried": tried, "private_hint": snap.private_hint, "ms": elapsed_ms(t0) }),
            )
        }
    }

    // ---- steps ------------------------------------------------------------------------------------------------------------

    fn snapshot_json(s: &Snapshot) -> serde_json::Value {
        json!({
            "exe_name": s.exe_name, "friendly_name": s.friendly(), "file_description": s.description, "product_name": s.product,
            "pid": s.app_pid, "window_class": s.class, "title_len": s.title_len, "title_empty": s.title_len == 0,
            "is_annote": s.is_own, "elevation": s.elevation.as_str(), "hosted_by_application_frame_host": s.hosted_app,
            "browser": s.browser().map(|b| b.label), "private_hint": s.private_hint,
        })
    }

    fn step_foreground(snap: Option<&Snapshot>, waited_ms: u64, is_other: bool) -> Parts {
        let Some(s) = snap else {
            return (Outcome::Fail, "GetForegroundWindow returned no window.".to_string(), json!({ "waited_ms": waited_ms }));
        };
        let mut data = snapshot_json(s);
        data["waited_ms"] = json!(waited_ms);
        if !is_other {
            return (
                Outcome::Manual,
                "Annote itself is in front, so there is no other app to read. Bring another app forward within the wait and run it again."
                    .to_string(),
                data,
            );
        }
        if s.exe_name.is_none() {
            return (Outcome::Fail, "The process of the front window could not be opened to read its exe.".to_string(), data);
        }
        let mut detail = format!(
            "Front app: {} ({}), window title of {} characters (text not shown), {}.",
            s.friendly(),
            s.exe_name.as_deref().unwrap_or("?"),
            s.title_len,
            s.elevation.as_str()
        );
        if s.elevation != Elevation::Normal {
            detail.push_str(" UI Automation from a normal process cannot read an elevated one (UIPI), so highlighted text and URL will fail there.");
        }
        (Outcome::Pass, detail, data)
    }

    fn with_front(wait_ms: u64, f: impl FnOnce(&IUIAutomation, &Snapshot, u64) -> Parts) -> Parts {
        let _com = match Com::init() {
            Ok(c) => c,
            Err(e) => return (Outcome::Fail, e, json!({})),
        };
        let (raw, other, waited) = wait_for_other_foreground(wait_ms);
        let snap = match snapshot(raw) {
            Some(s) if other => s,
            Some(s) => {
                return (
                    Outcome::Manual,
                    format!("No other app came to the front within {} s. Annote is in front.", wait_ms / 1000),
                    json!({ "waited_ms": waited, "is_annote": s.is_own }),
                )
            }
            None => return (Outcome::Fail, "GetForegroundWindow returned no window.".to_string(), json!({ "waited_ms": waited })),
        };
        let uia = match make_uia() {
            Ok(u) => u,
            Err(e) => return (Outcome::Fail, e, snapshot_json(&snap)),
        };
        f(&uia, &snap, waited)
    }

    pub fn run(step: &str) -> Report {
        let (name, arg) = split_step(step);
        let wait_ms = wait_ms_from_arg(arg);
        let result = match name {
            "foreground" => on_thread(move || {
                let _com = Com::init();
                let (raw, other, waited) = wait_for_other_foreground(wait_ms);
                step_foreground(snapshot(raw).as_ref(), waited, other)
            }),
            "selected_text" => on_thread(move || {
                with_front(wait_ms, |uia, snap, waited| {
                    let (o, d, mut v) = read_selection(uia, snap.app_pid);
                    v["app"] = snapshot_json(snap);
                    v["waited_ms"] = json!(waited);
                    (o, d, v)
                })
            }),
            "browser_url" => on_thread(move || {
                with_front(wait_ms, |uia, snap, waited| match snap.browser() {
                    Some(b) => {
                        let (o, d, mut v) = read_browser_url(uia, snap, b);
                        v["waited_ms"] = json!(waited);
                        (o, d, v)
                    }
                    None => (
                        Outcome::Skipped,
                        "The front app is not a known browser (Chrome, Edge, Firefox, Brave, Vivaldi, Opera).".to_string(),
                        snapshot_json(snap),
                    ),
                })
            }),
            "bundle" => on_thread(move || {
                with_front(wait_ms, |uia, snap, waited| {
                    // The clock starts here: the wait for the person to switch app is not part of a save.
                    let t0 = Instant::now();
                    let snap2 = snapshot(snap.hwnd).unwrap_or_else(|| snap.clone());
                    let (fo, _, fv) = step_foreground(Some(&snap2), 0, true);
                    let (so, sd, sv) = read_selection(uia, snap2.app_pid);
                    let url = snap2.browser().map(|b| read_browser_url(uia, &snap2, b));
                    let total = elapsed_ms(t0);
                    let ok = fo != Outcome::Fail && reads_within_budget(total);
                    let url_part = match &url {
                        Some((o, d, _)) => format!("url {:?}: {d}", o),
                        None => "url: not a browser".to_string(),
                    };
                    let detail = format!(
                        "A save would read: app {}, selection {:?} ({}), {}. Total {total} ms for the reads, budget {} ms.",
                        snap2.friendly(),
                        so,
                        sd,
                        url_part,
                        READS_BUDGET_MS as u32
                    );
                    let data = json!({
                        "total_ms": total, "budget_ms": READS_BUDGET_MS, "within_budget": reads_within_budget(total), "waited_ms": waited,
                        "foreground": fv,
                        "selected_text": { "outcome": format!("{:?}", so).to_lowercase(), "data": sv },
                        "browser_url": url.map(|(o, _, v)| json!({ "outcome": format!("{:?}", o).to_lowercase(), "data": v })),
                    });
                    (if ok { Outcome::Pass } else { Outcome::Fail }, detail, data)
                })
            }),
            _ => return unknown_step(step),
        };
        match result {
            Ok(parts) => report(step, parts),
            Err(e) => Report::new("frontmost", step, Outcome::Fail, e),
        }
    }
}

/// Pure rule for `win::eligible`, kept outside `cfg(windows)` so it has a test on every host.
#[allow(clippy::too_many_arguments)]
pub fn eligible_for_capture(
    visible: bool,
    minimized: bool,
    own: bool,
    title_len: usize,
    tool_window: bool,
    cloaked: bool,
    class: &str,
    width: i32,
    height: i32,
) -> bool {
    const SHELL_CLASSES: [&str; 4] = ["Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd"];
    visible
        && !minimized
        && !own
        && title_len > 0
        && !tool_window
        && !cloaked
        && !SHELL_CLASSES.contains(&class)
        && width >= 100
        && height >= 100
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn step_arguments_split_on_the_first_colon() {
        assert_eq!(split_step("region"), ("region", None));
        assert_eq!(split_step("region:1,2,3,4"), ("region", Some("1,2,3,4")));
        assert_eq!(split_step(" selected_text : 12 "), ("selected_text", Some("12")));
    }

    #[test]
    fn wait_comes_from_seconds_and_is_clamped() {
        assert_eq!(wait_ms_from_arg(None), 5_000);
        assert_eq!(wait_ms_from_arg(Some("2")), 2_000);
        assert_eq!(wait_ms_from_arg(Some("0")), 0);
        assert_eq!(wait_ms_from_arg(Some("0.5")), 500);
        assert_eq!(wait_ms_from_arg(Some("999")), MAX_WAIT_MS);
        assert_eq!(wait_ms_from_arg(Some("-3")), 0);
        assert_eq!(wait_ms_from_arg(Some("abc")), 5_000);
    }

    #[test]
    fn reads_budget_is_500_ms_exclusive() {
        assert!(reads_within_budget(499.9));
        assert!(!reads_within_budget(500.0));
    }

    #[test]
    fn browsers_are_found_by_exe_name() {
        assert_eq!(browser_from_exe("chrome.exe").unwrap().family, Family::Chromium);
        assert_eq!(browser_from_exe("MSEdge.exe").unwrap().label, "Edge");
        assert_eq!(browser_from_exe("firefox.exe").unwrap().family, Family::Gecko);
        assert_eq!(browser_from_exe("brave.exe").unwrap().label, "Brave");
        assert!(browser_from_exe("notepad.exe").is_none());
    }

    #[test]
    fn exe_name_comes_from_a_windows_path() {
        assert_eq!(exe_file_name(r"C:\Program Files\Google\Chrome\Application\chrome.exe"), "chrome.exe");
        assert_eq!(exe_file_name("notepad.exe"), "notepad.exe");
        assert_eq!(exe_file_name("C:/x/y.exe"), "y.exe");
    }

    #[test]
    fn friendly_name_prefers_description_then_product_then_exe() {
        assert_eq!(friendly_name(Some("Notepad"), Some("Microsoft Windows"), "notepad.exe"), "Notepad");
        assert_eq!(friendly_name(Some("  "), Some("Visual Studio Code"), "Code.exe"), "Visual Studio Code");
        assert_eq!(friendly_name(None, None, "Code.exe"), "Code");
        assert_eq!(friendly_name(Some(""), Some(""), "tool"), "tool");
    }

    #[test]
    fn control_types_have_names() {
        assert_eq!(control_type_name(50004), "edit");
        assert_eq!(control_type_name(50030), "document");
        assert_eq!(control_type_name(1), "other");
    }

    #[test]
    fn address_bar_is_recognised_by_class_id_or_name() {
        assert_eq!(address_bar_score("", "OmniboxViewViews", ""), 100);
        assert_eq!(address_bar_score("", "", "urlbar-input"), 100);
        assert_eq!(address_bar_score("Address and search bar", "", ""), 60);
        assert_eq!(address_bar_score("Search", "Edit", "x"), 0);
    }

    #[test]
    fn private_windows_are_hinted_from_the_title() {
        assert!(private_window_hint("New tab - Google Chrome (Incognito)"));
        assert!(private_window_hint("Bing - InPrivate - Microsoft Edge"));
        assert!(private_window_hint("Mozilla Firefox Private Browsing"));
        assert!(!private_window_hint("Annote - Google Chrome"));
    }

    #[test]
    fn host_is_taken_from_a_full_url() {
        assert_eq!(host_from_address("https://User:pw@Example.com:8080/a?b#c").as_deref(), Some("example.com"));
        assert_eq!(host_from_address("https://www.ibm.com").as_deref(), Some("www.ibm.com"));
        assert_eq!(host_from_address("http://localhost:3000/x").as_deref(), Some("localhost"));
        assert_eq!(host_from_address("https://[::1]:8443/").as_deref(), Some("::1"));
        assert_eq!(host_from_address("https://example.com./").as_deref(), Some("example.com"));
    }

    #[test]
    fn host_is_taken_from_what_chromium_shows_without_a_scheme() {
        assert_eq!(host_from_address("example.com/path?q=1").as_deref(), Some("example.com"));
        assert_eq!(host_from_address("localhost:3000").as_deref(), Some("localhost"));
        assert_eq!(host_from_address("192.168.0.1/admin").as_deref(), Some("192.168.0.1"));
        assert_eq!(host_from_address("docs.rs").as_deref(), Some("docs.rs"));
    }

    #[test]
    fn search_text_and_internal_pages_have_no_host() {
        assert_eq!(host_from_address(""), None);
        assert_eq!(host_from_address("   "), None);
        assert_eq!(host_from_address("two words"), None);
        assert_eq!(host_from_address("hello"), None);
        assert_eq!(host_from_address("chrome://settings"), None);
        assert_eq!(host_from_address("edge://newtab"), None);
        assert_eq!(host_from_address("about:blank"), None);
        assert_eq!(host_from_address("javascript:alert(1)"), None);
        assert_eq!(host_from_address("file:///C:/x"), None);
        assert_eq!(host_from_address("http://"), None);
    }

    #[test]
    fn host_never_keeps_the_path_or_credentials() {
        let h = host_from_address("https://me:secret@private.example.org/very/secret/path?token=abc").unwrap();
        assert_eq!(h, "private.example.org");
        assert!(!h.contains("secret") && !h.contains("token"));
    }

    #[test]
    fn capture_target_rules() {
        let ok = |visible, minimized, own, title, tool, cloaked, class: &str, w, h| {
            eligible_for_capture(visible, minimized, own, title, tool, cloaked, class, w, h)
        };
        assert!(ok(true, false, false, 5, false, false, "Notepad", 800, 600));
        assert!(!ok(false, false, false, 5, false, false, "Notepad", 800, 600));
        assert!(!ok(true, true, false, 5, false, false, "Notepad", 800, 600));
        assert!(!ok(true, false, true, 5, false, false, "Notepad", 800, 600));
        assert!(!ok(true, false, false, 0, false, false, "Notepad", 800, 600));
        assert!(!ok(true, false, false, 5, true, false, "Notepad", 800, 600));
        assert!(!ok(true, false, false, 5, false, true, "Notepad", 800, 600));
        assert!(!ok(true, false, false, 5, false, false, "Progman", 800, 600));
        assert!(!ok(true, false, false, 5, false, false, "Notepad", 99, 600));
    }

    #[test]
    fn elevation_has_plain_names() {
        assert_eq!(Elevation::Elevated.as_str(), "elevated");
        assert_eq!(Elevation::Unknown.as_str(), "unknown");
    }
}
