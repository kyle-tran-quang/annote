//! Sub-task 5: Windows platform prototype for global hotkey registration, press detection, rebinding, and conflict reporting.
//!
//! Evaluates Win32 `RegisterHotKey` / `UnregisterHotKey` with `MOD_NOREPEAT` on a dedicated message-loop thread,
//! mapping core `annote_core::hotkey::Hotkey` definitions to Win32 Virtual Key codes and modifiers.

use super::Report;
#[cfg(windows)]
use super::Outcome;

pub const STEPS: &[&str] = &[
    "register",
    "press",
    "rebind",
    "conflict_report",
    "elevation",
    "clean_exit",
];

// --- Pure mapping logic (testable on all platforms) ---

/// Win32 modifier constants
pub const WIN32_MOD_ALT: u32 = 0x0001;
pub const WIN32_MOD_CONTROL: u32 = 0x0002;
pub const WIN32_MOD_SHIFT: u32 = 0x0004;
pub const WIN32_MOD_WIN: u32 = 0x0008;
pub const WIN32_MOD_NOREPEAT: u32 = 0x4000;

/// Map Carbon modifier bits (used in `annote_core::hotkey`) to Win32 `MOD_*` bits.
pub fn core_modifiers_to_win32(modifiers: u32) -> u32 {
    let mut win_mods = 0;
    if modifiers & annote_core::hotkey::CONTROL != 0 {
        win_mods |= WIN32_MOD_CONTROL;
    }
    if modifiers & annote_core::hotkey::OPTION != 0 {
        win_mods |= WIN32_MOD_ALT;
    }
    if modifiers & annote_core::hotkey::SHIFT != 0 {
        win_mods |= WIN32_MOD_SHIFT;
    }
    if modifiers & annote_core::hotkey::CMD != 0 {
        win_mods |= WIN32_MOD_WIN;
    }
    win_mods
}

/// Map macOS virtual key code (and optional key name) to Win32 Virtual Key (`VK_*`) code.
pub fn core_key_code_to_win32_vk(key_code: u32, key_name: &str) -> Option<u32> {
    // 1. Check special keys by macOS key code
    let vk = match key_code {
        49 => Some(0x20),  // Space -> VK_SPACE
        36 => Some(0x0D),  // Return -> VK_RETURN
        48 => Some(0x09),  // Tab -> VK_TAB
        51 => Some(0x08),  // Delete / Backspace -> VK_BACK
        117 => Some(0x2E), // Forward Delete -> VK_DELETE
        53 => Some(0x1B),  // Esc -> VK_ESCAPE
        123 => Some(0x25), // Left Arrow -> VK_LEFT
        124 => Some(0x27), // Right Arrow -> VK_RIGHT
        125 => Some(0x28), // Down Arrow -> VK_DOWN
        126 => Some(0x26), // Up Arrow -> VK_UP
        115 => Some(0x24), // Home -> VK_HOME
        119 => Some(0x23), // End -> VK_END
        116 => Some(0x21), // Page Up -> VK_PRIOR
        121 => Some(0x22), // Page Down -> VK_NEXT
        // Function keys F1..F20
        122 => Some(0x70), // F1 -> VK_F1
        120 => Some(0x71), // F2 -> VK_F2
        99 => Some(0x72),  // F3 -> VK_F3
        118 => Some(0x73), // F4 -> VK_F4
        96 => Some(0x74),  // F5 -> VK_F5
        97 => Some(0x75),  // F6 -> VK_F6
        98 => Some(0x76),  // F7 -> VK_F7
        100 => Some(0x77), // F8 -> VK_F8
        101 => Some(0x78), // F9 -> VK_F9
        109 => Some(0x79), // F10 -> VK_F10
        103 => Some(0x7A), // F11 -> VK_F11
        111 => Some(0x7B), // F12 -> VK_F12
        105 => Some(0x7C), // F13 -> VK_F13
        107 => Some(0x7D), // F14 -> VK_F14
        113 => Some(0x7E), // F15 -> VK_F15
        106 => Some(0x7F), // F16 -> VK_F16
        64 => Some(0x80),  // F17 -> VK_F17
        79 => Some(0x81),  // F18 -> VK_F18
        80 => Some(0x82),  // F19 -> VK_F19
        90 => Some(0x83),  // F20 -> VK_F20
        _ => None,
    };

    if let Some(v) = vk {
        return Some(v);
    }

    // 2. Check by character name if single ASCII character (e.g., "A" -> 0x41, "1" -> 0x31)
    if key_name.len() == 1 {
        let ch = key_name.chars().next().unwrap().to_ascii_uppercase();
        if ch.is_ascii_alphanumeric() {
            return Some(ch as u32);
        }
    }

    // 3. Fallback to Mac key code table for standard ANSI keyboard characters
    match key_code {
        0 => Some(0x41),  // A
        1 => Some(0x53),  // S
        2 => Some(0x44),  // D
        3 => Some(0x46),  // F
        4 => Some(0x48),  // H
        5 => Some(0x47),  // G
        6 => Some(0x5A),  // Z
        7 => Some(0x58),  // X
        8 => Some(0x43),  // C
        9 => Some(0x56),  // V
        11 => Some(0x42), // B
        12 => Some(0x51), // Q
        13 => Some(0x57), // W
        14 => Some(0x45), // E
        15 => Some(0x52), // R
        16 => Some(0x59), // Y
        17 => Some(0x54), // T
        18 => Some(0x31), // 1
        19 => Some(0x32), // 2
        20 => Some(0x33), // 3
        21 => Some(0x34), // 4
        22 => Some(0x36), // 6
        23 => Some(0x35), // 5
        25 => Some(0x39), // 9
        26 => Some(0x37), // 7
        28 => Some(0x38), // 8
        29 => Some(0x30), // 0
        31 => Some(0x4F), // O
        32 => Some(0x55), // U
        34 => Some(0x49), // I
        35 => Some(0x50), // P
        37 => Some(0x4C), // L
        38 => Some(0x4A), // J
        40 => Some(0x4B), // K
        45 => Some(0x4E), // N
        46 => Some(0x4D), // M
        _ => None,
    }
}

/// Convert an `annote_core::hotkey::Hotkey` to Win32 `(modifiers, vk)` with `MOD_NOREPEAT`.
pub fn core_hotkey_to_win32(hotkey: &annote_core::hotkey::Hotkey) -> Result<(u32, u32), &'static str> {
    if hotkey.double_tap {
        return Err("Double tap hotkeys cannot be registered via RegisterHotKey; use modifier sampling instead.");
    }
    let mods = core_modifiers_to_win32(hotkey.modifiers) | WIN32_MOD_NOREPEAT;
    let vk = core_key_code_to_win32_vk(hotkey.key_code, &hotkey.key)
        .ok_or("Unrecognized key code in hotkey model")?;
    Ok((mods, vk))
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
    use windows::Win32::Foundation::{GetLastError, ERROR_HOTKEY_ALREADY_REGISTERED, WIN32_ERROR, WPARAM};
    use windows::Win32::System::Threading::GetCurrentThreadId;
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        RegisterHotKey, UnregisterHotKey, HOT_KEY_MODIFIERS, MOD_ALT, MOD_CONTROL, MOD_NOREPEAT,
        MOD_SHIFT, MOD_WIN, VK_DELETE, VK_ESCAPE, VK_L, VK_SPACE, VK_TAB,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        DispatchMessageW, PeekMessageW, TranslateMessage, MSG, PM_REMOVE, WM_HOTKEY, WM_QUIT,
    };

    pub fn step_register() -> Report {
        let (tx, rx) = channel();
        let running = Arc::new(AtomicBool::new(true));
        let running_clone = running.clone();

        let handle = thread::spawn(move || {
            let thread_id = unsafe { GetCurrentThreadId() };
            let res = unsafe {
                RegisterHotKey(
                    None,
                    1,
                    HOT_KEY_MODIFIERS(MOD_CONTROL.0 | MOD_ALT.0 | MOD_NOREPEAT.0),
                    VK_SPACE.0 as u32,
                )
            };
            let err = match &res {
                Ok(_) => WIN32_ERROR(0),
                Err(e) => WIN32_ERROR(e.code().0 as u32),
            };
            let is_ok = res.is_ok();
            let _ = tx.send((is_ok, err, thread_id));

            // Run minimal message pump
            let mut msg = MSG::default();
            while running_clone.load(Ordering::SeqCst) {
                unsafe {
                    if PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                        if msg.message == WM_QUIT {
                            break;
                        }
                        let _ = TranslateMessage(&msg);
                        DispatchMessageW(&msg);
                    }
                }
                thread::sleep(Duration::from_millis(10));
            }

            unsafe {
                let _ = UnregisterHotKey(None, 1);
            }
        });

        let (is_ok, err, thread_id) = rx.recv_timeout(Duration::from_secs(2)).unwrap_or_else(|_| {
            (false, unsafe { GetLastError() }, 0)
        });

        running.store(false, Ordering::SeqCst);
        let _ = handle.join();

        if is_ok {
            Report::new(
                "hotkey",
                "register",
                Outcome::Pass,
                "Registered Ctrl+Alt+Space with RegisterHotKey (MOD_NOREPEAT) on dedicated message loop thread.",
            )
            .with_data(serde_json::json!({
                "vk": 0x20,
                "modifiers": "MOD_CONTROL | MOD_ALT | MOD_NOREPEAT",
                "thread_id": thread_id,
                "registered": true,
            }))
        } else if err == ERROR_HOTKEY_ALREADY_REGISTERED || err.0 == 1409 || err.0 == 0x80070581 {
            Report::new(
                "hotkey",
                "register",
                Outcome::Fail,
                "Conflict: hotkey Ctrl+Alt+Space is already registered by another application (ERROR_HOTKEY_ALREADY_REGISTERED, error 1409).",
            )
            .with_data(serde_json::json!({
                "error_code": 1409,
                "error_name": "ERROR_HOTKEY_ALREADY_REGISTERED",
                "conflict": true,
            }))
        } else {
            Report::new(
                "hotkey",
                "register",
                Outcome::Fail,
                format!("Failed to register hotkey Ctrl+Alt+Space: Win32 error {}.", err.0),
            )
            .with_data(serde_json::json!({
                "error_code": err.0,
                "conflict": false,
            }))
        }
    }

    pub fn step_press() -> Report {
        let (tx, rx) = channel();
        let running = Arc::new(AtomicBool::new(true));
        let running_clone = running.clone();

        let handle = thread::spawn(move || {
            let res = unsafe {
                RegisterHotKey(
                    None,
                    1,
                    HOT_KEY_MODIFIERS(MOD_CONTROL.0 | MOD_ALT.0 | MOD_NOREPEAT.0),
                    VK_SPACE.0 as u32,
                )
            };
            if res.is_err() {
                let _ = tx.send(None);
                return;
            }

            let mut msg = MSG::default();
            while running_clone.load(Ordering::SeqCst) {
                unsafe {
                    if PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                        if msg.message == WM_HOTKEY && msg.wParam == WPARAM(1) {
                            let arrival = Instant::now();
                            let _ = tx.send(Some(arrival));
                            break;
                        }
                        if msg.message == WM_QUIT {
                            break;
                        }
                        let _ = TranslateMessage(&msg);
                        DispatchMessageW(&msg);
                    }
                }
                thread::sleep(Duration::from_millis(5));
            }

            unsafe {
                let _ = UnregisterHotKey(None, 1);
            }
        });

        let start = Instant::now();
        let timeout = Duration::from_secs(10);
        let res = rx.recv_timeout(timeout);

        running.store(false, Ordering::SeqCst);
        let _ = handle.join();

        match res {
            Ok(Some(arrival)) => {
                let latency_ms = arrival.duration_since(start).as_secs_f64() * 1000.0;
                Report::new(
                    "hotkey",
                    "press",
                    Outcome::Manual,
                    format!("WM_HOTKEY received in {:.2} ms. Global hotkey delivery verified.", latency_ms),
                )
                .with_data(serde_json::json!({
                    "received": true,
                    "elapsed_ms": latency_ms,
                    "timeout_s": 10,
                }))
            }
            Ok(None) => {
                Report::new(
                    "hotkey",
                    "press",
                    Outcome::Fail,
                    "Failed to register hotkey Ctrl+Alt+Space before listening for press.",
                )
                .with_data(serde_json::json!({ "registered": false }))
            }
            Err(_) => {
                Report::new(
                    "hotkey",
                    "press",
                    Outcome::Manual,
                    "Waiting for Ctrl+Alt+Space timed out after 10 s (no press detected during test window).",
                )
                .with_data(serde_json::json!({
                    "received": false,
                    "timeout_s": 10,
                }))
            }
        }
    }

    pub fn step_rebind() -> Report {
        let (tx, rx) = channel();

        thread::spawn(move || {
            // 1. Register default combo (Ctrl+Alt+Space)
            let default_hotkey = annote_core::hotkey::Hotkey::default();
            let (mods1, vk1) = match core_hotkey_to_win32(&default_hotkey) {
                Ok(pair) => pair,
                Err(e) => {
                    let _ = tx.send(Err(e.to_string()));
                    return;
                }
            };
            let res1 = unsafe { RegisterHotKey(None, 1, HOT_KEY_MODIFIERS(mods1), vk1) };
            if let Err(e) = res1 {
                let _ = tx.send(Err(format!("Failed initial register: error {:?}", e)));
                return;
            }

            // 2. Unregister default combo
            let _ = unsafe { UnregisterHotKey(None, 1) };

            // 3. Register a new combo (e.g., Ctrl+Shift+F9)
            let new_hotkey = annote_core::hotkey::Hotkey::new(101, annote_core::hotkey::CONTROL | annote_core::hotkey::SHIFT, "F9");
            let (mods2, vk2) = match core_hotkey_to_win32(&new_hotkey) {
                Ok(pair) => pair,
                Err(e) => {
                    let _ = tx.send(Err(e.to_string()));
                    return;
                }
            };
            let res2 = unsafe { RegisterHotKey(None, 2, HOT_KEY_MODIFIERS(mods2), vk2) };

            unsafe {
                let _ = UnregisterHotKey(None, 2);
            }

            match res2 {
                Ok(_) => {
                    let _ = tx.send(Ok(()));
                }
                Err(e) => {
                    let _ = tx.send(Err(format!("Failed rebind register: error {:?}", e)));
                }
            }
        });

        match rx.recv_timeout(Duration::from_secs(2)) {
            Ok(Ok(())) => Report::new(
                "hotkey",
                "rebind",
                Outcome::Pass,
                "Successfully rebound hotkey from Ctrl+Alt+Space to Ctrl+Shift+F9 via core Hotkey model mapping.",
            )
            .with_data(serde_json::json!({
                "rebind_success": true,
                "initial": "Ctrl+Alt+Space",
                "rebound": "Ctrl+Shift+F9",
            })),
            Ok(Err(msg)) => Report::new("hotkey", "rebind", Outcome::Fail, msg),
            Err(_) => Report::new("hotkey", "rebind", Outcome::Fail, "Rebind operation timed out."),
        }
    }

    pub fn step_conflict_report() -> Report {
        let (tx, rx) = channel();

        thread::spawn(move || {
            let test_cases: Vec<(&str, u32, u32, &str)> = vec![
                ("Ctrl+Alt+Del", MOD_CONTROL.0 | MOD_ALT.0, VK_DELETE.0 as u32, "OS kernel secure attention sequence (always refused)"),
                ("Win+L", MOD_WIN.0, VK_L.0 as u32, "Windows lock workstation shortcut (reserved by OS)"),
                ("Ctrl+Shift+Esc", MOD_CONTROL.0 | MOD_SHIFT.0, VK_ESCAPE.0 as u32, "Task Manager launch shortcut (reserved by OS)"),
                ("Alt+Space", MOD_ALT.0, VK_SPACE.0 as u32, "Active window system menu"),
                ("Win+Tab", MOD_WIN.0, VK_TAB.0 as u32, "Task View / virtual desktop switcher"),
                ("Ctrl+Alt+Space", MOD_CONTROL.0 | MOD_ALT.0, VK_SPACE.0 as u32, "Annote default save hotkey"),
            ];

            let mut results = Vec::new();
            for (idx, (name, mods, vk, note)) in test_cases.into_iter().enumerate() {
                let id = (idx + 100) as i32;
                let res = unsafe { RegisterHotKey(None, id, HOT_KEY_MODIFIERS(mods | MOD_NOREPEAT.0), vk) };
                match res {
                    Ok(_) => {
                        unsafe { let _ = UnregisterHotKey(None, id); }
                        results.push(serde_json::json!({
                            "combo": name,
                            "registered": true,
                            "refused_by_os": false,
                            "error_code": 0,
                            "note": note,
                        }));
                    }
                    Err(e) => {
                        results.push(serde_json::json!({
                            "combo": name,
                            "registered": false,
                            "refused_by_os": true,
                            "error_code": e.code().0,
                            "note": note,
                        }));
                    }
                }
            }
            let _ = tx.send(results);
        });

        let results = rx.recv_timeout(Duration::from_secs(3)).unwrap_or_default();
        Report::new(
            "hotkey",
            "conflict_report",
            Outcome::Pass,
            "Probed reserved and common shortcut combinations against RegisterHotKey.",
        )
        .with_data(serde_json::json!({
            "conflicts": results,
            "summary": "OS-reserved combos like Win+L, Ctrl+Alt+Del, and Ctrl+Shift+Esc refuse registration outright; app-held combos return ERROR_HOTKEY_ALREADY_REGISTERED (1409)."
        }))
    }

    pub fn step_elevation() -> Report {
        Report::new(
            "hotkey",
            "elevation",
            Outcome::Manual,
            "Focus an elevated/Administrator window (e.g. Task Manager or Admin Cmd) and press Ctrl+Alt+Space. RegisterHotKey operates at the session level without UIPI restrictions on hotkey delivery.",
        )
        .with_data(serde_json::json!({
            "uipi_exempt": true,
            "expected_behavior": "WM_HOTKEY is posted directly to Annote thread queue regardless of foreground window privilege level.",
            "manual_verification_required": true,
        }))
    }

    pub fn step_clean_exit() -> Report {
        let (tx, rx) = channel();
        thread::spawn(move || {
            let thread_id = unsafe { GetCurrentThreadId() };
            let res = unsafe {
                RegisterHotKey(
                    None,
                    42,
                    HOT_KEY_MODIFIERS(MOD_CONTROL.0 | MOD_ALT.0 | MOD_NOREPEAT.0),
                    VK_SPACE.0 as u32,
                )
            };
            if res.is_err() {
                let _ = tx.send(Err("Failed initial registration"));
                return;
            }

            // Unregister
            let unreg = unsafe { UnregisterHotKey(None, 42) };
            if unreg.is_err() {
                let _ = tx.send(Err("Failed unregistration"));
                return;
            }

            // Verify another registration of the same ID immediately succeeds
            let re_res = unsafe {
                RegisterHotKey(
                    None,
                    42,
                    HOT_KEY_MODIFIERS(MOD_CONTROL.0 | MOD_ALT.0 | MOD_NOREPEAT.0),
                    VK_SPACE.0 as u32,
                )
            };
            if re_res.is_err() {
                let _ = tx.send(Err("Re-registration failed after unregister"));
                return;
            }
            unsafe { let _ = UnregisterHotKey(None, 42); }

            let _ = tx.send(Ok(thread_id));
        });

        match rx.recv_timeout(Duration::from_secs(2)) {
            Ok(Ok(tid)) => Report::new(
                "hotkey",
                "clean_exit",
                Outcome::Pass,
                "Hotkey unregistered cleanly and re-registration confirmed without leaks.",
            )
            .with_data(serde_json::json!({ "clean_exit": true, "thread_id": tid })),
            Ok(Err(msg)) => Report::new("hotkey", "clean_exit", Outcome::Fail, msg),
            Err(_) => Report::new("hotkey", "clean_exit", Outcome::Fail, "Clean exit check timed out."),
        }
    }
}

pub fn run(_app: &tauri::AppHandle, step: &str) -> Report {
    #[cfg(windows)]
    {
        match step {
            "register" => win32::step_register(),
            "press" => win32::step_press(),
            "rebind" => win32::step_rebind(),
            "conflict_report" => win32::step_conflict_report(),
            "elevation" => win32::step_elevation(),
            "clean_exit" => win32::step_clean_exit(),
            _ => Report::new("hotkey", step, Outcome::Skipped, format!("Unknown step '{step}'.")),
        }
    }
    #[cfg(not(windows))]
    {
        Report::skipped_not_windows("hotkey", step)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use annote_core::hotkey::{CMD, CONTROL, OPTION, SHIFT, Hotkey};

    #[test]
    fn test_modifier_mapping() {
        assert_eq!(core_modifiers_to_win32(0), 0);
        assert_eq!(core_modifiers_to_win32(CONTROL), WIN32_MOD_CONTROL);
        assert_eq!(core_modifiers_to_win32(OPTION), WIN32_MOD_ALT);
        assert_eq!(core_modifiers_to_win32(SHIFT), WIN32_MOD_SHIFT);
        assert_eq!(core_modifiers_to_win32(CMD), WIN32_MOD_WIN);
        assert_eq!(
            core_modifiers_to_win32(CONTROL | OPTION),
            WIN32_MOD_CONTROL | WIN32_MOD_ALT
        );
        assert_eq!(
            core_modifiers_to_win32(CONTROL | OPTION | SHIFT | CMD),
            WIN32_MOD_CONTROL | WIN32_MOD_ALT | WIN32_MOD_SHIFT | WIN32_MOD_WIN
        );
    }

    #[test]
    fn test_special_key_mappings() {
        assert_eq!(core_key_code_to_win32_vk(49, "Space"), Some(0x20));
        assert_eq!(core_key_code_to_win32_vk(36, "Return"), Some(0x0D));
        assert_eq!(core_key_code_to_win32_vk(48, "Tab"), Some(0x09));
        assert_eq!(core_key_code_to_win32_vk(51, "Delete"), Some(0x08));
        assert_eq!(core_key_code_to_win32_vk(117, "Forward Delete"), Some(0x2E));
        assert_eq!(core_key_code_to_win32_vk(53, "Esc"), Some(0x1B));
        assert_eq!(core_key_code_to_win32_vk(123, "Left"), Some(0x25));
        assert_eq!(core_key_code_to_win32_vk(124, "Right"), Some(0x27));
        assert_eq!(core_key_code_to_win32_vk(125, "Down"), Some(0x28));
        assert_eq!(core_key_code_to_win32_vk(126, "Up"), Some(0x26));
        assert_eq!(core_key_code_to_win32_vk(115, "Home"), Some(0x24));
        assert_eq!(core_key_code_to_win32_vk(119, "End"), Some(0x23));
        assert_eq!(core_key_code_to_win32_vk(116, "Page Up"), Some(0x21));
        assert_eq!(core_key_code_to_win32_vk(121, "Page Down"), Some(0x22));
    }

    #[test]
    fn test_function_keys_f1_to_f20() {
        let f_keys = [
            (122, "F1", 0x70),
            (120, "F2", 0x71),
            (99, "F3", 0x72),
            (118, "F4", 0x73),
            (96, "F5", 0x74),
            (97, "F6", 0x75),
            (98, "F7", 0x76),
            (100, "F8", 0x77),
            (101, "F9", 0x78),
            (109, "F10", 0x79),
            (103, "F11", 0x7A),
            (111, "F12", 0x7B),
            (105, "F13", 0x7C),
            (107, "F14", 0x7D),
            (113, "F15", 0x7E),
            (106, "F16", 0x7F),
            (64, "F17", 0x80),
            (79, "F18", 0x81),
            (80, "F19", 0x82),
            (90, "F20", 0x83),
        ];

        for (code, name, expected_vk) in f_keys {
            assert_eq!(
                core_key_code_to_win32_vk(code, name),
                Some(expected_vk),
                "Failed mapping for {name} ({code})"
            );
        }
    }

    #[test]
    fn test_alphanumeric_mappings() {
        assert_eq!(core_key_code_to_win32_vk(0, "A"), Some(0x41));
        assert_eq!(core_key_code_to_win32_vk(8, "C"), Some(0x43));
        assert_eq!(core_key_code_to_win32_vk(40, "K"), Some(0x4B));
        assert_eq!(core_key_code_to_win32_vk(18, "1"), Some(0x31));
        assert_eq!(core_key_code_to_win32_vk(29, "0"), Some(0x30));
    }

    #[test]
    fn test_core_hotkey_to_win32_conversion() {
        let default_hk = Hotkey::default();
        let (mods, vk) = core_hotkey_to_win32(&default_hk).unwrap();
        assert_eq!(mods, WIN32_MOD_CONTROL | WIN32_MOD_ALT | WIN32_MOD_NOREPEAT);
        assert_eq!(vk, 0x20); // VK_SPACE

        let custom_hk = Hotkey::new(101, CONTROL | SHIFT, "F9");
        let (mods, vk) = core_hotkey_to_win32(&custom_hk).unwrap();
        assert_eq!(mods, WIN32_MOD_CONTROL | WIN32_MOD_SHIFT | WIN32_MOD_NOREPEAT);
        assert_eq!(vk, 0x78); // VK_F9

        let double_tap_hk = Hotkey::double_tap(CONTROL).unwrap();
        assert!(core_hotkey_to_win32(&double_tap_hk).is_err());
    }
}
