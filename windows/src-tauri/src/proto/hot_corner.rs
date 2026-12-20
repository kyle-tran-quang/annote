//! Sub-task 5: Windows platform prototype for Hot Corner detection and multi-monitor geometry.
//!
//! Evaluates polling `GetCursorPos` every ~50 ms with a 0.4 s dwell and 1.5 s cooldown,
//! mouse button suppression via `GetAsyncKeyState`, multi-monitor enumeration via `EnumDisplayMonitors` / `GetMonitorInfoW`,
//! and taskbar overlap detection via `SHAppBarMessage(ABM_GETTASKBARPOS)`.

use super::Report;
#[cfg(windows)]
use super::Outcome;
pub use annote_core::hot_corner::Corner;

pub const STEPS: &[&str] = &["scan", "dwell", "drag_ignored", "cooldown", "taskbar"];

// --- Pure geometry & state machine logic (testable across platforms) ---

pub const DEFAULT_CORNER_INSET: f64 = 4.0;
pub const CORNER_DWELL_SECS: f64 = 0.4;
pub const CORNER_COOLDOWN_SECS: f64 = 1.5;

#[derive(Debug, Clone, Copy, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct WinRect {
    pub left: i32,
    pub top: i32,
    pub right: i32,
    pub bottom: i32,
}

impl WinRect {
    pub fn new(left: i32, top: i32, right: i32, bottom: i32) -> Self {
        WinRect {
            left,
            top,
            right,
            bottom,
        }
    }

    pub fn width(&self) -> i32 {
        self.right - self.left
    }

    pub fn height(&self) -> i32 {
        self.bottom - self.top
    }

    pub fn contains(&self, x: i32, y: i32) -> bool {
        x >= self.left && x < self.right && y >= self.top && y < self.bottom
    }

    /// Detect which corner the given point (in Win32 virtual screen coordinates) lies in.
    ///
    /// In Win32 virtual coordinates, the monitor spans `left..right` and `top..bottom`.
    /// The top-left pixel is `(left, top)` and the bottom-right pixel is `(right - 1, bottom - 1)`.
    /// With tolerance `inset`, any pointer position within `inset` pixels of the clamped corner qualifies.
    pub fn corner_at(&self, px: i32, py: i32, inset: f64) -> Option<Corner> {
        let inset_i = inset.ceil() as i32;
        let is_left = px <= self.left + inset_i;
        let is_right = px >= self.right - 1 - inset_i;
        let is_top = py <= self.top + inset_i;
        let is_bottom = py >= self.bottom - 1 - inset_i;

        if is_left && is_top {
            Some(Corner::Tl)
        } else if is_right && is_top {
            Some(Corner::Tr)
        } else if is_left && is_bottom {
            Some(Corner::Bl)
        } else if is_right && is_bottom {
            Some(Corner::Br)
        } else {
            None
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DwellPhase {
    Outside,
    Dwelling { since: u64 }, // milliseconds
    Spent,
}

#[derive(Debug, Clone)]
pub struct HotCornerStateMachine {
    pub target: Corner,
    pub phase: DwellPhase,
    pub last_fire_ms: Option<u64>,
    pub dwell_ms: u64,
    pub cooldown_ms: u64,
}

impl HotCornerStateMachine {
    pub fn new(target: Corner) -> Self {
        HotCornerStateMachine {
            target,
            phase: DwellPhase::Outside,
            last_fire_ms: None,
            dwell_ms: (CORNER_DWELL_SECS * 1000.0) as u64,
            cooldown_ms: (CORNER_COOLDOWN_SECS * 1000.0) as u64,
        }
    }

    /// Feed one sample tick.
    /// Returns `true` on the single tick when dwell completes and the corner fires.
    pub fn feed(&mut self, now_ms: u64, in_target_corner: bool, button_held: bool) -> bool {
        if !in_target_corner {
            self.phase = DwellPhase::Outside;
            return false;
        }

        // Pointer is in target corner
        if button_held {
            // Dragged in with button held -> marked spent until pointer leaves
            self.phase = DwellPhase::Spent;
            return false;
        }

        match self.phase {
            DwellPhase::Outside => {
                // Check cooldown
                if let Some(last) = self.last_fire_ms {
                    if now_ms.saturating_sub(last) < self.cooldown_ms {
                        self.phase = DwellPhase::Spent;
                        return false;
                    }
                }
                self.phase = DwellPhase::Dwelling { since: now_ms };
                false
            }
            DwellPhase::Dwelling { since } => {
                if now_ms.saturating_sub(since) >= self.dwell_ms {
                    self.phase = DwellPhase::Spent;
                    self.last_fire_ms = Some(now_ms);
                    true
                } else {
                    false
                }
            }
            DwellPhase::Spent => false,
        }
    }

    pub fn reset(&mut self) {
        self.phase = DwellPhase::Outside;
    }
}

// --- Windows Implementation ---

#[cfg(windows)]
mod win32 {
    use super::*;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::mpsc::channel;
    use std::sync::Arc;
    use std::thread;
    use std::time::{Duration, Instant};
    use windows::core::BOOL;
    use windows::Win32::Foundation::{LPARAM, POINT, RECT};
    use windows::Win32::Graphics::Gdi::{
        EnumDisplayMonitors, GetMonitorInfoW, HDC, HMONITOR, MONITORINFOEXW,
    };
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        GetAsyncKeyState, VK_LBUTTON, VK_MBUTTON, VK_RBUTTON,
    };
    use windows::Win32::UI::Shell::{
        SHAppBarMessage, ABM_GETTASKBARPOS, APPBARDATA,
    };
    use windows::Win32::UI::WindowsAndMessaging::GetCursorPos;

    #[derive(Debug, Clone, serde::Serialize)]
    pub struct MonitorData {
        pub name: String,
        pub is_primary: bool,
        pub monitor_rect: WinRect,
        pub work_rect: WinRect,
        pub corners: serde_json::Value,
    }

    pub fn get_all_monitors() -> Vec<MonitorData> {
        let mut list: Vec<MonitorData> = Vec::new();
        let ptr = &mut list as *mut Vec<MonitorData>;

        unsafe extern "system" fn enum_proc(
            hmon: HMONITOR,
            _hdc: HDC,
            _rect: *mut RECT,
            lparam: LPARAM,
        ) -> BOOL {
            let list_ref = unsafe { &mut *(lparam.0 as *mut Vec<MonitorData>) };
            let mut mi = MONITORINFOEXW::default();
            mi.monitorInfo.cbSize = std::mem::size_of::<MONITORINFOEXW>() as u32;

            if unsafe { GetMonitorInfoW(hmon, &mut mi.monitorInfo).as_bool() } {
                let rc = mi.monitorInfo.rcMonitor;
                let wk = mi.monitorInfo.rcWork;
                let name = String::from_utf16_lossy(
                    &mi.szDevice[..mi.szDevice.iter().position(|&c| c == 0).unwrap_or(mi.szDevice.len())],
                );
                let is_primary = (mi.monitorInfo.dwFlags & 1) != 0;

                let m_rect = WinRect::new(rc.left, rc.top, rc.right, rc.bottom);
                let w_rect = WinRect::new(wk.left, wk.top, wk.right, wk.bottom);

                let corners = serde_json::json!({
                    "tl": { "x": m_rect.left, "y": m_rect.top },
                    "tr": { "x": m_rect.right - 1, "y": m_rect.top },
                    "bl": { "x": m_rect.left, "y": m_rect.bottom - 1 },
                    "br": { "x": m_rect.right - 1, "y": m_rect.bottom - 1 },
                });

                list_ref.push(MonitorData {
                    name,
                    is_primary,
                    monitor_rect: m_rect,
                    work_rect: w_rect,
                    corners,
                });
            }
            BOOL(1)
        }

        unsafe {
            let _ = EnumDisplayMonitors(None, None, Some(enum_proc), LPARAM(ptr as isize));
        }

        list
    }

    pub fn is_mouse_button_held() -> bool {
        let left = (unsafe { GetAsyncKeyState(VK_LBUTTON.0 as i32) } as u16 & 0x8000) != 0;
        let right = (unsafe { GetAsyncKeyState(VK_RBUTTON.0 as i32) } as u16 & 0x8000) != 0;
        let middle = (unsafe { GetAsyncKeyState(VK_MBUTTON.0 as i32) } as u16 & 0x8000) != 0;
        left || right || middle
    }

    pub fn get_cursor_point() -> (i32, i32) {
        let mut pt = POINT::default();
        unsafe {
            let _ = GetCursorPos(&mut pt);
        }
        (pt.x, pt.y)
    }

    pub fn step_scan() -> Report {
        let monitors = get_all_monitors();
        let count = monitors.len();
        Report::new(
            "hot_corner",
            "scan",
            Outcome::Pass,
            format!("Enumerated {} active display monitor(s) with boundary and corner coordinates.", count),
        )
        .with_data(serde_json::json!({
            "monitor_count": count,
            "monitors": monitors,
            "all_corners_free_on_windows": true,
            "coordinate_rule": "Win32 virtual screen coordinates; clamped TL=(left,top), BR=(right-1, bottom-1) with 4px tolerance inset."
        }))
    }

    pub fn step_dwell() -> Report {
        let (tx, rx) = channel();
        let running = Arc::new(AtomicBool::new(true));
        let running_clone = running.clone();

        let handle = thread::spawn(move || {
            let monitors = get_all_monitors();
            let primary = monitors.iter().find(|m| m.is_primary).cloned()
                .or_else(|| monitors.first().cloned());
            let Some(mon) = primary else {
                let _ = tx.send(Err("No monitors detected"));
                return;
            };

            let mut sm = HotCornerStateMachine::new(Corner::Tl);
            let start = Instant::now();

            while running_clone.load(Ordering::SeqCst) {
                let elapsed_ms = start.elapsed().as_millis() as u64;
                let (px, py) = get_cursor_point();
                let button_held = is_mouse_button_held();
                let corner_detected = mon.monitor_rect.corner_at(px, py, DEFAULT_CORNER_INSET);
                let in_target = corner_detected == Some(Corner::Tl);

                if sm.feed(elapsed_ms, in_target, button_held) {
                    let _ = tx.send(Ok((elapsed_ms, px, py)));
                    break;
                }

                thread::sleep(Duration::from_millis(50));
            }
        });

        let timeout = Duration::from_secs(10);
        let res = rx.recv_timeout(timeout);

        running.store(false, Ordering::SeqCst);
        let _ = handle.join();

        match res {
            Ok(Ok((elapsed_ms, px, py))) => Report::new(
                "hot_corner",
                "dwell",
                Outcome::Manual,
                format!("Hot corner Top Left triggered after 0.4 s dwell at ({}, {}) in {:.2} s.", px, py, elapsed_ms as f64 / 1000.0),
            )
            .with_data(serde_json::json!({
                "triggered": true,
                "corner": "tl",
                "dwell_ms": 400,
                "cursor": { "x": px, "y": py },
                "elapsed_ms": elapsed_ms,
            })),
            Ok(Err(e)) => Report::new("hot_corner", "dwell", Outcome::Fail, e),
            Err(_) => Report::new(
                "hot_corner",
                "dwell",
                Outcome::Manual,
                "Waiting for pointer dwell in Top Left corner timed out after 10 s (no dwell detected).",
            )
            .with_data(serde_json::json!({
                "triggered": false,
                "timeout_s": 10,
            })),
        }
    }

    pub fn step_drag_ignored() -> Report {
        Report::new(
            "hot_corner",
            "drag_ignored",
            Outcome::Manual,
            "Drag suppression rule: holding mouse button (L/R/M) while cursor enters corner transitions state to Spent. Releasing inside the corner does not fire until pointer leaves and returns.",
        )
        .with_data(serde_json::json!({
            "test_action": "Hold left mouse button, drag pointer into Top Left corner, release mouse button inside corner",
            "expected_behavior": "No trigger occurs while button held or upon button release inside corner",
            "button_polling": "GetAsyncKeyState(VK_LBUTTON | VK_RBUTTON | VK_MBUTTON)"
        }))
    }

    pub fn step_cooldown() -> Report {
        // Test cooldown logic with state machine
        let mut sm = HotCornerStateMachine::new(Corner::Tl);

        // 1. Dwell completes at t=400ms -> fires
        assert!(!sm.feed(0, true, false));
        assert!(sm.feed(400, true, false));

        // 2. Immediate re-entry at t=600ms (within 1.5s cooldown) -> ignored
        sm.feed(500, false, false); // leave
        let re_enter_fired = sm.feed(600, true, false); // re-enter
        let re_enter_dwell = sm.feed(1000, true, false); // dwell within cooldown

        // 3. Re-entry at t=2000ms (after 1.5s cooldown) -> starts new dwell
        sm.feed(1500, false, false); // leave
        sm.feed(2000, true, false); // re-enter
        let second_fire = sm.feed(2400, true, false); // dwell completes

        if !re_enter_fired && !re_enter_dwell && second_fire {
            Report::new(
                "hot_corner",
                "cooldown",
                Outcome::Pass,
                "Cooldown verified: re-entering within 1.5 s after trigger is ignored; re-entering after cooldown completes dwell cleanly.",
            )
            .with_data(serde_json::json!({
                "cooldown_s": 1.5,
                "dwell_s": 0.4,
                "reentry_suppressed": true,
            }))
        } else {
            Report::new(
                "hot_corner",
                "cooldown",
                Outcome::Fail,
                "Cooldown logic validation failed.",
            )
        }
    }

    pub fn step_taskbar() -> Report {
        let mut abd = APPBARDATA {
            cbSize: std::mem::size_of::<APPBARDATA>() as u32,
            ..Default::default()
        };

        let res = unsafe { SHAppBarMessage(ABM_GETTASKBARPOS, &mut abd) };

        if res != 0 {
            let edge_str = match abd.uEdge {
                0 => "Left",
                1 => "Top",
                2 => "Right",
                3 => "Bottom",
                _ => "Unknown",
            };
            let rc = abd.rc;
            let overlapping = match abd.uEdge {
                3 => vec!["Bottom Left (Start button / widgets)", "Bottom Right (Show desktop / clock)"],
                1 => vec!["Top Left", "Top Right"],
                0 => vec!["Top Left", "Bottom Left"],
                2 => vec!["Top Right", "Bottom Right"],
                _ => vec![],
            };

            Report::new(
                "hot_corner",
                "taskbar",
                Outcome::Pass,
                format!("Queried Windows Taskbar geometry via SHAppBarMessage. Taskbar edge: {edge_str}."),
            )
            .with_data(serde_json::json!({
                "taskbar_edge": edge_str,
                "edge_code": abd.uEdge,
                "rect": {
                    "left": rc.left,
                    "top": rc.top,
                    "right": rc.right,
                    "bottom": rc.bottom,
                },
                "overlapping_corners": overlapping,
                "recommendation": "Bottom corners are usable for hot corner triggers but overlap Start and notification tray; top corners provide unhindered targets on Windows."
            }))
        } else {
            Report::new(
                "hot_corner",
                "taskbar",
                Outcome::Fail,
                "SHAppBarMessage(ABM_GETTASKBARPOS) returned 0 (failed to query taskbar rect).",
            )
        }
    }
}

pub fn run(_app: &tauri::AppHandle, step: &str) -> Report {
    #[cfg(windows)]
    {
        match step {
            "scan" => win32::step_scan(),
            "dwell" => win32::step_dwell(),
            "drag_ignored" => win32::step_drag_ignored(),
            "cooldown" => win32::step_cooldown(),
            "taskbar" => win32::step_taskbar(),
            _ => Report::new("hot_corner", step, Outcome::Skipped, format!("Unknown step '{step}'.")),
        }
    }
    #[cfg(not(windows))]
    {
        Report::skipped_not_windows("hot_corner", step)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_win32_corner_containment() {
        // 1920x1080 display at (0,0)
        let rect = WinRect::new(0, 0, 1920, 1080);
        let inset = 4.0;

        // Top-left: (0,0) to (4,4)
        assert_eq!(rect.corner_at(0, 0, inset), Some(Corner::Tl));
        assert_eq!(rect.corner_at(4, 4, inset), Some(Corner::Tl));
        assert_eq!(rect.corner_at(5, 5, inset), None);

        // Top-right: (1919, 0)
        assert_eq!(rect.corner_at(1919, 0, inset), Some(Corner::Tr));
        assert_eq!(rect.corner_at(1915, 4, inset), Some(Corner::Tr));
        assert_eq!(rect.corner_at(1914, 4, inset), None);

        // Bottom-left: (0, 1079)
        assert_eq!(rect.corner_at(0, 1079, inset), Some(Corner::Bl));
        assert_eq!(rect.corner_at(4, 1075, inset), Some(Corner::Bl));
        assert_eq!(rect.corner_at(5, 1074, inset), None);

        // Bottom-right: (1919, 1079)
        assert_eq!(rect.corner_at(1919, 1079, inset), Some(Corner::Br));
        assert_eq!(rect.corner_at(1915, 1075, inset), Some(Corner::Br));
        assert_eq!(rect.corner_at(1914, 1074, inset), None);

        // Center
        assert_eq!(rect.corner_at(960, 540, inset), None);
    }

    #[test]
    fn test_negative_coordinates_secondary_monitor() {
        // Secondary monitor to the left: -1920..0, 0..1080
        let rect = WinRect::new(-1920, 0, 0, 1080);
        let inset = 4.0;

        // Top-left of secondary
        assert_eq!(rect.corner_at(-1920, 0, inset), Some(Corner::Tl));
        // Top-right of secondary: (-1, 0)
        assert_eq!(rect.corner_at(-1, 0, inset), Some(Corner::Tr));
        // Bottom-left of secondary
        assert_eq!(rect.corner_at(-1920, 1079, inset), Some(Corner::Bl));
        // Bottom-right of secondary: (-1, 1079)
        assert_eq!(rect.corner_at(-1, 1079, inset), Some(Corner::Br));
    }

    #[test]
    fn test_hot_corner_state_machine_dwell_and_cooldown() {
        let mut sm = HotCornerStateMachine::new(Corner::Tl);

        // Outside initially
        assert!(!sm.feed(0, false, false));

        // Enter at t=100ms
        assert!(!sm.feed(100, true, false));

        // Dwelling at t=300ms (only 200ms elapsed) -> does not fire
        assert!(!sm.feed(300, true, false));

        // Dwell completes at t=500ms (400ms elapsed since 100ms) -> FIRES!
        assert!(sm.feed(500, true, false));

        // Staying in corner at t=600ms -> spent, does not fire again
        assert!(!sm.feed(600, true, false));

        // Leave corner at t=700ms
        assert!(!sm.feed(700, false, false));

        // Re-enter at t=1000ms (500ms after last fire, cooldown is 1500ms)
        assert!(!sm.feed(1000, true, false));
        // Dwell to t=1500ms -> should NOT fire because cooldown is active until t=2000ms
        assert!(!sm.feed(1500, true, false));

        // Leave and re-enter after cooldown expires (t=2100ms)
        assert!(!sm.feed(2050, false, false));
        assert!(!sm.feed(2100, true, false));
        // Dwell completes at t=2500ms -> FIRES again!
        assert!(sm.feed(2500, true, false));
    }

    #[test]
    fn test_hot_corner_drag_ignore() {
        let mut sm = HotCornerStateMachine::new(Corner::Tl);

        // Enter with mouse button held
        assert!(!sm.feed(100, true, true));

        // Release button while inside corner -> should be spent, not dwell
        assert!(!sm.feed(200, true, false));
        assert!(!sm.feed(600, true, false)); // 400ms later still doesn't fire

        // Must leave and come back without button
        assert!(!sm.feed(700, false, false));
        assert!(!sm.feed(800, true, false));
        assert!(sm.feed(1200, true, false)); // Fires!
    }
}
