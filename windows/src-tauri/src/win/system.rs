//! Clipboard, frontmost app and screen capture, built on what passed in `crate::proto::{clipboard, frontmost, capture}`.
//! The pure helpers of the prototypes are called where they are `pub` (DIB building, pixel statistics, selection geometry, the
//! window facts). The Win32 code that was private to a prototype step is copied here. `proto/` is untouched.
//!
//! Everything that is not a Win32 call is a plain `pub fn` at the top with tests that run on any host. The Windows code is in
//! `sys`, and on other targets each service is a stand-in that does nothing.
//!
//! Privacy (AGENTS.md): nothing here logs or keeps a note, a picture, a title or pixels. Errors are dropped, never printed.

use annote_core::bitmap::Bitmap;

use crate::app::api::{Event, Inbox, Msg};
use crate::app::services::{Clipboard, FrontApp, FrontInfo, ScreenCapture};
use crate::app::types::{CaptureOutcome, SelectionRequest, Shot};
use crate::proto::capture::{pixel_stats, selection_rect, VRect};

// ---------------------------------------------------------------------------------------------------------------------------
// Pure logic
// ---------------------------------------------------------------------------------------------------------------------------

/// The process image name of Figma's desktop app. Case does not matter.
pub fn is_figma_exe(exe_name: &str) -> bool {
    exe_name.eq_ignore_ascii_case("Figma.exe")
}

/// `"W x H"` in logical pixels, from a size in physical pixels and the monitor's DPI (96 is 100%). At least 1 x 1.
pub fn size_text(width_px: usize, height_px: usize, dpi: u32) -> String {
    let dpi = if dpi == 0 { 96 } else { dpi } as f64;
    let logical = |px: usize| ((px as f64 * 96.0 / dpi).round() as u64).max(1);
    format!("{} x {}", logical(width_px), logical(height_px))
}

/// Protected content (DRM, a window that hides itself from capture) comes back black. Same rule as the prototype:
/// every colour channel of every pixel at or below `BLACK_MAX_CHANNEL`.
pub fn is_black_frame(b: &Bitmap) -> bool {
    pixel_stats(b).all_black
}

/// The person left the app that was in front when the selection began: the foreground is now a window that is not the one
/// from the start and not one of Annote's own (the overlay, the island). A null foreground (a switch in progress) says nothing.
pub fn left_front(start_hwnd: isize, now_hwnd: isize, now_is_own: bool) -> bool {
    now_hwnd != 0 && now_hwnd != start_hwnd && !now_is_own
}

/// The region a drag chose, in virtual-desktop pixels. `start` and `cur` are overlay coordinates (the overlay's top left is
/// the desktop's top left). None for Esc, no press at all, and a click or a drag too small to be a region: those save nothing.
pub fn chosen_rect(start: Option<(i32, i32)>, cur: (i32, i32), cancelled: bool, desktop: VRect) -> Option<VRect> {
    let a = start?;
    if cancelled {
        return None;
    }
    selection_rect((a.0 + desktop.left, a.1 + desktop.top), (cur.0 + desktop.left, cur.1 + desktop.top), desktop)
}

/// What the selection and the grab came to, before it is turned into a `CaptureOutcome`.
pub enum Picked {
    /// Esc, a click on nothing, a drag too small.
    Nothing,
    /// The grab call failed.
    Failed,
    /// The pixels of the region and the DPI of the monitor it is on.
    Region { bitmap: Bitmap, dpi: u32 },
}

/// The outcome the model gets. `app` and `window` are what was in front at the press (the request). A black frame or an
/// encoder failure is `Failed`: the model shows its plain capture error.
pub fn outcome_for(picked: Picked, req: &SelectionRequest, left_front_app: bool) -> CaptureOutcome {
    match picked {
        Picked::Nothing => CaptureOutcome::Cancelled,
        Picked::Failed => CaptureOutcome::Failed,
        Picked::Region { bitmap, dpi } => {
            if is_black_frame(&bitmap) {
                return CaptureOutcome::Failed;
            }
            let Some(png) = bitmap.to_png() else { return CaptureOutcome::Failed };
            CaptureOutcome::Saved(Shot {
                png,
                app: req.front_app.clone(),
                window: req.front_window.clone(),
                size: size_text(bitmap.width, bitmap.height, dpi),
                left_front_app,
            })
        }
    }
}

/// UTF-16 little endian with the closing NUL, as `CF_UNICODETEXT` wants it.
pub fn utf16_nul(s: &str) -> Vec<u8> {
    let mut out = Vec::with_capacity(s.len() * 2 + 2);
    for u in s.encode_utf16().chain(std::iter::once(0)) {
        out.extend_from_slice(&u.to_le_bytes());
    }
    out
}

/// The text in a `CF_UNICODETEXT` block: up to the first NUL, bad units replaced.
pub fn text_from_utf16(bytes: &[u8]) -> String {
    let units: Vec<u16> = bytes.chunks(2).filter_map(|c| <[u8; 2]>::try_from(c).ok()).map(u16::from_le_bytes).take_while(|&u| u != 0).collect();
    String::from_utf16_lossy(&units)
}

// ---------------------------------------------------------------------------------------------------------------------------
// Services
// ---------------------------------------------------------------------------------------------------------------------------

pub struct ClipboardWin;

impl ClipboardWin {
    pub fn new() -> ClipboardWin {
        ClipboardWin
    }
}

impl Default for ClipboardWin {
    fn default() -> Self {
        ClipboardWin::new()
    }
}

impl Clipboard for ClipboardWin {
    /// Opens the clipboard once, reads the text, closes it. Called only on the hotkey, never on a timer.
    fn read_string(&mut self) -> Option<String> {
        #[cfg(windows)]
        {
            sys::read_text()
        }
        #[cfg(not(windows))]
        {
            None
        }
    }

    /// Kept out of Win+V history and cloud sync: the Copy comment holds the person's notes.
    fn write_text(&mut self, text: &str) {
        #[cfg(windows)]
        sys::write_text(text);
        #[cfg(not(windows))]
        let _ = text;
    }

    /// PNG, DIBV5 and a DIB flattened onto white, and the text when given. Also kept out of history and cloud sync.
    fn write_png(&mut self, png: &[u8], text: Option<&str>) {
        #[cfg(windows)]
        sys::write_png(png, text);
        #[cfg(not(windows))]
        let _ = (png, text);
    }
}

pub struct FrontWin;

impl FrontWin {
    pub fn new() -> FrontWin {
        FrontWin
    }
}

impl Default for FrontWin {
    fn default() -> Self {
        FrontWin::new()
    }
}

impl FrontApp for FrontWin {
    /// The foreground window at this moment: its app name, whether the process is `Figma.exe`, and the OS window title.
    /// No selected text and no address are read.
    fn read(&mut self) -> FrontInfo {
        #[cfg(windows)]
        {
            sys::read_front()
        }
        #[cfg(not(windows))]
        {
            FrontInfo::default()
        }
    }
}

pub struct CaptureWin {
    inbox: Inbox,
    /// One selection at a time: a second `begin` while one is up does nothing.
    #[cfg(windows)]
    busy: std::sync::Arc<std::sync::atomic::AtomicBool>,
}

impl CaptureWin {
    pub fn new(inbox: Inbox) -> CaptureWin {
        CaptureWin {
            inbox,
            #[cfg(windows)]
            busy: Default::default(),
        }
    }
}

impl ScreenCapture for CaptureWin {
    /// Shows the overlay on a thread of its own and returns at once. The thread posts `Event::CaptureDone` when it ends.
    fn begin(&mut self, req: &SelectionRequest) {
        #[cfg(windows)]
        sys::begin(&self.inbox, &self.busy, req.clone());
        #[cfg(not(windows))]
        {
            // There is no capture on this target: end the selection at once so the model does not wait for it.
            let _ = req;
            let _ = self.inbox.send(Msg::Event(Event::CaptureDone(CaptureOutcome::Failed)));
        }
    }

    /// Windows has no Screen Recording permission.
    fn has_permission(&self) -> bool {
        true
    }

    fn request_permission(&mut self) {}
}

// ---------------------------------------------------------------------------------------------------------------------------
// Windows
// ---------------------------------------------------------------------------------------------------------------------------

#[cfg(windows)]
mod sys {
    use std::cell::RefCell;
    use std::ffi::c_void;
    use std::panic::{catch_unwind, AssertUnwindSafe};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Arc;
    use std::time::{Duration, Instant};

    use windows::core::{w, BOOL, PCWSTR};
    use windows::Win32::Foundation::{COLORREF, GlobalFree, HANDLE, HGLOBAL, HINSTANCE, HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
    use windows::Win32::Graphics::Dwm::DwmFlush;
    use windows::Win32::Graphics::Gdi::{
        BeginPaint, BitBlt, CreateCompatibleBitmap, CreateCompatibleDC, DeleteDC, DeleteObject, EndPaint, FillRect, GetDC, GetDIBits,
        GetStockObject, InvalidateRect, MonitorFromPoint, ReleaseDC, SelectObject, BITMAPINFO, BITMAPINFOHEADER, BI_RGB, BLACK_BRUSH,
        CAPTUREBLT, DIB_RGB_COLORS, HBRUSH, HGDIOBJ, MONITOR_DEFAULTTONEAREST, PAINTSTRUCT, ROP_CODE, SRCCOPY, WHITE_BRUSH,
    };
    use windows::Win32::System::DataExchange::{
        CloseClipboard, EmptyClipboard, GetClipboardData, IsClipboardFormatAvailable, OpenClipboard, RegisterClipboardFormatW,
        SetClipboardData,
    };
    use windows::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows::Win32::System::Memory::{GlobalAlloc, GlobalLock, GlobalSize, GlobalUnlock, GMEM_MOVEABLE};
    use windows::Win32::System::Ole::{CF_DIB, CF_DIBV5, CF_UNICODETEXT};
    use windows::Win32::UI::HiDpi::{
        GetDpiForMonitor, SetThreadDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, MDT_EFFECTIVE_DPI,
    };
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        RegisterHotKey, ReleaseCapture, SetCapture, SetFocus, UnregisterHotKey, HOT_KEY_MODIFIERS, VK_ESCAPE,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, EnumWindows, GetForegroundWindow, GetSystemMetrics,
        GetWindowDisplayAffinity, GetWindowTextLengthW, GetWindowTextW, IsWindowVisible, LoadCursorW, MsgWaitForMultipleObjects,
        PeekMessageW, RegisterClassW, SetForegroundWindow, SetLayeredWindowAttributes, SetWindowDisplayAffinity, ShowWindow,
        TranslateMessage, UnregisterClassW, HWND_MESSAGE, IDC_CROSS, LWA_ALPHA, MSG, PM_REMOVE, QS_ALLINPUT, SM_CXVIRTUALSCREEN,
        SM_CYVIRTUALSCREEN, SM_XVIRTUALSCREEN, SM_YVIRTUALSCREEN, SW_SHOW, SW_SHOWNOACTIVATE, WDA_EXCLUDEFROMCAPTURE,
        WINDOW_DISPLAY_AFFINITY, WINDOW_EX_STYLE, WINDOW_STYLE, WM_ERASEBKGND, WM_HOTKEY, WM_KEYDOWN, WM_LBUTTONDOWN, WM_LBUTTONUP,
        WM_MOUSEMOVE, WM_PAINT, WNDCLASSW, WS_EX_LAYERED, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST, WS_POPUP,
    };

    use super::*;
    use crate::proto::capture::{bitmap_from_bgra, normalise};
    use crate::proto::clipboard::{dib24_from_bitmap, dibv5_from_bitmap, AlphaMode, FLATTEN_BACKGROUND, MAX_PIXELS};
    use crate::proto::frontmost::win::{own_pid, snapshot, window_pid};

    // ---- clipboard ----------------------------------------------------------------------------------------------------------

    /// `OpenClipboard` fails while another process has it open (a clipboard manager, a remote desktop client). 20 tries 25 ms
    /// apart, so a call gives up after about half a second.
    const OPEN_TRIES: u32 = 20;
    const OPEN_WAIT: Duration = Duration::from_millis(25);
    /// Text from the clipboard is only wanted for a link. A bigger item is not read.
    const MAX_TEXT_BYTES: usize = 16 * 1024 * 1024;

    /// A message-only window that owns the clipboard while we write. `OpenClipboard(NULL)` is a trap: `EmptyClipboard` then sets
    /// the owner to NULL and `SetClipboardData` fails. A window of the system "STATIC" class needs no class registration.
    struct OwnerWindow(HWND);

    impl OwnerWindow {
        fn create() -> Option<OwnerWindow> {
            // SAFETY: only static wide strings are passed; the window is destroyed in Drop on the same thread.
            unsafe {
                CreateWindowExW(
                    WINDOW_EX_STYLE(0),
                    w!("STATIC"),
                    w!("Annote clipboard owner"),
                    WINDOW_STYLE(0),
                    0,
                    0,
                    0,
                    0,
                    Some(HWND_MESSAGE),
                    None,
                    None,
                    None,
                )
            }
            .ok()
            .map(OwnerWindow)
        }
    }

    impl Drop for OwnerWindow {
        fn drop(&mut self) {
            // SAFETY: the handle was created by this thread and is destroyed once.
            let _ = unsafe { DestroyWindow(self.0) };
        }
    }

    /// The clipboard is open while this lives. Always closed on drop.
    struct Open;

    impl Drop for Open {
        fn drop(&mut self) {
            // SAFETY: only constructed after a successful OpenClipboard on this thread.
            let _ = unsafe { CloseClipboard() };
        }
    }

    fn open(owner: Option<HWND>) -> Option<Open> {
        for _ in 0..OPEN_TRIES {
            // SAFETY: the owner window outlives the open clipboard (the caller holds both).
            if unsafe { OpenClipboard(owner) }.is_ok() {
                return Some(Open);
            }
            std::thread::sleep(OPEN_WAIT);
        }
        None
    }

    fn registered(name: PCWSTR) -> u32 {
        // SAFETY: `name` is a static wide string.
        unsafe { RegisterClipboardFormatW(name) }
    }

    /// Copies `bytes` into a movable global block and gives it to the clipboard, which owns the block after success. The
    /// clipboard must be open and emptied by the caller.
    fn set_data(format: u32, bytes: &[u8]) -> bool {
        // SAFETY: the block is locked only while copying, freed on every failure path, and handed to the system on success.
        unsafe {
            let Ok(h) = GlobalAlloc(GMEM_MOVEABLE, bytes.len().max(1)) else { return false };
            let p = GlobalLock(h);
            if p.is_null() {
                let _ = GlobalFree(Some(h));
                return false;
            }
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), p as *mut u8, bytes.len());
            let _ = GlobalUnlock(h);
            if SetClipboardData(format, Some(HANDLE(h.0))).is_ok() {
                true
            } else {
                let _ = GlobalFree(Some(h));
                false
            }
        }
    }

    /// A copy of one clipboard item, or None when it is missing, empty or bigger than `max`. The clipboard must be open.
    fn read_data(format: u32, max: usize) -> Option<Vec<u8>> {
        // SAFETY: the handle comes from GetClipboardData and is only locked for the copy; it stays the system's.
        unsafe {
            let h = HGLOBAL(GetClipboardData(format).ok()?.0);
            let size = GlobalSize(h);
            if size == 0 || size > max {
                return None;
            }
            let p = GlobalLock(h);
            if p.is_null() {
                return None;
            }
            let out = std::slice::from_raw_parts(p as *const u8, size).to_vec();
            let _ = GlobalUnlock(h);
            Some(out)
        }
    }

    /// `ExcludeClipboardContentFromMonitorProcessing`, `CanIncludeInClipboardHistory` = 0 and `CanUploadToCloudClipboard` = 0.
    /// Win+V history is kept on disk and cloud clipboard syncs it to the person's other PCs, so nothing Annote writes goes there.
    /// The first is honoured by being present (its data is ignored), the other two are a DWORD, 0 for no.
    fn set_exclusion_markers() {
        let zero = 0u32.to_le_bytes();
        for name in [w!("ExcludeClipboardContentFromMonitorProcessing"), w!("CanIncludeInClipboardHistory"), w!("CanUploadToCloudClipboard")] {
            let id = registered(name);
            if id != 0 {
                set_data(id, &zero);
            }
        }
    }

    /// Replaces the clipboard with `items` (format, bytes) and the exclusion markers. A failure is dropped.
    fn write_items(items: &[(u32, Vec<u8>)]) {
        let Some(owner) = OwnerWindow::create() else { return };
        // Declared after `owner`, so the clipboard is closed before the owner window goes.
        let Some(_open) = open(Some(owner.0)) else { return };
        // SAFETY: the clipboard is open and owned by `owner`.
        if unsafe { EmptyClipboard() }.is_err() {
            return;
        }
        for (format, bytes) in items {
            if *format != 0 {
                set_data(*format, bytes);
            }
        }
        set_exclusion_markers();
    }

    pub fn read_text() -> Option<String> {
        let _open = open(None)?;
        let format: u32 = CF_UNICODETEXT.0 as _;
        // SAFETY: plain query while open.
        if unsafe { IsClipboardFormatAvailable(format) }.is_err() {
            return None;
        }
        read_data(format, MAX_TEXT_BYTES).map(|b| text_from_utf16(&b))
    }

    pub fn write_text(text: &str) {
        write_items(&[(CF_UNICODETEXT.0 as _, utf16_nul(text))]);
    }

    pub fn write_png(png: &[u8], text: Option<&str>) {
        // Richest first: a receiver that walks the formats in order takes the first it understands.
        let mut items: Vec<(u32, Vec<u8>)> = vec![(registered(w!("PNG")), png.to_vec())];
        if let Some(b) = Bitmap::from_png(png).filter(|b| b.width * b.height <= MAX_PIXELS) {
            items.push((CF_DIBV5.0 as _, dibv5_from_bitmap(&b, AlphaMode::Straight)));
            items.push((CF_DIB.0 as _, dib24_from_bitmap(&b, FLATTEN_BACKGROUND)));
        }
        if let Some(t) = text {
            items.push((CF_UNICODETEXT.0 as _, utf16_nul(t)));
        }
        write_items(&items);
    }

    // ---- front app ----------------------------------------------------------------------------------------------------------

    fn title_text(hwnd: HWND) -> String {
        // SAFETY: plain queries; the buffer is local and one unit longer than the title.
        unsafe {
            let len = GetWindowTextLengthW(hwnd).max(0) as usize;
            if len == 0 {
                return String::new();
            }
            let mut buf = vec![0u16; len + 1];
            let n = GetWindowTextW(hwnd, &mut buf);
            String::from_utf16_lossy(&buf[..n.max(0) as usize])
        }
    }

    pub fn read_front() -> FrontInfo {
        // SAFETY: plain query.
        let fg = unsafe { GetForegroundWindow() };
        if fg.0.is_null() {
            return FrontInfo::default();
        }
        let Some(s) = snapshot(fg.0 as isize) else { return FrontInfo::default() };
        FrontInfo { is_figma: s.exe_name.as_deref().is_some_and(is_figma_exe), name: s.friendly(), window_title: title_text(fg) }
    }

    // ---- capture: the pixels ------------------------------------------------------------------------------------------------

    fn virtual_desktop() -> VRect {
        // SAFETY: plain queries.
        unsafe {
            let (x, y) = (GetSystemMetrics(SM_XVIRTUALSCREEN), GetSystemMetrics(SM_YVIRTUALSCREEN));
            VRect::new(x, y, x + GetSystemMetrics(SM_CXVIRTUALSCREEN), y + GetSystemMetrics(SM_CYVIRTUALSCREEN))
        }
    }

    fn dpi_at(x: i32, y: i32) -> u32 {
        let (mut dx, mut dy) = (96u32, 96u32);
        // SAFETY: the out pointers are locals.
        unsafe {
            let m = MonitorFromPoint(POINT { x, y }, MONITOR_DEFAULTTONEAREST);
            if GetDpiForMonitor(m, MDT_EFFECTIVE_DPI, &mut dx, &mut dy).is_err() {
                return 96;
            }
        }
        dx
    }

    /// A rectangle of the screen with `BitBlt`, layered windows included (`CAPTUREBLT`). Pixels stay in memory only.
    fn gdi_screen_rect(r: VRect) -> Result<Bitmap, ()> {
        let (w, h) = (r.width(), r.height());
        if w <= 0 || h <= 0 {
            return Err(());
        }
        // SAFETY: every GDI object made here is released on every path before returning.
        unsafe {
            let screen = GetDC(None);
            let mem = CreateCompatibleDC(Some(screen));
            let bmp = CreateCompatibleBitmap(screen, w, h);
            let old = SelectObject(mem, HGDIOBJ(bmp.0));
            let drew = BitBlt(mem, 0, 0, w, h, Some(screen), r.left, r.top, ROP_CODE(SRCCOPY.0 | CAPTUREBLT.0)).is_ok();
            SelectObject(mem, old);
            let mut bi = BITMAPINFO {
                bmiHeader: BITMAPINFOHEADER {
                    biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                    biWidth: w,
                    biHeight: -h,
                    biPlanes: 1,
                    biBitCount: 32,
                    biCompression: BI_RGB.0,
                    ..Default::default()
                },
                ..Default::default()
            };
            let mut buf = vec![0u8; w as usize * h as usize * 4];
            let lines = GetDIBits(mem, bmp, 0, h as u32, Some(buf.as_mut_ptr() as *mut c_void), &mut bi, DIB_RGB_COLORS);
            let _ = DeleteObject(HGDIOBJ(bmp.0));
            let _ = DeleteDC(mem);
            ReleaseDC(None, screen);
            if !drew || lines == 0 {
                return Err(());
            }
            bitmap_from_bgra(&buf, w as usize, h as usize, w as usize * 4).ok_or(())
        }
    }

    unsafe extern "system" fn collect_own(hwnd: HWND, lparam: LPARAM) -> BOOL {
        let list = &mut *(lparam.0 as *mut Vec<HWND>);
        if window_pid(hwnd) == own_pid() && IsWindowVisible(hwnd).as_bool() {
            list.push(hwnd);
        }
        BOOL(1)
    }

    /// Annote's own windows (the island, the note card) are left out of the picture while this lives, as the Mac capture does.
    /// The display affinity of each is put back on drop.
    struct HideOwnWindows(Vec<(HWND, u32)>);

    impl HideOwnWindows {
        fn apply() -> HideOwnWindows {
            let mut windows: Vec<HWND> = Vec::new();
            // SAFETY: the callback only reads the pointer to this local vector during the call.
            unsafe {
                let _ = EnumWindows(Some(collect_own), LPARAM(&mut windows as *mut Vec<HWND> as isize));
            }
            let mut saved = Vec::new();
            for h in windows {
                let mut previous = 0u32;
                // SAFETY: the window belongs to this process; the out pointer is a local.
                unsafe {
                    if GetWindowDisplayAffinity(h, &mut previous).is_ok() && SetWindowDisplayAffinity(h, WDA_EXCLUDEFROMCAPTURE).is_ok() {
                        saved.push((h, previous));
                    }
                }
            }
            HideOwnWindows(saved)
        }
    }

    impl Drop for HideOwnWindows {
        fn drop(&mut self) {
            for (h, previous) in &self.0 {
                // SAFETY: restores the value read before; a window that is gone just fails.
                let _ = unsafe { SetWindowDisplayAffinity(*h, WINDOW_DISPLAY_AFFINITY(*previous)) };
            }
        }
    }

    // ---- capture: the selection overlay -------------------------------------------------------------------------------------

    /// Esc is a global key ONLY while the overlay exists. Registered after the window is up, released right after the loop.
    const ESC_HOTKEY_ID: i32 = 0x4E01;
    /// If Esc could not be registered and the overlay has not been touched this long, the selection ends: a full-screen overlay
    /// that cannot be dismissed is worse than a missed screenshot (the Mac `SelectionSession.idleLimit`).
    const IDLE_LIMIT: Duration = Duration::from_secs(60);
    /// What the overlay paints over: a dim layer (alpha of 255) so the person sees the desktop through it.
    const OVERLAY_ALPHA: u8 = 90;

    #[derive(Default)]
    struct Sel {
        start: Option<(i32, i32)>,
        cur: (i32, i32),
        dragging: bool,
        done: bool,
        cancelled: bool,
        /// Counts pointer messages, so the loop can tell the overlay was touched.
        touched: u64,
    }

    thread_local! { static SEL: RefCell<Sel> = RefCell::new(Sel::default()); }

    fn lparam_xy(lp: LPARAM) -> (i32, i32) {
        ((lp.0 & 0xffff) as u16 as i16 as i32, ((lp.0 >> 16) & 0xffff) as u16 as i16 as i32)
    }

    unsafe extern "system" fn overlay_proc(hwnd: HWND, msg: u32, wp: WPARAM, lp: LPARAM) -> LRESULT {
        match msg {
            WM_LBUTTONDOWN => {
                let p = lparam_xy(lp);
                SEL.with(|s| {
                    let mut s = s.borrow_mut();
                    s.start = Some(p);
                    s.cur = p;
                    s.dragging = true;
                    s.touched += 1;
                });
                SetCapture(hwnd);
                LRESULT(0)
            }
            WM_MOUSEMOVE => {
                let dragging = SEL.with(|s| {
                    let mut s = s.borrow_mut();
                    s.touched += 1;
                    if s.dragging {
                        s.cur = lparam_xy(lp);
                    }
                    s.dragging
                });
                if dragging {
                    let _ = InvalidateRect(Some(hwnd), None, false);
                }
                LRESULT(0)
            }
            WM_LBUTTONUP => {
                let _ = ReleaseCapture();
                SEL.with(|s| {
                    let mut s = s.borrow_mut();
                    if s.dragging {
                        s.cur = lparam_xy(lp);
                        s.dragging = false;
                        s.done = true;
                    }
                });
                LRESULT(0)
            }
            // Esc only. Every other key is swallowed: the overlay owns the keyboard while it is up.
            WM_KEYDOWN => {
                if wp.0 as u16 == VK_ESCAPE.0 {
                    SEL.with(|s| {
                        let mut s = s.borrow_mut();
                        s.cancelled = true;
                        s.done = true;
                    });
                }
                LRESULT(0)
            }
            WM_ERASEBKGND => DefWindowProcW(hwnd, msg, wp, lp),
            WM_PAINT => {
                let mut ps = PAINTSTRUCT::default();
                let hdc = BeginPaint(hwnd, &mut ps);
                if let Some((a, b)) = SEL.with(|s| s.borrow().start.map(|st| (st, s.borrow().cur))) {
                    let r = normalise(a, b);
                    let rect = RECT { left: r.left, top: r.top, right: r.right, bottom: r.bottom };
                    FillRect(hdc, &rect, HBRUSH(GetStockObject(WHITE_BRUSH).0));
                }
                let _ = EndPaint(hwnd, &ps);
                LRESULT(0)
            }
            _ => DefWindowProcW(hwnd, msg, wp, lp),
        }
    }

    fn hinstance() -> HINSTANCE {
        // SAFETY: plain query.
        HINSTANCE(unsafe { GetModuleHandleW(None) }.map(|m| m.0).unwrap_or_default())
    }

    /// What the overlay came to: the region chosen (overlay coordinates are turned into desktop ones), and whether the person left
    /// the app that was in front. `Err` is a window that could not be made.
    fn run_overlay(takes_keyboard: bool, desktop: VRect) -> Result<(Option<VRect>, bool), ()> {
        SEL.with(|s| *s.borrow_mut() = Sel::default());
        let class = w!("AnnoteSelectionOverlay");
        let hinst = hinstance();
        // SAFETY: the window, its class and the hotkey are all released before returning; the callbacks only touch thread locals.
        unsafe {
            let start_fg = GetForegroundWindow().0 as isize;
            let wc = WNDCLASSW {
                lpfnWndProc: Some(overlay_proc),
                hInstance: hinst,
                lpszClassName: class,
                hCursor: LoadCursorW(None, IDC_CROSS).unwrap_or_default(),
                hbrBackground: HBRUSH(GetStockObject(BLACK_BRUSH).0),
                ..Default::default()
            };
            RegisterClassW(&wc);
            // Without the keyboard (a hot corner right after typing) the overlay must not activate, so keys keep going to the user's app.
            let mut ex = WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW;
            if !takes_keyboard {
                ex |= WS_EX_NOACTIVATE;
            }
            let hwnd = match CreateWindowExW(
                ex,
                class,
                w!(""),
                WS_POPUP,
                desktop.left,
                desktop.top,
                desktop.width(),
                desktop.height(),
                None,
                None,
                Some(hinst),
                None,
            ) {
                Ok(h) => h,
                Err(_) => {
                    let _ = UnregisterClassW(class, Some(hinst));
                    return Err(());
                }
            };
            let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), OVERLAY_ALPHA, LWA_ALPHA);
            // The overlay itself must never be in the picture (best effort: needs Windows 10 2004). It is destroyed before the grab anyway.
            let _ = SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE);
            if takes_keyboard {
                let _ = ShowWindow(hwnd, SW_SHOW);
                let _ = SetForegroundWindow(hwnd);
                let _ = SetFocus(Some(hwnd));
            } else {
                let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);
            }
            let esc_registered = RegisterHotKey(None, ESC_HOTKEY_ID, HOT_KEY_MODIFIERS(0), VK_ESCAPE.0 as u32).is_ok();

            let mut left = false;
            let mut last_touched = 0u64;
            let mut last_input = Instant::now();
            loop {
                let mut msg = MSG::default();
                while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                    if msg.message == WM_HOTKEY && msg.wParam.0 as i32 == ESC_HOTKEY_ID {
                        SEL.with(|s| {
                            let mut s = s.borrow_mut();
                            s.cancelled = true;
                            s.done = true;
                        });
                    }
                    let _ = TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
                let (done, touched) = SEL.with(|s| (s.borrow().done, s.borrow().touched));
                if done {
                    break;
                }
                if touched != last_touched {
                    last_touched = touched;
                    last_input = Instant::now();
                }
                let fg = GetForegroundWindow();
                left |= left_front(start_fg, fg.0 as isize, !fg.0.is_null() && window_pid(fg) == own_pid());
                if !esc_registered && last_input.elapsed() >= IDLE_LIMIT {
                    SEL.with(|s| {
                        let mut s = s.borrow_mut();
                        s.cancelled = true;
                        s.done = true;
                    });
                    break;
                }
                MsgWaitForMultipleObjects(None, false, 50, QS_ALLINPUT);
            }
            if esc_registered {
                let _ = UnregisterHotKey(None, ESC_HOTKEY_ID);
            }
            let _ = DestroyWindow(hwnd);
            let _ = UnregisterClassW(class, Some(hinst));
            let (start, cur, cancelled) = SEL.with(|s| {
                let s = s.borrow();
                (s.start, s.cur, s.cancelled)
            });
            Ok((chosen_rect(start, cur, cancelled, desktop), left))
        }
    }

    /// One whole selection and grab. Runs on its own thread.
    fn run(req: &SelectionRequest) -> CaptureOutcome {
        // Pixels are physical from here on, whatever the app manifest says, so the overlay and the grab agree on every monitor.
        // SAFETY: affects this thread only.
        unsafe {
            SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        }
        let desktop = virtual_desktop();
        if desktop.width() <= 0 || desktop.height() <= 0 {
            return CaptureOutcome::Failed;
        }
        let Ok((chosen, left)) = run_overlay(req.takes_keyboard, desktop) else { return CaptureOutcome::Failed };
        let picked = match chosen {
            None => Picked::Nothing,
            Some(r) => {
                // The overlay is gone. Hide Annote's own windows, let the compositor draw a frame without them, then grab.
                let _hide = HideOwnWindows::apply();
                // SAFETY: plain call.
                let _ = unsafe { DwmFlush() };
                std::thread::sleep(Duration::from_millis(30));
                match gdi_screen_rect(r) {
                    Ok(bitmap) => Picked::Region { bitmap, dpi: dpi_at(r.left + r.width() / 2, r.top + r.height() / 2) },
                    Err(()) => Picked::Failed,
                }
            }
        };
        outcome_for(picked, req, left)
    }

    pub fn begin(inbox: &Inbox, busy: &Arc<AtomicBool>, req: SelectionRequest) {
        if busy.swap(true, Ordering::SeqCst) {
            return;
        }
        let (tx, flag, on_error) = (inbox.clone(), busy.clone(), inbox.clone());
        let spawned = std::thread::Builder::new().name("annote-capture".into()).spawn(move || {
            let outcome = catch_unwind(AssertUnwindSafe(|| run(&req))).unwrap_or(CaptureOutcome::Failed);
            // Free before posting, so the model can begin again as soon as it has the event.
            flag.store(false, Ordering::SeqCst);
            let _ = tx.send(Msg::Event(Event::CaptureDone(outcome)));
        });
        if spawned.is_err() {
            busy.store(false, Ordering::SeqCst);
            let _ = on_error.send(Msg::Event(Event::CaptureDone(CaptureOutcome::Failed)));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn req() -> SelectionRequest {
        SelectionRequest { front_app: "Notepad".into(), front_window: "notes.txt - Notepad".into(), takes_keyboard: true }
    }

    fn desktop() -> VRect {
        VRect::new(-1920, 0, 1920, 1080)
    }

    #[test]
    fn size_text_is_logical_pixels() {
        assert_eq!(size_text(640, 420, 96), "640 x 420");
        assert_eq!(size_text(800, 600, 192), "400 x 300");
        assert_eq!(size_text(400, 300, 144), "267 x 200");
        assert_eq!(size_text(640, 420, 0), "640 x 420");
        assert_eq!(size_text(1, 1, 288), "1 x 1");
    }

    #[test]
    fn figma_is_the_exe_name_in_any_case() {
        assert!(is_figma_exe("Figma.exe"));
        assert!(is_figma_exe("figma.EXE"));
        assert!(!is_figma_exe("FigmaAgent.exe"));
        assert!(!is_figma_exe("notepad.exe"));
        assert!(!is_figma_exe(""));
    }

    #[test]
    fn a_black_frame_is_told_from_a_dark_one() {
        assert!(is_black_frame(&Bitmap::filled(4, 4, [0, 0, 0, 255])));
        assert!(is_black_frame(&Bitmap::filled(4, 4, [2, 1, 0, 255])));
        assert!(!is_black_frame(&Bitmap::filled(4, 4, [30, 30, 30, 255])));
        let mut b = Bitmap::filled(4, 4, [0, 0, 0, 255]);
        b.set_px(3, 3, [0, 0, 200, 255]);
        assert!(!is_black_frame(&b));
    }

    #[test]
    fn nothing_chosen_is_cancelled() {
        assert_eq!(outcome_for(Picked::Nothing, &req(), false), CaptureOutcome::Cancelled);
        assert_eq!(outcome_for(Picked::Nothing, &req(), true), CaptureOutcome::Cancelled);
    }

    #[test]
    fn a_failed_grab_is_failed() {
        assert_eq!(outcome_for(Picked::Failed, &req(), false), CaptureOutcome::Failed);
    }

    #[test]
    fn a_black_grab_is_failed_not_saved() {
        let black = Picked::Region { bitmap: Bitmap::filled(40, 30, [0, 0, 0, 255]), dpi: 96 };
        assert_eq!(outcome_for(black, &req(), false), CaptureOutcome::Failed);
    }

    #[test]
    fn a_real_grab_is_saved_with_the_request_labels_and_a_logical_size() {
        let bitmap = Bitmap::filled(300, 150, [200, 100, 50, 255]);
        let CaptureOutcome::Saved(shot) = outcome_for(Picked::Region { bitmap: bitmap.clone(), dpi: 144 }, &req(), true) else {
            panic!("expected Saved")
        };
        assert_eq!(shot.size, "200 x 100");
        assert_eq!(shot.app, "Notepad");
        assert_eq!(shot.window, "notes.txt - Notepad");
        assert!(shot.left_front_app);
        assert_eq!(Bitmap::from_png(&shot.png), Some(bitmap));
    }

    #[test]
    fn left_front_app_is_false_when_it_did_not_change() {
        let CaptureOutcome::Saved(shot) = outcome_for(Picked::Region { bitmap: Bitmap::filled(8, 8, [9, 9, 9, 255]), dpi: 96 }, &req(), false) else {
            panic!("expected Saved")
        };
        assert!(!shot.left_front_app);
    }

    #[test]
    fn leaving_the_front_app_needs_another_foreground_that_is_not_ours() {
        assert!(!left_front(10, 10, false), "same window");
        assert!(!left_front(10, 0, false), "a switch in progress says nothing");
        assert!(!left_front(10, 99, true), "the overlay or the island");
        assert!(left_front(10, 99, false), "another app");
        assert!(left_front(0, 99, false), "there was no foreground at the start");
    }

    #[test]
    fn a_drag_is_a_region_in_desktop_pixels() {
        // Overlay coordinates start at the desktop's top left, which is negative here.
        let r = chosen_rect(Some((100, 50)), (400, 250), false, desktop()).expect("a region");
        assert_eq!((r.left, r.top, r.right, r.bottom), (-1820, 50, -1520, 250));
        // Dragged the other way gives the same box.
        assert_eq!(chosen_rect(Some((400, 250)), (100, 50), false, desktop()), Some(r));
    }

    #[test]
    fn a_click_a_tiny_drag_esc_and_no_press_choose_nothing() {
        assert_eq!(chosen_rect(Some((100, 50)), (100, 50), false, desktop()), None, "a click on nothing");
        assert_eq!(chosen_rect(Some((100, 50)), (102, 300), false, desktop()), None, "too narrow");
        assert_eq!(chosen_rect(Some((100, 50)), (400, 250), true, desktop()), None, "Esc");
        assert_eq!(chosen_rect(None, (400, 250), false, desktop()), None, "no press");
    }

    #[test]
    fn a_drag_past_the_edge_is_cut_to_the_desktop() {
        let r = chosen_rect(Some((3700, 1000)), (5000, 2000), false, desktop()).expect("a region");
        assert_eq!((r.right, r.bottom), (1920, 1080));
    }

    #[test]
    fn clipboard_text_round_trips_through_utf16() {
        let s = "Annote: ñ é 日本語 ✓ 😀\nline two";
        let bytes = utf16_nul(s);
        assert_eq!(bytes.len(), (s.encode_utf16().count() + 1) * 2);
        assert_eq!(&bytes[bytes.len() - 2..], &[0, 0]);
        assert_eq!(text_from_utf16(&bytes), s);
        assert_eq!(text_from_utf16(&[]), "");
        assert_eq!(text_from_utf16(&utf16_nul("")), "");
    }

    #[test]
    fn text_stops_at_the_first_nul_and_ignores_a_stray_byte() {
        let mut bytes = utf16_nul("abc");
        bytes.extend_from_slice(&utf16_nul("junk"));
        assert_eq!(text_from_utf16(&bytes), "abc");
        assert_eq!(text_from_utf16(&[b'a', 0, b'b']), "a");
    }

    #[cfg(not(windows))]
    mod stand_ins {
        use super::*;
        use std::sync::mpsc;

        #[test]
        fn clipboard_reads_nothing_and_drops_writes() {
            let mut c = ClipboardWin::new();
            assert_eq!(c.read_string(), None);
            assert_eq!(c.read_image(), None);
            c.write_text("secret");
            c.write_png(&[1, 2, 3], Some("text"));
        }

        #[test]
        fn front_is_the_default() {
            assert_eq!(FrontWin::new().read(), FrontInfo::default());
        }

        #[test]
        fn capture_has_permission_and_ends_a_selection_at_once() {
            let (tx, rx) = mpsc::channel();
            let mut c = CaptureWin::new(tx);
            assert!(c.has_permission());
            c.request_permission();
            c.reset_permission();
            c.begin(&req());
            match rx.try_recv() {
                Ok(Msg::Event(Event::CaptureDone(CaptureOutcome::Failed))) => {}
                other => panic!("expected CaptureDone(Failed), got {other:?}"),
            }
            assert!(rx.try_recv().is_err());
        }
    }
}
