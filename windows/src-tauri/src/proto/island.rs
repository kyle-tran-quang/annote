//! Sub-task 5 prototype: the island pill on Windows. Plain Win32 window on its own thread with a message loop, so the
//! ex-styles are ours (`WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST`). Questions answered: can it show without taking
//! focus, can it take the keyboard on demand and hand it back, is it off the taskbar and Alt+Tab, does it follow monitors,
//! DPI and display changes. Windows code is in `imp`; the geometry and style maths is plain and unit tested everywhere.
#![cfg_attr(not(windows), allow(dead_code))]

use super::Report;

pub const STEPS: &[&str] = &[
    "create",
    "show_no_focus",
    "take_keyboard",
    "hand_back",
    "taskbar_flags",
    "monitors",
    "place_on_cursor_monitor",
    "fullscreen",
    "display_change",
    "close",
];

// --- Pure logic (no Win32) ---

pub const PILL_WIDTH_LOGICAL: f64 = 220.0;
pub const PILL_HEIGHT_LOGICAL: f64 = 36.0;
pub const PILL_TOP_MARGIN_LOGICAL: f64 = 0.0;

pub const WS_EX_TOPMOST_BIT: u32 = 0x0000_0008;
pub const WS_EX_TOOLWINDOW_BIT: u32 = 0x0000_0080;
pub const WS_EX_APPWINDOW_BIT: u32 = 0x0004_0000;
pub const WS_EX_NOACTIVATE_BIT: u32 = 0x0800_0000;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rect {
    pub left: i32,
    pub top: i32,
    pub right: i32,
    pub bottom: i32,
}

impl Rect {
    pub fn new(left: i32, top: i32, right: i32, bottom: i32) -> Rect {
        Rect { left, top, right, bottom }
    }
    pub fn width(&self) -> i32 {
        self.right - self.left
    }
    pub fn height(&self) -> i32 {
        self.bottom - self.top
    }
}

/// Scale factor for an effective DPI (96 is 1.0).
pub fn scale_from_dpi(dpi: u32) -> f64 {
    f64::from(dpi) / 96.0
}

/// Logical px to physical px at `dpi`, rounded to the nearest pixel.
pub fn logical_to_physical(logical: f64, dpi: u32) -> i32 {
    (logical * scale_from_dpi(dpi)).round() as i32
}

/// Rect of size `w` x `h` centred horizontally on `monitor`, `margin` below its top edge. Monitor rect is in physical px
/// and may have negative origin (a display left of or above the primary).
pub fn top_centre(monitor: Rect, w: i32, h: i32, margin: i32) -> Rect {
    let left = monitor.left + (monitor.width() - w) / 2;
    let top = monitor.top + margin;
    Rect::new(left, top, left + w, top + h)
}

/// The pill rect for a monitor given its physical rect and effective DPI.
pub fn pill_rect(monitor: Rect, dpi: u32) -> Rect {
    top_centre(
        monitor,
        logical_to_physical(PILL_WIDTH_LOGICAL, dpi),
        logical_to_physical(PILL_HEIGHT_LOGICAL, dpi),
        logical_to_physical(PILL_TOP_MARGIN_LOGICAL, dpi),
    )
}

/// The extended style the pill is created with.
pub fn island_ex_style() -> u32 {
    WS_EX_NOACTIVATE_BIT | WS_EX_TOOLWINDOW_BIT | WS_EX_TOPMOST_BIT
}

/// Bits of `want` that are not set in `style`.
pub fn missing_bits(style: u32, want: u32) -> u32 {
    want & !style
}

#[cfg(not(windows))]
pub fn run(_app: &tauri::AppHandle, step: &str) -> Report {
    Report::skipped_not_windows("island", step)
}

#[cfg(windows)]
pub fn run(_app: &tauri::AppHandle, step: &str) -> Report {
    imp::run(step)
}

#[cfg(windows)]
mod imp {
    use super::*;
    use crate::proto::Outcome;
    use serde_json::{json, Value};
    use std::ffi::c_void;
    use std::sync::atomic::{AtomicBool, AtomicIsize, AtomicU32, Ordering};
    use std::sync::{mpsc, Mutex, Once};
    use std::time::{Duration, Instant};
    use windows::core::{w, BOOL};
    use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
    use windows::Win32::Graphics::Gdi::{
        EnumDisplayMonitors, GetMonitorInfoW, GetStockObject, MonitorFromPoint, MonitorFromWindow, BLACK_BRUSH, HBRUSH, HDC,
        HMONITOR, MONITORINFO, MONITOR_DEFAULTTONEAREST, MONITOR_DEFAULTTOPRIMARY,
    };
    use windows::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows::Win32::System::Threading::{AttachThreadInput, GetCurrentThreadId};
    use windows::Win32::UI::HiDpi::{GetDpiForMonitor, SetThreadDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, MDT_EFFECTIVE_DPI};
    use windows::Win32::UI::Shell::SHQueryUserNotificationState;
    use windows::Win32::UI::WindowsAndMessaging::*;

    struct Island {
        hwnd: isize,
        tid: u32,
        thread: std::thread::JoinHandle<()>,
    }

    static ISLAND: Mutex<Option<Island>> = Mutex::new(None);
    static PREV_FG: AtomicIsize = AtomicIsize::new(0);
    static TOOK_KEYBOARD: AtomicBool = AtomicBool::new(false);
    static CLICK_ACTIVATES: AtomicBool = AtomicBool::new(false);
    static DISPLAY_CHANGES: AtomicU32 = AtomicU32::new(0);
    static DPI_CHANGES: AtomicU32 = AtomicU32::new(0);
    static REGISTER: Once = Once::new();

    fn hw(v: isize) -> HWND {
        HWND(v as *mut c_void)
    }
    fn fg() -> isize {
        unsafe { GetForegroundWindow() }.0 as isize
    }
    fn rep(step: &str, o: Outcome, detail: impl Into<String>, data: Value) -> Report {
        Report::new("island", step, o, detail).with_data(data)
    }
    fn rect_json(r: Rect) -> Value {
        json!({"left": r.left, "top": r.top, "right": r.right, "bottom": r.bottom, "w": r.width(), "h": r.height()})
    }
    fn win_rect(h: isize) -> Option<Rect> {
        let mut r = RECT::default();
        unsafe { GetWindowRect(hw(h), &mut r) }.ok()?;
        Some(Rect::new(r.left, r.top, r.right, r.bottom))
    }

    fn monitor_rect(m: HMONITOR) -> Option<(Rect, bool)> {
        let mut mi = MONITORINFO { cbSize: std::mem::size_of::<MONITORINFO>() as u32, ..Default::default() };
        if !unsafe { GetMonitorInfoW(m, &mut mi) }.as_bool() {
            return None;
        }
        let r = mi.rcMonitor;
        Some((Rect::new(r.left, r.top, r.right, r.bottom), mi.dwFlags & 1 != 0)) // MONITORINFOF_PRIMARY = 1
    }
    fn monitor_dpi(m: HMONITOR) -> u32 {
        let (mut x, mut y) = (0u32, 0u32);
        match unsafe { GetDpiForMonitor(m, MDT_EFFECTIVE_DPI, &mut x, &mut y) } {
            Ok(()) if x > 0 => x,
            _ => 96,
        }
    }
    fn primary_monitor() -> HMONITOR {
        unsafe { MonitorFromPoint(POINT { x: 0, y: 0 }, MONITOR_DEFAULTTOPRIMARY) }
    }
    fn cursor_monitor() -> HMONITOR {
        let mut p = POINT::default();
        let _ = unsafe { GetCursorPos(&mut p) };
        unsafe { MonitorFromPoint(p, MONITOR_DEFAULTTONEAREST) }
    }

    unsafe extern "system" fn enum_cb(m: HMONITOR, _: HDC, _: *mut RECT, lp: LPARAM) -> BOOL {
        let v = unsafe { &mut *(lp.0 as *mut Vec<isize>) };
        v.push(m.0 as isize);
        BOOL(1)
    }
    fn all_monitors() -> Vec<HMONITOR> {
        let mut v: Vec<isize> = Vec::new();
        let _ = unsafe { EnumDisplayMonitors(None, None, Some(enum_cb), LPARAM(&mut v as *mut Vec<isize> as isize)) };
        v.into_iter().map(|p| HMONITOR(p as *mut c_void)).collect()
    }

    /// Move and size the pill to top centre of `m` without activating it. Returns the rect asked for.
    fn place(h: isize, m: HMONITOR) -> Result<Rect, String> {
        let (mr, _) = monitor_rect(m).ok_or("GetMonitorInfoW failed")?;
        let want = pill_rect(mr, monitor_dpi(m));
        unsafe { SetWindowPos(hw(h), Some(HWND_TOPMOST), want.left, want.top, want.width(), want.height(), SWP_NOACTIVATE) }
            .map_err(|e| format!("SetWindowPos: {e}"))?;
        Ok(want)
    }

    unsafe extern "system" fn wndproc(hwnd: HWND, msg: u32, wp: WPARAM, lp: LPARAM) -> LRESULT {
        match msg {
            WM_MOUSEACTIVATE => {
                let a = if CLICK_ACTIVATES.load(Ordering::SeqCst) { MA_ACTIVATE } else { MA_NOACTIVATE };
                LRESULT(a as isize)
            }
            WM_DISPLAYCHANGE | WM_DPICHANGED => {
                let counter = if msg == WM_DISPLAYCHANGE { &DISPLAY_CHANGES } else { &DPI_CHANGES };
                counter.fetch_add(1, Ordering::SeqCst);
                let m = unsafe { MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST) };
                let _ = place(hwnd.0 as isize, m);
                LRESULT(0)
            }
            WM_DESTROY => {
                unsafe { PostQuitMessage(0) };
                LRESULT(0)
            }
            _ => unsafe { DefWindowProcW(hwnd, msg, wp, lp) },
        }
    }

    /// Window thread: create the window, report `(hwnd, thread id)`, pump messages until WM_QUIT.
    fn window_thread(want: Rect, tx: mpsc::Sender<Result<(isize, u32), String>>) {
        unsafe {
            SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
            let inst = match GetModuleHandleW(None) {
                Ok(i) => i,
                Err(e) => return drop(tx.send(Err(format!("GetModuleHandleW: {e}")))),
            };
            REGISTER.call_once(|| {
                let wc = WNDCLASSW {
                    lpfnWndProc: Some(wndproc),
                    hInstance: inst.into(),
                    lpszClassName: w!("AnnoteIslandProbe"),
                    hbrBackground: HBRUSH(GetStockObject(BLACK_BRUSH).0),
                    ..Default::default()
                };
                RegisterClassW(&wc);
            });
            let created = CreateWindowExW(
                WINDOW_EX_STYLE(island_ex_style()),
                w!("AnnoteIslandProbe"),
                w!("Annote island probe"),
                WS_POPUP,
                want.left,
                want.top,
                want.width(),
                want.height(),
                None,
                None,
                Some(inst.into()),
                None,
            );
            match created {
                Ok(h) => {
                    let _ = tx.send(Ok((h.0 as isize, GetCurrentThreadId())));
                }
                Err(e) => return drop(tx.send(Err(format!("CreateWindowExW: {e}")))),
            }
            let mut msg = MSG::default();
            while GetMessageW(&mut msg, None, 0, 0).as_bool() {
                let _ = TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
        }
    }

    /// Existing pill, or create one on the primary monitor. Returns `(hwnd, window thread id, created now, computed rect)`.
    fn ensure() -> Result<(isize, u32, bool, Rect), String> {
        let mut g = ISLAND.lock().map_err(|_| "state lock poisoned")?;
        if let Some(i) = g.as_ref() {
            if unsafe { IsWindow(Some(hw(i.hwnd))) }.as_bool() {
                let m = unsafe { MonitorFromWindow(hw(i.hwnd), MONITOR_DEFAULTTONEAREST) };
                let want = monitor_rect(m).map(|(r, _)| pill_rect(r, monitor_dpi(m))).unwrap_or(Rect::new(0, 0, 0, 0));
                return Ok((i.hwnd, i.tid, false, want));
            }
        }
        let m = primary_monitor();
        let (mr, _) = monitor_rect(m).ok_or("GetMonitorInfoW failed for the primary monitor")?;
        let want = pill_rect(mr, monitor_dpi(m));
        let (tx, rx) = mpsc::channel();
        let thread = std::thread::spawn(move || window_thread(want, tx));
        let (hwnd, tid) = rx.recv_timeout(Duration::from_secs(5)).map_err(|e| format!("window thread: {e}"))??;
        *g = Some(Island { hwnd, tid, thread });
        Ok((hwnd, tid, true, want))
    }

    fn show_no_activate(h: isize) {
        unsafe {
            let _ = ShowWindow(hw(h), SW_SHOWNOACTIVATE);
            let _ = SetWindowPos(hw(h), Some(HWND_TOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
        }
    }

    /// Poll until the foreground window is `target` or `limit_ms` passes.
    fn wait_foreground(target: isize, limit_ms: u64) -> bool {
        let t0 = Instant::now();
        while t0.elapsed() < Duration::from_millis(limit_ms) {
            if fg() == target {
                return true;
            }
            std::thread::sleep(Duration::from_millis(10));
        }
        fg() == target
    }

    /// `SetForegroundWindow(target)` after attaching our thread input to the current foreground thread.
    fn force_foreground(target: isize) -> bool {
        unsafe {
            let cur = fg();
            let fg_tid = if cur != 0 { GetWindowThreadProcessId(hw(cur), None) } else { 0 };
            let me = GetCurrentThreadId();
            let attached = fg_tid != 0 && fg_tid != me && AttachThreadInput(me, fg_tid, true).as_bool();
            let ok = SetForegroundWindow(hw(target)).as_bool();
            if attached {
                let _ = AttachThreadInput(me, fg_tid, false);
            }
            ok
        }
    }

    fn step_create() -> Result<Report, String> {
        let (h, _, created, want) = ensure()?;
        let got = win_rect(h).ok_or("GetWindowRect failed")?;
        let ok = got == want;
        let detail = format!(
            "{} pill {}. computed {}x{} at ({}, {}), GetWindowRect {}x{} at ({}, {}).",
            if created { "Created" } else { "Reused existing" },
            if ok { "matches the computed rect" } else { "does NOT match the computed rect" },
            want.width(), want.height(), want.left, want.top, got.width(), got.height(), got.left, got.top
        );
        Ok(rep("create", if ok { Outcome::Pass } else { Outcome::Fail }, detail, json!({"computed": rect_json(want), "actual": rect_json(got), "created_now": created})))
    }

    fn step_show_no_focus() -> Result<Report, String> {
        let (h, ..) = ensure()?;
        let before = fg();
        show_no_activate(h);
        std::thread::sleep(Duration::from_millis(150));
        let after = fg();
        let visible = unsafe { IsWindowVisible(hw(h)) }.as_bool();
        let ok = before == after && visible;
        let detail = format!(
            "Foreground before {before:#x}, after {after:#x}, pill visible {visible}. {}",
            if ok { "Foreground unchanged." } else { "Foreground changed or pill not visible." }
        );
        Ok(rep("show_no_focus", if ok { Outcome::Pass } else { Outcome::Fail }, detail, json!({"before": before, "after": after, "visible": visible, "pill": h})))
    }

    fn step_take_keyboard() -> Result<Report, String> {
        let (h, tid, ..) = ensure()?;
        show_no_activate(h);
        let prev = fg();
        if prev != h {
            PREV_FG.store(prev, Ordering::SeqCst);
        }
        let t0 = Instant::now();
        let called = force_foreground(h);
        let got = wait_foreground(h, 300);
        let ms = t0.elapsed().as_millis() as u64;
        let mut gi = GUITHREADINFO { cbSize: std::mem::size_of::<GUITHREADINFO>() as u32, ..Default::default() };
        let have_gi = unsafe { GetGUIThreadInfo(tid, &mut gi) }.is_ok();
        let focus = if have_gi { gi.hwndFocus.0 as isize } else { 0 };
        let active = if have_gi { gi.hwndActive.0 as isize } else { 0 };
        let focus_is_pill = focus == h;
        TOOK_KEYBOARD.store(got, Ordering::SeqCst);
        let data = json!({"prev_foreground": prev, "pill": h, "set_foreground_returned": called, "pill_is_foreground": got, "gui_focus": focus, "gui_active": active, "focus_is_pill": focus_is_pill, "ms": ms});
        if got {
            Ok(rep("take_keyboard", Outcome::Pass, format!("Pill became foreground in {ms} ms (SetForegroundWindow returned {called}); keyboard focus window in the pill thread is {}. Run hand_back next.", if focus_is_pill { "the pill" } else { "not the pill" }), data))
        } else {
            CLICK_ACTIVATES.store(true, Ordering::SeqCst);
            Ok(rep("take_keyboard", Outcome::Fail, format!("Windows refused (SetForegroundWindow returned {called}, foreground is still {:#x}). This is the foreground lock: only the foreground process may hand it on. Fallback is \"click the card to type\": WM_MOUSEACTIVATE now returns MA_ACTIVATE, so click the pill, then check it takes the keyboard.", fg()), data))
        }
    }

    fn step_hand_back() -> Result<Report, String> {
        let prev = PREV_FG.load(Ordering::SeqCst);
        if !TOOK_KEYBOARD.load(Ordering::SeqCst) || prev == 0 {
            return Ok(rep("hand_back", Outcome::Skipped, "Run take_keyboard first in this process and have it PASS; there is nothing to hand back.", Value::Null));
        }
        if !unsafe { IsWindow(Some(hw(prev))) }.as_bool() {
            return Ok(rep("hand_back", Outcome::Skipped, "The previously foreground window no longer exists.", json!({"prev": prev})));
        }
        let t0 = Instant::now();
        let called = force_foreground(prev);
        let ok = wait_foreground(prev, 300);
        let ms = t0.elapsed().as_millis() as u64;
        TOOK_KEYBOARD.store(false, Ordering::SeqCst);
        let detail = if ok {
            format!("Previous window {prev:#x} is foreground again after {ms} ms.")
        } else {
            format!("Previous window {prev:#x} did not regain the foreground (SetForegroundWindow returned {called}, foreground is {:#x}). Same foreground lock as take_keyboard.", fg())
        };
        Ok(rep("hand_back", if ok { Outcome::Pass } else { Outcome::Fail }, detail, json!({"prev": prev, "set_foreground_returned": called, "restored": ok, "ms": ms})))
    }

    fn step_taskbar_flags() -> Result<Report, String> {
        let (h, ..) = ensure()?;
        let ex = unsafe { GetWindowLongPtrW(hw(h), GWL_EXSTYLE) } as u32;
        let missing = missing_bits(ex, island_ex_style());
        let appwindow = ex & WS_EX_APPWINDOW_BIT != 0;
        let owner = unsafe { GetWindow(hw(h), GW_OWNER) }.map(|o| o.0 as isize).unwrap_or(0);
        let ok = missing == 0 && !appwindow;
        let detail = format!("GWL_EXSTYLE {ex:#010x}: missing bits {missing:#010x}, WS_EX_APPWINDOW {appwindow}. WS_EX_TOOLWINDOW without APPWINDOW means no taskbar button and not in Alt+Tab; confirm by eye with the checklist.");
        Ok(rep("taskbar_flags", if ok { Outcome::Pass } else { Outcome::Fail }, detail, json!({"ex_style": ex, "missing": missing, "appwindow": appwindow, "owner": owner})))
    }

    fn step_monitors() -> Result<Report, String> {
        let list: Vec<Value> = all_monitors()
            .into_iter()
            .filter_map(|m| {
                let (r, primary) = monitor_rect(m)?;
                let dpi = monitor_dpi(m);
                Some(json!({"rect": rect_json(r), "dpi": dpi, "scale": scale_from_dpi(dpi), "primary": primary, "pill": rect_json(pill_rect(r, dpi))}))
            })
            .collect();
        let n = list.len();
        let data = json!({"count": n, "monitors": list});
        Ok(if n == 0 {
            rep("monitors", Outcome::Fail, "EnumDisplayMonitors returned no monitors.", data)
        } else if n == 1 {
            rep("monitors", Outcome::Manual, "Only one monitor present; plug in a second (ideally a different scale) and run again. Rect and scale of this one are in data.", data)
        } else {
            rep("monitors", Outcome::Pass, format!("{n} monitors enumerated with rect and effective DPI each; compare against Settings > Display."), data)
        })
    }

    fn step_place_on_cursor_monitor() -> Result<Report, String> {
        let (h, ..) = ensure()?;
        let m = cursor_monitor();
        let want = place(h, m)?;
        show_no_activate(h);
        let got = win_rect(h).ok_or("GetWindowRect failed")?;
        let n = all_monitors().len();
        let ok = got == want;
        let data = json!({"monitors": n, "computed": rect_json(want), "actual": rect_json(got), "dpi": monitor_dpi(m)});
        let detail = format!("Placed at top centre of the monitor under the cursor: computed ({}, {}) {}x{}, actual ({}, {}) {}x{}.", want.left, want.top, want.width(), want.height(), got.left, got.top, got.width(), got.height());
        Ok(if !ok {
            rep("place_on_cursor_monitor", Outcome::Fail, detail, data)
        } else if n < 2 {
            rep("place_on_cursor_monitor", Outcome::Manual, format!("{detail} Only one monitor, so moving between monitors is untested."), data)
        } else {
            rep("place_on_cursor_monitor", Outcome::Pass, detail, data)
        })
    }

    fn step_fullscreen() -> Result<Report, String> {
        let state = unsafe { SHQueryUserNotificationState() }.map_err(|e| format!("SHQueryUserNotificationState: {e}"))?;
        let name = match state.0 {
            1 => "QUNS_NOT_PRESENT",
            2 => "QUNS_BUSY (a fullscreen app is in front)",
            3 => "QUNS_RUNNING_D3D_FULL_SCREEN (exclusive fullscreen)",
            4 => "QUNS_PRESENTATION_MODE",
            5 => "QUNS_ACCEPTS_NOTIFICATIONS (normal)",
            6 => "QUNS_QUIET_TIME",
            7 => "QUNS_APP",
            _ => "unknown",
        };
        Ok(rep("fullscreen", Outcome::Manual, format!("State now: {name}. Test: (1) play a video borderless fullscreen (browser F11 or a player) and run this step; (2) start a game in exclusive fullscreen and run it via --proto from another window. Note the state and whether the pill is visible over it."), json!({"state": state.0, "name": name})))
    }

    fn step_display_change() -> Result<Report, String> {
        let _ = ensure()?;
        let d = DISPLAY_CHANGES.load(Ordering::SeqCst);
        let p = DPI_CHANGES.load(Ordering::SeqCst);
        Ok(rep("display_change", Outcome::Manual, format!("Received WM_DISPLAYCHANGE x{d}, WM_DPICHANGED x{p} so far (each one re-places the pill). Change scale or resolution in Settings > Display, then run this step again in the same process and check the pill is still top centre at the new size."), json!({"wm_displaychange": d, "wm_dpichanged": p})))
    }

    fn step_close() -> Result<Report, String> {
        let island = ISLAND.lock().map_err(|_| "state lock poisoned")?.take();
        let Some(i) = island else {
            return Ok(rep("close", Outcome::Skipped, "No pill is open.", Value::Null));
        };
        unsafe { PostMessageW(Some(hw(i.hwnd)), WM_CLOSE, WPARAM(0), LPARAM(0)) }.map_err(|e| format!("PostMessageW: {e}"))?;
        let joined = i.thread.join().is_ok();
        let gone = !unsafe { IsWindow(Some(hw(i.hwnd))) }.as_bool();
        let ok = joined && gone;
        Ok(rep("close", if ok { Outcome::Pass } else { Outcome::Fail }, format!("Window destroyed {gone}, window thread joined {joined}."), json!({"destroyed": gone, "thread_joined": joined})))
    }

    pub fn run(step: &str) -> Report {
        let r = match step {
            "create" => step_create(),
            "show_no_focus" => step_show_no_focus(),
            "take_keyboard" => step_take_keyboard(),
            "hand_back" => step_hand_back(),
            "taskbar_flags" => step_taskbar_flags(),
            "monitors" => step_monitors(),
            "place_on_cursor_monitor" => step_place_on_cursor_monitor(),
            "fullscreen" => step_fullscreen(),
            "display_change" => step_display_change(),
            "close" => step_close(),
            _ => Ok(rep(step, Outcome::Skipped, format!("No island step called {step}."), Value::Null)),
        };
        r.unwrap_or_else(|e| rep(step, Outcome::Fail, e, Value::Null))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn logical_to_physical_scales_and_rounds() {
        assert_eq!(logical_to_physical(220.0, 96), 220);
        assert_eq!(logical_to_physical(220.0, 144), 330);
        assert_eq!(logical_to_physical(36.0, 120), 45);
        assert_eq!(logical_to_physical(6.0, 168), 11); // 10.5 rounds away from zero
    }

    #[test]
    fn top_centre_on_primary_at_100_percent() {
        let r = pill_rect(Rect::new(0, 0, 1920, 1080), 96);
        assert_eq!(r, Rect::new(850, 0, 1070, 36));
    }

    #[test]
    fn top_centre_at_150_percent() {
        let r = pill_rect(Rect::new(0, 0, 2880, 1620), 144);
        assert_eq!((r.width(), r.height(), r.top), (330, 54, 0));
        assert_eq!(r.left, 1275);
    }

    #[test]
    fn top_centre_follows_negative_origin_monitor() {
        let r = pill_rect(Rect::new(-1920, -200, 0, 880), 96);
        assert_eq!(r, Rect::new(-1070, -200, -850, -164));
    }

    #[test]
    fn ex_style_has_the_three_bits_and_no_appwindow() {
        let s = island_ex_style();
        assert_eq!(s, 0x0800_0088);
        assert_eq!(missing_bits(s, island_ex_style()), 0);
        assert_eq!(s & WS_EX_APPWINDOW_BIT, 0);
    }

    #[test]
    fn missing_bits_reports_what_is_absent() {
        assert_eq!(missing_bits(WS_EX_TOPMOST_BIT, island_ex_style()), WS_EX_NOACTIVATE_BIT | WS_EX_TOOLWINDOW_BIT);
    }

    #[test]
    fn scale_from_dpi_is_ratio_to_96() {
        assert!((scale_from_dpi(192) - 2.0).abs() < f64::EPSILON);
    }
}
