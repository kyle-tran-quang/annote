//! Group A C ABI functions: words, note rules, Figma link, geometry, double tap, hotkey, hot corner, nudge, update, agent setup.
//!
//! Strings go in as NUL-terminated UTF-8 (`*const c_char`) and come out as `AnnoteStr` (null means none or error).
//! Lists and records come out as compact JSON text, built with `annote_core::json`. The declarations are in
//! `Sources/CAnnoteCore/include/annote_rules.h` and must match this file one to one.

use crate::{opt_cstr, req_cstr, AnnoteStr};
use annote_core::json::{self, Value};
use annote_core::{agent_setup, double_tap, figma_link, geometry, hot_corner, hotkey, note_rules, nudge, update, words};
use std::collections::HashMap;
use std::ffi::c_void;
use std::os::raw::c_char;
use std::sync::OnceLock;

// MARK: helpers

fn out(s: String) -> AnnoteStr {
    AnnoteStr::from_string(s)
}

fn out_opt(s: Option<String>) -> AnnoteStr {
    s.map(AnnoteStr::from_string).unwrap_or_else(AnnoteStr::none)
}

fn out_json(v: &Value) -> AnnoteStr {
    AnnoteStr::from_string(json::compact(v))
}

fn obj(pairs: Vec<(&str, Value)>) -> Value {
    Value::Object(pairs.into_iter().map(|(k, v)| (k.to_string(), v)).collect())
}

fn strings_value(v: Vec<String>) -> Value {
    Value::Array(v.into_iter().map(Value::Str).collect())
}

fn str_value(s: &str) -> Value {
    Value::Str(s.to_string())
}

/// A slice from a C pointer and a count. Empty when the pointer is null.
unsafe fn raw_slice<'a, T>(ptr: *const T, len: usize) -> &'a [T] {
    if ptr.is_null() || len == 0 {
        &[]
    } else {
        std::slice::from_raw_parts(ptr, len)
    }
}

// MARK: words

#[no_mangle]
pub unsafe extern "C" fn annote_words_saved_to(project: *const c_char) -> AnnoteStr {
    out(words::saved_to(req_cstr(project)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_corner_taken_row(action: *const c_char) -> AnnoteStr {
    out(words::corner_taken_row(req_cstr(action)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_no_note_list(ids: *const c_char) -> AnnoteStr {
    out(words::no_note_list(req_cstr(ids)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_corner_taken(corner: *const c_char, action: *const c_char) -> AnnoteStr {
    out(words::corner_taken(req_cstr(corner), req_cstr(action)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_hotkey_macos(what: *const c_char) -> AnnoteStr {
    out(words::hotkey_macos(req_cstr(what)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_guide_copied(agent: *const c_char) -> AnnoteStr {
    out(words::guide_copied(req_cstr(agent)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_about_available(version: *const c_char) -> AnnoteStr {
    out(words::about_available(req_cstr(version)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_about_ready(version: *const c_char) -> AnnoteStr {
    out(words::about_ready(req_cstr(version)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_nudge_line(ago: *const c_char) -> AnnoteStr {
    out(words::nudge_line(req_cstr(ago)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_linked_to(file: *const c_char) -> AnnoteStr {
    out(words::linked_to(req_cstr(file)))
}

fn words_problem(kind: i32, what: &str, code: i64) -> words::HotkeyProblem {
    match kind {
        0 => words::HotkeyProblem::NeedsModifier,
        1 => words::HotkeyProblem::MacOS(what.to_string()),
        2 => words::HotkeyProblem::Taken,
        _ => words::HotkeyProblem::Failed(code),
    }
}

/// `kind`: 0 needs a modifier, 1 macOS holds it (`what` names the action), 2 another app holds it, 3 registering failed (`code`).
#[no_mangle]
pub unsafe extern "C" fn annote_words_notice_cause(kind: i32, what: *const c_char, code: i64) -> AnnoteStr {
    out(words::notice_cause(&words_problem(kind, req_cstr(what), code)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_count(s: *const c_char) -> i64 {
    words::count(req_cstr(s)) as i64
}

fn named() -> &'static HashMap<&'static str, &'static str> {
    static NAMED: OnceLock<HashMap<&'static str, &'static str>> = OnceLock::new();
    NAMED.get_or_init(|| words::named_strings().into_iter().collect())
}

/// One fixed string by its snake_case name (`library.` before the Library ones). Null when the name is unknown.
#[no_mangle]
pub unsafe extern "C" fn annote_words_named(name: *const c_char) -> AnnoteStr {
    named().get(req_cstr(name)).map(|s| AnnoteStr::from_str_lossy(s)).unwrap_or_else(AnnoteStr::none)
}

fn budgets_value(v: Vec<words::Budget>) -> Value {
    Value::Array(
        v.into_iter()
            .map(|b| obj(vec![("state", str_value(b.state)), ("strings", strings_value(b.strings)), ("max", Value::Int(b.max as i64))]))
            .collect(),
    )
}

fn static_strings(v: &[&str]) -> Value {
    strings_value(v.iter().map(|s| s.to_string()).collect())
}

/// A list from `annote_core::words`, as JSON. `which`: budgets, settings_budgets, island_budgets, library_budgets (arrays of
/// `{state, strings, max}`), errors (array of `[name, text]`), every_string, settings_strings, island_strings, library_strings,
/// library_v2_strings, welcome_fixed, banned, ask_suggestions, ask_subject_suggestions (arrays of text) and spoken_keys (an object).
/// Null when `which` is unknown.
#[no_mangle]
pub unsafe extern "C" fn annote_words_list_json(which: *const c_char) -> AnnoteStr {
    let v = match req_cstr(which) {
        "budgets" => budgets_value(words::budgets()),
        "settings_budgets" => budgets_value(words::settings_budgets()),
        "island_budgets" => budgets_value(words::island_budgets()),
        "library_budgets" => budgets_value(words::library_budgets()),
        "errors" => Value::Array(words::errors().into_iter().map(|(n, t)| Value::Array(vec![str_value(n), Value::Str(t)])).collect()),
        "every_string" => strings_value(words::every_string()),
        "settings_strings" => strings_value(words::settings_strings()),
        "island_strings" => strings_value(words::island_strings()),
        "library_strings" => strings_value(words::library_strings()),
        "library_v2_strings" => strings_value(words::library_v2_strings()),
        "welcome_fixed" => strings_value(words::welcome_fixed()),
        "banned" => static_strings(&words::BANNED),
        "ask_suggestions" => static_strings(&words::library::ASK_SUGGESTIONS),
        "ask_subject_suggestions" => static_strings(&words::library::ASK_SUBJECT_SUGGESTIONS),
        "spoken_keys" => obj(words::SPOKEN_KEYS.iter().map(|(k, v)| (*k, str_value(v))).collect()),
        _ => return AnnoteStr::none(),
    };
    out_json(&v)
}

// MARK: words, Library

#[no_mangle]
pub extern "C" fn annote_words_library_item_count(n: i64) -> AnnoteStr {
    out(words::library::item_count(n))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_library_date_range(a: *const c_char, b: *const c_char) -> AnnoteStr {
    out(words::library::date_range(req_cstr(a), req_cstr(b)))
}

#[no_mangle]
pub extern "C" fn annote_words_library_deleted_number(id: i64) -> AnnoteStr {
    out(words::library::deleted_number(id))
}

#[no_mangle]
pub extern "C" fn annote_words_library_removed_number(id: i64) -> AnnoteStr {
    out(words::library::removed_number(id))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_library_removed_name(name: *const c_char) -> AnnoteStr {
    out(words::library::removed_name(req_cstr(name)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_library_opened_in(app: *const c_char) -> AnnoteStr {
    out(words::library::opened_in(req_cstr(app)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_library_deleted_project(name: *const c_char) -> AnnoteStr {
    out(words::library::deleted_project(req_cstr(name)))
}

#[no_mangle]
pub extern "C" fn annote_words_library_with_note_count(n: i64, of_total: i64) -> AnnoteStr {
    out(words::library::with_note_count(n, of_total))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_library_items_summary(n: i64, from: *const c_char, to: *const c_char) -> AnnoteStr {
    out(words::library::items_summary(n, req_cstr(from), req_cstr(to)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_library_delete_project_ask(name: *const c_char, n: i64) -> AnnoteStr {
    out(words::library::delete_project_ask(req_cstr(name), n))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_library_saves_will_go(name: *const c_char) -> AnnoteStr {
    out(words::library::saves_will_go(req_cstr(name)))
}

#[no_mangle]
pub extern "C" fn annote_words_library_asking_model(used: i64, total: i64) -> AnnoteStr {
    out(words::library::asking_model(used, total))
}

/// Null when it read everything and named no days. `days` may be null.
#[no_mangle]
pub unsafe extern "C" fn annote_words_library_ask_read(used: i64, of_total: i64, days: *const c_char) -> AnnoteStr {
    out_opt(words::library::ask_read(used, of_total, opt_cstr(days)))
}

/// Null when all of them went. `left` points at `left_len` item numbers.
#[no_mangle]
pub unsafe extern "C" fn annote_words_library_ask_read_chosen(used: i64, of_total: i64, left: *const i64, left_len: usize) -> AnnoteStr {
    out_opt(words::library::ask_read_chosen(used, of_total, raw_slice(left, left_len)))
}

#[no_mangle]
pub extern "C" fn annote_words_library_no_note_on(n: i64) -> AnnoteStr {
    out(words::library::no_note_on(n))
}

#[no_mangle]
pub extern "C" fn annote_words_library_ask_about(n: i64) -> AnnoteStr {
    out(words::library::ask_about(n))
}

#[no_mangle]
pub extern "C" fn annote_words_library_selected(n: i64) -> AnnoteStr {
    out(words::library::selected(n))
}

#[no_mangle]
pub extern "C" fn annote_words_library_more_items(n: i64) -> AnnoteStr {
    out(words::library::more_items(n))
}

#[no_mangle]
pub extern "C" fn annote_words_library_naming(done: i64, of_total: i64) -> AnnoteStr {
    out(words::library::naming(done, of_total))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_library_named_from_picture(name: *const c_char) -> AnnoteStr {
    out(words::library::named_from_picture(req_cstr(name)))
}

/// `days` may be null.
#[no_mangle]
pub unsafe extern "C" fn annote_words_library_nothing_saved(days: *const c_char) -> AnnoteStr {
    out(words::library::nothing_saved(opt_cstr(days)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_library_remove_ask(name: *const c_char) -> AnnoteStr {
    out(words::library::remove_ask(req_cstr(name)))
}

#[no_mangle]
pub extern "C" fn annote_words_library_percent_done(p: i64) -> AnnoteStr {
    out(words::library::percent_done(p))
}

#[no_mangle]
pub extern "C" fn annote_words_library_more_sources(n: i64) -> AnnoteStr {
    out(words::library::more_sources(n))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_library_source_spoken(id: i64, note: *const c_char, day: *const c_char) -> AnnoteStr {
    out(words::library::source_spoken(id, req_cstr(note), req_cstr(day)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_words_library_move_ask_folder(folder: *const c_char) -> AnnoteStr {
    out(words::library::move_ask_folder(req_cstr(folder)))
}

// MARK: note rules

/// `name`: idle_seconds, hover_rearm_seconds, corner_dwell, corner_cooldown, typing_window, toast_seconds, error_seconds,
/// undo_seconds, reveal_dwell, reveal_hide_delay. 0 when unknown.
#[no_mangle]
pub unsafe extern "C" fn annote_note_rules_constant(name: *const c_char) -> f64 {
    match req_cstr(name) {
        "idle_seconds" => note_rules::IDLE_SECONDS,
        "hover_rearm_seconds" => note_rules::HOVER_REARM_SECONDS,
        "corner_dwell" => note_rules::CORNER_DWELL,
        "corner_cooldown" => note_rules::CORNER_COOLDOWN,
        "typing_window" => note_rules::TYPING_WINDOW,
        "toast_seconds" => note_rules::TOAST_SECONDS,
        "error_seconds" => note_rules::ERROR_SECONDS,
        "undo_seconds" => note_rules::UNDO_SECONDS,
        "reveal_dwell" => note_rules::REVEAL_DWELL,
        "reveal_hide_delay" => note_rules::REVEAL_HIDE_DELAY,
        _ => 0.0,
    }
}

/// `mode`: 0 save, 1 skip, 2 idle. Null means "leave the note as it is".
#[no_mangle]
pub unsafe extern "C" fn annote_note_rules_note_to_store(mode: i32, draft: *const c_char) -> AnnoteStr {
    let mode = match mode {
        0 => note_rules::CloseMode::Save,
        1 => note_rules::CloseMode::Skip,
        _ => note_rules::CloseMode::Idle,
    };
    out_opt(note_rules::note_to_store(mode, req_cstr(draft)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_note_rules_should_idle_close(draft: *const c_char, pointer_inside: bool) -> bool {
    note_rules::should_idle_close(req_cstr(draft), pointer_inside)
}

#[no_mangle]
pub extern "C" fn annote_note_rules_corner_takes_keyboard(seconds_since_key: f64) -> bool {
    note_rules::corner_takes_keyboard(seconds_since_key)
}

// MARK: Figma link

/// `{"fileKey","fileName","nodeID","url"}`, or null when the text is not a Figma frame link.
#[no_mangle]
pub unsafe extern "C" fn annote_figma_link_parse(raw: *const c_char) -> AnnoteStr {
    match figma_link::parse(req_cstr(raw)) {
        Some(l) => out_json(&obj(vec![
            ("fileKey", Value::Str(l.file_key)),
            ("fileName", Value::Str(l.file_name)),
            ("nodeID", Value::Str(l.node_id)),
            ("url", Value::Str(l.url)),
        ])),
        None => AnnoteStr::none(),
    }
}

// MARK: geometry

#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnoteGeoPoint {
    pub x: f64,
    pub y: f64,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnoteGeoRect {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
}

/// A window without its strings. The app and the title stay in Swift, and `annote_geometry_top_window` answers an index.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnoteGeoWindow {
    pub id: u32,
    pub pid: i32,
    pub layer: i64,
    pub alpha: f64,
    pub frame: AnnoteGeoRect,
}

fn point_in(p: AnnoteGeoPoint) -> geometry::Point {
    geometry::Point::new(p.x, p.y)
}

fn point_out(p: geometry::Point) -> AnnoteGeoPoint {
    AnnoteGeoPoint { x: p.x, y: p.y }
}

fn rect_in(r: AnnoteGeoRect) -> geometry::Rect {
    geometry::Rect::new(r.x, r.y, r.w, r.h)
}

fn rect_out(r: geometry::Rect) -> AnnoteGeoRect {
    AnnoteGeoRect { x: r.x, y: r.y, w: r.w, h: r.h }
}

#[no_mangle]
pub extern "C" fn annote_geometry_notch_width(screen_width: f64, left: f64, right: f64) -> f64 {
    geometry::notch_width(screen_width, left, right)
}

#[no_mangle]
pub extern "C" fn annote_geometry_from_cocoa(p: AnnoteGeoPoint, primary_height: f64) -> AnnoteGeoPoint {
    point_out(geometry::from_cocoa(point_in(p), primary_height))
}

#[no_mangle]
pub extern "C" fn annote_geometry_to_cocoa(r: AnnoteGeoRect, primary_height: f64) -> AnnoteGeoRect {
    rect_out(geometry::to_cocoa(rect_in(r), primary_height))
}

/// The index in `windows` (front to back) of the window under `p`, or -1.
#[no_mangle]
pub unsafe extern "C" fn annote_geometry_top_window(p: AnnoteGeoPoint, windows: *const AnnoteGeoWindow, len: usize, excluding_pid: i32) -> i64 {
    let list: Vec<geometry::WindowInfo> = raw_slice(windows, len)
        .iter()
        .map(|w| geometry::WindowInfo {
            id: w.id,
            pid: w.pid,
            app: String::new(),
            title: String::new(),
            frame: rect_in(w.frame),
            layer: w.layer,
            alpha: w.alpha,
        })
        .collect();
    match geometry::top_window(point_in(p), &list, excluding_pid) {
        Some(found) => list.iter().position(|w| std::ptr::eq(w, found)).map_or(-1, |i| i as i64),
        None => -1,
    }
}

#[no_mangle]
pub extern "C" fn annote_geometry_is_drag(a: AnnoteGeoPoint, b: AnnoteGeoPoint, threshold: f64) -> bool {
    geometry::is_drag_with(point_in(a), point_in(b), threshold)
}

#[no_mangle]
pub extern "C" fn annote_geometry_selection_rect(a: AnnoteGeoPoint, b: AnnoteGeoPoint) -> AnnoteGeoRect {
    rect_out(geometry::selection_rect(point_in(a), point_in(b)))
}

#[no_mangle]
pub extern "C" fn annote_geometry_size_text(r: AnnoteGeoRect) -> AnnoteStr {
    out(geometry::size_text(rect_in(r)))
}

/// `name`: zone_width, zone_height, margin. 0 when unknown.
#[no_mangle]
pub unsafe extern "C" fn annote_geometry_reveal_constant(name: *const c_char) -> f64 {
    match req_cstr(name) {
        "zone_width" => geometry::REVEAL_ZONE_WIDTH,
        "zone_height" => geometry::REVEAL_ZONE_HEIGHT,
        "margin" => geometry::REVEAL_MARGIN,
        _ => 0.0,
    }
}

#[no_mangle]
pub extern "C" fn annote_geometry_reveal_zone(screen: AnnoteGeoRect) -> AnnoteGeoRect {
    rect_out(geometry::reveal_zone(rect_in(screen)))
}

#[no_mangle]
pub extern "C" fn annote_geometry_reveal_keep(screen: AnnoteGeoRect, panel: AnnoteGeoRect) -> AnnoteGeoRect {
    rect_out(geometry::reveal_keep(rect_in(screen), rect_in(panel)))
}

/// 0 top left, 1 top right, 2 bottom left, 3 bottom right, -1 none.
#[no_mangle]
pub unsafe extern "C" fn annote_geometry_corner_at(p: AnnoteGeoPoint, frames: *const AnnoteGeoRect, len: usize, inset: f64) -> i32 {
    let list: Vec<geometry::Rect> = raw_slice(frames, len).iter().map(|r| rect_in(*r)).collect();
    match geometry::corner_at(point_in(p), &list, inset) {
        Some(geometry::Corner::Tl) => 0,
        Some(geometry::Corner::Tr) => 1,
        Some(geometry::Corner::Bl) => 2,
        Some(geometry::Corner::Br) => 3,
        None => -1,
    }
}

// MARK: double tap (an opaque handle, one per detector)

type DoubleTapHandle = *mut c_void;

fn double_tap_box(d: double_tap::DoubleTapDetector) -> DoubleTapHandle {
    Box::into_raw(Box::new(d)) as DoubleTapHandle
}

#[no_mangle]
pub extern "C" fn annote_double_tap_new(has_target: bool, target: u32) -> DoubleTapHandle {
    double_tap_box(double_tap::DoubleTapDetector::new(has_target.then_some(target)))
}

/// Safety: `h` came from `annote_double_tap_new` or `annote_double_tap_clone` and is not used again.
#[no_mangle]
pub unsafe extern "C" fn annote_double_tap_free(h: DoubleTapHandle) {
    if !h.is_null() {
        drop(Box::from_raw(h as *mut double_tap::DoubleTapDetector));
    }
}

/// A copy with the same target and phase, so a Swift value can be copied.
#[no_mangle]
pub unsafe extern "C" fn annote_double_tap_clone(h: DoubleTapHandle) -> DoubleTapHandle {
    if h.is_null() {
        return std::ptr::null_mut();
    }
    double_tap_box((*(h as *const double_tap::DoubleTapDetector)).clone())
}

/// The modifier tapped twice, or -1.
#[no_mangle]
pub unsafe extern "C" fn annote_double_tap_feed(h: DoubleTapHandle, time: f64, held: u32, activity: i64) -> i64 {
    if h.is_null() {
        return -1;
    }
    (*(h as *mut double_tap::DoubleTapDetector)).feed(time, held, activity).map_or(-1, i64::from)
}

#[no_mangle]
pub unsafe extern "C" fn annote_double_tap_reset(h: DoubleTapHandle) {
    if !h.is_null() {
        (*(h as *mut double_tap::DoubleTapDetector)).reset();
    }
}

/// The modifier to watch, or -1 for all four.
#[no_mangle]
pub unsafe extern "C" fn annote_double_tap_target(h: DoubleTapHandle) -> i64 {
    if h.is_null() {
        return -1;
    }
    (*(h as *const double_tap::DoubleTapDetector)).target.map_or(-1, i64::from)
}

#[no_mangle]
pub unsafe extern "C" fn annote_double_tap_set_target(h: DoubleTapHandle, has_target: bool, target: u32) {
    if !h.is_null() {
        (*(h as *mut double_tap::DoubleTapDetector)).target = has_target.then_some(target);
    }
}

#[no_mangle]
pub extern "C" fn annote_double_tap_max_hold() -> f64 {
    double_tap::MAX_HOLD
}

#[no_mangle]
pub extern "C" fn annote_double_tap_gap() -> f64 {
    double_tap::GAP
}

#[no_mangle]
pub extern "C" fn annote_double_tap_all() -> u32 {
    double_tap::ALL
}

// MARK: hotkey

fn hotkey_from(key_code: u32, modifiers: u32, key: &str, double_tap: bool) -> hotkey::Hotkey {
    hotkey::Hotkey { key_code, modifiers, key: key.to_string(), double_tap }
}

/// `name`: cmd, shift, option, control, space_key_code (Carbon bits and key code), shift_flag, control_flag, option_flag, cmd_flag
/// (NSEvent bits). 0 when unknown.
#[no_mangle]
pub unsafe extern "C" fn annote_hotkey_constant(name: *const c_char) -> u32 {
    match req_cstr(name) {
        "cmd" => hotkey::CMD,
        "shift" => hotkey::SHIFT,
        "option" => hotkey::OPTION,
        "control" => hotkey::CONTROL,
        "space_key_code" => hotkey::SPACE_KEY_CODE,
        "shift_flag" => hotkey::SystemShortcuts::SHIFT_FLAG,
        "control_flag" => hotkey::SystemShortcuts::CONTROL_FLAG,
        "option_flag" => hotkey::SystemShortcuts::OPTION_FLAG,
        "cmd_flag" => hotkey::SystemShortcuts::CMD_FLAG,
        _ => 0,
    }
}

/// The symbol a modifier is drawn as when it is one of the four that can be tapped twice, otherwise null.
#[no_mangle]
pub extern "C" fn annote_hotkey_double_tap_symbol(modifier: u32) -> AnnoteStr {
    out_opt(hotkey::Hotkey::double_tap(modifier).map(|h| h.key))
}

#[no_mangle]
pub unsafe extern "C" fn annote_hotkey_caps_json(key_code: u32, modifiers: u32, key: *const c_char, double_tap: bool) -> AnnoteStr {
    out_json(&strings_value(hotkey_from(key_code, modifiers, req_cstr(key), double_tap).caps()))
}

#[no_mangle]
pub unsafe extern "C" fn annote_hotkey_display(key_code: u32, modifiers: u32, key: *const c_char, double_tap: bool) -> AnnoteStr {
    out(hotkey_from(key_code, modifiers, req_cstr(key), double_tap).display())
}

/// Null when the key has no name of its own.
#[no_mangle]
pub extern "C" fn annote_hotkey_special_key_name(key_code: u32) -> AnnoteStr {
    out_opt(hotkey::Hotkey::special_key_name(key_code).map(String::from))
}

#[no_mangle]
pub extern "C" fn annote_hotkey_is_function_key(key_code: u32) -> bool {
    hotkey::Hotkey::is_function_key(key_code)
}

#[no_mangle]
pub extern "C" fn annote_hotkey_carbon_from_flags(raw: u64) -> u32 {
    hotkey::Hotkey::carbon_from_flags(raw)
}

fn shortcuts_value(list: &[hotkey::SystemShortcut]) -> Value {
    Value::Array(
        list.iter()
            .map(|s| {
                obj(vec![
                    ("id", Value::Int(s.id)),
                    ("keyCode", Value::Int(i64::from(s.key_code))),
                    ("flags", Value::Int(i64::from(s.flags))),
                    ("name", str_value(&s.name)),
                ])
            })
            .collect(),
    )
}

/// `[{"id","keyCode","flags","name"}]`. An entry that is not that shape is dropped.
fn shortcuts_from_json(text: &str) -> Vec<hotkey::SystemShortcut> {
    let Some(Value::Array(items)) = json::parse(text) else { return Vec::new() };
    items
        .iter()
        .filter_map(|v| {
            let o = v.as_object()?;
            Some(hotkey::SystemShortcut {
                id: o.get("id")?.as_int()?,
                key_code: u32::try_from(o.get("keyCode")?.as_int()?).ok()?,
                flags: u32::try_from(o.get("flags")?.as_int()?).ok()?,
                name: o.get("name")?.as_str()?.to_string(),
            })
        })
        .collect()
}

/// `plist` is the value of `AppleSymbolicHotKeys` as JSON. Answers the shortcuts macOS has on, sorted by id, as
/// `[{"id","keyCode","flags","name"}]`.
#[no_mangle]
pub unsafe extern "C" fn annote_system_shortcuts_parse(plist: *const c_char) -> AnnoteStr {
    let list = match json::parse(req_cstr(plist)) {
        Some(Value::Object(o)) => hotkey::SystemShortcuts::parse(&o),
        _ => Vec::new(),
    };
    out_json(&shortcuts_value(&list))
}

/// The index in `shortcuts` (the JSON `annote_system_shortcuts_parse` answers) of the one that clashes with the hotkey, or -1.
#[no_mangle]
pub unsafe extern "C" fn annote_system_shortcuts_conflict(key_code: u32, modifiers: u32, shortcuts: *const c_char) -> i64 {
    let list = shortcuts_from_json(req_cstr(shortcuts));
    let h = hotkey_from(key_code, modifiers, "", false);
    match hotkey::SystemShortcuts::conflict(&h, &list) {
        Some(found) => list.iter().position(|s| std::ptr::eq(s, found)).map_or(-1, |i| i as i64),
        None => -1,
    }
}

fn hotkey_problem(kind: i32, what: &str, code: i64) -> hotkey::HotkeyProblem {
    match kind {
        0 => hotkey::HotkeyProblem::NeedsModifier,
        1 => hotkey::HotkeyProblem::MacOs(what.to_string()),
        2 => hotkey::HotkeyProblem::Taken,
        _ => hotkey::HotkeyProblem::Failed(code),
    }
}

fn problem_value(p: &hotkey::HotkeyProblem) -> Value {
    let (kind, what, code) = match p {
        hotkey::HotkeyProblem::NeedsModifier => (0, String::new(), 0),
        hotkey::HotkeyProblem::MacOs(w) => (1, w.clone(), 0),
        hotkey::HotkeyProblem::Taken => (2, String::new(), 0),
        hotkey::HotkeyProblem::Failed(c) => (3, String::new(), *c),
    };
    obj(vec![("kind", Value::Int(kind)), ("what", Value::Str(what)), ("code", Value::Int(code))])
}

/// `{"kind","what","code"}` for the problem with the shortcut, or null when it is fine. `kind` is 0 needs a modifier, 1 macOS holds it,
/// 2 another app holds it, 3 registering failed. `shortcuts` is what `annote_system_shortcuts_parse` answered.
#[no_mangle]
pub unsafe extern "C" fn annote_hotkey_validate(key_code: u32, modifiers: u32, key: *const c_char, double_tap: bool, shortcuts: *const c_char) -> AnnoteStr {
    let h = hotkey_from(key_code, modifiers, req_cstr(key), double_tap);
    match hotkey::validate(&h, &shortcuts_from_json(req_cstr(shortcuts))) {
        Some(p) => out_json(&problem_value(&p)),
        None => AnnoteStr::none(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_hotkey_problem_message(kind: i32, what: *const c_char, code: i64) -> AnnoteStr {
    out(hotkey_problem(kind, req_cstr(what), code).message())
}

#[no_mangle]
pub unsafe extern "C" fn annote_hotkey_problem_key(kind: i32, what: *const c_char, code: i64) -> AnnoteStr {
    out(hotkey_problem(kind, req_cstr(what), code).key())
}

#[no_mangle]
pub extern "C" fn annote_settings_page_keyboard_pane() -> AnnoteStr {
    AnnoteStr::from_str_lossy(hotkey::SystemSettingsPage::KEYBOARD_PANE)
}

#[no_mangle]
pub unsafe extern "C" fn annote_settings_page_section(action: *const c_char) -> AnnoteStr {
    AnnoteStr::from_str_lossy(hotkey::SystemSettingsPage::section(req_cstr(action)))
}

/// Null when the problem has no page.
#[no_mangle]
pub unsafe extern "C" fn annote_settings_page_link(kind: i32, what: *const c_char, code: i64) -> AnnoteStr {
    out_opt(hotkey::SystemSettingsPage::link(&hotkey_problem(kind, req_cstr(what), code)))
}

#[no_mangle]
pub extern "C" fn annote_settings_page_fallback() -> AnnoteStr {
    out(hotkey::SystemSettingsPage::fallback())
}

// MARK: hot corner

fn corner_from(index: i32) -> Option<hot_corner::Corner> {
    usize::try_from(index).ok().and_then(|i| hot_corner::Corner::ALL.get(i).copied())
}

/// `corner`: 0 top left, 1 top right, 2 bottom left, 3 bottom right.
#[no_mangle]
pub extern "C" fn annote_hot_corner_title(corner: i32) -> AnnoteStr {
    out_opt(corner_from(corner).map(|c| c.title().to_string()))
}

/// What macOS runs from this corner, or null when it leaves the corner free. `value` is the `com.apple.dock` number, when it is set.
#[no_mangle]
pub extern "C" fn annote_hot_corner_action(corner: i32, has_value: bool, value: i64) -> AnnoteStr {
    match corner_from(corner) {
        Some(c) => out_opt(hot_corner::status(c, has_value.then_some(value)).mac_action),
        None => AnnoteStr::none(),
    }
}

// MARK: nudge

#[repr(C)]
pub struct AnnoteNudgeState {
    pub has_day: bool,
    pub day: i64,
    pub active_since_save: i64,
    pub active_since_nudge: i64,
    pub shown_today: i64,
    pub has_last_dismissed_day: bool,
    pub last_dismissed_day: i64,
    pub streak: i64,
    pub has_quiet_until: bool,
    pub quiet_until: i64,
    pub has_seen_save: bool,
    pub seen_save: i64,
}

fn state_in(s: &AnnoteNudgeState) -> nudge::State {
    nudge::State {
        day: s.has_day.then_some(s.day),
        active_since_save: s.active_since_save,
        active_since_nudge: s.active_since_nudge,
        shown_today: s.shown_today,
        last_dismissed_day: s.has_last_dismissed_day.then_some(s.last_dismissed_day),
        streak: s.streak,
        quiet_until: s.has_quiet_until.then_some(s.quiet_until),
        seen_save: s.has_seen_save.then_some(s.seen_save),
    }
}

fn state_out(out: &mut AnnoteNudgeState, s: &nudge::State) {
    out.has_day = s.day.is_some();
    out.day = s.day.unwrap_or(0);
    out.active_since_save = s.active_since_save;
    out.active_since_nudge = s.active_since_nudge;
    out.shown_today = s.shown_today;
    out.has_last_dismissed_day = s.last_dismissed_day.is_some();
    out.last_dismissed_day = s.last_dismissed_day.unwrap_or(0);
    out.streak = s.streak;
    out.has_quiet_until = s.quiet_until.is_some();
    out.quiet_until = s.quiet_until.unwrap_or(0);
    out.has_seen_save = s.seen_save.is_some();
    out.seen_save = s.seen_save.unwrap_or(0);
}

/// `name`: after_minutes, per_day, quiet_days. 0 when unknown.
#[no_mangle]
pub unsafe extern "C" fn annote_nudge_constant(name: *const c_char) -> i64 {
    match req_cstr(name) {
        "after_minutes" => nudge::AFTER_MINUTES,
        "per_day" => nudge::PER_DAY,
        "quiet_days" => nudge::QUIET_DAYS,
        _ => 0,
    }
}

/// `name`: active_within, pause_for (seconds). 0 when unknown.
#[no_mangle]
pub unsafe extern "C" fn annote_nudge_constant_seconds(name: *const c_char) -> f64 {
    match req_cstr(name) {
        "active_within" => nudge::ACTIVE_WITHIN,
        "pause_for" => nudge::PAUSE_FOR,
        _ => 0.0,
    }
}

/// One minute passed. Dates are whole seconds since 1970 and `offset` is the local UTC offset in seconds.
/// Answers the minutes to say when the nudge should show now, otherwise -1. Changes `state`.
#[no_mangle]
pub unsafe extern "C" fn annote_nudge_tick(
    state: *mut AnnoteNudgeState,
    now: i64,
    idle: f64,
    since_key: f64,
    has_last_save: bool,
    last_save: i64,
    ready: bool,
    offset: i64,
) -> i64 {
    let Some(state) = state.as_mut() else { return -1 };
    let mut s = state_in(state);
    let shown = nudge::tick(&mut s, now, idle, since_key, has_last_save.then_some(last_save), ready, offset);
    state_out(state, &s);
    shown.unwrap_or(-1)
}

#[no_mangle]
pub unsafe extern "C" fn annote_nudge_dismiss(state: *mut AnnoteNudgeState, now: i64, offset: i64) {
    let Some(state) = state.as_mut() else { return };
    let mut s = state_in(state);
    nudge::dismiss(&mut s, now, offset);
    state_out(state, &s);
}

#[no_mangle]
pub extern "C" fn annote_nudge_ago(minutes: i64) -> AnnoteStr {
    out(nudge::ago(minutes))
}

// MARK: update

/// `{"parts":[..],"text":".."}`, or null when the text is not a version.
#[no_mangle]
pub unsafe extern "C" fn annote_app_version_parse(text: *const c_char) -> AnnoteStr {
    match update::AppVersion::parse(req_cstr(text)) {
        Some(v) => out_json(&obj(vec![("parts", Value::Array(v.parts.iter().map(|p| Value::Int(*p)).collect())), ("text", Value::Str(v.text()))])),
        None => AnnoteStr::none(),
    }
}

/// -1, 0 or 1. Both texts are what `annote_app_version_parse` answered for `text`. A text that is not a version counts as 0.
#[no_mangle]
pub unsafe extern "C" fn annote_app_version_compare(a: *const c_char, b: *const c_char) -> i32 {
    let zero = || update::AppVersion { parts: vec![0] };
    let a = update::AppVersion::parse(req_cstr(a)).unwrap_or_else(zero);
    let b = update::AppVersion::parse(req_cstr(b)).unwrap_or_else(zero);
    a.cmp(&b) as i32
}

/// `name`: owner, repo, releases_page, latest_url. Null when unknown.
#[no_mangle]
pub unsafe extern "C" fn annote_update_const(name: *const c_char) -> AnnoteStr {
    match req_cstr(name) {
        "owner" => AnnoteStr::from_str_lossy(update::OWNER),
        "repo" => AnnoteStr::from_str_lossy(update::REPO),
        "releases_page" => AnnoteStr::from_str_lossy(update::RELEASES_PAGE),
        "latest_url" => AnnoteStr::from_str_lossy(update::LATEST_URL),
        _ => AnnoteStr::none(),
    }
}

/// The answer to GitHub's latest-release JSON as `{"kind":"upToDate"|"failed"}` or
/// `{"kind":"available","version","page","package":{"url","bytes","sha256"}|null}`.
#[no_mangle]
pub unsafe extern "C" fn annote_update_result(current: *const c_char, body: *const c_char) -> AnnoteStr {
    let v = match update::result(req_cstr(current), req_cstr(body)) {
        update::UpdateResult::UpToDate => obj(vec![("kind", str_value("upToDate"))]),
        update::UpdateResult::Failed => obj(vec![("kind", str_value("failed"))]),
        update::UpdateResult::Available { version, page, package } => obj(vec![
            ("kind", str_value("available")),
            ("version", Value::Str(version)),
            ("page", Value::Str(page)),
            (
                "package",
                match package {
                    Some(p) => obj(vec![("url", Value::Str(p.url)), ("bytes", Value::Int(p.bytes)), ("sha256", Value::Str(p.sha256))]),
                    None => Value::Null,
                },
            ),
        ]),
    };
    out_json(&v)
}

// MARK: agent setup

/// `name`: remote_url, after_paste. Null when unknown.
#[no_mangle]
pub unsafe extern "C" fn annote_agent_setup_const(name: *const c_char) -> AnnoteStr {
    match req_cstr(name) {
        "remote_url" => AnnoteStr::from_str_lossy(agent_setup::REMOTE_URL),
        "after_paste" => AnnoteStr::from_str_lossy(agent_setup::AFTER_PASTE),
        _ => AnnoteStr::none(),
    }
}

/// `[{"name","text","whereToPaste"}]`, `whereToPaste` null when the source names none.
#[no_mangle]
pub extern "C" fn annote_agent_setup_entries_json() -> AnnoteStr {
    out_json(&Value::Array(
        agent_setup::ENTRIES
            .iter()
            .map(|e| {
                obj(vec![
                    ("name", str_value(e.name)),
                    ("text", str_value(e.text)),
                    ("whereToPaste", e.where_to_paste.map_or(Value::Null, str_value)),
                ])
            })
            .collect(),
    ))
}

#[no_mangle]
pub extern "C" fn annote_agent_setup_custom_agents_json() -> AnnoteStr {
    out_json(&static_strings(&agent_setup::custom::AGENTS))
}

#[no_mangle]
pub unsafe extern "C" fn annote_agent_setup_clean_name(raw: *const c_char) -> AnnoteStr {
    out_opt(agent_setup::custom::clean_name(req_cstr(raw)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_agent_setup_clean_url(raw: *const c_char) -> AnnoteStr {
    out_opt(agent_setup::custom::clean_url(req_cstr(raw)))
}

/// Null when the name or address is refused or the agent has no documented shape.
#[no_mangle]
pub unsafe extern "C" fn annote_agent_setup_custom_text(agent: *const c_char, name: *const c_char, url: *const c_char) -> AnnoteStr {
    out_opt(agent_setup::custom::text(req_cstr(agent), req_cstr(name), req_cstr(url)))
}
