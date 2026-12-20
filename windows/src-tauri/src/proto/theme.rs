//! Sub-task 5: Windows platform prototype for theme: OS version, Mica/Acrylic backdrop, dark/light, accent colour,
//! Segoe UI Variable, rounded corners. A probe window runs on its own thread with a plain Win32 message loop.
//! Pure decisions live outside `cfg(windows)` so they are unit-tested on any host.

use super::Report;

pub const STEPS: &[&str] = &["os_version", "backdrop", "dark_light", "accent", "font", "corners", "close"];

// --- Pure logic (testable on every platform) ---

/// First build of Windows 11.
pub const WIN11_BUILD: u32 = 22000;
/// First build where `DWMWA_SYSTEMBACKDROP_TYPE` (Mica) is honoured (Windows 11 22H2).
pub const MICA_BUILD: u32 = 22621;
/// Windows 10 1803, the first build where the undocumented acrylic accent works.
pub const ACRYLIC_BUILD: u32 = 17134;

pub fn os_family(build: u32) -> &'static str {
    if build >= WIN11_BUILD {
        "Windows 11"
    } else if build >= 10240 {
        "Windows 10"
    } else {
        "older than Windows 10"
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Backdrop {
    Mica,
    Acrylic,
    Solid,
}

pub fn choose_backdrop(build: u32) -> Backdrop {
    if build >= MICA_BUILD {
        Backdrop::Mica
    } else if build >= ACRYLIC_BUILD {
        Backdrop::Acrylic
    } else {
        Backdrop::Solid
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CornerStrategy {
    /// `DWMWA_WINDOW_CORNER_PREFERENCE` = `DWMWCP_ROUND`.
    Dwm,
    /// `SetWindowRgn` with a rounded region.
    Region,
}

pub fn corner_strategy(build: u32) -> CornerStrategy {
    if build >= WIN11_BUILD {
        CornerStrategy::Dwm
    } else {
        CornerStrategy::Region
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Theme {
    Light,
    Dark,
}

/// `AppsUseLightTheme` / `SystemUsesLightTheme`: 0 is dark, any other value is light, a missing value means light
/// (Windows 10 before 1809 has no such value and is always light).
pub fn theme_from_registry(value: Option<u32>) -> Theme {
    match value {
        Some(0) => Theme::Dark,
        _ => Theme::Light,
    }
}

pub fn rgb_hex(r: u8, g: u8, b: u8) -> String {
    format!("#{r:02X}{g:02X}{b:02X}")
}

/// `DwmGetColorizationColor` returns `0xAARRGGBB`.
pub fn accent_from_argb(argb: u32) -> String {
    rgb_hex((argb >> 16) as u8, (argb >> 8) as u8, argb as u8)
}

/// A `COLORREF` is `0x00BBGGRR`.
pub fn accent_from_colorref(c: u32) -> String {
    rgb_hex(c as u8, (c >> 8) as u8, (c >> 16) as u8)
}

/// Gradient colour for the acrylic accent policy, `0xAABBGGRR`.
pub fn acrylic_tint(theme: Theme) -> u32 {
    match theme {
        Theme::Dark => 0xCC20_2020,
        Theme::Light => 0xCCF3_F3F3,
    }
}

/// `(font family to use, is it the variable font)` from the value names under `...\Fonts`.
pub fn pick_font(value_names: &[String]) -> (&'static str, bool) {
    if value_names.iter().any(|n| n.starts_with("Segoe UI Variable")) {
        ("Segoe UI Variable", true)
    } else {
        ("Segoe UI", false)
    }
}

pub fn segoe_ui_present(value_names: &[String]) -> bool {
    value_names.iter().any(|n| n.starts_with("Segoe UI ("))
}

pub fn is_theme_change(setting: &str) -> bool {
    setting == "ImmersiveColorSet"
}

// --- Entry point ---

#[cfg(not(windows))]
pub fn run(_app: &tauri::AppHandle, step: &str) -> Report {
    Report::skipped_not_windows("theme", step)
}

#[cfg(windows)]
pub fn run(_app: &tauri::AppHandle, step: &str) -> Report {
    win::run(step)
}

#[cfg(windows)]
mod win {
    use super::*;
    use crate::proto::Outcome;
    use serde_json::json;
    use std::ffi::c_void;
    use std::sync::atomic::{AtomicU32, Ordering};
    use std::sync::{mpsc, Mutex};
    use std::thread::{self, JoinHandle};
    use std::time::Duration;
    use windows::core::{s, w, PCWSTR, PWSTR};
    use windows::Wdk::System::SystemServices::RtlGetVersion;
    use windows::Win32::Foundation::{COLORREF, ERROR_SUCCESS, HINSTANCE, HWND, LPARAM, LRESULT, RECT, WPARAM};
    use windows::Win32::Graphics::Dwm::{
        DwmExtendFrameIntoClientArea, DwmGetColorizationColor, DwmSetWindowAttribute, DWMWINDOWATTRIBUTE,
    };
    use windows::Win32::Graphics::Gdi::{CreateRoundRectRgn, CreateSolidBrush, DeleteObject, FillRect, InvalidateRect, SetWindowRgn, HDC};
    use windows::Win32::System::LibraryLoader::{GetModuleHandleW, GetProcAddress};
    use windows::Win32::System::Registry::{
        RegCloseKey, RegEnumValueW, RegGetValueW, RegOpenKeyExW, HKEY, HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE, KEY_READ,
        RRF_RT_REG_DWORD,
    };
    use windows::Win32::System::SystemInformation::OSVERSIONINFOW;
    use windows::Win32::System::WinRT::{RoInitialize, RO_INIT_MULTITHREADED};
    use windows::Win32::UI::Controls::MARGINS;
    use windows::Win32::UI::WindowsAndMessaging::{
        DefWindowProcW, DispatchMessageW, GetClientRect, GetMessageW, GetWindowRect, PostMessageW, PostQuitMessage,
        RegisterClassW, TranslateMessage, UnregisterClassW, CreateWindowExW, MSG, WINDOW_EX_STYLE, WM_CLOSE,
        WM_DESTROY, WM_ERASEBKGND, WM_SETTINGCHANGE, WNDCLASSW, WS_OVERLAPPEDWINDOW, WS_VISIBLE,
    };
    use windows::UI::ViewManagement::{UIColorType, UISettings};

    const PERSONALIZE: PCWSTR = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize");
    const DWMWA_USE_IMMERSIVE_DARK_MODE: i32 = 20;
    const DWMWA_WINDOW_CORNER_PREFERENCE: i32 = 33;
    const DWMWA_SYSTEMBACKDROP_TYPE: i32 = 38;
    const DWMSBT_MAINWINDOW: i32 = 2;
    const DWMWCP_ROUND: i32 = 2;

    /// Counts `WM_SETTINGCHANGE` with "ImmersiveColorSet" seen by the probe window.
    static SETTING_EVENTS: AtomicU32 = AtomicU32::new(0);
    /// Client background as a `COLORREF`. Black lets Mica and Acrylic show through.
    static BG_COLORREF: AtomicU32 = AtomicU32::new(0);

    struct Probe {
        hwnd: isize,
        thread: JoinHandle<()>,
    }
    static PROBE: Mutex<Option<Probe>> = Mutex::new(None);

    fn hwnd_of(h: isize) -> HWND {
        HWND(h as *mut c_void)
    }

    unsafe extern "system" fn wndproc(hwnd: HWND, msg: u32, wp: WPARAM, lp: LPARAM) -> LRESULT {
        match msg {
            WM_SETTINGCHANGE => {
                if lp.0 != 0 {
                    let text = unsafe { PCWSTR(lp.0 as *const u16).to_string() }.unwrap_or_default();
                    if is_theme_change(&text) {
                        SETTING_EVENTS.fetch_add(1, Ordering::SeqCst);
                    }
                }
                LRESULT(0)
            }
            WM_ERASEBKGND => {
                let hdc = HDC(wp.0 as *mut c_void);
                let mut rc = RECT::default();
                unsafe {
                    let _ = GetClientRect(hwnd, &mut rc);
                    let brush = CreateSolidBrush(COLORREF(BG_COLORREF.load(Ordering::SeqCst)));
                    FillRect(hdc, &rc, brush);
                    let _ = DeleteObject(brush.into());
                }
                LRESULT(1)
            }
            WM_DESTROY => {
                unsafe { PostQuitMessage(0) };
                LRESULT(0)
            }
            _ => unsafe { DefWindowProcW(hwnd, msg, wp, lp) },
        }
    }

    fn probe_thread(tx: mpsc::Sender<Result<isize, String>>) {
        unsafe {
            let hinst: HINSTANCE = match GetModuleHandleW(None) {
                Ok(h) => h.into(),
                Err(e) => {
                    let _ = tx.send(Err(format!("GetModuleHandleW: {e}")));
                    return;
                }
            };
            let class = w!("AnnoteThemeProbe");
            let wc = WNDCLASSW { lpfnWndProc: Some(wndproc), hInstance: hinst, lpszClassName: class, ..Default::default() };
            RegisterClassW(&wc);
            let hwnd = match CreateWindowExW(
                WINDOW_EX_STYLE(0),
                class,
                w!("Annote theme probe"),
                WS_OVERLAPPEDWINDOW | WS_VISIBLE,
                200,
                200,
                520,
                340,
                None,
                None,
                Some(hinst),
                None,
            ) {
                Ok(h) => h,
                Err(e) => {
                    let _ = tx.send(Err(format!("CreateWindowExW: {e}")));
                    let _ = UnregisterClassW(class, Some(hinst));
                    return;
                }
            };
            let _ = tx.send(Ok(hwnd.0 as isize));
            let mut msg = MSG::default();
            while GetMessageW(&mut msg, None, 0, 0).0 > 0 {
                let _ = TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
            let _ = UnregisterClassW(class, Some(hinst));
        }
    }

    /// The probe window handle, creating the window (and its thread) if there is none or the user closed it.
    fn ensure_probe() -> Result<isize, String> {
        let mut guard = PROBE.lock().map_err(|_| "probe lock poisoned".to_string())?;
        if let Some(p) = guard.as_ref() {
            if !p.thread.is_finished() {
                return Ok(p.hwnd);
            }
        }
        if let Some(old) = guard.take() {
            let _ = old.thread.join();
        }
        let (tx, rx) = mpsc::channel();
        let thread = thread::spawn(move || probe_thread(tx));
        match rx.recv_timeout(Duration::from_secs(5)) {
            Ok(Ok(hwnd)) => {
                *guard = Some(Probe { hwnd, thread });
                Ok(hwnd)
            }
            Ok(Err(e)) => Err(e),
            Err(_) => Err("the probe thread did not report a window within 5 seconds".to_string()),
        }
    }

    fn build_number() -> Option<u32> {
        let mut info = OSVERSIONINFOW { dwOSVersionInfoSize: std::mem::size_of::<OSVERSIONINFOW>() as u32, ..Default::default() };
        let status = unsafe { RtlGetVersion(&mut info) };
        if status.0 == 0 {
            Some(info.dwBuildNumber)
        } else {
            None
        }
    }

    /// HRESULT of `DwmSetWindowAttribute` with an `i32` value (0 is success).
    fn dwm_set(hwnd: HWND, attr: i32, value: i32) -> i32 {
        let r = unsafe {
            DwmSetWindowAttribute(hwnd, DWMWINDOWATTRIBUTE(attr), &value as *const i32 as *const c_void, std::mem::size_of::<i32>() as u32)
        };
        match r {
            Ok(()) => 0,
            Err(e) => e.code().0,
        }
    }

    fn hr_text(hr: i32) -> String {
        format!("0x{:08X}", hr as u32)
    }

    fn reg_dword(name: PCWSTR) -> Option<u32> {
        let mut value = 0u32;
        let mut size = std::mem::size_of::<u32>() as u32;
        let st = unsafe {
            RegGetValueW(
                HKEY_CURRENT_USER,
                PERSONALIZE,
                name,
                RRF_RT_REG_DWORD,
                None,
                Some(&mut value as *mut u32 as *mut c_void),
                Some(&mut size),
            )
        };
        if st == ERROR_SUCCESS {
            Some(value)
        } else {
            None
        }
    }

    fn registry_theme() -> (Theme, Theme, Option<u32>, Option<u32>) {
        let apps = reg_dword(w!("AppsUseLightTheme"));
        let system = reg_dword(w!("SystemUsesLightTheme"));
        (theme_from_registry(apps), theme_from_registry(system), apps, system)
    }

    fn font_value_names() -> Vec<String> {
        let mut names = Vec::new();
        unsafe {
            let mut key = HKEY::default();
            if RegOpenKeyExW(HKEY_LOCAL_MACHINE, w!("SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Fonts"), None, KEY_READ, &mut key)
                != ERROR_SUCCESS
            {
                return names;
            }
            let mut index = 0u32;
            loop {
                let mut buf = [0u16; 256];
                let mut len = buf.len() as u32;
                let st = RegEnumValueW(key, index, Some(PWSTR(buf.as_mut_ptr())), &mut len, None, None, None, None);
                if st != ERROR_SUCCESS {
                    break;
                }
                names.push(String::from_utf16_lossy(&buf[..len as usize]));
                index += 1;
            }
            let _ = RegCloseKey(key);
        }
        names
    }

    #[repr(C)]
    struct AccentPolicy {
        state: i32,
        flags: i32,
        gradient: u32,
        animation: i32,
    }
    #[repr(C)]
    struct WinCompAttrData {
        attribute: i32,
        data: *mut c_void,
        size: usize,
    }
    type SetWcaFn = unsafe extern "system" fn(HWND, *mut WinCompAttrData) -> i32;

    /// Undocumented `SetWindowCompositionAttribute` with `ACCENT_ENABLE_ACRYLICBLURBEHIND` (4). Err when the export is missing.
    fn set_acrylic(hwnd: HWND, tint: u32) -> Result<i32, String> {
        unsafe {
            let user32 = GetModuleHandleW(w!("user32.dll")).map_err(|e| format!("GetModuleHandleW(user32): {e}"))?;
            let proc = GetProcAddress(user32, s!("SetWindowCompositionAttribute"))
                .ok_or_else(|| "SetWindowCompositionAttribute is not exported by user32".to_string())?;
            let f: SetWcaFn = std::mem::transmute(proc);
            let mut policy = AccentPolicy { state: 4, flags: 2, gradient: tint, animation: 0 };
            let mut data = WinCompAttrData {
                attribute: 19, // WCA_ACCENT_POLICY
                data: &mut policy as *mut AccentPolicy as *mut c_void,
                size: std::mem::size_of::<AccentPolicy>(),
            };
            Ok(f(hwnd, &mut data))
        }
    }

    fn extend_frame(hwnd: HWND) -> i32 {
        let m = MARGINS { cxLeftWidth: -1, cxRightWidth: -1, cyTopHeight: -1, cyBottomHeight: -1 };
        match unsafe { DwmExtendFrameIntoClientArea(hwnd, &m) } {
            Ok(()) => 0,
            Err(e) => e.code().0,
        }
    }

    pub fn run(step: &str) -> Report {
        let rep = |o: Outcome, d: String| Report::new("theme", step, o, d);
        let Some(build) = build_number() else {
            return rep(Outcome::Fail, "RtlGetVersion failed, so the build number is unknown.".into());
        };
        match step {
            "os_version" => rep(Outcome::Pass, format!("{} (build {build}).", os_family(build)))
                .with_data(json!({ "build": build, "family": os_family(build), "mica_supported": build >= MICA_BUILD })),
            "backdrop" => backdrop(step, build),
            "dark_light" => dark_light(step),
            "accent" => accent(step),
            "font" => {
                let names = font_value_names();
                let (family, variable) = pick_font(&names);
                let segoe = segoe_ui_present(&names);
                let data = json!({ "variable_installed": variable, "segoe_ui_installed": segoe, "family": family, "font_values": names.len() });
                if names.is_empty() {
                    rep(Outcome::Fail, "Could not read the Fonts registry key.".into())
                } else if !variable && !segoe {
                    rep(Outcome::Fail, "Neither Segoe UI Variable nor Segoe UI is registered.".into()).with_data(data)
                } else if variable {
                    rep(Outcome::Pass, "Segoe UI Variable is installed; use it.".into()).with_data(data)
                } else {
                    rep(Outcome::Pass, "Segoe UI Variable is not installed; fall back to Segoe UI.".into()).with_data(data)
                }
            }
            "corners" => corners(step, build),
            "close" => close(step),
            _ => rep(Outcome::Skipped, format!("Unknown step {step}.")),
        }
    }

    fn apply_dark(hwnd: HWND) -> (Theme, i32) {
        let (apps, _, _, _) = registry_theme();
        let hr = dwm_set(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, (apps == Theme::Dark) as i32);
        (apps, hr)
    }

    fn backdrop(step: &str, build: u32) -> Report {
        let rep = |o: Outcome, d: String| Report::new("theme", step, o, d);
        let hwnd = match ensure_probe() {
            Ok(h) => hwnd_of(h),
            Err(e) => return rep(Outcome::Fail, e),
        };
        let (theme, _) = apply_dark(hwnd);
        let choice = choose_backdrop(build);
        let (applied, hr, look) = match choice {
            Backdrop::Mica => {
                BG_COLORREF.store(0, Ordering::SeqCst);
                let hr = dwm_set(hwnd, DWMWA_SYSTEMBACKDROP_TYPE, DWMSBT_MAINWINDOW);
                let ext = extend_frame(hwnd);
                (
                    "Mica",
                    if hr != 0 { hr } else { ext },
                    "a soft, desktop-wallpaper-tinted opaque-looking surface over the whole window, not see-through",
                )
            }
            Backdrop::Acrylic => {
                BG_COLORREF.store(0, Ordering::SeqCst);
                match set_acrylic(hwnd, acrylic_tint(theme)) {
                    Ok(ret) => ("Acrylic", if ret != 0 { 0 } else { -1 }, "a blurred, translucent surface that shows the windows behind it"),
                    Err(e) => return rep(Outcome::Fail, e),
                }
            }
            Backdrop::Solid => {
                BG_COLORREF.store(if theme == Theme::Dark { 0x0020_2020 } else { 0x00F3_F3F3 }, Ordering::SeqCst);
                ("Solid", 0, "a flat dark grey (dark theme) or light grey (light theme) window")
            }
        };
        unsafe {
            let _ = InvalidateRect(Some(hwnd), None, true);
        }
        let data = json!({ "build": build, "applied": applied, "hresult": hr_text(hr) });
        if hr < 0 {
            rep(Outcome::Fail, format!("{applied} failed with HRESULT {}.", hr_text(hr))).with_data(data)
        } else {
            rep(Outcome::Manual, format!("{applied} applied (HRESULT {}). Look at the probe window: it should be {look}.", hr_text(hr)))
                .with_data(data)
        }
    }

    fn dark_light(step: &str) -> Report {
        let rep = |o: Outcome, d: String| Report::new("theme", step, o, d);
        let hwnd = match ensure_probe() {
            Ok(h) => hwnd_of(h),
            Err(e) => return rep(Outcome::Fail, e),
        };
        let (apps, system, apps_raw, system_raw) = registry_theme();
        let (_, hr) = apply_dark(hwnd);
        let events = SETTING_EVENTS.load(Ordering::SeqCst);
        let data = json!({
            "apps_use_light_theme": apps_raw, "system_uses_light_theme": system_raw,
            "apps": format!("{apps:?}"), "system": format!("{system:?}"),
            "dark_mode_hresult": hr_text(hr), "setting_change_events": events,
        });
        if hr < 0 {
            return rep(Outcome::Fail, format!("DWMWA_USE_IMMERSIVE_DARK_MODE failed with HRESULT {}.", hr_text(hr))).with_data(data);
        }
        rep(
            Outcome::Manual,
            format!(
                "Apps theme {apps:?}, system theme {system:?}; the probe title bar was set to match. ImmersiveColorSet events so far: {events}. \
                 Flip the Windows colour mode with the probe open, then run this step again: the count should rise and the title bar should follow."
            ),
        )
        .with_data(data)
    }

    fn accent(step: &str) -> Report {
        let rep = |o: Outcome, d: String| Report::new("theme", step, o, d);
        // WinRT wants an initialised apartment; a fresh thread keeps that away from Tauri's threads.
        let winrt = thread::spawn(|| unsafe {
            let _ = RoInitialize(RO_INIT_MULTITHREADED);
            let c = UISettings::new()?.GetColorValue(UIColorType::Accent)?;
            Ok::<String, windows::core::Error>(rgb_hex(c.R, c.G, c.B))
        })
        .join();
        let winrt_err = match winrt {
            Ok(Ok(hex)) => {
                return rep(Outcome::Pass, format!("Accent colour {hex} from UISettings.")).with_data(json!({ "accent": hex, "source": "UISettings" }));
            }
            Ok(Err(e)) => e.to_string(),
            Err(_) => "UISettings thread panicked".to_string(),
        };
        let mut argb = 0u32;
        let mut opaque = windows::core::BOOL(0);
        match unsafe { DwmGetColorizationColor(&mut argb, &mut opaque) } {
            Ok(()) => {
                let hex = accent_from_argb(argb);
                rep(Outcome::Pass, format!("UISettings failed ({winrt_err}); accent {hex} from DwmGetColorizationColor."))
                    .with_data(json!({ "accent": hex, "source": "DwmGetColorizationColor", "uisettings_error": winrt_err }))
            }
            Err(e) => rep(Outcome::Fail, format!("UISettings failed ({winrt_err}) and DwmGetColorizationColor failed ({e}).")),
        }
    }

    fn corners(step: &str, build: u32) -> Report {
        let rep = |o: Outcome, d: String| Report::new("theme", step, o, d);
        let hwnd = match ensure_probe() {
            Ok(h) => hwnd_of(h),
            Err(e) => return rep(Outcome::Fail, e),
        };
        match corner_strategy(build) {
            CornerStrategy::Dwm => {
                let hr = dwm_set(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, DWMWCP_ROUND);
                let data = json!({ "strategy": "DWMWCP_ROUND", "hresult": hr_text(hr) });
                if hr < 0 {
                    rep(Outcome::Fail, format!("DWMWCP_ROUND failed with HRESULT {}.", hr_text(hr))).with_data(data)
                } else {
                    rep(Outcome::Manual, format!("DWMWCP_ROUND applied (HRESULT {}). The probe window corners should be rounded (about 8 px).", hr_text(hr)))
                        .with_data(data)
                }
            }
            CornerStrategy::Region => {
                let mut rc = RECT::default();
                unsafe {
                    let _ = GetWindowRect(hwnd, &mut rc);
                    let rgn = CreateRoundRectRgn(0, 0, rc.right - rc.left + 1, rc.bottom - rc.top + 1, 16, 16);
                    // On success the system owns the region.
                    let ok = SetWindowRgn(hwnd, Some(rgn), true);
                    let data = json!({ "strategy": "SetWindowRgn", "result": ok });
                    if ok == 0 {
                        let _ = DeleteObject(rgn.into());
                        return rep(Outcome::Fail, "SetWindowRgn returned 0.".into()).with_data(data);
                    }
                    rep(Outcome::Manual, "SetWindowRgn rounded region applied. The probe window corners should be rounded (about 8 px radius); do not resize the probe.".into())
                        .with_data(data)
                }
            }
        }
    }

    fn close(step: &str) -> Report {
        let rep = |o: Outcome, d: String| Report::new("theme", step, o, d);
        let probe = match PROBE.lock() {
            Ok(mut g) => g.take(),
            Err(_) => return rep(Outcome::Fail, "probe lock poisoned".into()),
        };
        let Some(p) = probe else {
            return rep(Outcome::Skipped, "No probe window is open.".into());
        };
        let _ = unsafe { PostMessageW(Some(hwnd_of(p.hwnd)), WM_CLOSE, WPARAM(0), LPARAM(0)) };
        let events = SETTING_EVENTS.load(Ordering::SeqCst);
        match p.thread.join() {
            Ok(()) => rep(Outcome::Pass, "Probe window destroyed and its thread stopped.".into()).with_data(json!({ "setting_change_events": events })),
            Err(_) => rep(Outcome::Fail, "The probe thread panicked.".into()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn family_by_build() {
        assert_eq!(os_family(19045), "Windows 10");
        assert_eq!(os_family(21999), "Windows 10");
        assert_eq!(os_family(22000), "Windows 11");
        assert_eq!(os_family(26100), "Windows 11");
        assert_eq!(os_family(9600), "older than Windows 10");
    }

    #[test]
    fn backdrop_by_build() {
        assert_eq!(choose_backdrop(22621), Backdrop::Mica);
        assert_eq!(choose_backdrop(22000), Backdrop::Acrylic);
        assert_eq!(choose_backdrop(19045), Backdrop::Acrylic);
        assert_eq!(choose_backdrop(17134), Backdrop::Acrylic);
        assert_eq!(choose_backdrop(17133), Backdrop::Solid);
        assert_eq!(choose_backdrop(9600), Backdrop::Solid);
    }

    #[test]
    fn corners_by_build() {
        assert_eq!(corner_strategy(22000), CornerStrategy::Dwm);
        assert_eq!(corner_strategy(19045), CornerStrategy::Region);
    }

    #[test]
    fn registry_theme_values() {
        assert_eq!(theme_from_registry(Some(0)), Theme::Dark);
        assert_eq!(theme_from_registry(Some(1)), Theme::Light);
        assert_eq!(theme_from_registry(None), Theme::Light);
    }

    #[test]
    fn colour_formatting() {
        assert_eq!(rgb_hex(0, 120, 212), "#0078D4");
        assert_eq!(accent_from_argb(0xC40078D4), "#0078D4");
        assert_eq!(accent_from_colorref(0x00D47800), "#0078D4");
        assert_eq!(acrylic_tint(Theme::Dark) >> 24, 0xCC);
    }

    #[test]
    fn font_choice() {
        let with = vec!["Segoe UI (TrueType)".to_string(), "Segoe UI Variable Display (TrueType)".to_string()];
        let without = vec!["Segoe UI (TrueType)".to_string(), "Arial (TrueType)".to_string()];
        assert_eq!(pick_font(&with), ("Segoe UI Variable", true));
        assert_eq!(pick_font(&without), ("Segoe UI", false));
        assert!(segoe_ui_present(&with) && segoe_ui_present(&without));
        assert!(!segoe_ui_present(&["Segoe UI Variable Text (TrueType)".to_string()]));
        assert!(!segoe_ui_present(&[]));
    }

    #[test]
    fn theme_change_string() {
        assert!(is_theme_change("ImmersiveColorSet"));
        assert!(!is_theme_change("Environment"));
    }
}
