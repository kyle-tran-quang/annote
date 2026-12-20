//! Prototype: clipboard. Writes text and a picture, reads a picture only when a step asks, and puts a file on the clipboard.
//! Mac equivalent: `Sources/AnnoteApp/Input/PasteboardClipboard.swift`.
//!
//! Non-negotiable (AGENTS.md): never poll the clipboard, read it only in response to a hotkey. This module has no clipboard listener
//! (no `AddClipboardFormatListener`, no clipboard viewer chain) and no timer. `read_image` opens the clipboard once per call and
//! closes it. Nothing here runs unless a step is invoked.
//!
//! Steps (a step may carry one argument after a colon, as in `frontmost`):
//! - `write_text`, `write_text:no_exclusion`: Unicode text. The default marks it so clipboard history and cloud sync skip it.
//! - `write_image` (PNG + CF_DIBV5 + CF_DIB), and one-format variants `write_image:png`, `:dibv5`, `:dibv5_premultiplied`, `:dib`
//!   so the owner can find out which format each paste target needs. `write_image:no_exclusion` is the full set without the markers.
//! - `read_image`, `read_image:save` (also writes the converted picture to the temp folder so a person can look at it).
//! - `copy_files`: a PNG file in the temp folder as CF_HDROP.
//!
//! Everything that is not a Win32 call is a plain function at the top, with tests that run on any host.

use super::Report;
#[cfg(windows)]
use super::Outcome;
use annote_core::bitmap::Bitmap;

pub const STEPS: &[&str] = &[
    "write_text",
    "write_text:no_exclusion",
    "write_image",
    "write_image:png",
    "write_image:dibv5",
    "write_image:dibv5_premultiplied",
    "write_image:dib",
    "write_image:no_exclusion",
    "read_image",
    "read_image:save",
    "copy_files",
];

// ---------------------------------------------------------------------------------------------------------------------------
// Pure logic
// ---------------------------------------------------------------------------------------------------------------------------

const BI_RGB: u32 = 0;
const BI_BITFIELDS: u32 = 3;
const BI_ALPHABITFIELDS: u32 = 6;
/// `LCS_sRGB`, the four characters "sRGB".
const LCS_SRGB: u32 = 0x7352_4742;
/// `LCS_GM_IMAGES`.
const LCS_GM_IMAGES: u32 = 4;
const DIBV5_HEADER: usize = 124;
const DIB_HEADER: usize = 40;
/// A clipboard picture bigger than this is refused (side length and pixel count). The core caps decoding at 1 GiB.
pub const MAX_DIM: usize = 32_768;
pub const MAX_PIXELS: usize = 100_000_000;
/// What a CF_DIB without alpha is flattened onto. Apps that ignore alpha then show white, not black.
pub const FLATTEN_BACKGROUND: [u8; 3] = [255, 255, 255];
/// The one sentence the text step writes. Fixed and harmless: reports never carry clipboard contents.
pub const TEST_TEXT: &str = "Annote clipboard test: ñ é 日本語 ✓";

/// How alpha is stored in a 32-bit DIBV5. The convention for clipboard DIBV5 is straight (not premultiplied). Premultiplied is
/// kept as an experiment because apps differ.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AlphaMode {
    Straight,
    Premultiplied,
}

/// Premultiplied RGBA to straight RGBA. Same rule as `Bitmap::to_png`.
pub fn unpremultiply(p: [u8; 4]) -> [u8; 4] {
    let a = p[3] as u32;
    if a == 0 {
        return [0, 0, 0, 0];
    }
    let f = |c: u8| ((c as u32 * 255 + a / 2) / a).min(255) as u8;
    [f(p[0]), f(p[1]), f(p[2]), p[3]]
}

/// Straight RGBA to premultiplied RGBA. Same rule as `Bitmap::from_rgba_image`.
pub fn premultiply(p: [u8; 4]) -> [u8; 4] {
    let a = p[3] as u32;
    let f = |c: u8| ((c as u32 * a + 127) / 255) as u8;
    [f(p[0]), f(p[1]), f(p[2]), p[3]]
}

/// One premultiplied pixel laid over an opaque background, RGB.
pub fn over_background(p: [u8; 4], bg: [u8; 3]) -> [u8; 3] {
    let inv = 255 - p[3] as u32;
    let f = |c: u8, b: u8| (c as u32 + (inv * b as u32 + 127) / 255).min(255) as u8;
    [f(p[0], bg[0]), f(p[1], bg[1]), f(p[2], bg[2])]
}

fn put16(v: &mut Vec<u8>, x: u16) {
    v.extend_from_slice(&x.to_le_bytes());
}
fn put32(v: &mut Vec<u8>, x: u32) {
    v.extend_from_slice(&x.to_le_bytes());
}
fn put_i32(v: &mut Vec<u8>, x: i32) {
    v.extend_from_slice(&x.to_le_bytes());
}
fn rd16(d: &[u8], o: usize) -> Option<u16> {
    d.get(o..o.checked_add(2)?).map(|b| u16::from_le_bytes([b[0], b[1]]))
}
fn rd32(d: &[u8], o: usize) -> Option<u32> {
    d.get(o..o.checked_add(4)?).map(|b| u32::from_le_bytes([b[0], b[1], b[2], b[3]]))
}

/// The bytes of a `CF_DIBV5` item: a 124-byte `BITMAPV5HEADER` and 32-bit BGRA rows, bottom-up, no padding (a 32-bit row is always
/// a multiple of 4). `BI_BITFIELDS` with explicit channel masks and an alpha mask, colour space sRGB. In a V5 header the masks are
/// in the header, so the pixels follow it directly.
pub fn dibv5_from_bitmap(b: &Bitmap, mode: AlphaMode) -> Vec<u8> {
    let (w, h) = (b.width, b.height);
    let size_image = w * h * 4;
    let mut out = Vec::with_capacity(DIBV5_HEADER + size_image);
    put32(&mut out, DIBV5_HEADER as u32);
    put_i32(&mut out, w as i32);
    put_i32(&mut out, h as i32); // positive: bottom-up
    put16(&mut out, 1);
    put16(&mut out, 32);
    put32(&mut out, BI_BITFIELDS);
    put32(&mut out, size_image as u32);
    put_i32(&mut out, 0);
    put_i32(&mut out, 0);
    put32(&mut out, 0);
    put32(&mut out, 0);
    put32(&mut out, 0x00FF_0000); // red
    put32(&mut out, 0x0000_FF00); // green
    put32(&mut out, 0x0000_00FF); // blue
    put32(&mut out, 0xFF00_0000); // alpha
    put32(&mut out, LCS_SRGB);
    out.extend_from_slice(&[0u8; 36]); // CIEXYZTRIPLE endpoints, unused for sRGB
    put32(&mut out, 0);
    put32(&mut out, 0);
    put32(&mut out, 0); // gamma, unused
    put32(&mut out, LCS_GM_IMAGES);
    put32(&mut out, 0); // profile data
    put32(&mut out, 0); // profile size
    put32(&mut out, 0); // reserved
    debug_assert_eq!(out.len(), DIBV5_HEADER);
    for y in (0..h).rev() {
        for x in 0..w {
            let p = b.px(x, y);
            let p = match mode {
                AlphaMode::Straight => unpremultiply(p),
                AlphaMode::Premultiplied => p,
            };
            out.extend_from_slice(&[p[2], p[1], p[0], p[3]]);
        }
    }
    out
}

/// Row length in bytes of a DIB with `bpp` bits per pixel: padded to a multiple of 4.
pub fn dib_stride(width: usize, bpp: usize) -> usize {
    (width * bpp).div_ceil(32) * 4
}

/// The bytes of a `CF_DIB` item: a 40-byte `BITMAPINFOHEADER` and 24-bit BGR rows, bottom-up, each row padded to 4 bytes. There is
/// no alpha in this format, so the picture is laid over `background` first.
pub fn dib24_from_bitmap(b: &Bitmap, background: [u8; 3]) -> Vec<u8> {
    let (w, h) = (b.width, b.height);
    let stride = dib_stride(w, 24);
    let mut out = Vec::with_capacity(DIB_HEADER + stride * h);
    put32(&mut out, DIB_HEADER as u32);
    put_i32(&mut out, w as i32);
    put_i32(&mut out, h as i32);
    put16(&mut out, 1);
    put16(&mut out, 24);
    put32(&mut out, BI_RGB);
    put32(&mut out, (stride * h) as u32);
    put_i32(&mut out, 0);
    put_i32(&mut out, 0);
    put32(&mut out, 0);
    put32(&mut out, 0);
    for y in (0..h).rev() {
        let row_start = out.len();
        for x in 0..w {
            let c = over_background(b.px(x, y), background);
            out.extend_from_slice(&[c[2], c[1], c[0]]);
        }
        out.resize(row_start + stride, 0);
    }
    out
}

struct DibInfo {
    width: usize,
    height: usize,
    top_down: bool,
    bpp: usize,
    compression: u32,
    header_size: usize,
    masks: [u32; 4],
    pixel_offset: usize,
}

fn read_dib_info(d: &[u8]) -> Option<DibInfo> {
    let header_size = rd32(d, 0)? as usize;
    if !matches!(header_size, 40 | 108 | 124) {
        return None;
    }
    let width = rd32(d, 4)? as i32;
    let height = rd32(d, 8)? as i32;
    if rd16(d, 12)? != 1 || width <= 0 || height == 0 || height == i32::MIN {
        return None;
    }
    let bpp = rd16(d, 14)? as usize;
    let compression = rd32(d, 16)?;
    let clr_used = rd32(d, 32)? as usize;
    let (width, h_abs) = (width as usize, height.unsigned_abs() as usize);
    if width > MAX_DIM || h_abs > MAX_DIM || width.checked_mul(h_abs)? > MAX_PIXELS {
        return None;
    }
    let mut masks = [0u32; 4];
    let mut mask_bytes = 0;
    match compression {
        BI_RGB => {
            if bpp == 32 {
                masks = [0x00FF_0000, 0x0000_FF00, 0x0000_00FF, 0xFF00_0000];
            }
        }
        BI_BITFIELDS | BI_ALPHABITFIELDS => {
            let count = if compression == BI_ALPHABITFIELDS { 4 } else { 3 };
            for (i, m) in masks.iter_mut().enumerate().take(if header_size == DIB_HEADER { count } else { 4 }) {
                *m = rd32(d, 40 + i * 4)?;
            }
            if header_size == DIB_HEADER {
                mask_bytes = count * 4;
            }
        }
        _ => return None,
    }
    if !(bpp == 24 && compression == BI_RGB) && bpp != 32 {
        return None;
    }
    let pixel_offset = header_size.checked_add(mask_bytes)?.checked_add(clr_used.checked_mul(4)?)?;
    Some(DibInfo { width, height: h_abs, top_down: height < 0, bpp, compression, header_size, masks, pixel_offset })
}

/// One channel out of a 32-bit pixel, scaled to 8 bits. A zero mask gives 0.
fn channel(px: u32, mask: u32) -> u8 {
    if mask == 0 {
        return 0;
    }
    let shift = mask.trailing_zeros();
    let max = mask >> shift;
    let v = (px & mask) >> shift;
    if max == 255 {
        v as u8
    } else {
        ((v * 255 + max / 2) / max) as u8
    }
}

/// Reads a `CF_DIB` or `CF_DIBV5` item (header, optional masks, pixels) into a premultiplied `Bitmap`. Handles 24-bit `BI_RGB` and
/// 32-bit `BI_RGB` or bitfields, bottom-up or top-down. Anything else (palettes, 16-bit, RLE, a profile header) is None, and
/// `bitmap_from_dib` falls back to the `image` decoder for those.
///
/// ALPHA RULE (the classic trap): a 32-bit `BI_RGB` item with a 40-byte header has no alpha, the fourth byte is padding and often
/// garbage, so it is read as opaque. A V4 or V5 header with an alpha mask has straight alpha. A V4 or V5 `BI_RGB` item has alpha
/// only when some fourth byte is not 0 (many producers leave it 0).
pub fn parse_dib(dib: &[u8]) -> Option<Bitmap> {
    let info = read_dib_info(dib)?;
    let stride = dib_stride(info.width, info.bpp);
    let end = info.pixel_offset.checked_add(stride.checked_mul(info.height)?)?;
    if dib.len() < end {
        return None;
    }
    let pixels = &dib[info.pixel_offset..end];
    let v4plus = info.header_size >= 108;
    let alpha_mask = info.masks[3];
    let uses_alpha = if info.bpp != 32 {
        false
    } else if info.compression == BI_RGB {
        v4plus && (0..info.height).any(|y| (0..info.width).any(|x| pixels[y * stride + x * 4 + 3] != 0))
    } else {
        alpha_mask != 0 && (v4plus || info.compression == BI_ALPHABITFIELDS)
    };
    let mut out = Bitmap::new(info.width, info.height);
    for y in 0..info.height {
        let src_y = if info.top_down { y } else { info.height - 1 - y };
        let row = &pixels[src_y * stride..src_y * stride + stride];
        for x in 0..info.width {
            let straight = if info.bpp == 24 {
                [row[x * 3 + 2], row[x * 3 + 1], row[x * 3], 255]
            } else {
                let px = u32::from_le_bytes([row[x * 4], row[x * 4 + 1], row[x * 4 + 2], row[x * 4 + 3]]);
                let a = if uses_alpha { channel(px, alpha_mask) } else { 255 };
                [channel(px, info.masks[0]), channel(px, info.masks[1]), channel(px, info.masks[2]), a]
            };
            out.set_px(x, y, premultiply(straight));
        }
    }
    Some(out)
}

/// A `.bmp` file made from a DIB (the 14-byte file header put in front), so the `image` decoder can read the formats `parse_dib`
/// does not. None when the header is not one this knows how to size.
pub fn bmp_file_from_dib(dib: &[u8]) -> Option<Vec<u8>> {
    let header_size = rd32(dib, 0)? as usize;
    if header_size < DIB_HEADER {
        return None;
    }
    let bpp = rd16(dib, 14)? as usize;
    let compression = rd32(dib, 16)?;
    let mut clr_used = rd32(dib, 32)? as usize;
    if clr_used == 0 && bpp <= 8 {
        clr_used = 1 << bpp;
    }
    let masks = if header_size == DIB_HEADER && compression == BI_BITFIELDS {
        12
    } else if header_size == DIB_HEADER && compression == BI_ALPHABITFIELDS {
        16
    } else {
        0
    };
    let offset = 14usize.checked_add(header_size)?.checked_add(masks)?.checked_add(clr_used.checked_mul(4)?)?;
    let mut out = Vec::with_capacity(14 + dib.len());
    out.extend_from_slice(b"BM");
    put32(&mut out, (14 + dib.len()) as u32);
    put32(&mut out, 0);
    put32(&mut out, offset as u32);
    out.extend_from_slice(dib);
    Some(out)
}

/// A DIB or DIBV5 item to a `Bitmap`: the own reader first, the `image` BMP decoder for what it does not cover.
pub fn bitmap_from_dib(dib: &[u8]) -> Option<Bitmap> {
    parse_dib(dib).or_else(|| Bitmap::from_png(&bmp_file_from_dib(dib)?))
}

/// The bytes of a `CF_HDROP` item: a 20-byte `DROPFILES` (offset 20, wide characters) then each path as UTF-16 ending in a NUL,
/// then one more NUL.
pub fn hdrop_from_paths(paths: &[String]) -> Vec<u8> {
    let mut out = Vec::new();
    put32(&mut out, 20);
    put_i32(&mut out, 0);
    put_i32(&mut out, 0);
    put32(&mut out, 0); // fNC
    put32(&mut out, 1); // fWide
    for p in paths {
        for u in p.encode_utf16() {
            put16(&mut out, u);
        }
        put16(&mut out, 0);
    }
    put16(&mut out, 0);
    out
}

/// The paths in a `CF_HDROP` item. Reads wide and ANSI lists (ANSI as lossy UTF-8).
pub fn paths_from_hdrop(d: &[u8]) -> Vec<String> {
    let (Some(offset), Some(wide)) = (rd32(d, 0), rd32(d, 16)) else { return Vec::new() };
    let Some(body) = d.get(offset as usize..) else { return Vec::new() };
    let mut paths = Vec::new();
    if wide != 0 {
        let units: Vec<u16> = body.chunks(2).filter_map(|c| <[u8; 2]>::try_from(c).ok()).map(u16::from_le_bytes).collect();
        for part in units.split(|&u| u == 0) {
            if part.is_empty() {
                break;
            }
            paths.push(String::from_utf16_lossy(part));
        }
    } else {
        for part in body.split(|&b| b == 0) {
            if part.is_empty() {
                break;
            }
            paths.push(String::from_utf8_lossy(part).into_owned());
        }
    }
    paths
}

/// File names the core can decode (`image_import`: PNG, JPEG, TIFF, GIF, BMP).
pub fn is_image_file_name(name: &str) -> bool {
    let ext = name.rsplit_once('.').map(|(_, e)| e.to_ascii_lowercase()).unwrap_or_default();
    matches!(ext.as_str(), "png" | "jpg" | "jpeg" | "jpe" | "gif" | "bmp" | "dib" | "tif" | "tiff")
}

/// What a read can use, most wanted first. Mirrors `PasteboardClipboard.readImage` (png, tiff, jpeg, heic, file URLs).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ReadFormat {
    /// Registered format "PNG" (or "image/png"): lossless, keeps alpha. Browsers, Slack, Figma and the Snipping Tool write it.
    Png,
    /// `CF_DIBV5`: keeps alpha when the header says so.
    DibV5,
    /// `CF_DIB`: no alpha. Windows also makes one from any other picture format on the clipboard, so it is almost always there.
    Dib,
    /// `CF_HDROP`: files copied in Explorer. Used when the first image file in the list decodes.
    FileDrop,
}

pub const READ_ORDER: [ReadFormat; 4] = [ReadFormat::Png, ReadFormat::DibV5, ReadFormat::Dib, ReadFormat::FileDrop];

impl ReadFormat {
    pub fn label(self) -> &'static str {
        match self {
            ReadFormat::Png => "PNG",
            ReadFormat::DibV5 => "CF_DIBV5",
            ReadFormat::Dib => "CF_DIB",
            ReadFormat::FileDrop => "CF_HDROP",
        }
    }
}

/// The formats to try, in order, from the ones present.
pub fn choose_read_formats(present: &[ReadFormat]) -> Vec<ReadFormat> {
    READ_ORDER.iter().copied().filter(|f| present.contains(f)).collect()
}

/// The registered names a PNG can be under. "PNG" is what Chromium, Firefox, Office and the Snipping Tool use; "image/png" is
/// what some cross-platform toolkits use.
pub const PNG_FORMAT_NAMES: [&str; 2] = ["PNG", "image/png"];

/// A name for a clipboard format number, for reports. Registered formats (0xC000 and up) are named by the caller.
pub fn std_format_name(f: u32) -> String {
    match f {
        1 => "CF_TEXT".into(),
        2 => "CF_BITMAP".into(),
        7 => "CF_OEMTEXT".into(),
        8 => "CF_DIB".into(),
        13 => "CF_UNICODETEXT".into(),
        14 => "CF_ENHMETAFILE".into(),
        15 => "CF_HDROP".into(),
        16 => "CF_LOCALE".into(),
        17 => "CF_DIBV5".into(),
        other => format!("format {other}"),
    }
}

/// A 64 by 48 picture for the write steps: a colour gradient, the left half opaque, the right half half-transparent, and an empty
/// 8 by 8 corner at the top right. If alpha is mishandled, the right half and the corner show it at once.
pub fn test_bitmap() -> Bitmap {
    let (w, h) = (64usize, 48usize);
    let mut b = Bitmap::new(w, h);
    for y in 0..h {
        for x in 0..w {
            let straight = [(x * 255 / (w - 1)) as u8, (y * 255 / (h - 1)) as u8, 160, if x < w / 2 { 255 } else { 128 }];
            let in_corner = x >= w - 8 && y < 8;
            b.set_px(x, y, if in_corner { [0, 0, 0, 0] } else { premultiply(straight) });
        }
    }
    b
}

/// Which formats a `write_image` variant puts on the clipboard.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ImageSet {
    pub png: bool,
    pub dibv5: Option<AlphaMode>,
    pub dib: bool,
}

/// `None` when the argument is not a variant. The default (no argument) is all three, PNG first.
pub fn image_set_for(arg: Option<&str>) -> Option<ImageSet> {
    Some(match arg {
        None | Some("no_exclusion") => ImageSet { png: true, dibv5: Some(AlphaMode::Straight), dib: true },
        Some("png") => ImageSet { png: true, dibv5: None, dib: false },
        Some("dibv5") => ImageSet { png: false, dibv5: Some(AlphaMode::Straight), dib: false },
        Some("dibv5_premultiplied") => ImageSet { png: false, dibv5: Some(AlphaMode::Premultiplied), dib: false },
        Some("dib") => ImageSet { png: false, dibv5: None, dib: true },
        _ => return None,
    })
}

/// `"read_image:save"` into `("read_image", Some("save"))`.
pub fn split_step(step: &str) -> (&str, Option<&str>) {
    match step.split_once(':') {
        Some((name, arg)) => (name.trim(), Some(arg.trim())),
        None => (step.trim(), None),
    }
}

// ---------------------------------------------------------------------------------------------------------------------------
// Windows
// ---------------------------------------------------------------------------------------------------------------------------

pub fn run(app: &tauri::AppHandle, step: &str) -> Report {
    #[cfg(windows)]
    {
        let _ = app;
        win::run(step)
    }
    #[cfg(not(windows))]
    {
        let _ = app;
        Report::skipped_not_windows("clipboard", step)
    }
}

#[cfg(windows)]
mod win {
    use super::*;
    use serde_json::json;
    use std::time::{Duration, Instant};
    use windows::core::{w, PCWSTR};
    use windows::Win32::Foundation::{GlobalFree, HANDLE, HGLOBAL, HWND};
    use windows::Win32::System::DataExchange::{
        CloseClipboard, EmptyClipboard, EnumClipboardFormats, GetClipboardData, GetClipboardFormatNameW, GetClipboardOwner,
        GetOpenClipboardWindow, IsClipboardFormatAvailable, OpenClipboard, RegisterClipboardFormatW, SetClipboardData,
    };
    use windows::Win32::System::Memory::{GlobalAlloc, GlobalLock, GlobalSize, GlobalUnlock, GMEM_MOVEABLE};
    use windows::Win32::System::Ole::{CF_DIB, CF_DIBV5, CF_HDROP, CF_UNICODETEXT};
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DestroyWindow, GetWindowThreadProcessId, HWND_MESSAGE, WINDOW_EX_STYLE, WINDOW_STYLE,
    };

    /// `OpenClipboard` fails while another process has it open. Another app (a clipboard manager, a remote desktop client) can hold it
    /// for a few milliseconds. 20 tries 25 ms apart, so a write gives up after about half a second.
    const OPEN_TRIES: u32 = 20;
    const OPEN_WAIT: Duration = Duration::from_millis(25);
    /// A clipboard item bigger than this is not read.
    const MAX_READ_BYTES: usize = 512 * 1024 * 1024;

    const REPORT: &str = "clipboard";

    fn report(step: &str, outcome: Outcome, detail: impl Into<String>, data: serde_json::Value) -> Report {
        Report::new(REPORT, step, outcome, detail).with_data(data)
    }

    fn fail(step: &str, detail: impl Into<String>) -> Report {
        Report::new(REPORT, step, Outcome::Fail, detail)
    }

    /// A message-only window that owns the clipboard while we write. `OpenClipboard(NULL)` is a trap: `EmptyClipboard` then sets the owner to
    /// NULL and `SetClipboardData` fails. A window of the system "STATIC" class needs no class registration and no message loop.
    struct OwnerWindow(HWND);

    impl OwnerWindow {
        fn create() -> Result<OwnerWindow, String> {
            // SAFETY: no pointers are passed except static wide strings; the window is destroyed in Drop on the same thread.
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
            .map(OwnerWindow)
            .map_err(|e| format!("could not create the owner window: {e}"))
        }
    }

    impl Drop for OwnerWindow {
        fn drop(&mut self) {
            // SAFETY: the handle was created by this thread and is destroyed once.
            let _ = unsafe { DestroyWindow(self.0) };
        }
    }

    /// The clipboard is open while this lives. Always closed on drop.
    struct Open {
        attempts: u32,
    }

    impl Drop for Open {
        fn drop(&mut self) {
            // SAFETY: only constructed after a successful OpenClipboard on this thread.
            let _ = unsafe { CloseClipboard() };
        }
    }

    fn holder_pid() -> Option<u32> {
        // SAFETY: plain queries; the out pointer is a local.
        unsafe {
            let hwnd = GetOpenClipboardWindow().ok()?;
            let mut pid = 0u32;
            GetWindowThreadProcessId(hwnd, Some(&mut pid));
            Some(pid)
        }
    }

    fn open(owner: Option<HWND>) -> Result<Open, String> {
        let mut last = String::new();
        for attempt in 1..=OPEN_TRIES {
            // SAFETY: the owner window outlives the open clipboard (the caller holds both).
            match unsafe { OpenClipboard(owner) } {
                Ok(()) => return Ok(Open { attempts: attempt }),
                Err(e) => last = e.to_string(),
            }
            std::thread::sleep(OPEN_WAIT);
        }
        Err(format!("OpenClipboard failed {OPEN_TRIES} times ({last}); held by process id {:?}", holder_pid()))
    }

    fn registered(name: PCWSTR) -> u32 {
        // SAFETY: `name` is a static wide string.
        unsafe { RegisterClipboardFormatW(name) }
    }

    fn png_formats() -> Vec<u32> {
        let ids = [registered(w!("PNG")), registered(w!("image/png"))];
        ids.into_iter().filter(|&i| i != 0).collect()
    }

    /// Copies `bytes` into a movable global block and gives it to the clipboard. The clipboard owns the block after success. The
    /// clipboard must be open and emptied by the caller.
    fn set_data(format: u32, bytes: &[u8]) -> Result<(), String> {
        // SAFETY: the block is locked only while copying, freed on every failure path, and handed to the system on success.
        unsafe {
            let h = GlobalAlloc(GMEM_MOVEABLE, bytes.len().max(1)).map_err(|e| format!("GlobalAlloc: {e}"))?;
            let p = GlobalLock(h);
            if p.is_null() {
                let _ = GlobalFree(Some(h));
                return Err("GlobalLock returned null".into());
            }
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), p as *mut u8, bytes.len());
            let _ = GlobalUnlock(h);
            match SetClipboardData(format, Some(HANDLE(h.0))) {
                Ok(_) => Ok(()),
                Err(e) => {
                    let _ = GlobalFree(Some(h));
                    Err(format!("SetClipboardData({format}): {e}"))
                }
            }
        }
    }

    /// A copy of one clipboard item. The clipboard must be open. The handle stays the system's; this only reads it.
    fn read_data(format: u32) -> Result<Vec<u8>, String> {
        // SAFETY: the handle comes from GetClipboardData and is only locked for the copy.
        unsafe {
            let handle = GetClipboardData(format).map_err(|e| format!("GetClipboardData({format}): {e}"))?;
            let h = HGLOBAL(handle.0);
            let size = GlobalSize(h);
            if size == 0 || size > MAX_READ_BYTES {
                return Err(format!("item size {size} is not readable"));
            }
            let p = GlobalLock(h);
            if p.is_null() {
                return Err("GlobalLock returned null".into());
            }
            let out = std::slice::from_raw_parts(p as *const u8, size).to_vec();
            let _ = GlobalUnlock(h);
            Ok(out)
        }
    }

    fn available(format: u32) -> bool {
        // SAFETY: plain query.
        format != 0 && unsafe { IsClipboardFormatAvailable(format) }.is_ok()
    }

    /// Names of the formats on the clipboard now. The clipboard must be open.
    fn format_names() -> Vec<String> {
        let mut names = Vec::new();
        let mut f = 0u32;
        // SAFETY: the clipboard is open; the name buffer is local.
        unsafe {
            loop {
                f = EnumClipboardFormats(f);
                if f == 0 || names.len() > 64 {
                    break;
                }
                if f >= 0xC000 {
                    let mut buf = [0u16; 128];
                    let n = GetClipboardFormatNameW(f, &mut buf);
                    names.push(if n > 0 { String::from_utf16_lossy(&buf[..n as usize]) } else { format!("registered {f}") });
                } else {
                    names.push(std_format_name(f));
                }
            }
        }
        names
    }

    /// `ExcludeClipboardContentFromMonitorProcessing`, `CanIncludeInClipboardHistory` = 0 and `CanUploadToCloudClipboard` = 0. DECISION:
    /// the Copy comment holds the person's notes, and Win+V history is kept on disk and cloud clipboard syncs it to the person's
    /// other PCs, so everything Annote writes is kept out of both. The cost: it is not in the Win+V list. Paste works as usual.
    /// ASSUMED from Microsoft's clipboard format list: the first is honoured by monitoring processes by being present (the data is
    /// ignored), the other two are a DWORD, 0 for no.
    fn set_exclusion_markers() -> Result<(), String> {
        let zero = 0u32.to_le_bytes();
        for name in [w!("ExcludeClipboardContentFromMonitorProcessing"), w!("CanIncludeInClipboardHistory"), w!("CanUploadToCloudClipboard")] {
            let id = registered(name);
            if id == 0 {
                return Err("RegisterClipboardFormat failed for an exclusion marker".into());
            }
            set_data(id, &zero)?;
        }
        Ok(())
    }

    fn markers_present() -> serde_json::Value {
        json!({
            "ExcludeClipboardContentFromMonitorProcessing": available(registered(w!("ExcludeClipboardContentFromMonitorProcessing"))),
            "CanIncludeInClipboardHistory": available(registered(w!("CanIncludeInClipboardHistory"))),
            "CanUploadToCloudClipboard": available(registered(w!("CanUploadToCloudClipboard"))),
        })
    }

    fn utf16_nul(s: &str) -> Vec<u8> {
        let mut out = Vec::new();
        for u in s.encode_utf16().chain(std::iter::once(0)) {
            out.extend_from_slice(&u.to_le_bytes());
        }
        out
    }

    pub(super) fn run(step: &str) -> Report {
        let (name, arg) = split_step(step);
        match name {
            "write_text" => match arg {
                None => write_text(step, true),
                Some("no_exclusion") => write_text(step, false),
                Some(other) => fail(step, format!("Unknown variant {other}.")),
            },
            "write_image" => match image_set_for(arg) {
                Some(set) => write_image(step, set, arg != Some("no_exclusion")),
                None => fail(step, format!("Unknown variant {}.", arg.unwrap_or_default())),
            },
            "read_image" => match arg {
                None => read_image(step, false),
                Some("save") => read_image(step, true),
                Some(other) => fail(step, format!("Unknown variant {other}.")),
            },
            "copy_files" => copy_files(step),
            _ => Report::new(REPORT, step, Outcome::Skipped, format!("No step called {step}.")),
        }
    }

    fn write_text(step: &str, exclude: bool) -> Report {
        let started = Instant::now();
        let owner = match OwnerWindow::create() {
            Ok(o) => o,
            Err(e) => return fail(step, e),
        };
        let (attempts, owner_is_ours) = {
            let guard = match open(Some(owner.0)) {
                Ok(g) => g,
                Err(e) => return fail(step, e),
            };
            // SAFETY: the clipboard is open and owned by `owner`.
            if let Err(e) = unsafe { EmptyClipboard() } {
                return fail(step, format!("EmptyClipboard: {e}"));
            }
            if let Err(e) = set_data(CF_UNICODETEXT.0 as u32, &utf16_nul(TEST_TEXT)) {
                return fail(step, e);
            }
            if exclude {
                if let Err(e) = set_exclusion_markers() {
                    return fail(step, e);
                }
            }
            // SAFETY: plain query while open.
            let ours = unsafe { GetClipboardOwner() }.map(|h| h == owner.0).unwrap_or(false);
            (guard.attempts, ours)
        };
        // Read back once, in a second open, to prove what a paste would see. This is a test; the product never reads its own write.
        let (round_trip, markers, formats) = match open(None) {
            Ok(_guard) => {
                let text = read_data(CF_UNICODETEXT.0 as u32).ok().map(|b| {
                    let units: Vec<u16> = b.chunks(2).filter_map(|c| <[u8; 2]>::try_from(c).ok()).map(u16::from_le_bytes).take_while(|&u| u != 0).collect();
                    String::from_utf16_lossy(&units)
                });
                (text.as_deref() == Some(TEST_TEXT), markers_present(), format_names())
            }
            Err(e) => return fail(step, format!("Written, but the read-back could not open the clipboard: {e}")),
        };
        let ms = started.elapsed().as_secs_f64() * 1000.0;
        let data = json!({
            "ms": ms, "open_attempts": attempts, "read_back_equal": round_trip, "owner_window": "message-only STATIC window created for this write",
            "owner_is_our_window": owner_is_ours, "exclusion_markers_requested": exclude, "markers_present": markers, "formats": formats,
        });
        if !round_trip {
            return report(step, Outcome::Fail, "The text read back is not the text written.", data);
        }
        report(
            step,
            Outcome::Pass,
            if exclude {
                "Text written and read back equal. Exclusion markers set. MANUAL: Win+V must not list it (checklist 1.2)."
            } else {
                "Text written and read back equal, with no exclusion markers. MANUAL: Win+V should list it (checklist 1.3)."
            },
            data,
        )
    }

    fn write_image(step: &str, set: ImageSet, exclude: bool) -> Report {
        let started = Instant::now();
        let bitmap = test_bitmap();
        let png = if set.png { bitmap.to_png() } else { None };
        if set.png && png.is_none() {
            return fail(step, "The PNG encoder failed.");
        }
        let dibv5 = set.dibv5.map(|m| dibv5_from_bitmap(&bitmap, m));
        let dib = if set.dib { Some(dib24_from_bitmap(&bitmap, FLATTEN_BACKGROUND)) } else { None };
        let png_id = registered(w!("PNG"));
        let owner = match OwnerWindow::create() {
            Ok(o) => o,
            Err(e) => return fail(step, e),
        };
        let (attempts, written) = {
            let guard = match open(Some(owner.0)) {
                Ok(g) => g,
                Err(e) => return fail(step, e),
            };
            // SAFETY: the clipboard is open and owned by `owner`.
            if let Err(e) = unsafe { EmptyClipboard() } {
                return fail(step, format!("EmptyClipboard: {e}"));
            }
            let mut written = Vec::new();
            // Order matters: a receiver that walks the formats in order takes the first it understands. Richest first.
            if let Some(png) = &png {
                if png_id == 0 {
                    return fail(step, "RegisterClipboardFormat(\"PNG\") returned 0.");
                }
                if let Err(e) = set_data(png_id, png) {
                    return fail(step, e);
                }
                written.push("PNG");
            }
            if let Some(d) = &dibv5 {
                if let Err(e) = set_data(CF_DIBV5.0 as u32, d) {
                    return fail(step, e);
                }
                written.push("CF_DIBV5");
            }
            if let Some(d) = &dib {
                if let Err(e) = set_data(CF_DIB.0 as u32, d) {
                    return fail(step, e);
                }
                written.push("CF_DIB");
            }
            if exclude {
                if let Err(e) = set_exclusion_markers() {
                    return fail(step, e);
                }
            }
            (guard.attempts, written)
        };
        // Read back in a second open: byte-identical items, and the list of formats Windows added on its own.
        let (identical, parsed_ok, max_diff, markers, formats) = match open(None) {
            Ok(_guard) => {
                let mut identical = true;
                if let Some(png) = &png {
                    identical &= read_data(png_id).ok().as_deref() == Some(png.as_slice());
                }
                if let Some(d) = &dibv5 {
                    identical &= read_data(CF_DIBV5.0 as u32).ok().as_deref() == Some(d.as_slice());
                }
                if let Some(d) = &dib {
                    identical &= read_data(CF_DIB.0 as u32).ok().as_deref() == Some(d.as_slice());
                }
                let mut parsed_ok = true;
                let mut max_diff = 0u8;
                if let Some(d) = &dibv5 {
                    match parse_dib(d) {
                        Some(back) if back.width == bitmap.width && back.height == bitmap.height => {
                            max_diff = back.data.iter().zip(&bitmap.data).map(|(a, b)| a.abs_diff(*b)).max().unwrap_or(0);
                        }
                        _ => parsed_ok = false,
                    }
                }
                (identical, parsed_ok, max_diff, markers_present(), format_names())
            }
            Err(e) => return fail(step, format!("Written, but the read-back could not open the clipboard: {e}")),
        };
        let ms = started.elapsed().as_secs_f64() * 1000.0;
        let data = json!({
            "ms": ms, "open_attempts": attempts, "formats_written": written, "read_back_identical": identical,
            "own_parse_of_dibv5_ok": parsed_ok, "own_parse_max_channel_diff": max_diff,
            "size": [bitmap.width, bitmap.height], "dibv5_alpha": set.dibv5.map(|m| format!("{m:?}")),
            "dib_flattened_onto": if set.dib { Some(FLATTEN_BACKGROUND) } else { None },
            "exclusion_markers_requested": exclude, "markers_present": markers,
            "formats_on_clipboard_now": formats,
        });
        if !identical || !parsed_ok {
            return report(step, Outcome::Fail, "An item read back is not what was written.", data);
        }
        report(
            step,
            Outcome::Manual,
            "Picture written (64 by 48, left half opaque, right half 50% transparent, empty top right corner). MANUAL: paste it into each target in the checklist table.",
            data,
        )
    }

    /// Reads one format into a `Bitmap`. The clipboard must be open.
    fn read_format(fmt: ReadFormat, png_ids: &[u32]) -> Result<Bitmap, String> {
        match fmt {
            ReadFormat::Png => {
                let id = png_ids.iter().copied().find(|&i| available(i)).ok_or("no PNG item")?;
                let bytes = read_data(id)?;
                Bitmap::from_png(&bytes).ok_or_else(|| "the PNG did not decode".to_string())
            }
            ReadFormat::DibV5 => {
                bitmap_from_dib(&read_data(CF_DIBV5.0 as u32)?).ok_or_else(|| "the DIBV5 did not convert".to_string())
            }
            ReadFormat::Dib => bitmap_from_dib(&read_data(CF_DIB.0 as u32)?).ok_or_else(|| "the DIB did not convert".to_string()),
            ReadFormat::FileDrop => {
                let paths = paths_from_hdrop(&read_data(CF_HDROP.0 as u32)?);
                let first = paths
                    .iter()
                    .find(|p| is_image_file_name(p))
                    .ok_or_else(|| format!("{} file(s) on the clipboard, none an image by name", paths.len()))?;
                let png = annote_core::image_import::png_from_file(std::path::Path::new(first))
                    .ok_or_else(|| "the file did not decode".to_string())?;
                Bitmap::from_png(&png).ok_or_else(|| "the converted file did not decode".to_string())
            }
        }
    }

    fn read_image(step: &str, save: bool) -> Report {
        let started = Instant::now();
        let png_ids = png_formats();
        let guard = match open(None) {
            Ok(g) => g,
            Err(e) => return fail(step, e),
        };
        let names = format_names();
        let present: Vec<ReadFormat> = READ_ORDER
            .iter()
            .copied()
            .filter(|f| match f {
                ReadFormat::Png => png_ids.iter().any(|&i| available(i)),
                ReadFormat::DibV5 => available(CF_DIBV5.0 as u32),
                ReadFormat::Dib => available(CF_DIB.0 as u32),
                ReadFormat::FileDrop => available(CF_HDROP.0 as u32),
            })
            .collect();
        let order = choose_read_formats(&present);
        let mut tried = Vec::new();
        let mut found: Option<(ReadFormat, Bitmap)> = None;
        for fmt in &order {
            match read_format(*fmt, &png_ids) {
                Ok(b) => {
                    tried.push(format!("{}: ok", fmt.label()));
                    found = Some((*fmt, b));
                    break;
                }
                Err(e) => tried.push(format!("{}: {e}", fmt.label())),
            }
        }
        let attempts = guard.attempts;
        drop(guard);
        let ms = started.elapsed().as_secs_f64() * 1000.0;
        let no_listener = "none: no AddClipboardFormatListener, no clipboard viewer, no timer. The clipboard was opened once, for this call.";
        let Some((fmt, bitmap)) = found else {
            let data = json!({ "ms": ms, "formats_on_clipboard": names, "tried": tried, "listener": no_listener });
            return if order.is_empty() {
                report(step, Outcome::Skipped, "No picture on the clipboard. Copy a picture first, then run this step.", data)
            } else {
                report(step, Outcome::Fail, "A picture format is on the clipboard but none converted.", data)
            };
        };
        let saved = if save {
            let path = std::env::temp_dir().join("annote-proto-clipboard-read.png");
            bitmap.to_png().and_then(|p| std::fs::write(&path, p).ok().map(|_| path))
        } else {
            None
        };
        let data = json!({
            "ms": ms, "format_used": fmt.label(), "size": [bitmap.width, bitmap.height], "open_attempts": attempts,
            "formats_on_clipboard": names, "tried": tried, "listener": no_listener,
            "saved_to": saved.as_ref().map(|p| p.to_string_lossy().into_owned()),
        });
        report(
            step,
            Outcome::Pass,
            format!("Read a {} by {} picture from {} in {ms:.1} ms.", bitmap.width, bitmap.height, fmt.label()),
            data,
        )
    }

    fn copy_files(step: &str) -> Report {
        let started = Instant::now();
        let path = std::env::temp_dir().join("annote-proto-clipboard-file.png");
        let Some(png) = test_bitmap().to_png() else { return fail(step, "The PNG encoder failed.") };
        if let Err(e) = std::fs::write(&path, png) {
            return fail(step, format!("Could not write the test file: {e}"));
        }
        let drop_bytes = hdrop_from_paths(&[path.to_string_lossy().into_owned()]);
        let owner = match OwnerWindow::create() {
            Ok(o) => o,
            Err(e) => return fail(step, e),
        };
        let (attempts, listed) = {
            let guard = match open(Some(owner.0)) {
                Ok(g) => g,
                Err(e) => return fail(step, e),
            };
            // SAFETY: the clipboard is open and owned by `owner`.
            if let Err(e) = unsafe { EmptyClipboard() } {
                return fail(step, format!("EmptyClipboard: {e}"));
            }
            if let Err(e) = set_data(CF_HDROP.0 as u32, &drop_bytes) {
                return fail(step, e);
            }
            if let Err(e) = set_exclusion_markers() {
                return fail(step, e);
            }
            (guard.attempts, read_data(CF_HDROP.0 as u32).map(|b| paths_from_hdrop(&b)))
        };
        let ms = started.elapsed().as_secs_f64() * 1000.0;
        let name = path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        let read_back_ok = listed.as_ref().map(|l| l.len() == 1 && l[0] == path.to_string_lossy()).unwrap_or(false);
        let data = json!({ "ms": ms, "open_attempts": attempts, "file_name": name, "folder": "the user's temp folder", "read_back_ok": read_back_ok });
        if !read_back_ok {
            return report(step, Outcome::Fail, "The file list read back is not what was written.", data);
        }
        report(
            step,
            Outcome::Manual,
            format!("{name} is on the clipboard as a file. MANUAL: paste into Explorer, Slack, Teams or a browser upload (checklist 3). The file stays in the temp folder."),
            data,
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn gradient(w: usize, h: usize) -> Bitmap {
        let mut b = Bitmap::new(w, h);
        for y in 0..h {
            for x in 0..w {
                let a = ((x * 255) / (w - 1).max(1)) as u8;
                b.set_px(x, y, premultiply([(x * 7 % 256) as u8, (y * 13 % 256) as u8, ((x + y) * 5 % 256) as u8, a]));
            }
        }
        b
    }

    #[test]
    fn dibv5_round_trip_is_exact_for_premultiplied_input() {
        let b = gradient(37, 11);
        let back = parse_dib(&dibv5_from_bitmap(&b, AlphaMode::Straight)).unwrap();
        assert_eq!(back, b);
    }

    #[test]
    fn dibv5_premultiplied_mode_writes_the_buffer_as_is() {
        let b = gradient(5, 3);
        let dib = dibv5_from_bitmap(&b, AlphaMode::Premultiplied);
        // Bottom row first. Pixel (0, h-1) is BGRA at the start of the pixel data.
        let p = b.px(0, 2);
        assert_eq!(&dib[DIBV5_HEADER..DIBV5_HEADER + 4], &[p[2], p[1], p[0], p[3]]);
    }

    #[test]
    fn dibv5_header_fields() {
        let b = Bitmap::filled(3, 2, [10, 20, 30, 255]);
        let d = dibv5_from_bitmap(&b, AlphaMode::Straight);
        assert_eq!(d.len(), 124 + 3 * 2 * 4);
        assert_eq!(rd32(&d, 0), Some(124));
        assert_eq!(rd32(&d, 4), Some(3));
        assert_eq!(rd32(&d, 8), Some(2)); // positive height: bottom-up
        assert_eq!(rd16(&d, 14), Some(32));
        assert_eq!(rd32(&d, 16), Some(BI_BITFIELDS));
        assert_eq!(rd32(&d, 20), Some(24));
        assert_eq!(rd32(&d, 40), Some(0x00FF_0000));
        assert_eq!(rd32(&d, 52), Some(0xFF00_0000));
        assert_eq!(rd32(&d, 56), Some(LCS_SRGB));
        assert_eq!(rd32(&d, 108), Some(LCS_GM_IMAGES));
    }

    #[test]
    fn rows_are_bottom_up() {
        let mut b = Bitmap::new(2, 2);
        b.set_px(0, 0, [255, 0, 0, 255]); // top left red
        b.set_px(0, 1, [0, 0, 255, 255]); // bottom left blue
        let d = dib24_from_bitmap(&b, FLATTEN_BACKGROUND);
        // First stored row is the bottom row: blue is BGR 255,0,0.
        assert_eq!(&d[DIB_HEADER..DIB_HEADER + 3], &[255, 0, 0]);
        // Second stored row is the top row: red is BGR 0,0,255.
        let stride = dib_stride(2, 24);
        assert_eq!(&d[DIB_HEADER + stride..DIB_HEADER + stride + 3], &[0, 0, 255]);
    }

    #[test]
    fn stride_is_padded_to_four_bytes() {
        assert_eq!(dib_stride(1, 24), 4);
        assert_eq!(dib_stride(3, 24), 12);
        assert_eq!(dib_stride(4, 24), 12);
        assert_eq!(dib_stride(5, 24), 16);
        assert_eq!(dib_stride(3, 32), 12);
        let b = Bitmap::filled(3, 2, [1, 2, 3, 255]);
        let d = dib24_from_bitmap(&b, FLATTEN_BACKGROUND);
        assert_eq!(d.len(), DIB_HEADER + 12 * 2);
        assert_eq!(&d[DIB_HEADER + 9..DIB_HEADER + 12], &[0, 0, 0]); // the pad bytes
        assert_eq!(rd32(&d, 20), Some(24)); // SizeImage
    }

    #[test]
    fn dib24_is_flattened_onto_white() {
        let b = Bitmap::new(2, 1); // fully transparent
        let back = parse_dib(&dib24_from_bitmap(&b, FLATTEN_BACKGROUND)).unwrap();
        assert_eq!(back.px(0, 0), [255, 255, 255, 255]);
        let half = Bitmap::filled(1, 1, premultiply([0, 0, 0, 128]));
        let back = parse_dib(&dib24_from_bitmap(&half, FLATTEN_BACKGROUND)).unwrap();
        assert_eq!(back.px(0, 0), [127, 127, 127, 255]);
    }

    #[test]
    fn dib24_round_trips_an_opaque_picture_with_odd_width() {
        let mut b = Bitmap::new(5, 4);
        for y in 0..4 {
            for x in 0..5 {
                b.set_px(x, y, [(x * 40) as u8, (y * 60) as u8, 99, 255]);
            }
        }
        assert_eq!(parse_dib(&dib24_from_bitmap(&b, FLATTEN_BACKGROUND)).unwrap(), b);
    }

    #[test]
    fn the_image_decoder_agrees_with_the_dib24_builder() {
        // An independent reader (the `image` BMP decoder) checks header layout, row order and padding.
        let mut b = Bitmap::new(7, 5);
        for y in 0..5 {
            for x in 0..7 {
                b.set_px(x, y, [(x * 30) as u8, (y * 50) as u8, ((x + y) * 20) as u8, 255]);
            }
        }
        let bmp = bmp_file_from_dib(&dib24_from_bitmap(&b, FLATTEN_BACKGROUND)).unwrap();
        assert_eq!(Bitmap::from_png(&bmp).unwrap(), b);
    }

    #[test]
    fn bitmap_from_dib_uses_the_fallback_for_a_palette_picture() {
        // 2 by 2, 8-bit with a 2-entry palette: not handled by `parse_dib`, handled by the image decoder.
        let mut d = Vec::new();
        put32(&mut d, 40);
        put_i32(&mut d, 2);
        put_i32(&mut d, 2);
        put16(&mut d, 1);
        put16(&mut d, 8);
        put32(&mut d, BI_RGB);
        put32(&mut d, 8);
        put_i32(&mut d, 0);
        put_i32(&mut d, 0);
        put32(&mut d, 2); // colours used
        put32(&mut d, 0);
        d.extend_from_slice(&[0, 0, 255, 0, 255, 0, 0, 0]); // palette: red, then blue (BGRX)
        d.extend_from_slice(&[0, 1, 0, 0, 1, 0, 0, 0]); // two rows of 2 index bytes, each padded to 4
        assert!(parse_dib(&d).is_none());
        let b = bitmap_from_dib(&d).expect("fallback decodes");
        assert_eq!((b.width, b.height), (2, 2));
        assert_eq!(b.px(0, 1), [255, 0, 0, 255]); // bottom row (stored first): index 0 = red
        assert_eq!(b.px(1, 1), [0, 0, 255, 255]); // index 1 = blue
    }

    #[test]
    fn a_32_bit_dib_with_a_plain_header_ignores_the_fourth_byte() {
        let mut d = Vec::new();
        put32(&mut d, 40);
        put_i32(&mut d, 1);
        put_i32(&mut d, 1);
        put16(&mut d, 1);
        put16(&mut d, 32);
        put32(&mut d, BI_RGB);
        put32(&mut d, 4);
        put_i32(&mut d, 0);
        put_i32(&mut d, 0);
        put32(&mut d, 0);
        put32(&mut d, 0);
        d.extend_from_slice(&[10, 20, 30, 7]); // B, G, R, garbage in the unused byte
        assert_eq!(parse_dib(&d).unwrap().px(0, 0), [30, 20, 10, 255]);
    }

    #[test]
    fn a_v5_bi_rgb_dib_has_alpha_only_when_a_fourth_byte_is_set() {
        let make = |alpha: u8| {
            let mut d = dibv5_from_bitmap(&Bitmap::filled(1, 1, [0, 0, 0, 255]), AlphaMode::Straight);
            d[16..20].copy_from_slice(&BI_RGB.to_le_bytes()); // BI_RGB instead of bitfields
            d[DIBV5_HEADER..DIBV5_HEADER + 4].copy_from_slice(&[10, 20, 30, alpha]);
            d
        };
        assert_eq!(parse_dib(&make(0)).unwrap().px(0, 0), [30, 20, 10, 255]); // unused byte: opaque
        assert_eq!(parse_dib(&make(128)).unwrap().px(0, 0), premultiply([30, 20, 10, 128]));
    }

    #[test]
    fn a_top_down_dib_is_read_top_down() {
        let mut d = dibv5_from_bitmap(&Bitmap::new(1, 2), AlphaMode::Straight);
        d[8..12].copy_from_slice(&(-2i32).to_le_bytes()); // negative height
        d[DIBV5_HEADER..DIBV5_HEADER + 8].copy_from_slice(&[0, 0, 255, 255, 255, 0, 0, 255]); // red row first, then blue
        let b = parse_dib(&d).unwrap();
        assert_eq!(b.px(0, 0), [255, 0, 0, 255]);
        assert_eq!(b.px(0, 1), [0, 0, 255, 255]);
    }

    #[test]
    fn a_dib_with_bitfield_masks_after_a_plain_header_is_read() {
        let mut d = Vec::new();
        put32(&mut d, 40);
        put_i32(&mut d, 1);
        put_i32(&mut d, 1);
        put16(&mut d, 1);
        put16(&mut d, 32);
        put32(&mut d, BI_BITFIELDS);
        put32(&mut d, 4);
        put_i32(&mut d, 0);
        put_i32(&mut d, 0);
        put32(&mut d, 0);
        put32(&mut d, 0);
        put32(&mut d, 0x0000_00FF); // red in the low byte (RGBA order)
        put32(&mut d, 0x0000_FF00);
        put32(&mut d, 0x00FF_0000);
        d.extend_from_slice(&[1, 2, 3, 0]);
        assert_eq!(parse_dib(&d).unwrap().px(0, 0), [1, 2, 3, 255]);
        assert_eq!(read_dib_info(&d).unwrap().pixel_offset, 52);
    }

    #[test]
    fn bad_or_cut_off_dibs_are_none_not_a_panic() {
        let good = dibv5_from_bitmap(&gradient(4, 4), AlphaMode::Straight);
        for cut in [0, 3, 40, 123, 124, good.len() - 1] {
            assert!(parse_dib(&good[..cut]).is_none(), "cut at {cut}");
        }
        let mut huge = good.clone();
        huge[4..8].copy_from_slice(&0x7FFF_FFFFu32.to_le_bytes());
        assert!(parse_dib(&huge).is_none());
        let mut zero = good.clone();
        zero[4..8].copy_from_slice(&0u32.to_le_bytes());
        assert!(parse_dib(&zero).is_none());
        let mut min = good;
        min[8..12].copy_from_slice(&i32::MIN.to_le_bytes());
        assert!(parse_dib(&min).is_none());
    }

    #[test]
    fn hdrop_round_trip() {
        let paths = vec![r"C:\Users\someone\Pictures\a b.png".to_string(), r"D:\x\日本語.jpg".to_string()];
        let d = hdrop_from_paths(&paths);
        assert_eq!(rd32(&d, 0), Some(20));
        assert_eq!(rd32(&d, 16), Some(1));
        assert_eq!(paths_from_hdrop(&d), paths);
        assert_eq!(paths_from_hdrop(&hdrop_from_paths(&[])), Vec::<String>::new());
        assert_eq!(paths_from_hdrop(&d[..10]), Vec::<String>::new());
    }

    #[test]
    fn an_ansi_hdrop_is_read() {
        let mut d = Vec::new();
        put32(&mut d, 20);
        put_i32(&mut d, 0);
        put_i32(&mut d, 0);
        put32(&mut d, 0);
        put32(&mut d, 0); // not wide
        d.extend_from_slice(b"C:\\a.png\0C:\\b.png\0\0");
        assert_eq!(paths_from_hdrop(&d), vec!["C:\\a.png".to_string(), "C:\\b.png".to_string()]);
    }

    #[test]
    fn the_read_order_is_png_then_dibv5_then_dib_then_files() {
        use ReadFormat::*;
        assert_eq!(choose_read_formats(&[Dib, FileDrop, Png, DibV5]), vec![Png, DibV5, Dib, FileDrop]);
        assert_eq!(choose_read_formats(&[Dib, DibV5]), vec![DibV5, Dib]);
        assert_eq!(choose_read_formats(&[FileDrop]), vec![FileDrop]);
        assert!(choose_read_formats(&[]).is_empty());
    }

    #[test]
    fn image_file_names() {
        for n in ["a.png", r"C:\x\B.JPG", "c.jpeg", "d.GIF", "e.bmp", "f.tif", "g.TIFF"] {
            assert!(is_image_file_name(n), "{n}");
        }
        for n in ["a.pdf", "noext", "png", "a.heic", "a.png.txt"] {
            assert!(!is_image_file_name(n), "{n}");
        }
    }

    #[test]
    fn premultiply_and_unpremultiply_agree_with_the_core() {
        let b = gradient(16, 4);
        let straight: Vec<[u8; 4]> = (0..16).map(|x| unpremultiply(b.px(x, 0))).collect();
        for (x, s) in straight.iter().enumerate() {
            assert_eq!(premultiply(*s), b.px(x, 0));
        }
        assert_eq!(unpremultiply([9, 9, 9, 0]), [0, 0, 0, 0]);
    }

    #[test]
    fn the_test_picture_has_all_three_alpha_regions() {
        let b = test_bitmap();
        assert_eq!((b.width, b.height), (64, 48));
        assert_eq!(b.px(0, 20)[3], 255);
        assert_eq!(b.px(40, 20)[3], 128);
        assert_eq!(b.px(60, 2), [0, 0, 0, 0]);
    }

    #[test]
    fn image_variants() {
        assert_eq!(image_set_for(None), image_set_for(Some("no_exclusion")));
        let all = image_set_for(None).unwrap();
        assert!(all.png && all.dib && all.dibv5 == Some(AlphaMode::Straight));
        assert_eq!(image_set_for(Some("png")).unwrap(), ImageSet { png: true, dibv5: None, dib: false });
        assert_eq!(image_set_for(Some("dibv5_premultiplied")).unwrap().dibv5, Some(AlphaMode::Premultiplied));
        assert!(image_set_for(Some("tiff")).is_none());
    }

    #[test]
    fn steps_are_all_known_variants() {
        for s in STEPS {
            let (name, arg) = split_step(s);
            assert!(matches!(name, "write_text" | "write_image" | "read_image" | "copy_files"), "{s}");
            if name == "write_image" {
                assert!(image_set_for(arg).is_some(), "{s}");
            }
        }
    }

    #[test]
    fn format_names() {
        assert_eq!(std_format_name(13), "CF_UNICODETEXT");
        assert_eq!(std_format_name(17), "CF_DIBV5");
        assert_eq!(std_format_name(999), "format 999");
    }

    #[test]
    #[cfg(not(windows))]
    fn off_windows_every_step_is_skipped_by_the_run_wrapper() {
        // `run` needs an AppHandle, which cannot be built in a unit test; the non-Windows branch is checked through Report.
        let r = Report::skipped_not_windows("clipboard", "write_text");
        assert_eq!(r.outcome, crate::proto::Outcome::Skipped);
    }
}
