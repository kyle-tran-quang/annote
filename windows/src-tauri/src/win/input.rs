//! The global shortcut (a key combination or a double tap), the hot corner, the autohide strip, and input idle time.
//!
//! Built from what passed in `crate::proto::{hotkey, double_tap, hot_corner, island}` (copied, the prototypes are untouched).
//! Everything that decides something is a plain function or struct tested on the host: the Mac to Windows key mapping,
//! `Registrar` (register the new before releasing the old), `TapLogic` (double tap), `CornerDwell`, `RevealMachine`,
//! `Layout` (monitor maths) and `key_idle`. Everything that calls Windows is in `os`, which is type-checked only: it has
//! never run. On other targets `os` is a stand-in that does nothing, so the crate checks on a Mac.
//!
//! No hook, no window and no permission anywhere: `RegisterHotKey` for a combination, and polling `GetAsyncKeyState`,
//! `GetCursorPos` and `GetLastInputInfo` for the rest. Nothing here reads which key was pressed, only that one was.
#![cfg_attr(not(windows), allow(dead_code))]

use annote_core::double_tap::DoubleTapDetector;
use annote_core::hot_corner::{corner_at, reveal, Corner, Rect};
use annote_core::hotkey::{self, Hotkey, HotkeyProblem, TAPPABLE};
use annote_core::note_rules::{CORNER_COOLDOWN, CORNER_DWELL, REVEAL_DWELL, REVEAL_HIDE_DELAY};

use crate::app::api::{Event, Inbox};
use crate::app::services::{HotkeyRegistrar, InputIdle, PointerWatch};

// ---------------------------------------------------------------------------------------------------------------------
// Hotkey: Mac codes to Windows codes (from proto/hotkey.rs)
// ---------------------------------------------------------------------------------------------------------------------

const MOD_ALT: u32 = 0x0001;
const MOD_CONTROL: u32 = 0x0002;
const MOD_SHIFT: u32 = 0x0004;
const MOD_WIN: u32 = 0x0008;
const MOD_NOREPEAT: u32 = 0x4000;

/// Control is Ctrl, Option is Alt, Command is the Windows key.
fn win_modifiers(modifiers: u32) -> u32 {
    let mut m = 0;
    if modifiers & hotkey::CONTROL != 0 {
        m |= MOD_CONTROL;
    }
    if modifiers & hotkey::OPTION != 0 {
        m |= MOD_ALT;
    }
    if modifiers & hotkey::SHIFT != 0 {
        m |= MOD_SHIFT;
    }
    if modifiers & hotkey::CMD != 0 {
        m |= MOD_WIN;
    }
    m
}

/// A Mac virtual key code (and the key's name) to a Windows virtual key. None for a key this table does not know.
fn win_vk(key_code: u32, key_name: &str) -> Option<u32> {
    let special = match key_code {
        49 => 0x20,  // Space
        36 => 0x0D,  // Return
        48 => 0x09,  // Tab
        51 => 0x08,  // Delete (backspace)
        117 => 0x2E, // Forward delete
        53 => 0x1B,  // Esc
        123 => 0x25, // Left
        124 => 0x27, // Right
        125 => 0x28, // Down
        126 => 0x26, // Up
        115 => 0x24, // Home
        119 => 0x23, // End
        116 => 0x21, // Page up
        121 => 0x22, // Page down
        // F1 to F20 (0x70 to 0x83)
        122 => 0x70,
        120 => 0x71,
        99 => 0x72,
        118 => 0x73,
        96 => 0x74,
        97 => 0x75,
        98 => 0x76,
        100 => 0x77,
        101 => 0x78,
        109 => 0x79,
        103 => 0x7A,
        111 => 0x7B,
        105 => 0x7C,
        107 => 0x7D,
        113 => 0x7E,
        106 => 0x7F,
        64 => 0x80,
        79 => 0x81,
        80 => 0x82,
        90 => 0x83,
        _ => 0,
    };
    if special != 0 {
        return Some(special);
    }
    // A letter or digit: its Windows virtual key is its upper case character.
    let mut chars = key_name.chars();
    if let (Some(c), None) = (chars.next(), chars.next()) {
        if c.is_ascii_alphanumeric() {
            return Some(u32::from(c.to_ascii_uppercase()));
        }
    }
    // The Mac ANSI letter and digit positions.
    Some(match key_code {
        0 => 0x41,
        1 => 0x53,
        2 => 0x44,
        3 => 0x46,
        4 => 0x48,
        5 => 0x47,
        6 => 0x5A,
        7 => 0x58,
        8 => 0x43,
        9 => 0x56,
        11 => 0x42,
        12 => 0x51,
        13 => 0x57,
        14 => 0x45,
        15 => 0x52,
        16 => 0x59,
        17 => 0x54,
        18 => 0x31,
        19 => 0x32,
        20 => 0x33,
        21 => 0x34,
        22 => 0x36,
        23 => 0x35,
        25 => 0x39,
        26 => 0x37,
        28 => 0x38,
        29 => 0x30,
        31 => 0x4F,
        32 => 0x55,
        34 => 0x49,
        35 => 0x50,
        37 => 0x4C,
        38 => 0x4A,
        40 => 0x4B,
        45 => 0x4E,
        46 => 0x4D,
        _ => return None,
    })
}

/// `(modifiers with MOD_NOREPEAT, virtual key)` for `RegisterHotKey`, or the problem that says why not.
fn plan(h: &Hotkey) -> Result<(u32, u32), HotkeyProblem> {
    let mods = win_modifiers(h.modifiers);
    if mods == 0 {
        return Err(HotkeyProblem::NeedsModifier);
    }
    let vk = win_vk(h.key_code, &h.key).ok_or(HotkeyProblem::Failed(0))?;
    Ok((mods | MOD_NOREPEAT, vk))
}

/// Win32 error 1409, `ERROR_HOTKEY_ALREADY_REGISTERED`: another app, or Windows itself, holds the combination.
const ERROR_HOTKEY_ALREADY_REGISTERED: i64 = 1409;
/// The hotkey thread could not be started or did not answer. Not a Windows error number.
const ERR_THREAD: i64 = -1;

fn problem_for(code: i64) -> HotkeyProblem {
    if code == ERROR_HOTKEY_ALREADY_REGISTERED {
        HotkeyProblem::Taken
    } else {
        HotkeyProblem::Failed(code)
    }
}

/// The `windows` crate hands a Win32 error back as an HRESULT (`0x8007xxxx`). This gives the plain error number again.
fn win32_code(hresult: i32) -> i64 {
    let h = hresult as u32;
    if h >> 16 == 0x8007 {
        i64::from(h & 0xFFFF)
    } else {
        i64::from(hresult)
    }
}

// ---------------------------------------------------------------------------------------------------------------------
// Hotkey: the register-new-before-releasing-old rule
// ---------------------------------------------------------------------------------------------------------------------

/// What `Registrar` needs from the system. The real one is `os::HotkeyOs`, a fake in the tests.
trait HotkeyBackend {
    /// Registers `id` on the hotkey thread. Err is the Win32 error number.
    fn combo_register(&mut self, id: i32, mods: u32, vk: u32) -> Result<(), i64>;
    fn combo_unregister(&mut self, id: i32);
    /// Starts sampling for a double tap of `modifier`. A watcher already running is replaced.
    fn tap_start(&mut self, modifier: u32);
    fn tap_stop(&mut self);
}

struct Live {
    id: i32,
    mods: u32,
    vk: u32,
}

/// One shortcut is live at a time: a combination or a double tap. A new one is made live first and the old one is released
/// only after that worked, so a refused attempt never leaves the person without a shortcut.
struct Registrar<B: HotkeyBackend> {
    b: B,
    combo: Option<Live>,
    tap: Option<u32>,
}

impl<B: HotkeyBackend> Registrar<B> {
    fn new(b: B) -> Self {
        Registrar { b, combo: None, tap: None }
    }

    fn register(&mut self, h: &Hotkey) -> Option<HotkeyProblem> {
        if h.double_tap {
            if !TAPPABLE.iter().any(|(bit, _)| *bit == h.modifiers) {
                return Some(HotkeyProblem::NeedsModifier);
            }
            if self.tap == Some(h.modifiers) {
                return None;
            }
            // Sampling cannot be refused, so moving to a double tap never fails.
            self.b.tap_start(h.modifiers);
            self.tap = Some(h.modifiers);
            if let Some(old) = self.combo.take() {
                self.b.combo_unregister(old.id);
            }
            return None;
        }
        let (mods, vk) = match plan(h) {
            Ok(p) => p,
            Err(p) => return Some(p),
        };
        if self.combo.as_ref().is_some_and(|c| c.mods == mods && c.vk == vk) {
            return None; // registering the same combination again would be refused (1409) by our own registration
        }
        let id = if self.combo.as_ref().map(|c| c.id) == Some(1) { 2 } else { 1 };
        if let Err(code) = self.b.combo_register(id, mods, vk) {
            return Some(problem_for(code)); // the old shortcut, combination or double tap, stays as it was
        }
        if let Some(old) = self.combo.replace(Live { id, mods, vk }) {
            self.b.combo_unregister(old.id);
        }
        if self.tap.take().is_some() {
            self.b.tap_stop();
        }
        None
    }

    fn unregister(&mut self) {
        if self.tap.take().is_some() {
            self.b.tap_stop();
        }
        if let Some(old) = self.combo.take() {
            self.b.combo_unregister(old.id);
        }
    }
}

/// Posts `Event::Hotkey` on a press, whether the shortcut is a combination or a double tap.
pub struct HotkeyWin(Registrar<os::HotkeyOs>);

impl HotkeyWin {
    pub fn new(inbox: Inbox) -> HotkeyWin {
        HotkeyWin(Registrar::new(os::HotkeyOs::new(inbox)))
    }
}

impl HotkeyRegistrar for HotkeyWin {
    fn register(&mut self, h: &Hotkey) -> Option<HotkeyProblem> {
        self.0.register(h)
    }
    fn unregister(&mut self) {
        self.0.unregister()
    }
}

// ---------------------------------------------------------------------------------------------------------------------
// Double tap: what is sampled and how it feeds the core detector (from proto/double_tap.rs)
// ---------------------------------------------------------------------------------------------------------------------

/// One bit per Windows virtual key 0..=255.
type KeyBits = [u64; 4];

fn bits_set(b: &mut KeyBits, vk: usize) {
    b[vk / 64] |= 1 << (vk % 64);
}

/// How many keys or buttons went down since `prev`: the count that `DoubleTapDetector` calls `activity`.
fn new_presses(prev: &KeyBits, now: &KeyBits) -> i64 {
    prev.iter().zip(now).map(|(p, n)| i64::from((n & !p).count_ones())).sum()
}

/// Shift, Ctrl, Alt and the Windows keys, left and right: the modifiers, never counted as other activity.
fn is_modifier_vk(vk: i32) -> bool {
    matches!(vk, 0x10..=0x12 | 0x5B | 0x5C | 0xA0..=0xA5)
}

/// Feeds the core detector. `others` holds every key and mouse button that is down or was pressed since the last sample,
/// except the modifiers. A new press counts as activity and spoils a tap in progress (Ctrl+C, Ctrl+click).
///
/// A scroll cancels a tap on the Mac, because `CGEventSource` counts scroll events. Polling cannot see a scroll wheel
/// (`GetAsyncKeyState` has no wheel), so here a scroll does NOT cancel a tap. Seeing it would need a mouse hook.
struct TapLogic {
    detector: DoubleTapDetector,
    prev: KeyBits,
    activity: i64,
}

impl TapLogic {
    fn new(modifier: u32) -> Self {
        TapLogic { detector: DoubleTapDetector::new(Some(modifier)), prev: [0; 4], activity: 0 }
    }

    /// `time` in seconds, `held` the modifiers down now (Carbon bits). Some(modifier) when a double tap just finished.
    fn feed(&mut self, time: f64, held: u32, others: KeyBits) -> Option<u32> {
        self.activity += new_presses(&self.prev, &others);
        self.prev = others;
        self.detector.feed(time, held, self.activity)
    }
}

// ---------------------------------------------------------------------------------------------------------------------
// Pointer: monitor maths (top-centre maths from proto/island.rs, corners from proto/hot_corner.rs)
// ---------------------------------------------------------------------------------------------------------------------

/// A monitor in Windows virtual screen pixels (y grows downward, origin may be negative) and its effective DPI.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct MonitorInfo {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
    primary: bool,
    dpi: u32,
}

/// The pill the island draws, in logical px (the same numbers as `proto/island.rs`). The keep area around it decides when the strip hides.
const PILL_WIDTH: f64 = 220.0;
const PILL_HEIGHT: f64 = 36.0;
const PILL_TOP_MARGIN: f64 = 6.0;
/// How near a corner counts, in physical px (`proto/hot_corner.rs`).
const CORNER_INSET: f64 = 4.0;

/// The core's rules use y up (Cocoa). A Windows rect is turned over by negating y; a pointer goes through `up_point`.
fn up(m: &MonitorInfo) -> Rect {
    Rect::new(f64::from(m.left), -f64::from(m.bottom), f64::from(m.right - m.left), f64::from(m.bottom - m.top))
}

fn up_point(x: i32, y: i32) -> (f64, f64) {
    (f64::from(x), -f64::from(y))
}

/// `reveal::zone` with its size scaled to the monitor's DPI, so the strip is the same size to the eye on every screen.
fn reveal_zone(screen: Rect, scale: f64) -> Rect {
    Rect::new(
        screen.mid_x() - reveal::ZONE_WIDTH * scale / 2.0,
        screen.max_y() - reveal::ZONE_HEIGHT * scale,
        reveal::ZONE_WIDTH * scale,
        reveal::ZONE_HEIGHT * scale + 1.0,
    )
}

/// Where the pill sits: top centre, a margin below the top edge.
fn pill_panel(screen: Rect, scale: f64) -> Rect {
    Rect::new(
        screen.mid_x() - PILL_WIDTH * scale / 2.0,
        screen.max_y() - PILL_TOP_MARGIN * scale - PILL_HEIGHT * scale,
        PILL_WIDTH * scale,
        PILL_HEIGHT * scale,
    )
}

#[derive(Default)]
struct Layout {
    /// Every monitor, for the corner.
    frames: Vec<Rect>,
    /// The autohide strip and the area that keeps the island shown, on the primary monitor.
    zone: Option<Rect>,
    keep: Option<Rect>,
}

fn layout(monitors: &[MonitorInfo]) -> Layout {
    let primary = monitors.iter().find(|m| m.primary).or(monitors.first());
    let (zone, keep) = match primary {
        Some(m) => {
            let (screen, scale) = (up(m), f64::from(m.dpi) / 96.0);
            (Some(reveal_zone(screen, scale)), Some(reveal::keep(screen, pill_panel(screen, scale))))
        }
        None => (None, None),
    };
    Layout { frames: monitors.iter().map(up).collect(), zone, keep }
}

// ---------------------------------------------------------------------------------------------------------------------
// Pointer: the rules (`HotCornerMonitor.swift`, `RevealMonitor.swift`), fed one sample at a time with the time in seconds
// ---------------------------------------------------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq)]
enum Dwell {
    Outside,
    Dwelling { since: f64 },
    /// Fired, entered with a button held, or entered inside the cooldown: nothing more until the pointer leaves.
    Spent,
}

/// One entry fires at most once, after `CORNER_DWELL` at rest, never with a button held, and not again within `CORNER_COOLDOWN`.
struct CornerDwell {
    phase: Dwell,
    last_fire: Option<f64>,
}

impl CornerDwell {
    fn new() -> Self {
        CornerDwell { phase: Dwell::Outside, last_fire: None }
    }

    fn reset(&mut self) {
        self.phase = Dwell::Outside;
    }

    /// True on the one sample where the corner fires.
    fn feed(&mut self, now: f64, in_corner: bool, button_held: bool) -> bool {
        if !in_corner {
            self.phase = Dwell::Outside;
            return false;
        }
        if button_held {
            self.phase = Dwell::Spent;
            return false;
        }
        match self.phase {
            Dwell::Outside => {
                self.phase = if self.last_fire.is_some_and(|t| now - t < CORNER_COOLDOWN) { Dwell::Spent } else { Dwell::Dwelling { since: now } };
                false
            }
            Dwell::Dwelling { since } if now - since >= CORNER_DWELL => {
                self.phase = Dwell::Spent;
                self.last_fire = Some(now);
                true
            }
            Dwell::Dwelling { .. } | Dwell::Spent => false,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum RevealCall {
    Enter,
    Leave,
}

/// Rest in the strip for `REVEAL_DWELL` and the island shows. Stay out of the keep area for `REVEAL_HIDE_DELAY` and it hides.
/// A strip entered with a button held stays spent, and one entry reveals at most once.
///
/// `shown` is this watcher's own idea of the island. The services give it no way to ask the model, so after `Enter` it
/// assumes shown, and after `Leave` hidden. If the model hid or refused it meanwhile, a `Leave` it did not need is harmless.
struct RevealMachine {
    phase: Dwell,
    shown: bool,
    away_since: Option<f64>,
}

impl RevealMachine {
    fn new() -> Self {
        RevealMachine { phase: Dwell::Outside, shown: false, away_since: None }
    }

    fn feed(&mut self, now: f64, in_zone: bool, in_keep: bool, button_held: bool) -> Option<RevealCall> {
        if self.shown {
            // While shown nothing starts a new reveal. Out of the strip counts as away, so coming back reveals again.
            self.phase = if in_zone { Dwell::Spent } else { Dwell::Outside };
            if in_keep {
                self.away_since = None;
                return None;
            }
            let since = *self.away_since.get_or_insert(now);
            if now - since >= REVEAL_HIDE_DELAY {
                self.away_since = None;
                self.shown = false;
                return Some(RevealCall::Leave);
            }
            return None;
        }
        self.away_since = None;
        if !in_zone {
            self.phase = Dwell::Outside;
            return None;
        }
        if button_held {
            self.phase = Dwell::Spent;
            return None;
        }
        match self.phase {
            Dwell::Outside => {
                self.phase = Dwell::Dwelling { since: now };
                None
            }
            Dwell::Dwelling { since } if now - since >= REVEAL_DWELL => {
                self.phase = Dwell::Spent;
                self.shown = true;
                Some(RevealCall::Enter)
            }
            Dwell::Dwelling { .. } | Dwell::Spent => None,
        }
    }
}

/// `(corner to watch, whether the autohide strip is watched)`
type PointerConfig = (Option<Corner>, bool);

/// The two rules of the one watcher thread.
struct PointerLogic {
    corner: Option<Corner>,
    watch_reveal: bool,
    dwell: CornerDwell,
    reveal: RevealMachine,
}

impl PointerLogic {
    fn new(cfg: PointerConfig) -> Self {
        PointerLogic { corner: cfg.0, watch_reveal: cfg.1, dwell: CornerDwell::new(), reveal: RevealMachine::new() }
    }

    /// A changed corner forgets the dwell (the cooldown stays). A strip switched on or off starts fresh.
    fn set(&mut self, cfg: PointerConfig) {
        if cfg.0 != self.corner {
            self.corner = cfg.0;
            self.dwell.reset();
        }
        if cfg.1 != self.watch_reveal {
            self.watch_reveal = cfg.1;
            self.reveal = RevealMachine::new();
        }
    }

    /// One look at the pointer (`x`, `y` in virtual screen pixels). The events to post.
    fn tick(&mut self, now: f64, l: &Layout, x: i32, y: i32, button_held: bool) -> Vec<Event> {
        let (px, py) = up_point(x, y);
        let mut out = Vec::new();
        if let Some(target) = self.corner {
            let at = corner_at(px, py, &l.frames, CORNER_INSET);
            if self.dwell.feed(now, at == Some(target), button_held) {
                out.push(Event::CornerFired);
            }
        }
        if self.watch_reveal {
            if let (Some(zone), Some(keep)) = (l.zone, l.keep) {
                match self.reveal.feed(now, zone.contains(px, py), keep.contains(px, py), button_held) {
                    Some(RevealCall::Enter) => out.push(Event::RevealEnter),
                    Some(RevealCall::Leave) => out.push(Event::RevealLeave),
                    None => {}
                }
            }
        }
        out
    }
}

/// What `PointerCtl` needs to run the watcher thread. The real one is `os::PointerOs`, a fake in the tests.
trait PointerBackend {
    fn start(&mut self, cfg: PointerConfig);
    /// Changes what a running watcher looks at, without a new thread.
    fn update(&mut self, cfg: PointerConfig);
    fn stop(&mut self);
}

/// One watcher thread, running only while a corner or the strip is wanted. The same arguments again change nothing.
struct PointerCtl<B: PointerBackend> {
    b: B,
    last: PointerConfig,
    running: bool,
}

impl<B: PointerBackend> PointerCtl<B> {
    fn new(b: B) -> Self {
        PointerCtl { b, last: (None, false), running: false }
    }

    fn configure(&mut self, corner: Option<Corner>, watch_reveal: bool) {
        let want = (corner, watch_reveal);
        if want == self.last {
            return;
        }
        self.last = want;
        match (corner.is_some() || watch_reveal, self.running) {
            (true, true) => self.b.update(want),
            (true, false) => {
                self.b.start(want);
                self.running = true;
            }
            (false, true) => {
                self.b.stop();
                self.running = false;
            }
            (false, false) => {}
        }
    }
}

/// Posts `Event::CornerFired`, `Event::RevealEnter` and `Event::RevealLeave`. The pointer is polled every 50 ms from one
/// thread. There is no window over the corner or the strip. The strip is on the primary monitor, the corner on any monitor.
pub struct PointerWin(PointerCtl<os::PointerOs>);

impl PointerWin {
    pub fn new(inbox: Inbox) -> PointerWin {
        PointerWin(PointerCtl::new(os::PointerOs::new(inbox)))
    }
}

impl PointerWatch for PointerWin {
    fn configure(&mut self, corner: Option<Corner>, watch_reveal: bool) {
        self.0.configure(corner, watch_reveal)
    }
}

// ---------------------------------------------------------------------------------------------------------------------
// Idle
// ---------------------------------------------------------------------------------------------------------------------

/// What `seconds_since_key` says when no key has been seen. The same "long ago" the model starts with.
const NO_KEY_SECONDS: f64 = 1000.0;

/// `GetTickCount` and `GetLastInputInfo` are 32 bit milliseconds that wrap every 49.7 days: subtract with wrap.
fn idle_seconds(now_tick: u32, last_input_tick: u32) -> f64 {
    f64::from(now_tick.wrapping_sub(last_input_tick)) / 1000.0
}

/// A key press is input, so the key idle time is never shorter than the input idle time. `last_key_age` is how long ago
/// the sampler last saw a key, None if it never has.
fn key_idle(last_key_age: Option<f64>, input_idle: f64) -> f64 {
    last_key_age.unwrap_or(NO_KEY_SECONDS).max(input_idle)
}

/// `seconds_since_input` is `GetLastInputInfo`: exact, any keyboard or mouse input in this session.
///
/// `seconds_since_key` comes from a sampler thread that runs while the object lives. Every 100 ms it asks
/// `GetLastInputInfo` whether anything happened, and only then reads `GetAsyncKeyState` for the keys (so it costs next to
/// nothing when the person is away). A key counts when it is down or was pressed since the last read. It sees no key
/// content, only that some non-modifier key went down. What it cannot see: a press and release both inside one 100 ms gap
/// when `GetAsyncKeyState`'s "pressed since last call" bit was taken by another program's call, input to a secure desktop
/// (UAC, lock screen), and a modifier on its own (a Mac `keyDown` is not sent for a modifier either).
pub struct IdleWin(os::IdleOs);

impl IdleWin {
    pub fn new() -> IdleWin {
        IdleWin(os::IdleOs::new())
    }
}

impl Default for IdleWin {
    fn default() -> Self {
        IdleWin::new()
    }
}

impl InputIdle for IdleWin {
    fn seconds_since_key(&self) -> f64 {
        self.0.key_idle()
    }
    fn seconds_since_input(&self) -> f64 {
        self.0.input_idle()
    }
}

// ---------------------------------------------------------------------------------------------------------------------
// Windows. Type-checked only: none of this has run on Windows.
// ---------------------------------------------------------------------------------------------------------------------

#[cfg(windows)]
mod os {
    use super::*;
    use crate::app::api::Msg;
    use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
    use std::sync::mpsc::{self, Receiver, Sender};
    use std::sync::{Arc, Mutex};
    use std::thread;
    use std::time::{Duration, Instant};
    use windows::core::BOOL;
    use windows::Win32::Foundation::{LPARAM, POINT, RECT, WPARAM};
    use windows::Win32::Graphics::Gdi::{EnumDisplayMonitors, GetMonitorInfoW, HDC, HMONITOR, MONITORINFO};
    use windows::Win32::System::SystemInformation::GetTickCount;
    use windows::Win32::System::Threading::GetCurrentThreadId;
    use windows::Win32::UI::HiDpi::{
        GetDpiForMonitor, SetThreadDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, MDT_EFFECTIVE_DPI,
    };
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        GetAsyncKeyState, GetLastInputInfo, RegisterHotKey, UnregisterHotKey, HOT_KEY_MODIFIERS, LASTINPUTINFO,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        GetCursorPos, GetMessageW, PeekMessageW, PostThreadMessageW, MSG, PM_NOREMOVE, WM_APP, WM_HOTKEY, WM_USER,
    };

    const TAP_POLL: Duration = Duration::from_millis(50);
    const POINTER_POLL: Duration = Duration::from_millis(50);
    const IDLE_POLL: Duration = Duration::from_millis(100);
    /// The monitor list is read again about every second (a display plugged in, a resolution or scale changed).
    const LAYOUT_EVERY: u32 = 20;

    // --- sampling -----------------------------------------------------------------------------------------------------

    fn key_state(vk: i32) -> i16 {
        unsafe { GetAsyncKeyState(vk) }
    }

    fn is_down(vk: i32) -> bool {
        key_state(vk) as u16 & 0x8000 != 0
    }

    /// The modifiers held now, as Carbon bits.
    fn held_modifiers() -> u32 {
        let mut held = 0;
        if is_down(0x11) {
            held |= hotkey::CONTROL;
        }
        if is_down(0x12) {
            held |= hotkey::OPTION;
        }
        if is_down(0x10) {
            held |= hotkey::SHIFT;
        }
        if is_down(0x5B) || is_down(0x5C) {
            held |= hotkey::CMD;
        }
        held
    }

    /// Every non-modifier key (and, with `include_mouse`, mouse button) that is down or was pressed since the last call.
    /// The second part is `GetAsyncKeyState`'s low bit, which Microsoft says not to rely on: it catches a press that is
    /// over between two samples, and a miss only means that quick press is not seen.
    fn scan_keys(include_mouse: bool) -> KeyBits {
        let mut bits: KeyBits = [0; 4];
        for vk in (if include_mouse { 0x01 } else { 0x08 })..=0xFE_i32 {
            if !is_modifier_vk(vk) && key_state(vk) as u16 & 0x8001 != 0 {
                bits_set(&mut bits, vk as usize);
            }
        }
        bits
    }

    fn last_input_tick() -> Option<u32> {
        let mut info = LASTINPUTINFO { cbSize: std::mem::size_of::<LASTINPUTINFO>() as u32, dwTime: 0 };
        unsafe { GetLastInputInfo(&mut info) }.as_bool().then_some(info.dwTime)
    }

    // --- the hotkey ---------------------------------------------------------------------------------------------------

    enum Cmd {
        Register { id: i32, mods: u32, vk: u32, reply: Sender<Result<(), i64>> },
        Unregister { id: i32 },
        Quit,
    }

    /// `RegisterHotKey` with no window ties a hotkey to the thread that called it, and `WM_HOTKEY` arrives in that thread's
    /// queue. So one thread owns every registration and runs a message loop. Commands reach it over a channel, and a
    /// `WM_APP` message wakes the loop to read them.
    struct ComboThread {
        tid: u32,
        tx: Sender<Cmd>,
    }

    impl ComboThread {
        fn spawn(inbox: Inbox) -> Option<ComboThread> {
            let (tx, rx) = mpsc::channel();
            let (ready_tx, ready_rx) = mpsc::channel();
            thread::Builder::new().name("annote-hotkey".into()).spawn(move || combo_loop(inbox, rx, ready_tx)).ok()?;
            let tid = ready_rx.recv_timeout(Duration::from_secs(2)).ok()?;
            Some(ComboThread { tid, tx })
        }

        fn call(&self, cmd: Cmd) -> bool {
            self.tx.send(cmd).is_ok() && unsafe { PostThreadMessageW(self.tid, WM_APP, WPARAM(0), LPARAM(0)) }.is_ok()
        }
    }

    impl Drop for ComboThread {
        fn drop(&mut self) {
            self.call(Cmd::Quit);
        }
    }

    fn combo_loop(inbox: Inbox, rx: Receiver<Cmd>, ready: Sender<u32>) {
        let mut msg = MSG::default();
        // Touching the queue creates it, so `PostThreadMessageW` works from the moment the id is known.
        let _ = unsafe { PeekMessageW(&mut msg, None, WM_USER, WM_USER, PM_NOREMOVE) };
        let _ = ready.send(unsafe { GetCurrentThreadId() });
        let mut live: Vec<i32> = Vec::new();
        'pump: loop {
            if unsafe { GetMessageW(&mut msg, None, 0, 0) }.0 <= 0 {
                break;
            }
            match msg.message {
                WM_HOTKEY => {
                    if live.contains(&(msg.wParam.0 as i32)) && inbox.send(Msg::Event(Event::Hotkey)).is_err() {
                        break;
                    }
                }
                WM_APP => {
                    while let Ok(cmd) = rx.try_recv() {
                        match cmd {
                            Cmd::Register { id, mods, vk, reply } => {
                                let r = unsafe { RegisterHotKey(None, id, HOT_KEY_MODIFIERS(mods), vk) };
                                if r.is_ok() {
                                    live.push(id);
                                }
                                let _ = reply.send(r.map_err(|e| win32_code(e.code().0)));
                            }
                            Cmd::Unregister { id } => {
                                let _ = unsafe { UnregisterHotKey(None, id) };
                                live.retain(|i| *i != id);
                            }
                            Cmd::Quit => break 'pump,
                        }
                    }
                }
                _ => {}
            }
        }
        for id in live {
            let _ = unsafe { UnregisterHotKey(None, id) };
        }
    }

    /// Stops the double tap sampler when dropped.
    struct TapHandle(Arc<AtomicBool>);

    impl Drop for TapHandle {
        fn drop(&mut self) {
            self.0.store(true, Ordering::Release);
        }
    }

    /// Samples modifier state every 50 ms (a tap is at most 0.35 s long). Runs only while a double tap is the saved shortcut.
    /// Nothing is hooked, so it needs no permission. It cannot see a secure desktop (UAC prompt, lock screen). A double
    /// tap of the Windows key still opens Start, as the prototype found: it cannot be suppressed without a hook.
    fn tap_loop(inbox: Inbox, modifier: u32, stop: Arc<AtomicBool>) {
        let mut logic = TapLogic::new(modifier);
        let start = Instant::now();
        while !stop.load(Ordering::Acquire) {
            if logic.feed(start.elapsed().as_secs_f64(), held_modifiers(), scan_keys(true)).is_some()
                && inbox.send(Msg::Event(Event::Hotkey)).is_err()
            {
                return;
            }
            thread::sleep(TAP_POLL);
        }
    }

    pub struct HotkeyOs {
        inbox: Inbox,
        combo: Option<ComboThread>,
        tap: Option<TapHandle>,
    }

    impl HotkeyOs {
        pub fn new(inbox: Inbox) -> HotkeyOs {
            HotkeyOs { inbox, combo: None, tap: None }
        }

        /// The hotkey thread, started on first use and again if it has died.
        fn combo_thread(&mut self) -> Option<&ComboThread> {
            if self.combo.is_none() {
                self.combo = ComboThread::spawn(self.inbox.clone());
            }
            self.combo.as_ref()
        }
    }

    impl HotkeyBackend for HotkeyOs {
        fn combo_register(&mut self, id: i32, mods: u32, vk: u32) -> Result<(), i64> {
            let Some(t) = self.combo_thread() else { return Err(ERR_THREAD) };
            let (reply, answer) = mpsc::channel();
            if !t.call(Cmd::Register { id, mods, vk, reply }) {
                self.combo = None;
                return Err(ERR_THREAD);
            }
            answer.recv_timeout(Duration::from_secs(2)).unwrap_or(Err(ERR_THREAD))
        }

        fn combo_unregister(&mut self, id: i32) {
            if let Some(t) = &self.combo {
                t.call(Cmd::Unregister { id });
            }
        }

        fn tap_start(&mut self, modifier: u32) {
            let stop = Arc::new(AtomicBool::new(false));
            let (inbox, flag) = (self.inbox.clone(), stop.clone());
            if thread::Builder::new().name("annote-double-tap".into()).spawn(move || tap_loop(inbox, modifier, flag)).is_ok() {
                self.tap = Some(TapHandle(stop)); // the old handle drops here, after the new sampler is running
            }
        }

        fn tap_stop(&mut self) {
            self.tap = None;
        }
    }

    // --- the pointer --------------------------------------------------------------------------------------------------

    /// Every monitor with its rectangle in virtual screen pixels and its effective DPI (from the island and hot corner prototypes).
    fn monitors() -> Vec<MonitorInfo> {
        unsafe extern "system" fn each(m: HMONITOR, _: HDC, _: *mut RECT, lp: LPARAM) -> BOOL {
            let list = unsafe { &mut *(lp.0 as *mut Vec<MonitorInfo>) };
            let mut mi = MONITORINFO { cbSize: std::mem::size_of::<MONITORINFO>() as u32, ..Default::default() };
            if unsafe { GetMonitorInfoW(m, &mut mi) }.as_bool() {
                let (mut x, mut y) = (0u32, 0u32);
                let dpi = match unsafe { GetDpiForMonitor(m, MDT_EFFECTIVE_DPI, &mut x, &mut y) } {
                    Ok(()) if x > 0 => x,
                    _ => 96,
                };
                let r = mi.rcMonitor;
                list.push(MonitorInfo { left: r.left, top: r.top, right: r.right, bottom: r.bottom, primary: mi.dwFlags & 1 != 0, dpi });
            }
            BOOL(1)
        }
        let mut list: Vec<MonitorInfo> = Vec::new();
        let _ = unsafe { EnumDisplayMonitors(None, None, Some(each), LPARAM(&mut list as *mut Vec<MonitorInfo> as isize)) };
        list
    }

    fn cursor() -> Option<(i32, i32)> {
        let mut p = POINT::default();
        unsafe { GetCursorPos(&mut p) }.is_ok().then_some((p.x, p.y))
    }

    /// Any of the five mouse buttons.
    fn button_held() -> bool {
        [0x01, 0x02, 0x04, 0x05, 0x06].into_iter().any(is_down)
    }

    fn read(cfg: &Mutex<PointerConfig>) -> PointerConfig {
        *cfg.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn pointer_loop(inbox: Inbox, cfg: Arc<Mutex<PointerConfig>>, stop: Arc<AtomicBool>) {
        // Physical pixels for this thread, so the cursor and the monitor rectangles agree on every scale.
        let _ = unsafe { SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) };
        let start = Instant::now();
        let mut logic = PointerLogic::new(read(&cfg));
        let mut layout = Layout::default();
        let mut tick = 0u32;
        while !stop.load(Ordering::Acquire) {
            logic.set(read(&cfg));
            if tick.is_multiple_of(LAYOUT_EVERY) {
                layout = super::layout(&monitors());
            }
            tick = tick.wrapping_add(1);
            // No cursor means a secure desktop is up: nothing to look at.
            if let Some((x, y)) = cursor() {
                for e in logic.tick(start.elapsed().as_secs_f64(), &layout, x, y, button_held()) {
                    if inbox.send(Msg::Event(e)).is_err() {
                        return;
                    }
                }
            }
            thread::park_timeout(POINTER_POLL);
        }
    }

    pub struct PointerOs {
        inbox: Inbox,
        cfg: Arc<Mutex<PointerConfig>>,
        run: Option<(Arc<AtomicBool>, thread::JoinHandle<()>)>,
    }

    impl PointerOs {
        pub fn new(inbox: Inbox) -> PointerOs {
            PointerOs { inbox, cfg: Arc::new(Mutex::new((None, false))), run: None }
        }
    }

    impl PointerBackend for PointerOs {
        fn start(&mut self, cfg: PointerConfig) {
            self.stop();
            *self.cfg.lock().unwrap_or_else(|e| e.into_inner()) = cfg;
            let stop = Arc::new(AtomicBool::new(false));
            let (inbox, shared, flag) = (self.inbox.clone(), self.cfg.clone(), stop.clone());
            if let Ok(h) = thread::Builder::new().name("annote-pointer".into()).spawn(move || pointer_loop(inbox, shared, flag)) {
                self.run = Some((stop, h));
            }
        }

        fn update(&mut self, cfg: PointerConfig) {
            *self.cfg.lock().unwrap_or_else(|e| e.into_inner()) = cfg;
        }

        /// Waits for the thread, which ends within one poll, so there is never a second watcher.
        fn stop(&mut self) {
            if let Some((stop, h)) = self.run.take() {
                stop.store(true, Ordering::Release);
                h.thread().unpark();
                let _ = h.join();
            }
        }
    }

    impl Drop for PointerOs {
        fn drop(&mut self) {
            self.stop();
        }
    }

    // --- idle ---------------------------------------------------------------------------------------------------------

    struct Seen {
        base: Instant,
        /// Milliseconds since `base` of the last key the sampler saw, plus 1. 0 means none yet.
        last_key: AtomicU64,
    }

    fn idle_loop(seen: Arc<Seen>, stop: Arc<AtomicBool>) {
        let mut last_tick: Option<u32> = None;
        let mut key_down = false;
        while !stop.load(Ordering::Acquire) {
            let tick = last_input_tick();
            // Read the keys only when something happened, or while a key was last seen down.
            if tick != last_tick || key_down {
                last_tick = tick;
                key_down = scan_keys(false).iter().any(|w| *w != 0);
                if key_down {
                    seen.last_key.store(seen.base.elapsed().as_millis() as u64 + 1, Ordering::Release);
                }
            }
            thread::sleep(IDLE_POLL);
        }
    }

    pub struct IdleOs {
        seen: Arc<Seen>,
        stop: Arc<AtomicBool>,
    }

    impl IdleOs {
        pub fn new() -> IdleOs {
            let seen = Arc::new(Seen { base: Instant::now(), last_key: AtomicU64::new(0) });
            let stop = Arc::new(AtomicBool::new(false));
            let (s, f) = (seen.clone(), stop.clone());
            let _ = thread::Builder::new().name("annote-idle".into()).spawn(move || idle_loop(s, f));
            IdleOs { seen, stop }
        }

        pub fn input_idle(&self) -> f64 {
            // A failed read counts as input just now, so nothing is hidden or nudged on a guess.
            last_input_tick().map_or(0.0, |t| idle_seconds(unsafe { GetTickCount() }, t))
        }

        pub fn key_idle(&self) -> f64 {
            let age = match self.seen.last_key.load(Ordering::Acquire) {
                0 => None,
                v => Some(self.seen.base.elapsed().as_secs_f64() - (v - 1) as f64 / 1000.0),
            };
            key_idle(age, self.input_idle())
        }
    }

    impl Drop for IdleOs {
        fn drop(&mut self) {
            self.stop.store(true, Ordering::Release);
        }
    }
}

/// Not Windows: nothing is registered, watched or read. A press never comes, and the person has been idle a long time.
#[cfg(not(windows))]
mod os {
    use super::*;

    pub struct HotkeyOs;
    impl HotkeyOs {
        pub fn new(_inbox: Inbox) -> HotkeyOs {
            HotkeyOs
        }
    }
    impl HotkeyBackend for HotkeyOs {
        fn combo_register(&mut self, _id: i32, _mods: u32, _vk: u32) -> Result<(), i64> {
            Ok(())
        }
        fn combo_unregister(&mut self, _id: i32) {}
        fn tap_start(&mut self, _modifier: u32) {}
        fn tap_stop(&mut self) {}
    }

    pub struct PointerOs;
    impl PointerOs {
        pub fn new(_inbox: Inbox) -> PointerOs {
            PointerOs
        }
    }
    impl PointerBackend for PointerOs {
        fn start(&mut self, _cfg: PointerConfig) {}
        fn update(&mut self, _cfg: PointerConfig) {}
        fn stop(&mut self) {}
    }

    pub struct IdleOs;
    impl IdleOs {
        pub fn new() -> IdleOs {
            IdleOs
        }
        pub fn input_idle(&self) -> f64 {
            NO_KEY_SECONDS
        }
        pub fn key_idle(&self) -> f64 {
            NO_KEY_SECONDS
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use annote_core::hotkey::{CMD, CONTROL, OPTION, SHIFT};
    use annote_core::hot_corner::Corner;

    // --- mapping ---

    #[test]
    fn control_option_command_become_ctrl_alt_win() {
        assert_eq!(win_modifiers(CONTROL | OPTION), MOD_CONTROL | MOD_ALT);
        assert_eq!(win_modifiers(SHIFT), MOD_SHIFT);
        assert_eq!(win_modifiers(CMD), MOD_WIN);
        assert_eq!(win_modifiers(0), 0);
    }

    #[test]
    fn mac_key_codes_become_windows_virtual_keys() {
        assert_eq!(win_vk(49, "Space"), Some(0x20));
        assert_eq!(win_vk(96, "F5"), Some(0x74));
        assert_eq!(win_vk(90, "F20"), Some(0x83));
        assert_eq!(win_vk(126, "Up"), Some(0x26));
        assert_eq!(win_vk(40, "k"), Some(0x4B));
        assert_eq!(win_vk(29, "0"), Some(0x30));
        assert_eq!(win_vk(999, "?"), None);
    }

    #[test]
    fn the_default_shortcut_is_ctrl_alt_space_without_repeat() {
        assert_eq!(plan(&Hotkey::default()), Ok((MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, 0x20)));
    }

    #[test]
    fn a_shortcut_with_no_modifier_or_an_unknown_key_is_a_problem() {
        assert_eq!(plan(&Hotkey::new(49, 0, "Space")), Err(HotkeyProblem::NeedsModifier));
        assert_eq!(plan(&Hotkey::new(999, CONTROL, "?")), Err(HotkeyProblem::Failed(0)));
    }

    #[test]
    fn error_1409_is_taken_and_any_other_is_failed_with_its_code() {
        assert_eq!(problem_for(1409), HotkeyProblem::Taken);
        assert_eq!(problem_for(5), HotkeyProblem::Failed(5));
        assert_eq!(win32_code(0x8007_0581_u32 as i32), 1409);
        assert_eq!(win32_code(-5), -5);
    }

    // --- Registrar ---

    #[derive(Default)]
    struct Fake {
        log: Vec<String>,
        refuse: Option<i64>,
    }
    impl HotkeyBackend for Fake {
        fn combo_register(&mut self, id: i32, mods: u32, vk: u32) -> Result<(), i64> {
            self.log.push(format!("register {id} {mods:#x} {vk:#x}"));
            self.refuse.map_or(Ok(()), Err)
        }
        fn combo_unregister(&mut self, id: i32) {
            self.log.push(format!("unregister {id}"));
        }
        fn tap_start(&mut self, modifier: u32) {
            self.log.push(format!("tap start {modifier:#x}"));
        }
        fn tap_stop(&mut self) {
            self.log.push("tap stop".into());
        }
    }

    fn reg() -> Registrar<Fake> {
        Registrar::new(Fake::default())
    }

    fn ctrl_k() -> Hotkey {
        Hotkey::new(40, CONTROL, "K")
    }

    #[test]
    fn a_new_combination_is_registered_before_the_old_one_is_released() {
        let mut r = reg();
        assert_eq!(r.register(&Hotkey::default()), None);
        r.b.log.clear();
        assert_eq!(r.register(&ctrl_k()), None);
        assert_eq!(r.b.log.len(), 2);
        assert!(r.b.log[0].starts_with("register 2"), "{:?}", r.b.log);
        assert_eq!(r.b.log[1], "unregister 1");
    }

    #[test]
    fn a_refused_combination_leaves_the_old_shortcut_alone() {
        let mut r = reg();
        r.register(&Hotkey::default());
        r.b.log.clear();
        r.b.refuse = Some(1409);
        assert_eq!(r.register(&ctrl_k()), Some(HotkeyProblem::Taken));
        assert_eq!(r.b.log.len(), 1);
        assert!(r.b.log[0].starts_with("register"));
        // the old one is still the live one: a later success releases it, not something else
        r.b.refuse = None;
        r.b.log.clear();
        r.register(&ctrl_k());
        assert_eq!(r.b.log.last().unwrap(), "unregister 1");
    }

    #[test]
    fn another_failure_reports_its_code() {
        let mut r = reg();
        r.b.refuse = Some(87);
        assert_eq!(r.register(&Hotkey::default()), Some(HotkeyProblem::Failed(87)));
    }

    #[test]
    fn the_same_combination_again_changes_nothing() {
        let mut r = reg();
        r.register(&Hotkey::default());
        r.b.log.clear();
        assert_eq!(r.register(&Hotkey::default()), None);
        assert!(r.b.log.is_empty());
    }

    #[test]
    fn a_double_tap_starts_sampling_before_the_combination_is_released() {
        let mut r = reg();
        r.register(&Hotkey::default());
        r.b.log.clear();
        assert_eq!(r.register(&Hotkey::double_tap(CONTROL).unwrap()), None);
        assert_eq!(r.b.log, vec![format!("tap start {CONTROL:#x}"), "unregister 1".to_string()]);
    }

    #[test]
    fn the_same_double_tap_again_starts_nothing() {
        let mut r = reg();
        r.register(&Hotkey::double_tap(SHIFT).unwrap());
        r.b.log.clear();
        assert_eq!(r.register(&Hotkey::double_tap(SHIFT).unwrap()), None);
        assert!(r.b.log.is_empty());
    }

    #[test]
    fn moving_from_a_double_tap_to_a_combination_stops_sampling_only_after_it_worked() {
        let mut r = reg();
        r.register(&Hotkey::double_tap(CONTROL).unwrap());
        r.b.log.clear();
        r.b.refuse = Some(1409);
        assert_eq!(r.register(&ctrl_k()), Some(HotkeyProblem::Taken));
        assert!(!r.b.log.iter().any(|l| l == "tap stop"), "{:?}", r.b.log);
        r.b.refuse = None;
        r.b.log.clear();
        assert_eq!(r.register(&ctrl_k()), None);
        assert!(r.b.log[0].starts_with("register"));
        assert_eq!(r.b.log[1], "tap stop");
    }

    #[test]
    fn a_double_tap_of_something_that_is_not_one_modifier_is_refused() {
        let mut r = reg();
        let h = Hotkey { key_code: 0, modifiers: CONTROL | SHIFT, key: "x".into(), double_tap: true };
        assert_eq!(r.register(&h), Some(HotkeyProblem::NeedsModifier));
        assert!(r.b.log.is_empty());
    }

    #[test]
    fn unregister_releases_whichever_is_live() {
        let mut r = reg();
        r.register(&Hotkey::default());
        r.b.log.clear();
        r.unregister();
        assert_eq!(r.b.log, vec!["unregister 1".to_string()]);
        r.register(&Hotkey::double_tap(OPTION).unwrap());
        r.b.log.clear();
        r.unregister();
        assert_eq!(r.b.log, vec!["tap stop".to_string()]);
    }

    // --- double tap ---

    fn key(vk: usize) -> KeyBits {
        let mut b = [0; 4];
        bits_set(&mut b, vk);
        b
    }

    #[test]
    fn two_quick_taps_of_the_watched_modifier_fire_on_the_second_release() {
        let mut t = TapLogic::new(CONTROL);
        let none: KeyBits = [0; 4];
        let seq = [(0.00, CONTROL), (0.05, CONTROL), (0.10, 0), (0.20, CONTROL), (0.25, 0)];
        let fired: Vec<_> = seq.iter().map(|(time, held)| t.feed(*time, *held, none)).collect();
        assert_eq!(fired, vec![None, None, None, None, Some(CONTROL)]);
    }

    #[test]
    fn a_key_pressed_during_a_tap_spoils_it() {
        let mut t = TapLogic::new(CONTROL);
        let none: KeyBits = [0; 4];
        t.feed(0.00, CONTROL, none);
        t.feed(0.05, CONTROL, key(0x43)); // C
        t.feed(0.10, 0, none);
        t.feed(0.20, CONTROL, none);
        assert_eq!(t.feed(0.25, 0, none), None);
    }

    #[test]
    fn a_mouse_click_between_the_taps_spoils_it() {
        let mut t = TapLogic::new(CONTROL);
        let none: KeyBits = [0; 4];
        t.feed(0.00, CONTROL, none);
        t.feed(0.05, 0, none);
        t.feed(0.10, 0, key(0x01)); // left button down
        t.feed(0.15, 0, none);
        t.feed(0.20, CONTROL, none);
        assert_eq!(t.feed(0.25, 0, none), None);
    }

    #[test]
    fn a_key_already_held_before_the_tap_does_not_spoil_it() {
        // Same as the Mac: only a key going DOWN counts.
        let mut t = TapLogic::new(SHIFT);
        let a = key(0x41);
        t.feed(0.00, 0, a);
        t.feed(0.10, SHIFT, a);
        t.feed(0.15, 0, a);
        t.feed(0.25, SHIFT, a);
        assert_eq!(t.feed(0.30, 0, a), Some(SHIFT));
    }

    #[test]
    fn another_modifier_is_not_the_watched_one() {
        let mut t = TapLogic::new(CONTROL);
        let none: KeyBits = [0; 4];
        for (time, held) in [(0.0, SHIFT), (0.05, 0), (0.15, SHIFT), (0.2, 0)] {
            assert_eq!(t.feed(time, held, none), None);
        }
    }

    #[test]
    fn modifier_keys_are_not_counted_as_other_activity() {
        for vk in [0x10, 0x11, 0x12, 0x5B, 0x5C, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5] {
            assert!(is_modifier_vk(vk), "{vk:#x}");
        }
        for vk in [0x01, 0x08, 0x20, 0x41, 0x70, 0xFE] {
            assert!(!is_modifier_vk(vk), "{vk:#x}");
        }
    }

    // --- corner ---

    #[test]
    fn the_corner_fires_once_after_the_dwell() {
        let mut d = CornerDwell::new();
        assert!(!d.feed(0.0, true, false));
        assert!(!d.feed(0.2, true, false));
        assert!(!d.feed(0.39, true, false));
        assert!(d.feed(0.40, true, false));
        assert!(!d.feed(0.6, true, false), "one entry fires at most once");
    }

    #[test]
    fn leaving_before_the_dwell_forgets_it() {
        let mut d = CornerDwell::new();
        d.feed(0.0, true, false);
        d.feed(0.2, false, false);
        assert!(!d.feed(0.3, true, false));
        assert!(!d.feed(0.6, true, false));
        assert!(d.feed(0.8, true, false));
    }

    #[test]
    fn a_corner_entered_with_a_button_held_stays_spent_until_the_pointer_leaves() {
        let mut d = CornerDwell::new();
        assert!(!d.feed(0.0, true, true));
        for t in [0.2, 0.5, 1.0, 3.0] {
            assert!(!d.feed(t, true, false), "released inside the corner");
        }
        d.feed(3.1, false, false);
        d.feed(3.2, true, false);
        assert!(d.feed(3.7, true, false));
    }

    #[test]
    fn a_button_pressed_while_dwelling_cancels_it() {
        let mut d = CornerDwell::new();
        d.feed(0.0, true, false);
        assert!(!d.feed(0.5, true, true));
        assert!(!d.feed(0.9, true, false));
    }

    #[test]
    fn entering_again_inside_the_cooldown_does_nothing_and_after_it_fires_again() {
        let mut d = CornerDwell::new();
        d.feed(0.0, true, false);
        assert!(d.feed(0.4, true, false));
        d.feed(0.5, false, false);
        d.feed(1.0, true, false); // 0.6 s after the fire: inside the cooldown
        assert!(!d.feed(2.0, true, false), "spent for this entry");
        d.feed(2.1, false, false);
        d.feed(2.2, true, false); // 1.8 s after the fire
        assert!(d.feed(2.7, true, false));
    }

    // --- strip ---

    #[test]
    fn resting_in_the_strip_reveals_after_the_dwell() {
        let mut m = RevealMachine::new();
        assert_eq!(m.feed(0.0, true, true, false), None);
        assert_eq!(m.feed(0.2, true, true, false), None);
        assert_eq!(m.feed(0.3, true, true, false), Some(RevealCall::Enter));
        assert_eq!(m.feed(0.5, true, true, false), None);
    }

    #[test]
    fn a_strip_entered_with_a_button_held_does_not_reveal() {
        let mut m = RevealMachine::new();
        m.feed(0.0, true, true, true);
        assert_eq!(m.feed(0.5, true, true, false), None);
        assert_eq!(m.feed(1.0, true, true, false), None);
    }

    #[test]
    fn it_hides_only_after_the_pointer_stayed_out_of_the_keep_area() {
        let mut m = RevealMachine::new();
        m.feed(0.0, true, true, false);
        assert_eq!(m.feed(0.3, true, true, false), Some(RevealCall::Enter));
        assert_eq!(m.feed(0.4, false, true, false), None, "on the island: kept");
        assert_eq!(m.feed(1.0, false, false, false), None, "away, the timer starts");
        assert_eq!(m.feed(1.3, false, true, false), None, "came back: the timer is cancelled");
        assert_eq!(m.feed(2.0, false, false, false), None);
        assert_eq!(m.feed(2.5, false, false, false), None);
        assert_eq!(m.feed(2.6, false, false, false), Some(RevealCall::Leave));
        assert_eq!(m.feed(2.7, false, false, false), None);
    }

    #[test]
    fn after_a_hide_the_pointer_has_to_leave_the_strip_and_come_back() {
        let mut m = RevealMachine::new();
        m.feed(0.0, true, true, false);
        m.feed(0.3, true, true, false);
        m.feed(1.0, false, false, false);
        assert_eq!(m.feed(1.6, false, false, false), Some(RevealCall::Leave));
        m.feed(2.0, false, false, false);
        m.feed(3.0, true, true, false);
        assert_eq!(m.feed(3.4, true, true, false), Some(RevealCall::Enter));
    }

    // --- layout and the whole pointer rule ---

    fn mon(left: i32, top: i32, right: i32, bottom: i32, primary: bool, dpi: u32) -> MonitorInfo {
        MonitorInfo { left, top, right, bottom, primary, dpi }
    }

    #[test]
    fn the_strip_at_100_percent_is_the_cores_zone() {
        let m = mon(0, 0, 1920, 1080, true, 96);
        let l = layout(&[m]);
        assert_eq!(l.zone, Some(reveal::zone(up(&m))));
    }

    #[test]
    fn the_strip_grows_with_the_scale_and_stays_centred_on_the_top_edge() {
        let m = mon(0, 0, 2880, 1620, true, 192);
        let z = layout(&[m]).zone.unwrap();
        assert_eq!(z.w, 160.0);
        assert!((z.mid_x() - 1440.0).abs() < 1e-9);
        // the topmost pixel row (y = 0) is inside, the row below the zone is not
        let (px, py) = up_point(1440, 0);
        assert!(z.contains(px, py));
        let (px, py) = up_point(1440, 9);
        assert!(!z.contains(px, py));
    }

    #[test]
    fn the_strip_follows_the_primary_monitor_not_the_first() {
        let l = layout(&[mon(-1920, 0, 0, 1080, false, 96), mon(0, 0, 2560, 1440, true, 96)]);
        assert!((l.zone.unwrap().mid_x() - 1280.0).abs() < 1e-9);
    }

    #[test]
    fn corners_are_found_on_every_monitor_including_one_with_negative_coordinates() {
        let l = layout(&[mon(0, 0, 1920, 1080, true, 96), mon(-1280, -200, 0, 824, false, 96)]);
        let at = |x, y| {
            let (px, py) = up_point(x, y);
            corner_at(px, py, &l.frames, CORNER_INSET)
        };
        assert_eq!(at(0, 0), Some(Corner::Tl));
        assert_eq!(at(1919, 0), Some(Corner::Tr));
        assert_eq!(at(0, 1079), Some(Corner::Bl));
        assert_eq!(at(1919, 1079), Some(Corner::Br));
        assert_eq!(at(-1280, -200), Some(Corner::Tl));
        assert_eq!(at(-1, -200), Some(Corner::Tr));
        assert_eq!(at(960, 540), None);
        assert_eq!(at(4, 4), Some(Corner::Tl), "4 px in still counts");
        assert_eq!(at(10, 10), None);
    }

    #[test]
    fn the_pointer_rule_posts_the_corner_event_once_and_none_when_off() {
        let l = layout(&[mon(0, 0, 1920, 1080, true, 96)]);
        let mut p = PointerLogic::new((Some(Corner::Tr), false));
        assert!(p.tick(0.0, &l, 1919, 0, false).is_empty());
        assert_eq!(p.tick(0.4, &l, 1919, 0, false), vec![Event::CornerFired]);
        assert!(p.tick(0.5, &l, 1919, 0, false).is_empty());
        // the other corner is not watched
        assert!(p.tick(1.0, &l, 0, 0, false).is_empty());
        assert!(p.tick(1.5, &l, 0, 0, false).is_empty());
        p.set((None, false));
        assert!(p.tick(5.0, &l, 1919, 0, false).is_empty());
        assert!(p.tick(6.0, &l, 1919, 0, false).is_empty());
    }

    #[test]
    fn the_pointer_rule_posts_reveal_enter_and_leave() {
        let l = layout(&[mon(0, 0, 1920, 1080, true, 96)]);
        let mut p = PointerLogic::new((None, true));
        assert!(p.tick(0.0, &l, 960, 0, false).is_empty());
        assert_eq!(p.tick(0.3, &l, 960, 0, false), vec![Event::RevealEnter]);
        assert!(p.tick(0.5, &l, 960, 20, false).is_empty(), "on the pill");
        assert!(p.tick(1.0, &l, 300, 500, false).is_empty());
        assert_eq!(p.tick(1.6, &l, 300, 500, false), vec![Event::RevealLeave]);
    }

    #[test]
    fn the_strip_is_not_watched_when_switched_off() {
        let l = layout(&[mon(0, 0, 1920, 1080, true, 96)]);
        let mut p = PointerLogic::new((None, false));
        assert!(p.tick(0.0, &l, 960, 0, false).is_empty());
        assert!(p.tick(1.0, &l, 960, 0, false).is_empty());
    }

    // --- one thread, same arguments change nothing ---

    #[derive(Default)]
    struct FakePointer {
        log: Vec<String>,
    }
    impl PointerBackend for FakePointer {
        fn start(&mut self, cfg: PointerConfig) {
            self.log.push(format!("start {cfg:?}"));
        }
        fn update(&mut self, cfg: PointerConfig) {
            self.log.push(format!("update {cfg:?}"));
        }
        fn stop(&mut self) {
            self.log.push("stop".into());
        }
    }

    #[test]
    fn a_repeated_configure_changes_nothing() {
        let mut c = PointerCtl::new(FakePointer::default());
        c.configure(Some(Corner::Tl), false);
        c.configure(Some(Corner::Tl), false);
        c.configure(Some(Corner::Tl), false);
        assert_eq!(c.b.log.len(), 1);
    }

    #[test]
    fn a_running_watcher_is_updated_not_restarted_and_stopped_when_nothing_is_wanted() {
        let mut c = PointerCtl::new(FakePointer::default());
        c.configure(None, false);
        assert!(c.b.log.is_empty(), "nothing wanted: no thread");
        c.configure(Some(Corner::Tr), false);
        c.configure(Some(Corner::Tr), true);
        c.configure(None, true);
        c.configure(None, false);
        c.configure(None, false);
        assert_eq!(c.b.log.len(), 4);
        assert!(c.b.log[0].starts_with("start"));
        assert!(c.b.log[1].starts_with("update"));
        assert!(c.b.log[2].starts_with("update"));
        assert_eq!(c.b.log[3], "stop");
        c.configure(None, true);
        assert!(c.b.log[4].starts_with("start"), "a new one starts after a stop");
    }

    // --- idle ---

    #[test]
    fn idle_seconds_counts_milliseconds_and_survives_the_tick_count_wrapping() {
        assert_eq!(idle_seconds(10_500, 10_000), 0.5);
        assert!((idle_seconds(100, u32::MAX - 899) - 1.0).abs() < 1e-9);
        assert_eq!(idle_seconds(5, 5), 0.0);
    }

    #[test]
    fn key_idle_is_never_shorter_than_input_idle_and_is_long_when_no_key_was_seen() {
        assert_eq!(key_idle(Some(0.4), 0.1), 0.4);
        assert_eq!(key_idle(Some(0.4), 30.0), 30.0);
        assert_eq!(key_idle(None, 0.1), NO_KEY_SECONDS);
    }

    #[test]
    fn on_this_target_the_stand_ins_do_nothing() {
        // The service objects exist and are harmless on every target.
        let (tx, _rx) = std::sync::mpsc::channel();
        let mut h = HotkeyWin::new(tx.clone());
        let res = h.register(&Hotkey::default());
        assert!(res.is_none() || res == Some(annote_core::hotkey::HotkeyProblem::Taken));
        h.unregister();
        let mut p = PointerWin::new(tx);
        p.configure(Some(Corner::Tl), true);
        p.configure(None, false);
        let i = IdleWin::new();
        assert!(i.seconds_since_key() >= 0.0 && i.seconds_since_input() >= 0.0);
    }
}
