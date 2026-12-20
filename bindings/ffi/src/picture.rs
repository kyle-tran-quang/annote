//! Group C C ABI functions: image_import, background_library, picture (style, zoom, swipe, title) and render.
//!
//! Strings go in as NUL-terminated UTF-8 (`*const c_char`) and come out as `AnnoteStr` (null means none or error).
//! Byte buffers come out as `AnnoteBytes` (null `ptr` or `len == 0` means none or refused).
//! Plain numbers cross as small `#[repr(C)]` structs. A backdrop (a variable number of stops and glows) crosses as compact JSON.
//! The declarations are in `Sources/CAnnoteCore/include/annote_picture.h` and must match this file one to one.
//! `AnnotePoint`, `AnnoteSize` and `AnnoteRect` are the Group B structs from `vault.rs` and `annote_vault.h`.

use crate::vault::{AnnotePoint, AnnoteRect, AnnoteSize};
use crate::{byte_slice, opt_cstr, req_cstr, AnnoteBytes, AnnoteStr};
use annote_core::background_library::{AddError, BackgroundLibrary};
use annote_core::bitmap::Bitmap;
use annote_core::geometry::{Point, Rect, Size};
use annote_core::json::{self, Value};
use annote_core::picture::{
    self as pic, Backdrop, PictureBackground, PictureSize, PictureStyle, PictureZoom, Preset, Rgb, Stop, SwipeTracker,
};
use annote_core::{image_import, render};
use std::collections::BTreeMap;
use std::ffi::{c_void, CString};
use std::io;
use std::os::raw::c_char;
use std::path::{Path, PathBuf};
use std::slice;

// MARK: C structs

#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnoteRgb {
    pub r: f64,
    pub g: f64,
    pub b: f64,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnoteOklch {
    pub l: f64,
    pub c: f64,
    pub h: f64,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnoteStop {
    pub color: AnnoteRgb,
    pub at: f64,
}

/// The picture editor's controls. `background_kind`: 0 preset (`background_text` is its name), 1 colour (`background_color`),
/// 2 added picture (`background_text` is the file name). `size` is the `PictureSize` raw name ("auto", "wide", ...).
/// The strings only have to live for the call.
#[repr(C)]
pub struct AnnotePictureStyle {
    pub background_kind: i32,
    pub background_text: *const c_char,
    pub background_color: AnnoteRgb,
    pub padding: f64,
    pub corners: f64,
    pub shadow: f64,
    pub softness: f64,
    pub distance: f64,
    pub size: *const c_char,
    pub custom_width: i64,
    pub custom_height: i64,
}

/// What `PictureStyle.clamped()` changes. `background_reset` is true when an added picture's name was not one this app makes.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnoteStyleClamp {
    pub padding: f64,
    pub corners: f64,
    pub shadow: f64,
    pub softness: f64,
    pub distance: f64,
    pub custom_width: i64,
    pub custom_height: i64,
    pub background_reset: bool,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnotePictureLayout {
    pub canvas: AnnoteSize,
    pub picture: AnnoteRect,
    pub radius: f64,
    pub shadow_alpha: f64,
    pub shadow_blur: f64,
    pub shadow_offset: f64,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnotePictureZoom {
    pub scale: f64,
    pub offset: AnnotePoint,
}

pub struct AnnoteSwipeTracker {
    inner: SwipeTracker,
}

/// `is_taken(ctx, name)`: true when a file called `name` already exists.
pub type AnnoteTakenFn = Option<unsafe extern "C" fn(ctx: *mut c_void, name: *const c_char) -> bool>;

/// `trash(ctx, path)`: moves the file to the Trash. True when it is gone.
pub type AnnoteBackgroundTrashFn = Option<unsafe extern "C" fn(ctx: *mut c_void, path: *const c_char) -> bool>;

// MARK: conversions

impl From<AnnoteRgb> for Rgb {
    fn from(c: AnnoteRgb) -> Self {
        Rgb::new(c.r, c.g, c.b)
    }
}

impl From<Rgb> for AnnoteRgb {
    fn from(c: Rgb) -> Self {
        AnnoteRgb { r: c.r, g: c.g, b: c.b }
    }
}

fn size_to_c(s: Size) -> AnnoteSize {
    AnnoteSize { width: s.w, height: s.h }
}

fn size_from_c(s: AnnoteSize) -> Size {
    Size::new(s.width, s.height)
}

fn rect_to_c(r: Rect) -> AnnoteRect {
    AnnoteRect { x: r.x, y: r.y, width: r.w, height: r.h }
}

fn point_to_c(p: Point) -> AnnotePoint {
    AnnotePoint { x: p.x, y: p.y }
}

fn point_from_c(p: AnnotePoint) -> Point {
    Point::new(p.x, p.y)
}

fn zoom_to_c(z: PictureZoom) -> AnnotePictureZoom {
    AnnotePictureZoom { scale: z.scale, offset: point_to_c(z.offset) }
}

fn zoom_from_c(z: AnnotePictureZoom) -> PictureZoom {
    PictureZoom { scale: z.scale, offset: point_from_c(z.offset) }
}

unsafe fn background_from_c(kind: i32, text: *const c_char, color: AnnoteRgb) -> PictureBackground {
    match kind {
        1 => PictureBackground::Color(color.into()),
        2 => PictureBackground::Image(req_cstr(text).to_string()),
        _ => PictureBackground::Preset(Preset::from_stored(req_cstr(text))),
    }
}

unsafe fn style_from_c(s: *const AnnotePictureStyle) -> PictureStyle {
    let Some(s) = s.as_ref() else { return PictureStyle::default() };
    PictureStyle {
        background: background_from_c(s.background_kind, s.background_text, s.background_color),
        padding: s.padding,
        corners: s.corners,
        shadow: s.shadow,
        softness: s.softness,
        distance: s.distance,
        size: opt_cstr(s.size).and_then(PictureSize::from_raw).unwrap_or(PictureSize::Auto),
        custom_width: s.custom_width,
        custom_height: s.custom_height,
    }
}

fn obj(pairs: Vec<(&str, Value)>) -> Value {
    Value::Object(pairs.into_iter().map(|(k, v)| (k.to_string(), v)).collect::<BTreeMap<_, _>>())
}

fn rgb_json(c: Rgb) -> Value {
    obj(vec![("r", Value::Float(c.r)), ("g", Value::Float(c.g)), ("b", Value::Float(c.b))])
}

fn point_json(p: Point) -> Value {
    obj(vec![("x", Value::Float(p.x)), ("y", Value::Float(p.y))])
}

fn backdrop_json(b: &Backdrop) -> Value {
    let stops = b
        .stops
        .iter()
        .map(|s| obj(vec![("r", Value::Float(s.color.r)), ("g", Value::Float(s.color.g)), ("b", Value::Float(s.color.b)), ("at", Value::Float(s.at))]))
        .collect();
    let glows = b
        .glows
        .iter()
        .map(|g| {
            obj(vec![
                ("x", Value::Float(g.x)),
                ("y", Value::Float(g.y)),
                ("radius", Value::Float(g.radius)),
                ("r", Value::Float(g.color.r)),
                ("g", Value::Float(g.color.g)),
                ("b", Value::Float(g.color.b)),
                ("alpha", Value::Float(g.alpha)),
            ])
        })
        .collect();
    obj(vec![
        ("from", point_json(b.from)),
        ("to", point_json(b.to)),
        ("stops", Value::Array(stops)),
        ("glows", Value::Array(glows)),
        ("grain", Value::Float(b.grain)),
        ("shadow", rgb_json(b.shadow)),
    ])
}

fn bytes_out(v: Option<Vec<u8>>) -> AnnoteBytes {
    v.map(AnnoteBytes::from_vec).unwrap_or_else(AnnoteBytes::empty)
}

// MARK: colour

#[no_mangle]
pub extern "C" fn annote_picture_rgb_from_hex(hex: u32) -> AnnoteRgb {
    Rgb::from_hex(hex).into()
}

#[no_mangle]
pub extern "C" fn annote_picture_rgb_luma(c: AnnoteRgb) -> f64 {
    Rgb::from(c).luma()
}

#[no_mangle]
pub extern "C" fn annote_picture_rgb_from_oklch(l: f64, c: f64, h: f64) -> AnnoteRgb {
    Rgb::from_oklch(l, c, h).into()
}

#[no_mangle]
pub extern "C" fn annote_picture_rgb_oklch(c: AnnoteRgb) -> AnnoteOklch {
    let k = Rgb::from(c).oklch();
    AnnoteOklch { l: k.l, c: k.c, h: k.h }
}

// MARK: backdrop

/// Writes at most `cap` stops to `out` and returns how many `Backdrop.ramp` makes (at least 2).
#[no_mangle]
pub unsafe extern "C" fn annote_picture_ramp(a: AnnoteRgb, b: AnnoteRgb, steps: i64, out: *mut AnnoteStop, cap: usize) -> usize {
    let stops = Backdrop::ramp(a.into(), b.into(), steps);
    if !out.is_null() {
        for (i, s) in stops.iter().take(cap).enumerate() {
            *out.add(i) = AnnoteStop { color: s.color.into(), at: s.at };
        }
    }
    stops.len()
}

/// `Backdrop.isLight` for these stops.
#[no_mangle]
pub unsafe extern "C" fn annote_picture_backdrop_is_light(stops: *const AnnoteStop, n: usize) -> bool {
    let list: &[AnnoteStop] = if stops.is_null() || n == 0 { &[] } else { slice::from_raw_parts(stops, n) };
    let b = Backdrop {
        from: Point::ZERO,
        to: Point::ZERO,
        stops: list.iter().map(|s| Stop { color: s.color.into(), at: s.at }).collect(),
        glows: vec![],
        grain: 0.0,
        shadow: Rgb::new(0.0, 0.0, 0.0),
    };
    b.is_light()
}

/// The backdrop of a `PictureBackground` as JSON: `{from:{x,y}, to:{x,y}, stops:[{r,g,b,at}], glows:[{x,y,radius,r,g,b,alpha}], grain, shadow:{r,g,b}}`.
/// `kind` is as in `AnnotePictureStyle.background_kind`.
#[no_mangle]
pub unsafe extern "C" fn annote_picture_backdrop_json(kind: i32, text: *const c_char, color: AnnoteRgb) -> AnnoteStr {
    let b = background_from_c(kind, text, color).backdrop();
    AnnoteStr::from_string(json::compact(&backdrop_json(&b)))
}

// MARK: preset and size

/// How a stored preset name is read: a current preset, else a retired one, else "mist". Answers the raw name.
#[no_mangle]
pub unsafe extern "C" fn annote_picture_preset_from_stored(name: *const c_char) -> AnnoteStr {
    AnnoteStr::from_str_lossy(Preset::from_stored(req_cstr(name)).raw())
}

/// Spoken only. An unknown name reads as Mist.
#[no_mangle]
pub unsafe extern "C" fn annote_picture_preset_title(raw: *const c_char) -> AnnoteStr {
    AnnoteStr::from_str_lossy(Preset::from_stored(req_cstr(raw)).title())
}

/// Width over height for a `PictureSize` raw name. False (and `out` untouched) for Auto, Custom and an unknown name.
#[no_mangle]
pub unsafe extern "C" fn annote_picture_size_ratio(raw: *const c_char, out: *mut f64) -> bool {
    match PictureSize::from_raw(req_cstr(raw)).and_then(PictureSize::ratio) {
        Some(r) => {
            if !out.is_null() {
                *out = r;
            }
            true
        }
        None => false,
    }
}

// MARK: style and layout

#[no_mangle]
pub unsafe extern "C" fn annote_picture_style_clamped(style: *const AnnotePictureStyle) -> AnnoteStyleClamp {
    let st = style_from_c(style);
    let c = st.clamped();
    AnnoteStyleClamp {
        padding: c.padding,
        corners: c.corners,
        shadow: c.shadow,
        softness: c.softness,
        distance: c.distance,
        custom_width: c.custom_width,
        custom_height: c.custom_height,
        background_reset: matches!(st.background, PictureBackground::Image(_)) && c.background != st.background,
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_picture_style_layout(style: *const AnnotePictureStyle, picture: AnnoteSize) -> AnnotePictureLayout {
    let l = style_from_c(style).layout(size_from_c(picture));
    AnnotePictureLayout {
        canvas: size_to_c(l.canvas),
        picture: rect_to_c(l.picture),
        radius: l.radius,
        shadow_alpha: l.shadow_alpha,
        shadow_blur: l.shadow_blur,
        shadow_offset: l.shadow_offset,
    }
}

// MARK: export

/// `PictureExport.fileName`: "Annote 112.png", then "Annote 112 2.png" while `is_taken` says the name is taken.
#[no_mangle]
pub unsafe extern "C" fn annote_picture_export_file_name(id: i64, is_taken: AnnoteTakenFn, ctx: *mut c_void) -> AnnoteStr {
    let name = pic::export_file_name(id, |n| match is_taken {
        Some(f) => {
            let c = CString::new(n).unwrap_or_default();
            f(ctx, c.as_ptr())
        }
        None => false,
    });
    AnnoteStr::from_string(name)
}

/// `PictureExport.readout`: "1,586 x 1,026".
#[no_mangle]
pub extern "C" fn annote_picture_readout(size: AnnoteSize) -> AnnoteStr {
    AnnoteStr::from_string(pic::readout(size_from_c(size)))
}

// MARK: zoom

#[no_mangle]
pub extern "C" fn annote_picture_zoom_limit(content: AnnoteSize, scale: f64, viewport: AnnoteSize) -> AnnoteSize {
    size_to_c(PictureZoom::limit(size_from_c(content), scale, size_from_c(viewport)))
}

#[no_mangle]
pub extern "C" fn annote_picture_zoom_clamped(z: AnnotePictureZoom, content: AnnoteSize, viewport: AnnoteSize) -> AnnotePictureZoom {
    zoom_to_c(zoom_from_c(z).clamped(size_from_c(content), size_from_c(viewport)))
}

#[no_mangle]
pub extern "C" fn annote_picture_zoom_panned(z: AnnotePictureZoom, by: AnnoteSize, content: AnnoteSize, viewport: AnnoteSize) -> AnnotePictureZoom {
    zoom_to_c(zoom_from_c(z).panned(size_from_c(by), size_from_c(content), size_from_c(viewport)))
}

#[no_mangle]
pub extern "C" fn annote_picture_zoom_zoomed(
    z: AnnotePictureZoom,
    factor: f64,
    anchor: AnnotePoint,
    content: AnnoteSize,
    viewport: AnnoteSize,
) -> AnnotePictureZoom {
    zoom_to_c(zoom_from_c(z).zoomed(factor, point_from_c(anchor), size_from_c(content), size_from_c(viewport)))
}

#[no_mangle]
pub extern "C" fn annote_picture_zoom_settled(z: AnnotePictureZoom) -> AnnotePictureZoom {
    zoom_to_c(zoom_from_c(z).settled())
}

#[no_mangle]
pub extern "C" fn annote_picture_zoom_fitted(aspect: f64, in_box: AnnoteSize) -> AnnoteSize {
    size_to_c(PictureZoom::fitted(aspect, size_from_c(in_box)))
}

// MARK: swipe

#[no_mangle]
pub extern "C" fn annote_swipe_new() -> *mut AnnoteSwipeTracker {
    Box::into_raw(Box::new(AnnoteSwipeTracker { inner: SwipeTracker::new() }))
}

/// A separate copy of the tracker with the same gesture in hand.
#[no_mangle]
pub unsafe extern "C" fn annote_swipe_clone(t: *const AnnoteSwipeTracker) -> *mut AnnoteSwipeTracker {
    match t.as_ref() {
        Some(t) => Box::into_raw(Box::new(AnnoteSwipeTracker { inner: t.inner })),
        None => annote_swipe_new(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_swipe_free(t: *mut AnnoteSwipeTracker) {
    if !t.is_null() {
        drop(Box::from_raw(t));
    }
}

/// True when the gesture counted a step; the step (+1 or -1) is written to `out_step`.
#[no_mangle]
pub unsafe extern "C" fn annote_swipe_feed(
    t: *mut AnnoteSwipeTracker,
    dx: f64,
    dy: f64,
    time: f64,
    began: bool,
    momentum: bool,
    out_step: *mut i32,
) -> bool {
    let Some(t) = t.as_mut() else { return false };
    match t.inner.feed(dx, dy, time, began, momentum) {
        Some(step) => {
            if !out_step.is_null() {
                *out_step = step;
            }
            true
        }
        None => false,
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_swipe_is_sideways(t: *const AnnoteSwipeTracker) -> bool {
    t.as_ref().is_some_and(|t| t.inner.is_sideways())
}

#[no_mangle]
pub unsafe extern "C" fn annote_swipe_reset(t: *mut AnnoteSwipeTracker) {
    if let Some(t) = t.as_mut() {
        t.inner.reset();
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_swipe_equals(a: *const AnnoteSwipeTracker, b: *const AnnoteSwipeTracker) -> bool {
    match (a.as_ref(), b.as_ref()) {
        (Some(a), Some(b)) => a.inner == b.inner,
        _ => false,
    }
}

// MARK: title

/// `PictureTitle.clean`: a model's reply as one clean line.
#[no_mangle]
pub unsafe extern "C" fn annote_picture_title_clean(raw: *const c_char) -> AnnoteStr {
    AnnoteStr::from_string(pic::title::clean(req_cstr(raw)))
}

// MARK: image_import

/// PNG bytes for a file that holds a whole image, or empty bytes. Never writes to `path`.
#[no_mangle]
pub unsafe extern "C" fn annote_image_png_from_file(path: *const c_char) -> AnnoteBytes {
    bytes_out(image_import::png_from_file(Path::new(req_cstr(path))))
}

/// PNG bytes for image data that holds a whole image, or empty bytes.
#[no_mangle]
pub unsafe extern "C" fn annote_image_png_from_bytes(ptr: *const u8, len: usize) -> AnnoteBytes {
    bytes_out(image_import::png_from_bytes(byte_slice(ptr, len)))
}

/// The file name without its extension, for the item's title. An empty result is "Image".
#[no_mangle]
pub unsafe extern "C" fn annote_image_title_for_file_name(name: *const c_char) -> AnnoteStr {
    AnnoteStr::from_string(image_import::title_for_file_name(req_cstr(name)))
}

// MARK: background_library

unsafe fn library(folder: *const c_char) -> BackgroundLibrary {
    BackgroundLibrary::new(PathBuf::from(req_cstr(folder)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_background_is_valid(name: *const c_char) -> bool {
    BackgroundLibrary::is_valid(req_cstr(name))
}

/// The file for a name inside `folder`, or null when the name is not one of ours or the file is gone.
#[no_mangle]
pub unsafe extern "C" fn annote_background_path_for(folder: *const c_char, name: *const c_char) -> AnnoteStr {
    match library(folder).path_for(req_cstr(name)) {
        Some(p) => AnnoteStr::from_str_lossy(&p.to_string_lossy()),
        None => AnnoteStr::none(),
    }
}

/// Every added picture, oldest first, joined with `\n` (a valid name never has one). Empty string when there are none.
#[no_mangle]
pub unsafe extern "C" fn annote_background_names(folder: *const c_char) -> AnnoteStr {
    AnnoteStr::from_string(library(folder).names().join("\n"))
}

/// Writes already normalised PNG bytes as a new file (or finds the same bytes already there). 0 ok (`out_name` is the name),
/// 1 not an image, 2 could not write.
#[no_mangle]
pub unsafe extern "C" fn annote_background_add_png(folder: *const c_char, png_ptr: *const u8, png_len: usize, out_name: *mut AnnoteStr) -> i32 {
    match library(folder).add_png(byte_slice(png_ptr, png_len)) {
        Ok(name) => {
            if !out_name.is_null() {
                *out_name = AnnoteStr::from_string(name);
            }
            0
        }
        Err(AddError::NotAnImage) => 1,
        Err(AddError::CannotWrite) => 2,
    }
}

/// Deletes one added picture through `trash`. False when the name is not ours, the file is gone, or `trash` says no.
#[no_mangle]
pub unsafe extern "C" fn annote_background_remove(folder: *const c_char, name: *const c_char, trash: AnnoteBackgroundTrashFn, ctx: *mut c_void) -> bool {
    let Some(f) = trash else { return false };
    library(folder).remove(req_cstr(name), |p| {
        let c = CString::new(p.to_string_lossy().into_owned()).map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "invalid path"))?;
        if f(ctx, c.as_ptr()) {
            Ok(())
        } else {
            Err(io::Error::other("trash failed"))
        }
    })
}

/// PNG bytes for a picture file: whole image, frame 0, upright, long side at most 3000, never enlarged. Empty bytes when it is not one.
#[no_mangle]
pub unsafe extern "C" fn annote_background_normalised(path: *const c_char) -> AnnoteBytes {
    bytes_out(BackgroundLibrary::normalised(Path::new(req_cstr(path))))
}

// MARK: render

unsafe fn bitmap_from(ptr: *const u8, w: usize, h: usize) -> Option<Bitmap> {
    if ptr.is_null() || w == 0 || h == 0 {
        return None;
    }
    let len = w.checked_mul(h)?.checked_mul(4)?;
    Some(Bitmap { width: w, height: h, data: byte_slice(ptr, len).to_vec() })
}

/// `PictureRenderer.render`. Pixels are RGBA, 8 bits, premultiplied alpha, row-major, origin top left, no row padding.
/// `bg_ptr` is the added picture for an image background (null draws the plain ground). On success `out_rgba` holds `out_w * out_h * 4`
/// bytes, to be freed with `annote_free_bytes`. False when a bitmap is invalid or cannot be made.
#[no_mangle]
pub unsafe extern "C" fn annote_render_render(
    src_ptr: *const u8,
    src_w: usize,
    src_h: usize,
    true_size: AnnoteSize,
    style: *const AnnotePictureStyle,
    scale: f64,
    bg_ptr: *const u8,
    bg_w: usize,
    bg_h: usize,
    out_rgba: *mut AnnoteBytes,
    out_w: *mut usize,
    out_h: *mut usize,
) -> bool {
    let Some(src) = bitmap_from(src_ptr, src_w, src_h) else { return false };
    let bg = bitmap_from(bg_ptr, bg_w, bg_h);
    let Some(out) = render::render(&src, size_from_c(true_size), &style_from_c(style), scale, bg.as_ref()) else {
        return false;
    };
    if !out_w.is_null() {
        *out_w = out.width;
    }
    if !out_h.is_null() {
        *out_h = out.height;
    }
    if !out_rgba.is_null() {
        *out_rgba = AnnoteBytes::from_vec(out.data);
    }
    true
}
