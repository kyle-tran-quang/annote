//! Prototype: capture. How a save takes the screenshot of the app in front, a region, or a window that must not be captured.
//! Mac equivalents: ScreenCaptureKit `SCScreenshotManager`, `CGWindowListCreateImage`, the selection overlay window.
//!
//! Privacy (AGENTS.md "Screenshots and transcripts are sensitive"): pixels never go into a report or a log, only size, mean
//! brightness and an `all_black` flag. Nothing is written to disk by this module.
//!
//! Step arguments: `frontmost_window:SECONDS` (how long to wait for another app to be in front, default 0.3 s),
//! `selection:SECONDS` (how long the overlay waits, default 30, max 120).
//!
//! Everything that is not a Win32 call is a plain function at the top, with tests that run on any host.

use super::{Outcome, Report};
use annote_core::bitmap::Bitmap;
use serde_json::json;

pub const STEPS: &[&str] = &["support", "frontmost_window", "region", "selection", "protected_content", "encode"];

/// The screenshot's share of the "saves in under 2 seconds" budget (AGENTS.md). `frontmost` budgets the reads at 500 ms.
pub const CAPTURE_BUDGET_MS: f64 = 1000.0;
/// PNG encoding of a full primary-monitor frame. Release build; a debug build is several times slower.
pub const ENCODE_BUDGET_MS: f64 = 500.0;
pub const REGION_W: i32 = 400;
pub const REGION_H: i32 = 300;
/// A drag smaller than this in either direction is a click, not a selection.
pub const MIN_SELECTION_PX: i32 = 4;
/// Every colour channel of every pixel at or below this counts as black.
pub const BLACK_MAX_CHANNEL: u8 = 2;
pub const DEFAULT_SELECT_SECS: f64 = 30.0;
pub const MAX_SELECT_SECS: f64 = 120.0;
pub const DEFAULT_FRONT_WAIT_MS: u64 = 300;

// ---------------------------------------------------------------------------------------------------------------------------
// Pure logic
// ---------------------------------------------------------------------------------------------------------------------------

/// Brightness facts about a bitmap. Colour channels only (alpha ignored). Never the pixels themselves.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PixelStats {
    pub width: usize,
    pub height: usize,
    /// Mean of R, G and B over all pixels, 0..=255, one decimal.
    pub mean: f64,
    pub max_channel: u8,
    pub all_black: bool,
}

pub fn pixel_stats(b: &Bitmap) -> PixelStats {
    let (mut sum, mut count, mut max) = (0u64, 0u64, 0u8);
    for px in b.data.chunks(4) {
        for &c in &px[..3] {
            sum += c as u64;
            max = max.max(c);
        }
        count += 3;
    }
    let mean = if count == 0 { 0.0 } else { ((sum as f64 / count as f64) * 10.0).round() / 10.0 };
    PixelStats { width: b.width, height: b.height, mean, max_channel: max, all_black: max <= BLACK_MAX_CHANNEL }
}

/// Packed top-down B8G8R8A8 rows (with `row_pitch` bytes per row, which may be wider than `width * 4`) to a tight RGBA buffer
/// with alpha 255. Screen content is opaque, so premultiplied and straight alpha are the same.
pub fn bgra_rows_to_rgba_opaque(src: &[u8], width: usize, height: usize, row_pitch: usize) -> Option<Vec<u8>> {
    if width == 0 || height == 0 || row_pitch < width * 4 || src.len() < row_pitch * (height - 1) + width * 4 {
        return None;
    }
    let mut out = vec![0u8; width * height * 4];
    for y in 0..height {
        let row = &src[y * row_pitch..y * row_pitch + width * 4];
        let dst = &mut out[y * width * 4..(y + 1) * width * 4];
        for (d, s) in dst.chunks_mut(4).zip(row.chunks(4)) {
            d[0] = s[2];
            d[1] = s[1];
            d[2] = s[0];
            d[3] = 255;
        }
    }
    Some(out)
}

pub fn bitmap_from_bgra(src: &[u8], width: usize, height: usize, row_pitch: usize) -> Option<Bitmap> {
    let data = bgra_rows_to_rgba_opaque(src, width, height, row_pitch)?;
    Some(Bitmap { width, height, data })
}

/// A rectangle in virtual-desktop pixels. `right` and `bottom` are exclusive. The virtual desktop can have negative `left`/`top`
/// (a monitor to the left of or above the primary one).
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize)]
pub struct VRect {
    pub left: i32,
    pub top: i32,
    pub right: i32,
    pub bottom: i32,
}

impl VRect {
    pub fn new(left: i32, top: i32, right: i32, bottom: i32) -> VRect {
        VRect { left, top, right, bottom }
    }
    pub fn width(&self) -> i32 {
        self.right - self.left
    }
    pub fn height(&self) -> i32 {
        self.bottom - self.top
    }
}

/// The rectangle between two drag corners, whichever way the person dragged.
pub fn normalise(a: (i32, i32), b: (i32, i32)) -> VRect {
    VRect::new(a.0.min(b.0), a.1.min(b.1), a.0.max(b.0), a.1.max(b.1))
}

/// The part of `r` that lies inside `desktop`, or `None` when nothing is left.
pub fn clamp_to(r: VRect, desktop: VRect) -> Option<VRect> {
    let c = VRect::new(r.left.max(desktop.left), r.top.max(desktop.top), r.right.min(desktop.right), r.bottom.min(desktop.bottom));
    (c.width() > 0 && c.height() > 0).then_some(c)
}

/// The selection a drag from `a` to `b` means: normalised, clamped to the virtual desktop, `None` for a click or a tiny drag.
pub fn selection_rect(a: (i32, i32), b: (i32, i32), desktop: VRect) -> Option<VRect> {
    let c = clamp_to(normalise(a, b), desktop)?;
    (c.width() >= MIN_SELECTION_PX && c.height() >= MIN_SELECTION_PX).then_some(c)
}

/// A `w` by `h` rectangle in the middle of `area`, made smaller when `area` is smaller.
pub fn centre_rect(area: VRect, w: i32, h: i32) -> VRect {
    let (w, h) = (w.min(area.width()).max(1), h.min(area.height()).max(1));
    let left = area.left + (area.width() - w) / 2;
    let top = area.top + (area.height() - h) / 2;
    VRect::new(left, top, left + w, top + h)
}

pub fn scale_for_dpi(dpi: u32) -> f64 {
    dpi.max(1) as f64 / 96.0
}

pub fn physical_to_logical(px: i32, dpi: u32) -> f64 {
    ((px as f64 / scale_for_dpi(dpi)) * 100.0).round() / 100.0
}

pub fn logical_to_physical(logical: f64, dpi: u32) -> i32 {
    (logical * scale_for_dpi(dpi)).round() as i32
}

/// `DPI_AWARENESS` as `GetAwarenessFromDpiContext` returns it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DpiAwareness {
    Unaware,
    System,
    PerMonitor,
    Unknown,
}

impl DpiAwareness {
    pub fn from_raw(v: i32) -> DpiAwareness {
        match v {
            0 => DpiAwareness::Unaware,
            1 => DpiAwareness::System,
            2 => DpiAwareness::PerMonitor,
            _ => DpiAwareness::Unknown,
        }
    }
    pub fn label(self) -> &'static str {
        match self {
            DpiAwareness::Unaware => "unaware",
            DpiAwareness::System => "system aware",
            DpiAwareness::PerMonitor => "per-monitor aware",
            DpiAwareness::Unknown => "unknown",
        }
    }
}

/// What a capture result means. `PASS if non-empty and not all black.` Speed is reported next to it, not part of it.
pub fn capture_verdict(stats: Option<&PixelStats>) -> (Outcome, &'static str) {
    match stats {
        None => (Outcome::Fail, "no bitmap came back"),
        Some(s) if s.width == 0 || s.height == 0 => (Outcome::Fail, "the bitmap is empty"),
        Some(s) if s.all_black => (Outcome::Fail, "every pixel is black"),
        Some(_) => (Outcome::Pass, "not empty and not all black"),
    }
}

pub fn within_capture_budget(ms: f64) -> bool {
    ms < CAPTURE_BUDGET_MS
}

/// Region check: asked size equals the size that came back (physical px), the process is per-monitor aware and the pixels are real.
pub fn region_verdict(want: (i32, i32), got: Option<(usize, usize)>, awareness: DpiAwareness, stats: Option<&PixelStats>) -> (Outcome, String) {
    let Some((gw, gh)) = got else { return (Outcome::Fail, "no bitmap came back".into()) };
    if (gw as i32, gh as i32) != want {
        return (Outcome::Fail, format!("asked for {}x{} px, got {gw}x{gh} px", want.0, want.1));
    }
    let (o, why) = capture_verdict(stats);
    if o != Outcome::Pass {
        return (o, why.into());
    }
    if awareness != DpiAwareness::PerMonitor {
        return (Outcome::Fail, format!("the process is {}, not per-monitor aware; coordinates would be scaled on a mixed-DPI desktop", awareness.label()));
    }
    (Outcome::Pass, format!("{gw}x{gh} physical px, per-monitor aware, not all black"))
}

/// Protected window: affinity must stick, and the capture must not hand back real content.
pub fn protected_verdict(affinity_set: bool, affinity_read_back: bool, capture_failed: bool, stats: Option<&PixelStats>) -> (Outcome, &'static str) {
    if !affinity_set {
        return (Outcome::Skipped, "SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE) is not available (needs Windows 10 2004+)");
    }
    if !affinity_read_back {
        return (Outcome::Fail, "the display affinity did not read back as exclude-from-capture");
    }
    if capture_failed {
        return (Outcome::Pass, "the capture failed, which the product shows as a plain error");
    }
    match stats {
        Some(s) if !s.all_black => (Outcome::Fail, "protected content came back readable"),
        _ => (Outcome::Pass, "the capture came back black or empty, which the product shows as a plain error"),
    }
}

/// `IsBorderRequired` exists from Windows 11 (build 22000) and, per the task brief, from Windows 10 2004 (build 19041).
/// This is a guess from the build number; `frontmost_window` records whether `SetIsBorderRequired(false)` really worked.
pub fn border_api_label(build: u32) -> &'static str {
    if build >= 22000 {
        "Windows 11: GraphicsCaptureSession.IsBorderRequired"
    } else if build >= 19041 {
        "Windows 10 2004+: GraphicsCaptureSession.IsBorderRequired (build number rule only)"
    } else {
        "none: older than Windows 10 2004, the yellow border cannot be hidden"
    }
}

pub fn border_hide_expected(build: u32) -> bool {
    build >= 19041
}

pub fn seconds_from_arg(arg: Option<&str>, default: f64, max: f64) -> f64 {
    match arg.and_then(|a| a.parse::<f64>().ok()) {
        Some(s) if s.is_finite() => s.clamp(0.0, max),
        _ => default,
    }
}

pub fn ms_since(t: std::time::Instant) -> f64 {
    (t.elapsed().as_secs_f64() * 1000.0 * 10.0).round() / 10.0
}

#[allow(dead_code)]
fn unknown_step(step: &str) -> Report {
    Report::new("capture", step, Outcome::Skipped, format!("No step called {step}. Steps: {}.", STEPS.join(", ")))
}

#[allow(dead_code)]
fn stats_json(s: &PixelStats) -> serde_json::Value {
    json!({ "width": s.width, "height": s.height, "mean_brightness": s.mean, "max_channel": s.max_channel, "all_black": s.all_black })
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
        Report::skipped_not_windows("capture", step)
    }
}

// ---------------------------------------------------------------------------------------------------------------------------
// Windows
// ---------------------------------------------------------------------------------------------------------------------------

#[cfg(windows)]
mod win {
    use super::super::frontmost::win::{first_other_window_in_z_order, hwnd_from_raw, on_thread, wait_for_other_foreground, Com};
    use super::super::frontmost::split_step;
    use super::*;
    use std::cell::RefCell;
    use std::ffi::c_void;
    use std::time::{Duration, Instant};
    use windows::core::{w, Interface};
    use windows::Graphics::Capture::{Direct3D11CaptureFramePool, GraphicsCaptureItem, GraphicsCaptureSession};
    use windows::Graphics::DirectX::Direct3D11::IDirect3DDevice;
    use windows::Graphics::DirectX::DirectXPixelFormat;
    use windows::Wdk::System::SystemServices::RtlGetVersion;
    use windows::Win32::Foundation::{COLORREF, HANDLE, HINSTANCE, HMODULE, HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
    use windows::Win32::Graphics::Direct3D::D3D_DRIVER_TYPE_HARDWARE;
    use windows::Win32::Graphics::Direct3D11::{
        D3D11CreateDevice, ID3D11Device, ID3D11DeviceContext, ID3D11Texture2D, D3D11_CPU_ACCESS_READ, D3D11_CREATE_DEVICE_BGRA_SUPPORT,
        D3D11_MAPPED_SUBRESOURCE, D3D11_MAP_READ, D3D11_SDK_VERSION, D3D11_TEXTURE2D_DESC, D3D11_USAGE_STAGING,
    };
    use windows::Win32::Graphics::Dxgi::{IDXGIAdapter, IDXGIDevice};
    use windows::Win32::Graphics::Gdi::{
        BeginPaint, BitBlt, CreateCompatibleBitmap, CreateCompatibleDC, DeleteDC, DeleteObject, EndPaint, FillRect, GetDC, GetDIBits,
        GetStockObject, InvalidateRect, MonitorFromPoint, ReleaseDC, SelectObject, BITMAPINFO, BITMAPINFOHEADER, BI_RGB, BLACK_BRUSH,
        CAPTUREBLT, DIB_RGB_COLORS, HBRUSH, HDC, HGDIOBJ, MONITOR_DEFAULTTOPRIMARY, PAINTSTRUCT, ROP_CODE, SRCCOPY, WHITE_BRUSH,
    };
    use windows::Win32::Storage::Xps::PrintWindow;
    use windows::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows::Win32::System::SystemInformation::OSVERSIONINFOW;
    use windows::Win32::System::WinRT::Direct3D11::{CreateDirect3D11DeviceFromDXGIDevice, IDirect3DDxgiInterfaceAccess};
    use windows::Win32::System::WinRT::Graphics::Capture::IGraphicsCaptureItemInterop;
    use windows::Win32::UI::HiDpi::{
        GetAwarenessFromDpiAwarenessContext, GetDpiAwarenessContextForProcess, GetDpiForMonitor, GetThreadDpiAwarenessContext, MDT_EFFECTIVE_DPI,
    };
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        RegisterHotKey, ReleaseCapture, SetCapture, SetFocus, UnregisterHotKey, HOT_KEY_MODIFIERS, VK_ESCAPE, VK_RETURN,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, GetSystemMetrics, GetWindowDisplayAffinity, GetWindowRect, LoadCursorW,
        MsgWaitForMultipleObjects, PeekMessageW, RegisterClassW, SetForegroundWindow, SetLayeredWindowAttributes, SetWindowDisplayAffinity,
        ShowWindow, TranslateMessage, UnregisterClassW, IDC_CROSS, LWA_ALPHA, MSG, PM_REMOVE, QS_ALLINPUT, SM_CXSCREEN, SM_CXVIRTUALSCREEN,
        SM_CYSCREEN, SM_CYVIRTUALSCREEN, SM_XVIRTUALSCREEN, SM_YVIRTUALSCREEN, SW_SHOW, WDA_EXCLUDEFROMCAPTURE, WINDOW_DISPLAY_AFFINITY,
        WM_ERASEBKGND, WM_HOTKEY, WM_KEYDOWN, WM_LBUTTONDOWN, WM_LBUTTONUP, WM_MOUSEMOVE, WM_PAINT, WNDCLASSW, WS_EX_LAYERED, WS_EX_TOOLWINDOW,
        WS_EX_TOPMOST, WS_POPUP,
    };

    type Parts = (Outcome, String, serde_json::Value);

    fn err<'a>(what: &'a str) -> impl Fn(windows::core::Error) -> String + 'a {
        move |e| format!("{what}: {e}")
    }

    fn fail(msg: impl Into<String>) -> Parts {
        (Outcome::Fail, msg.into(), json!({}))
    }

    // ---- facts ------------------------------------------------------------------------------------------------------------

    fn os_build() -> u32 {
        let mut v = OSVERSIONINFOW { dwOSVersionInfoSize: std::mem::size_of::<OSVERSIONINFOW>() as u32, ..Default::default() };
        let _ = unsafe { RtlGetVersion(&mut v) };
        v.dwBuildNumber
    }

    fn thread_awareness() -> DpiAwareness {
        DpiAwareness::from_raw(unsafe { GetAwarenessFromDpiAwarenessContext(GetThreadDpiAwarenessContext()).0 })
    }

    fn process_awareness() -> DpiAwareness {
        DpiAwareness::from_raw(unsafe { GetAwarenessFromDpiAwarenessContext(GetDpiAwarenessContextForProcess(HANDLE::default())).0 })
    }

    fn primary_rect() -> VRect {
        VRect::new(0, 0, unsafe { GetSystemMetrics(SM_CXSCREEN) }, unsafe { GetSystemMetrics(SM_CYSCREEN) })
    }

    fn virtual_desktop() -> VRect {
        unsafe {
            let (x, y) = (GetSystemMetrics(SM_XVIRTUALSCREEN), GetSystemMetrics(SM_YVIRTUALSCREEN));
            VRect::new(x, y, x + GetSystemMetrics(SM_CXVIRTUALSCREEN), y + GetSystemMetrics(SM_CYVIRTUALSCREEN))
        }
    }

    fn primary_dpi() -> u32 {
        let (mut x, mut y) = (96u32, 96u32);
        unsafe {
            let m = MonitorFromPoint(POINT { x: 0, y: 0 }, MONITOR_DEFAULTTOPRIMARY);
            if GetDpiForMonitor(m, MDT_EFFECTIVE_DPI, &mut x, &mut y).is_err() {
                return 96;
            }
        }
        x
    }

    fn window_size(hwnd: HWND) -> Option<(i32, i32)> {
        let mut r = RECT::default();
        unsafe { GetWindowRect(hwnd, &mut r).ok()? };
        Some((r.right - r.left, r.bottom - r.top))
    }

    // ---- GDI --------------------------------------------------------------------------------------------------------------

    /// Makes a `w` by `h` bitmap, lets `draw(memory_dc, screen_dc)` fill it, reads it back. Pixels stay in memory only.
    fn gdi_render(w: i32, h: i32, draw: impl FnOnce(HDC, HDC) -> bool) -> Result<Bitmap, String> {
        if w <= 0 || h <= 0 {
            return Err("empty rectangle".into());
        }
        unsafe {
            let screen = GetDC(None);
            let mem = CreateCompatibleDC(Some(screen));
            let bmp = CreateCompatibleBitmap(screen, w, h);
            let old = SelectObject(mem, HGDIOBJ(bmp.0));
            let drew = draw(mem, screen);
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
            if !drew {
                return Err("the drawing call failed".into());
            }
            if lines == 0 {
                return Err("GetDIBits returned no lines".into());
            }
            bitmap_from_bgra(&buf, w as usize, h as usize, w as usize * 4).ok_or_else(|| "bad pixel buffer".to_string())
        }
    }

    /// A rectangle of the screen with `BitBlt`. Includes layered windows (`CAPTUREBLT`).
    fn gdi_screen_rect(r: VRect) -> Result<Bitmap, String> {
        gdi_render(r.width(), r.height(), |mem, screen| unsafe {
            BitBlt(mem, 0, 0, r.width(), r.height(), Some(screen), r.left, r.top, ROP_CODE(SRCCOPY.0 | CAPTUREBLT.0)).is_ok()
        })
    }

    fn gdi_print_window(hwnd: HWND) -> Result<Bitmap, String> {
        let (w, h) = window_size(hwnd).ok_or("GetWindowRect failed")?;
        gdi_render(w, h, |mem, _| unsafe { PrintWindow(hwnd, mem, windows::Win32::Storage::Xps::PRINT_WINDOW_FLAGS(2)).as_bool() })
    }

    // ---- Windows.Graphics.Capture -----------------------------------------------------------------------------------------

    fn create_device() -> Result<(ID3D11Device, ID3D11DeviceContext, IDirect3DDevice), String> {
        unsafe {
            let (mut device, mut ctx) = (None, None);
            D3D11CreateDevice(
                None::<&IDXGIAdapter>,
                D3D_DRIVER_TYPE_HARDWARE,
                HMODULE::default(),
                D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                None,
                D3D11_SDK_VERSION,
                Some(&mut device),
                None,
                Some(&mut ctx),
            )
            .map_err(err("D3D11CreateDevice"))?;
            let device = device.ok_or("no D3D11 device")?;
            let ctx = ctx.ok_or("no D3D11 context")?;
            let dxgi: IDXGIDevice = device.cast().map_err(err("IDXGIDevice"))?;
            let d3d: IDirect3DDevice =
                CreateDirect3D11DeviceFromDXGIDevice(&dxgi).map_err(err("CreateDirect3D11DeviceFromDXGIDevice"))?.cast().map_err(err("IDirect3DDevice"))?;
            Ok((device, ctx, d3d))
        }
    }

    /// Closes the session and the pool on every path.
    struct Guard {
        pool: Direct3D11CaptureFramePool,
        session: GraphicsCaptureSession,
    }

    impl Drop for Guard {
        fn drop(&mut self) {
            let _ = self.session.Close();
            let _ = self.pool.Close();
        }
    }

    fn copy_frame(frame: &windows::Graphics::Capture::Direct3D11CaptureFrame, device: &ID3D11Device, ctx: &ID3D11DeviceContext) -> Result<Bitmap, String> {
        unsafe {
            let content = frame.ContentSize().map_err(err("ContentSize"))?;
            let access: IDirect3DDxgiInterfaceAccess = frame.Surface().map_err(err("Surface"))?.cast().map_err(err("IDirect3DDxgiInterfaceAccess"))?;
            let tex: ID3D11Texture2D = access.GetInterface().map_err(err("GetInterface"))?;
            let mut desc = D3D11_TEXTURE2D_DESC::default();
            tex.GetDesc(&mut desc);
            desc.Usage = D3D11_USAGE_STAGING;
            desc.BindFlags = 0;
            desc.MiscFlags = 0;
            desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ.0 as u32;
            let mut staging = None;
            device.CreateTexture2D(&desc, None, Some(&mut staging)).map_err(err("CreateTexture2D"))?;
            let staging = staging.ok_or("no staging texture")?;
            ctx.CopyResource(&staging, &tex);
            let mut mapped = D3D11_MAPPED_SUBRESOURCE::default();
            ctx.Map(&staging, 0, D3D11_MAP_READ, 0, Some(&mut mapped)).map_err(err("Map"))?;
            let width = (content.Width.max(0) as u32).min(desc.Width) as usize;
            let height = (content.Height.max(0) as u32).min(desc.Height) as usize;
            let pitch = mapped.RowPitch as usize;
            let src = std::slice::from_raw_parts(mapped.pData as *const u8, pitch * desc.Height as usize);
            let out = bitmap_from_bgra(src, width, height, pitch).ok_or_else(|| "bad frame size".to_string());
            ctx.Unmap(&staging, 0);
            out
        }
    }

    /// One frame of `item`. Returns the bitmap and whether `SetIsBorderRequired(false)` was accepted.
    fn gc_capture(item: &GraphicsCaptureItem) -> Result<(Bitmap, bool), String> {
        let (device, ctx, d3d) = create_device()?;
        let size = item.Size().map_err(err("item size"))?;
        if size.Width <= 0 || size.Height <= 0 {
            return Err("the capture item has no size".into());
        }
        let pool = Direct3D11CaptureFramePool::CreateFreeThreaded(&d3d, DirectXPixelFormat::B8G8R8A8UIntNormalized, 1, size)
            .map_err(err("CreateFreeThreaded"))?;
        let session = pool.CreateCaptureSession(item).map_err(err("CreateCaptureSession"))?;
        let g = Guard { pool, session };
        let border_hidden = g.session.SetIsBorderRequired(false).is_ok();
        let _ = g.session.SetIsCursorCaptureEnabled(false);
        g.session.StartCapture().map_err(err("StartCapture"))?;
        let deadline = Instant::now() + Duration::from_millis(1500);
        let frame = loop {
            match g.pool.TryGetNextFrame() {
                Ok(f) => break f,
                Err(_) if Instant::now() < deadline => std::thread::sleep(Duration::from_millis(10)),
                Err(_) => return Err("no frame arrived within 1500 ms".into()),
            }
        };
        let out = copy_frame(&frame, &device, &ctx);
        let _ = frame.Close();
        out.map(|b| (b, border_hidden))
    }

    fn gc_window(hwnd: HWND) -> Result<(Bitmap, bool), String> {
        let interop = windows::core::factory::<GraphicsCaptureItem, IGraphicsCaptureItemInterop>().map_err(err("GraphicsCaptureItem factory"))?;
        let item: GraphicsCaptureItem = unsafe { interop.CreateForWindow(hwnd) }.map_err(err("CreateForWindow"))?;
        gc_capture(&item)
    }

    struct Shot {
        bmp: Bitmap,
        api: &'static str,
        ms: f64,
        border_hidden: Option<bool>,
        gc_error: Option<String>,
    }

    fn capture_hwnd(hwnd: HWND, allow_fallback: bool) -> Result<Shot, String> {
        let t0 = Instant::now();
        match gc_window(hwnd) {
            Ok((bmp, hidden)) => Ok(Shot { bmp, api: "Windows.Graphics.Capture", ms: ms_since(t0), border_hidden: Some(hidden), gc_error: None }),
            Err(gc) if allow_fallback => match gdi_print_window(hwnd) {
                Ok(bmp) => Ok(Shot { bmp, api: "PrintWindow(PW_RENDERFULLCONTENT)", ms: ms_since(t0), border_hidden: None, gc_error: Some(gc) }),
                Err(pw) => Err(format!("Graphics Capture failed ({gc}); PrintWindow failed ({pw})")),
            },
            Err(gc) => Err(gc),
        }
    }

    // ---- steps ------------------------------------------------------------------------------------------------------------

    fn step_support() -> Parts {
        let _com = match Com::init() {
            Ok(c) => c,
            Err(e) => return fail(e),
        };
        let build = os_build();
        let supported = GraphicsCaptureSession::IsSupported().unwrap_or(false);
        let data = json!({
            "graphics_capture_supported": supported,
            "os_build": build,
            "windows_11": build >= 22000,
            "border_api": border_api_label(build),
            "border_hide_expected": border_hide_expected(build),
            "thread_dpi_awareness": thread_awareness().label(),
        });
        if !supported {
            return (Outcome::Fail, format!("GraphicsCaptureSession.IsSupported is false on build {build}. The product would use PrintWindow and BitBlt only."), data);
        }
        (
            Outcome::Manual,
            format!(
                "Graphics Capture is supported on build {build}. Border: {}. ASSUMPTION to confirm by eye: an unpackaged desktop app shows no consent picker or prompt, and the yellow border is gone (see frontmost_window, border_hidden).",
                border_api_label(build)
            ),
            data,
        )
    }

    fn step_frontmost_window(wait_ms: u64) -> Parts {
        let _com = match Com::init() {
            Ok(c) => c,
            Err(e) => return fail(e),
        };
        let (raw, other, _) = wait_for_other_foreground(wait_ms);
        let (raw, how) = if other {
            (raw, "foreground window")
        } else {
            match first_other_window_in_z_order() {
                Some(r) => (r, "topmost other window (Annote was in front)"),
                None => return (Outcome::Manual, "No window other than Annote is open. Open an app and run again.".into(), json!({})),
            }
        };
        let hwnd = hwnd_from_raw(raw);
        let shot = match capture_hwnd(hwnd, true) {
            Ok(s) => s,
            Err(e) => return fail(e),
        };
        let stats = pixel_stats(&shot.bmp);
        let (outcome, why) = capture_verdict(Some(&stats));
        let detail = format!(
            "Captured the {how} with {} in {} ms: {}x{} px, {why}. Mean brightness {}.{}{}",
            shot.api,
            shot.ms,
            stats.width,
            stats.height,
            stats.mean,
            match shot.border_hidden {
                Some(true) => " Capture border hidden.",
                Some(false) => " SetIsBorderRequired(false) was refused: the capture border may show.",
                None => "",
            },
            if within_capture_budget(shot.ms) { "" } else { " Over the 1000 ms budget." }
        );
        let mut data = stats_json(&stats);
        data["api"] = json!(shot.api);
        data["ms"] = json!(shot.ms);
        data["within_budget"] = json!(within_capture_budget(shot.ms));
        data["border_hidden"] = json!(shot.border_hidden);
        data["graphics_capture_error"] = json!(shot.gc_error);
        (outcome, detail, data)
    }

    fn step_region() -> Parts {
        let area = primary_rect();
        let want = centre_rect(area, REGION_W, REGION_H);
        let awareness = thread_awareness();
        let dpi = primary_dpi();
        let t0 = Instant::now();
        let shot = gdi_screen_rect(want);
        let ms = ms_since(t0);
        let stats = shot.as_ref().ok().map(pixel_stats);
        let got = shot.as_ref().ok().map(|b| (b.width, b.height));
        let (outcome, why) = region_verdict((want.width(), want.height()), got, awareness, stats.as_ref());
        let data = json!({
            "rect": want, "physical_px": [want.width(), want.height()],
            "logical_px": [physical_to_logical(want.width(), dpi), physical_to_logical(want.height(), dpi)],
            "primary_monitor_px": [area.width(), area.height()], "monitor_dpi": dpi, "scale": scale_for_dpi(dpi),
            "thread_dpi_awareness": awareness.label(), "process_dpi_awareness": process_awareness().label(),
            "ms": ms, "api": "GDI BitBlt (SRCCOPY|CAPTUREBLT)",
            "pixels": stats.as_ref().map(stats_json), "error": shot.err(),
        });
        (outcome, format!("Region {}x{} px at {}% scale: {why}. {ms} ms.", want.width(), want.height(), (scale_for_dpi(dpi) * 100.0).round()), data)
    }

    // ---- selection overlay ------------------------------------------------------------------------------------------------

    const ESC_HOTKEY_ID: i32 = 0x4E01;

    #[derive(Default)]
    struct Sel {
        start: Option<(i32, i32)>,
        cur: (i32, i32),
        dragging: bool,
        finished: Option<&'static str>, // "mouse up", "return", "esc hotkey", "esc key", "return without a drag"
        cancelled: bool,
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
                });
                SetCapture(hwnd);
                LRESULT(0)
            }
            WM_MOUSEMOVE => {
                let dragging = SEL.with(|s| {
                    let mut s = s.borrow_mut();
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
                        s.finished = Some("mouse up");
                    }
                });
                LRESULT(0)
            }
            WM_KEYDOWN => {
                let vk = wp.0 as u16;
                SEL.with(|s| {
                    let mut s = s.borrow_mut();
                    if vk == VK_ESCAPE.0 {
                        s.cancelled = true;
                        s.finished = Some("esc key");
                    } else if vk == VK_RETURN.0 {
                        s.finished = Some(if s.start.is_some() { "return" } else { "return without a drag" });
                    }
                });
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

    unsafe extern "system" fn plain_proc(hwnd: HWND, msg: u32, wp: WPARAM, lp: LPARAM) -> LRESULT {
        DefWindowProcW(hwnd, msg, wp, lp)
    }

    fn hinstance() -> HINSTANCE {
        HINSTANCE(unsafe { GetModuleHandleW(None) }.map(|m| m.0).unwrap_or_default())
    }

    /// Handles messages for `ms` milliseconds, so a new window paints.
    fn pump(ms: u64) {
        let end = Instant::now() + Duration::from_millis(ms);
        while Instant::now() < end {
            unsafe {
                let mut msg = MSG::default();
                while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                    let _ = TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
                MsgWaitForMultipleObjects(None, false, 20, QS_ALLINPUT);
            }
        }
    }

    fn step_selection(secs: f64) -> Parts {
        let desktop = virtual_desktop();
        SEL.with(|s| *s.borrow_mut() = Sel::default());
        let class = w!("AnnoteProtoSelectionOverlay");
        let hinst = hinstance();
        unsafe {
            let wc = WNDCLASSW {
                lpfnWndProc: Some(overlay_proc),
                hInstance: hinst,
                lpszClassName: class,
                hCursor: LoadCursorW(None, IDC_CROSS).unwrap_or_default(),
                hbrBackground: HBRUSH(GetStockObject(BLACK_BRUSH).0),
                ..Default::default()
            };
            RegisterClassW(&wc);
            let hwnd = match CreateWindowExW(
                WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW,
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
                Err(e) => {
                    let _ = UnregisterClassW(class, Some(hinst));
                    return fail(format!("CreateWindowExW (overlay): {e}"));
                }
            };
            let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), 90, LWA_ALPHA);
            let _ = ShowWindow(hwnd, SW_SHOW);
            let _ = SetForegroundWindow(hwnd);
            let _ = SetFocus(Some(hwnd));
            // Esc is global ONLY while the overlay exists. Registered here, unregistered right after the loop.
            let hotkey_registered = RegisterHotKey(None, ESC_HOTKEY_ID, HOT_KEY_MODIFIERS(0), VK_ESCAPE.0 as u32).is_ok();
            let deadline = Instant::now() + Duration::from_millis((secs * 1000.0) as u64);
            let mut timed_out = false;
            loop {
                let mut msg = MSG::default();
                while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                    if msg.message == WM_HOTKEY && msg.wParam.0 as i32 == ESC_HOTKEY_ID {
                        SEL.with(|s| {
                            let mut s = s.borrow_mut();
                            s.cancelled = true;
                            s.finished = Some("esc hotkey");
                        });
                    }
                    let _ = TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
                if SEL.with(|s| s.borrow().finished.is_some()) {
                    break;
                }
                if Instant::now() >= deadline {
                    timed_out = true;
                    break;
                }
                MsgWaitForMultipleObjects(None, false, 50, QS_ALLINPUT);
            }
            let unregistered = hotkey_registered && UnregisterHotKey(None, ESC_HOTKEY_ID).is_ok();
            // Proof that Esc is free again: registering it a second time must work, then it is released at once.
            let esc_free_after = if unregistered {
                let ok = RegisterHotKey(None, ESC_HOTKEY_ID, HOT_KEY_MODIFIERS(0), VK_ESCAPE.0 as u32).is_ok();
                if ok {
                    let _ = UnregisterHotKey(None, ESC_HOTKEY_ID);
                }
                ok
            } else {
                false
            };
            let _ = DestroyWindow(hwnd);
            let _ = UnregisterClassW(class, Some(hinst));

            let (start, cur, via, cancelled) = SEL.with(|s| {
                let s = s.borrow();
                (s.start, s.cur, s.finished, s.cancelled)
            });
            let sel = match (start, cancelled) {
                (Some(a), false) => selection_rect((a.0 + desktop.left, a.1 + desktop.top), (cur.0 + desktop.left, cur.1 + desktop.top), desktop),
                _ => None,
            };
            let data = json!({
                "virtual_desktop": desktop, "selection": sel, "ended_by": via.unwrap_or("timeout"),
                "esc_hotkey_registered": hotkey_registered, "esc_hotkey_unregistered": unregistered, "esc_free_after": esc_free_after,
                "thread_dpi_awareness": thread_awareness().label(), "timed_out": timed_out,
            });
            if !hotkey_registered {
                return (Outcome::Fail, "RegisterHotKey(Esc) failed, so Esc could not cancel from any app. Another app may own Esc.".into(), data);
            }
            if !unregistered || !esc_free_after {
                return (Outcome::Fail, "Esc was not released after the overlay closed.".into(), data);
            }
            let what = match (sel, cancelled, timed_out) {
                (_, _, true) => "Nothing was done before the time ran out.".to_string(),
                (_, true, _) => format!("Cancelled with Esc ({}).", via.unwrap_or("")),
                (Some(r), _, _) => format!("Selected {}x{} px at {},{} (ended by {}).", r.width(), r.height(), r.left, r.top, via.unwrap_or("")),
                (None, _, _) => "The drag was a click or too small, no selection.".to_string(),
            };
            (Outcome::Manual, format!("{what} Esc was registered only while the overlay existed and is free again. Check by eye: the overlay covered every monitor and stayed on top through Alt+Tab and a virtual-desktop switch (see capture.md)."), data)
        }
    }

    // ---- protected content ------------------------------------------------------------------------------------------------

    fn step_protected_content() -> Parts {
        let _com = match Com::init() {
            Ok(c) => c,
            Err(e) => return fail(e),
        };
        let area = primary_rect();
        let r = centre_rect(area, 320, 200);
        let class = w!("AnnoteProtoProtected");
        let hinst = hinstance();
        unsafe {
            let wc = WNDCLASSW {
                lpfnWndProc: Some(plain_proc),
                hInstance: hinst,
                lpszClassName: class,
                hbrBackground: HBRUSH(GetStockObject(WHITE_BRUSH).0),
                ..Default::default()
            };
            RegisterClassW(&wc);
            let hwnd = match CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW, class, w!(""), WS_POPUP, r.left, r.top, r.width(), r.height(), None, None, Some(hinst), None) {
                Ok(h) => h,
                Err(e) => {
                    let _ = UnregisterClassW(class, Some(hinst));
                    return fail(format!("CreateWindowExW (protected window): {e}"));
                }
            };
            let _ = ShowWindow(hwnd, SW_SHOW);
            pump(400);
            let control = capture_hwnd(hwnd, false);
            let control_stats = control.as_ref().ok().map(|s| pixel_stats(&s.bmp));
            let set = SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE).is_ok();
            let mut aff = 0u32;
            let read_back = GetWindowDisplayAffinity(hwnd, &mut aff).is_ok() && WINDOW_DISPLAY_AFFINITY(aff) == WDA_EXCLUDEFROMCAPTURE;
            pump(300);
            let protected = capture_hwnd(hwnd, false);
            // Information only: does PrintWindow, which asks the window to draw itself, honour the affinity?
            let pw_stats = gdi_print_window(hwnd).ok().map(|b| pixel_stats(&b));
            let _ = DestroyWindow(hwnd);
            let _ = UnregisterClassW(class, Some(hinst));

            let prot_stats = protected.as_ref().ok().map(|s| pixel_stats(&s.bmp));
            let data = json!({
                "affinity_set": set, "affinity_read_back": read_back, "affinity_value": aff,
                "control": control_stats.as_ref().map(stats_json), "control_error": control.as_ref().err(),
                "protected": prot_stats.as_ref().map(stats_json), "protected_error": protected.as_ref().err(),
                "printwindow_readable": pw_stats.map(|s| !s.all_black),
            });
            if set && control_stats.map(|s| s.all_black).unwrap_or(true) {
                return (Outcome::Manual, "The control capture (before the affinity was set) was black or failed, so this run proves nothing. Run again with the display awake.".into(), data);
            }
            let (outcome, why) = protected_verdict(set, read_back, protected.is_err(), prot_stats.as_ref());
            (outcome, format!("WDA_EXCLUDEFROMCAPTURE: {why}."), data)
        }
    }

    // ---- encode -----------------------------------------------------------------------------------------------------------

    fn step_encode() -> Parts {
        let area = primary_rect();
        let t0 = Instant::now();
        let bmp = match gdi_screen_rect(area) {
            Ok(b) => b,
            Err(e) => return fail(format!("could not capture the primary monitor: {e}")),
        };
        let capture_ms = ms_since(t0);
        let t1 = Instant::now();
        let png = bmp.to_png();
        let ms = ms_since(t1);
        let bytes = png.as_ref().map(|p| p.len());
        drop(png);
        let data = json!({ "width": bmp.width, "height": bmp.height, "png_bytes": bytes, "encode_ms": ms, "capture_ms": capture_ms, "budget_ms": ENCODE_BUDGET_MS });
        match bytes {
            None => (Outcome::Fail, "PNG encoding returned nothing.".into(), data),
            Some(b) if ms < ENCODE_BUDGET_MS => (Outcome::Pass, format!("Encoded {}x{} px to {b} bytes of PNG in memory in {ms} ms (budget {} ms). Dropped.", bmp.width, bmp.height, ENCODE_BUDGET_MS as u32), data),
            Some(b) => (Outcome::Fail, format!("Encoded {}x{} px to {b} bytes in {ms} ms, over the {} ms budget. Build was debug? Use a release build.", bmp.width, bmp.height, ENCODE_BUDGET_MS as u32), data),
        }
    }

    pub fn run(step: &str) -> Report {
        let (name, arg) = split_step(step);
        let result = match name {
            "support" => on_thread(step_support),
            "frontmost_window" => {
                let wait = (seconds_from_arg(arg, DEFAULT_FRONT_WAIT_MS as f64 / 1000.0, 60.0) * 1000.0) as u64;
                on_thread(move || step_frontmost_window(wait))
            }
            "region" => on_thread(step_region),
            "selection" => {
                let secs = seconds_from_arg(arg, DEFAULT_SELECT_SECS, MAX_SELECT_SECS);
                on_thread(move || step_selection(secs))
            }
            "protected_content" => on_thread(step_protected_content),
            "encode" => on_thread(step_encode),
            _ => return unknown_step(step),
        };
        match result {
            Ok((o, d, data)) => Report::new("capture", step, o, d).with_data(data),
            Err(e) => Report::new("capture", step, Outcome::Fail, e),
        }
    }
}

// ---------------------------------------------------------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn black_and_bright_bitmaps_are_told_apart() {
        let black = Bitmap::filled(4, 4, [0, 0, 0, 255]);
        let s = pixel_stats(&black);
        assert!(s.all_black);
        assert_eq!(s.mean, 0.0);
        let near_black = Bitmap::filled(4, 4, [2, 1, 0, 255]);
        assert!(pixel_stats(&near_black).all_black);
        let grey = Bitmap::filled(4, 4, [100, 100, 100, 255]);
        let s = pixel_stats(&grey);
        assert!(!s.all_black);
        assert_eq!(s.mean, 100.0);
        let mut one = Bitmap::filled(4, 4, [0, 0, 0, 255]);
        one.set_px(3, 3, [0, 50, 0, 255]);
        assert!(!pixel_stats(&one).all_black);
    }

    #[test]
    fn alpha_does_not_count_as_brightness() {
        assert!(pixel_stats(&Bitmap::filled(2, 2, [0, 0, 0, 255])).all_black);
        assert!(pixel_stats(&Bitmap::new(2, 2)).all_black);
    }

    #[test]
    fn bgra_rows_become_opaque_rgba_and_skip_padding() {
        // 2x2, pitch 12 (4 padding bytes per row), pixel (0,0) is B=1 G=2 R=3.
        let mut src = vec![9u8; 24];
        src[0..4].copy_from_slice(&[1, 2, 3, 0]);
        src[4..8].copy_from_slice(&[4, 5, 6, 0]);
        src[12..16].copy_from_slice(&[7, 8, 9, 0]);
        src[16..20].copy_from_slice(&[10, 11, 12, 0]);
        let out = bgra_rows_to_rgba_opaque(&src, 2, 2, 12).unwrap();
        assert_eq!(&out[0..4], &[3, 2, 1, 255]);
        assert_eq!(&out[4..8], &[6, 5, 4, 255]);
        assert_eq!(&out[8..12], &[9, 8, 7, 255]);
        assert_eq!(&out[12..16], &[12, 11, 10, 255]);
        assert_eq!(out.len(), 16);
    }

    #[test]
    fn bgra_rows_reject_bad_sizes() {
        assert!(bgra_rows_to_rgba_opaque(&[0; 16], 2, 2, 4).is_none()); // pitch smaller than a row
        assert!(bgra_rows_to_rgba_opaque(&[0; 8], 2, 2, 8).is_none()); // buffer too short
        assert!(bgra_rows_to_rgba_opaque(&[], 0, 2, 8).is_none());
        assert!(bitmap_from_bgra(&[0; 16], 2, 2, 8).is_some());
    }

    #[test]
    fn drag_is_normalised_in_any_direction() {
        let r = normalise((50, 80), (10, 20));
        assert_eq!(r, VRect::new(10, 20, 50, 80));
        assert_eq!(normalise((10, 20), (50, 80)), r);
        assert_eq!(normalise((50, 20), (10, 80)), r);
    }

    #[test]
    fn selection_is_clamped_to_a_virtual_desktop_with_negative_origin() {
        // A monitor to the left of the primary one: the desktop starts at -1920.
        let desk = VRect::new(-1920, 0, 1920, 1080);
        assert_eq!(selection_rect((-2000, -50), (-1800, 100), desk), Some(VRect::new(-1920, 0, -1800, 100)));
        assert_eq!(selection_rect((1900, 1000), (2500, 2000), desk), Some(VRect::new(1900, 1000, 1920, 1080)));
        assert_eq!(selection_rect((-100, 10), (100, 90), desk), Some(VRect::new(-100, 10, 100, 90)));
    }

    #[test]
    fn clicks_tiny_drags_and_outside_drags_are_not_selections() {
        let desk = VRect::new(0, 0, 100, 100);
        assert_eq!(selection_rect((10, 10), (10, 10), desk), None);
        assert_eq!(selection_rect((10, 10), (13, 50), desk), None);
        assert_eq!(selection_rect((10, 10), (14, 14), desk), Some(VRect::new(10, 10, 14, 14)));
        assert_eq!(selection_rect((200, 200), (300, 300), desk), None);
        assert_eq!(clamp_to(VRect::new(100, 0, 200, 50), desk), None); // touching edge only
    }

    #[test]
    fn region_is_centred_and_shrinks_to_a_small_area() {
        let r = centre_rect(VRect::new(0, 0, 1920, 1080), 400, 300);
        assert_eq!(r, VRect::new(760, 390, 1160, 690));
        assert_eq!(centre_rect(VRect::new(0, 0, 200, 100), 400, 300), VRect::new(0, 0, 200, 100));
        assert_eq!(centre_rect(VRect::new(-1920, 0, 0, 1080), 400, 300), VRect::new(-1160, 390, -760, 690));
    }

    #[test]
    fn dpi_conversion() {
        assert_eq!(scale_for_dpi(96), 1.0);
        assert_eq!(scale_for_dpi(144), 1.5);
        assert_eq!(physical_to_logical(1920, 144), 1280.0);
        assert_eq!(physical_to_logical(400, 120), 320.0);
        assert_eq!(logical_to_physical(300.0, 144), 450);
        assert!(physical_to_logical(100, 0).is_finite()); // dpi 0 is treated as 1, no division by zero
    }

    #[test]
    fn awareness_names() {
        assert_eq!(DpiAwareness::from_raw(2), DpiAwareness::PerMonitor);
        assert_eq!(DpiAwareness::from_raw(0).label(), "unaware");
        assert_eq!(DpiAwareness::from_raw(7), DpiAwareness::Unknown);
    }

    #[test]
    fn capture_verdict_rules() {
        let ok = pixel_stats(&Bitmap::filled(2, 2, [90, 90, 90, 255]));
        let black = pixel_stats(&Bitmap::filled(2, 2, [0, 0, 0, 255]));
        assert_eq!(capture_verdict(Some(&ok)).0, Outcome::Pass);
        assert_eq!(capture_verdict(Some(&black)).0, Outcome::Fail);
        assert_eq!(capture_verdict(None).0, Outcome::Fail);
        let empty = PixelStats { width: 0, height: 0, mean: 0.0, max_channel: 0, all_black: true };
        assert_eq!(capture_verdict(Some(&empty)).0, Outcome::Fail);
        assert!(within_capture_budget(999.9));
        assert!(!within_capture_budget(1000.0));
    }

    #[test]
    fn region_verdict_rules() {
        let ok = pixel_stats(&Bitmap::filled(2, 2, [90, 90, 90, 255]));
        let pm = DpiAwareness::PerMonitor;
        assert_eq!(region_verdict((400, 300), Some((400, 300)), pm, Some(&ok)).0, Outcome::Pass);
        assert_eq!(region_verdict((400, 300), Some((300, 300)), pm, Some(&ok)).0, Outcome::Fail);
        assert_eq!(region_verdict((400, 300), None, pm, None).0, Outcome::Fail);
        assert_eq!(region_verdict((400, 300), Some((400, 300)), DpiAwareness::System, Some(&ok)).0, Outcome::Fail);
    }

    #[test]
    fn protected_verdict_rules() {
        let ok = pixel_stats(&Bitmap::filled(2, 2, [90, 90, 90, 255]));
        let black = pixel_stats(&Bitmap::filled(2, 2, [0, 0, 0, 255]));
        assert_eq!(protected_verdict(false, false, false, None).0, Outcome::Skipped);
        assert_eq!(protected_verdict(true, false, false, None).0, Outcome::Fail);
        assert_eq!(protected_verdict(true, true, true, None).0, Outcome::Pass);
        assert_eq!(protected_verdict(true, true, false, Some(&black)).0, Outcome::Pass);
        assert_eq!(protected_verdict(true, true, false, Some(&ok)).0, Outcome::Fail);
    }

    #[test]
    fn border_rules_follow_the_build_number() {
        assert!(border_api_label(22621).starts_with("Windows 11"));
        assert!(border_api_label(19045).starts_with("Windows 10 2004+"));
        assert!(border_api_label(18363).starts_with("none"));
        assert!(border_hide_expected(19041));
        assert!(!border_hide_expected(19040));
    }

    #[test]
    fn seconds_argument_is_clamped() {
        assert_eq!(seconds_from_arg(None, 30.0, 120.0), 30.0);
        assert_eq!(seconds_from_arg(Some("5"), 30.0, 120.0), 5.0);
        assert_eq!(seconds_from_arg(Some("999"), 30.0, 120.0), 120.0);
        assert_eq!(seconds_from_arg(Some("-3"), 30.0, 120.0), 0.0);
        assert_eq!(seconds_from_arg(Some("x"), 30.0, 120.0), 30.0);
    }

    #[test]
    fn png_encode_works_on_a_bitmap() {
        let b = Bitmap::filled(8, 8, [10, 20, 30, 255]);
        let png = b.to_png().unwrap();
        assert_eq!(&png[1..4], b"PNG");
    }

    #[test]
    fn steps_are_listed() {
        assert_eq!(STEPS.len(), 6);
        assert!(STEPS.contains(&"frontmost_window"));
    }
}
