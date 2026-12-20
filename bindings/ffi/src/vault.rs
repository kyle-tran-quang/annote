//! Group B C ABI functions: item, item_file, vault, comment, summary, story, story_rows, themes, item_relations, theme_canvas.
//!
//! Strings go in as NUL-terminated UTF-8 (`*const c_char`) and come out as `AnnoteStr` (null means none or error).
//! Complex structs and arrays are exchanged as compact JSON text built/parsed with `annote_core::json`.
//! The declarations are in `Sources/CAnnoteCore/include/annote_vault.h` and must match this file one to one.

use crate::{byte_slice, opt_cstr, req_cstr, AnnoteStr};
use annote_core::item::{Item, Kind, Project, Props};
use annote_core::item_relations::ItemRelations;
use annote_core::json::{self, Value};
use annote_core::story::{Story, StoryEntry};
use annote_core::story_rows::StoryRowId;
use annote_core::summary::{Digest, WeekId};
use annote_core::theme_canvas::{self, CanvasTheme, CanvasView, Point, Rect, Size, ThemeCanvasLayout};
use annote_core::themes::{self, LibraryTheme};
use annote_core::vault::{self, Vault};
use annote_core::{comment, item_file, story, text};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::ffi::{c_void, CStr, CString};
use std::io::{self, ErrorKind};
use std::os::raw::c_char;
use std::path::PathBuf;

// MARK: C structs

#[repr(C)]
pub struct AnnoteWeekId {
    pub year: i64,
    pub week: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnotePoint {
    pub x: f64,
    pub y: f64,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnoteSize {
    pub width: f64,
    pub height: f64,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnoteRect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct AnnoteCanvasView {
    pub scale: f64,
    pub offset_x: f64,
    pub offset_y: f64,
}

impl From<Point> for AnnotePoint {
    fn from(p: Point) -> Self {
        Self { x: p.x, y: p.y }
    }
}
impl From<AnnotePoint> for Point {
    fn from(p: AnnotePoint) -> Self {
        Self { x: p.x, y: p.y }
    }
}
impl From<Size> for AnnoteSize {
    fn from(s: Size) -> Self {
        Self { width: s.width, height: s.height }
    }
}
impl From<AnnoteSize> for Size {
    fn from(s: AnnoteSize) -> Self {
        Self { width: s.width, height: s.height }
    }
}
impl From<Rect> for AnnoteRect {
    fn from(r: Rect) -> Self {
        Self { x: r.x, y: r.y, width: r.width, height: r.height }
    }
}
impl From<AnnoteRect> for Rect {
    fn from(r: AnnoteRect) -> Self {
        Self { x: r.x, y: r.y, width: r.width, height: r.height }
    }
}
impl From<CanvasView> for AnnoteCanvasView {
    fn from(v: CanvasView) -> Self {
        Self { scale: v.scale, offset_x: v.offset.x, offset_y: v.offset.y }
    }
}
impl From<AnnoteCanvasView> for CanvasView {
    fn from(v: AnnoteCanvasView) -> Self {
        Self { scale: v.scale, offset: Point { x: v.offset_x, y: v.offset_y } }
    }
}

pub type AnnoteTrasherFn =
    Option<unsafe extern "C" fn(ctx: *mut c_void, path: *const c_char, out_trashed: *mut AnnoteStr, out_err: *mut AnnoteStr) -> bool>;

// MARK: JSON helpers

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

unsafe fn raw_slice<'a, T>(ptr: *const T, len: usize) -> &'a [T] {
    if ptr.is_null() || len == 0 {
        &[]
    } else {
        std::slice::from_raw_parts(ptr, len)
    }
}

fn props_to_json(p: &Props) -> Value {
    let mut o = BTreeMap::new();
    let mut put = |k: &str, v: &Option<String>| {
        if let Some(s) = v {
            o.insert(k.to_string(), Value::Str(s.clone()));
        }
    };
    put("link", &p.link);
    put("file", &p.file);
    put("repo", &p.repo);
    put("branch", &p.branch);
    put("site", &p.site);
    put("quote", &p.quote);
    put("app", &p.app);
    put("window", &p.window);
    put("size", &p.size);
    put("dropped", &p.dropped);
    if let Some(f) = &p.files {
        o.insert("files".into(), Value::Array(f.iter().map(|s| Value::Str(s.clone())).collect()));
    }
    Value::Object(o)
}

fn props_from_json(v: &Value) -> Props {
    let Some(o) = v.as_object() else { return Props::default() };
    let text_of = |k: &str| o.get(k).and_then(Value::as_str).map(String::from);
    let files = match o.get("files") {
        Some(Value::Array(a)) => Some(a.iter().filter_map(|x| x.as_str().map(String::from)).collect()),
        _ => None,
    };
    Props {
        link: text_of("link"),
        file: text_of("file"),
        repo: text_of("repo"),
        branch: text_of("branch"),
        files,
        site: text_of("site"),
        quote: text_of("quote"),
        app: text_of("app"),
        window: text_of("window"),
        size: text_of("size"),
        dropped: text_of("dropped"),
    }
}

fn item_to_json(i: &Item) -> Value {
    let mut o = BTreeMap::new();
    o.insert("id".into(), Value::Int(i.id));
    o.insert("kind".into(), Value::Str(i.kind.as_str().into()));
    o.insert("title".into(), Value::Str(i.title.clone()));
    o.insert("created".into(), Value::Int(i.created));
    o.insert("note".into(), Value::Str(i.note.clone()));
    o.insert("props".into(), props_to_json(&i.props));
    if let Some(img) = &i.image {
        o.insert("image".into(), Value::Str(img.clone()));
    }
    o.insert("project".into(), Value::Str(i.project.clone()));
    o.insert("fileName".into(), Value::Str(i.file_name.clone()));
    o.insert("starred".into(), Value::Bool(i.starred));
    if let Some(ed) = &i.edited {
        o.insert("edited".into(), Value::Str(ed.clone()));
    }
    Value::Object(o)
}

fn item_from_json(v: &Value) -> Option<Item> {
    let o = v.as_object()?;
    let id = o.get("id")?.as_int()?;
    let kind = Kind::parse(o.get("kind")?.as_str()?)?;
    let title = o.get("title").and_then(Value::as_str).unwrap_or("").to_string();
    let created = o.get("created")?.as_int()?;
    let note = o.get("note").and_then(Value::as_str).unwrap_or("").to_string();
    let props = o.get("props").map(props_from_json).unwrap_or_default();
    let image = o.get("image").and_then(Value::as_str).map(String::from);
    let project = o.get("project").and_then(Value::as_str).unwrap_or("").to_string();
    let file_name = o.get("fileName").and_then(Value::as_str).unwrap_or("").to_string();
    let starred = o.get("starred").and_then(Value::as_bool).unwrap_or(false);
    let edited = o.get("edited").and_then(Value::as_str).map(String::from);
    Some(Item { id, kind, title, created, note, props, image, project, file_name, starred, edited })
}

fn items_from_json_str(s: &str) -> Option<Vec<Item>> {
    match json::parse(s)? {
        Value::Array(a) => Some(a.iter().filter_map(item_from_json).collect()),
        _ => None,
    }
}

fn project_to_json(p: &Project) -> Value {
    let mut o = BTreeMap::new();
    o.insert("id".into(), Value::Str(p.id.clone()));
    o.insert("name".into(), Value::Str(p.name.clone()));
    o.insert("about".into(), Value::Str(p.about.clone()));
    if let Some(c) = &p.cover {
        o.insert("cover".into(), Value::Str(c.clone()));
    }
    let h: BTreeMap<String, Value> = p.timeline_headings.iter().map(|(k, v)| (k.clone(), Value::Str(v.clone()))).collect();
    o.insert("timelineHeadings".into(), Value::Object(h));
    Value::Object(o)
}

fn project_from_json(v: &Value) -> Option<Project> {
    let o = v.as_object()?;
    let id = o.get("id")?.as_str()?.to_string();
    let name = o.get("name")?.as_str()?.to_string();
    let about = o.get("about").and_then(Value::as_str).unwrap_or("").to_string();
    let cover = o.get("cover").and_then(Value::as_str).map(String::from);
    let timeline_headings = o.get("timelineHeadings").and_then(Value::as_string_map).unwrap_or_default();
    Some(Project { id, name, about, cover, timeline_headings })
}

fn theme_to_json(t: &LibraryTheme) -> Value {
    obj(vec![
        ("name", Value::Str(t.name.clone())),
        ("items", Value::Array(t.items.iter().map(|&n| Value::Int(n)).collect())),
        ("isOther", Value::Bool(t.is_other)),
    ])
}

fn theme_from_json(v: &Value) -> Option<LibraryTheme> {
    let o = v.as_object()?;
    let name = o.get("name").and_then(Value::as_str).unwrap_or("").to_string();
    let is_other = o.get("isOther").and_then(Value::as_bool).unwrap_or(false);
    let items = match o.get("items") {
        Some(Value::Array(a)) => a.iter().filter_map(Value::as_int).collect(),
        _ => Vec::new(),
    };
    Some(LibraryTheme { name, items, is_other })
}

fn themes_from_json_str(s: &str) -> Option<Vec<LibraryTheme>> {
    match json::parse(s)? {
        Value::Array(a) => Some(a.iter().filter_map(theme_from_json).collect()),
        _ => None,
    }
}

fn story_entry_to_json(e: &StoryEntry) -> Value {
    match e {
        StoryEntry::Section(s) => obj(vec![("section", Value::Str(s.clone()))]),
        StoryEntry::Item(n) => obj(vec![("item", Value::Int(*n))]),
    }
}

fn story_entry_from_json(v: &Value) -> Option<StoryEntry> {
    let o = v.as_object()?;
    if let Some(s) = o.get("section").and_then(Value::as_str) {
        Some(StoryEntry::Section(s.to_string()))
    } else {
        o.get("item").and_then(Value::as_int).map(StoryEntry::Item)
    }
}

fn story_to_json(s: &Story) -> Value {
    obj(vec![
        ("title", Value::Str(s.title.clone())),
        ("entries", Value::Array(s.entries.iter().map(story_entry_to_json).collect())),
    ])
}

fn story_from_json(v: &Value) -> Option<Story> {
    let o = v.as_object()?;
    let title = o.get("title").and_then(Value::as_str).unwrap_or("Story").to_string();
    let entries = match o.get("entries") {
        Some(Value::Array(a)) => a.iter().filter_map(story_entry_from_json).collect(),
        _ => Vec::new(),
    };
    Some(Story { title, entries })
}

fn point_to_json(p: Point) -> Value {
    obj(vec![("x", Value::Float(p.x)), ("y", Value::Float(p.y))])
}

fn rect_to_json(r: Rect) -> Value {
    obj(vec![
        ("x", Value::Float(r.x)),
        ("y", Value::Float(r.y)),
        ("w", Value::Float(r.width)),
        ("h", Value::Float(r.height)),
    ])
}

fn rect_from_json(v: &Value) -> Option<Rect> {
    let o = v.as_object()?;
    let num = |k: &str| match o.get(k)? {
        Value::Float(f) => Some(*f),
        Value::Int(n) => Some(*n as f64),
        _ => None,
    };
    Some(Rect { x: num("x")?, y: num("y")?, width: num("w")?, height: num("h")? })
}

fn layout_to_json(l: &ThemeCanvasLayout) -> Value {
    let clusters = l
        .clusters
        .iter()
        .map(|c| {
            let cards = c
                .cards
                .iter()
                .map(|k| obj(vec![("id", Value::Int(k.id)), ("rect", rect_to_json(k.rect))]))
                .collect();
            obj(vec![
                ("themeID", Value::Str(c.theme_id.clone())),
                ("title", Value::Str(c.title.clone())),
                ("isOther", Value::Bool(c.is_other)),
                ("hub", point_to_json(c.hub)),
                ("titleRect", rect_to_json(c.title_rect)),
                ("cards", Value::Array(cards)),
                ("bounds", rect_to_json(c.bounds)),
            ])
        })
        .collect();
    let owner = l
        .owner
        .iter()
        .map(|(k, v)| obj(vec![("id", Value::Int(*k)), ("theme", Value::Str(v.clone()))]))
        .collect();
    obj(vec![
        ("clusters", Value::Array(clusters)),
        ("bounds", rect_to_json(l.bounds)),
        ("owner", Value::Array(owner)),
    ])
}

fn layout_from_json(v: &Value) -> Option<ThemeCanvasLayout> {
    let o = v.as_object()?;
    let clusters_arr = match o.get("clusters") {
        Some(Value::Array(a)) => a,
        _ => return None,
    };
    let mut clusters = Vec::with_capacity(clusters_arr.len());
    for cv in clusters_arr {
        let co = cv.as_object()?;
        let cards_arr = match co.get("cards") {
            Some(Value::Array(a)) => a,
            _ => return None,
        };
        let mut cards = Vec::with_capacity(cards_arr.len());
        for kv in cards_arr {
            let ko = kv.as_object()?;
            cards.push(theme_canvas::Card {
                id: ko.get("id")?.as_int()?,
                rect: rect_from_json(ko.get("rect")?)?,
            });
        }
        let hub_o = co.get("hub")?.as_object()?;
        let num = |m: &BTreeMap<String, Value>, k: &str| match m.get(k)? {
            Value::Float(f) => Some(*f),
            Value::Int(n) => Some(*n as f64),
            _ => None,
        };
        clusters.push(theme_canvas::Cluster {
            theme_id: co.get("themeID")?.as_str()?.to_string(),
            title: co.get("title")?.as_str()?.to_string(),
            is_other: co.get("isOther")?.as_bool()?,
            hub: Point { x: num(hub_o, "x")?, y: num(hub_o, "y")? },
            title_rect: rect_from_json(co.get("titleRect")?)?,
            cards,
            bounds: rect_from_json(co.get("bounds")?)?,
        });
    }
    let bounds = rect_from_json(o.get("bounds")?)?;
    let mut owner = BTreeMap::new();
    if let Some(Value::Array(arr)) = o.get("owner") {
        for ov in arr {
            if let Some(oo) = ov.as_object() {
                if let (Some(id), Some(th)) = (oo.get("id").and_then(Value::as_int), oo.get("theme").and_then(Value::as_str)) {
                    owner.insert(id, th.to_string());
                }
            }
        }
    }
    Some(ThemeCanvasLayout { clusters, bounds, owner })
}

// MARK: item

#[no_mangle]
pub unsafe extern "C" fn annote_item_has_note(note: *const c_char) -> bool {
    !text::trim_ws(req_cstr(note)).is_empty()
}

// MARK: comment

#[no_mangle]
pub unsafe extern "C" fn annote_comment_one_line(s: *const c_char, n: usize) -> AnnoteStr {
    out(comment::one_line(req_cstr(s), n))
}

#[no_mangle]
pub unsafe extern "C" fn annote_comment_image_note(item_json: *const c_char) -> AnnoteStr {
    let Some(it) = json::parse(req_cstr(item_json)).as_ref().and_then(item_from_json) else {
        return AnnoteStr::none();
    };
    out_opt(comment::image_note(&it))
}

#[no_mangle]
pub unsafe extern "C" fn annote_comment_make(item_json: *const c_char, vault_path: *const c_char) -> AnnoteStr {
    let Some(it) = json::parse(req_cstr(item_json)).as_ref().and_then(item_from_json) else {
        return AnnoteStr::none();
    };
    out(comment::make(&it, req_cstr(vault_path)))
}

// MARK: item_file

#[no_mangle]
pub unsafe extern "C" fn annote_item_file_version(item_json: *const c_char) -> i64 {
    let Some(it) = json::parse(req_cstr(item_json)).as_ref().and_then(item_from_json) else {
        return item_file::VERSION;
    };
    item_file::version_of(&it)
}

#[no_mangle]
pub unsafe extern "C" fn annote_item_file_encode(item_json: *const c_char) -> AnnoteStr {
    let Some(it) = json::parse(req_cstr(item_json)).as_ref().and_then(item_from_json) else {
        return AnnoteStr::none();
    };
    out(item_file::encode(&it))
}

#[no_mangle]
pub unsafe extern "C" fn annote_item_file_decode(
    text_in: *const c_char,
    project: *const c_char,
    file_name: *const c_char,
) -> AnnoteStr {
    let Some(it) = item_file::decode(req_cstr(text_in), req_cstr(project), req_cstr(file_name)) else {
        return AnnoteStr::none();
    };
    out_json(&item_to_json(&it))
}

// MARK: vault

pub struct AnnoteVault {
    inner: Vault,
}

fn err_code(e: &io::Error, out_err: *mut AnnoteStr) -> i32 {
    if !out_err.is_null() {
        unsafe { *out_err = AnnoteStr::from_str_lossy(&e.to_string()) };
    }
    match e.kind() {
        ErrorKind::AlreadyExists => 1,
        ErrorKind::NotFound => 2,
        ErrorKind::InvalidInput => 3,
        ErrorKind::InvalidData => 4,
        _ => 5,
    }
}

unsafe fn take_owned_str(s: AnnoteStr) -> Option<String> {
    if s.ptr.is_null() {
        None
    } else {
        Some(CString::from_raw(s.ptr).to_string_lossy().into_owned())
    }
}

/// Allocates a Rust-owned `AnnoteStr` from a C string so Swift callbacks can return strings safely.
#[no_mangle]
pub unsafe extern "C" fn annote_vault_str_from_c(s: *const c_char) -> AnnoteStr {
    if s.is_null() {
        AnnoteStr::none()
    } else {
        AnnoteStr::from_str_lossy(&CStr::from_ptr(s).to_string_lossy())
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_new(root: *const c_char) -> *mut AnnoteVault {
    Box::into_raw(Box::new(AnnoteVault {
        inner: Vault::new(req_cstr(root)),
    }))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_free(v: *mut AnnoteVault) {
    if !v.is_null() {
        drop(Box::from_raw(v));
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_set_trasher(v: *mut AnnoteVault, cb: AnnoteTrasherFn, ctx: *mut c_void) {
    let Some(v) = v.as_mut() else { return };
    if let Some(f) = cb {
        let ctx_addr = ctx as usize;
        v.inner.trasher = Box::new(move |path| {
            let p_str = path.to_string_lossy();
            let c_path = CString::new(p_str.as_ref()).map_err(|_| io::Error::new(ErrorKind::InvalidInput, "invalid path"))?;
            let mut out_trashed = AnnoteStr::none();
            let mut out_err = AnnoteStr::none();
            let ok = f(ctx_addr as *mut c_void, c_path.as_ptr(), &mut out_trashed, &mut out_err);
            let trashed = take_owned_str(out_trashed);
            let err_msg = take_owned_str(out_err);
            if ok {
                Ok(trashed.map(PathBuf::from))
            } else {
                Err(io::Error::other(err_msg.unwrap_or_else(|| "trash failed".to_string())))
            }
        });
    } else {
        v.inner.trasher = Vault::removing();
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_set_utc_offset(v: *mut AnnoteVault, offset: i64) {
    if let Some(v) = v.as_mut() {
        v.inner.utc_offset = offset;
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_folder_name(name: *const c_char) -> AnnoteStr {
    out(vault::folder_name(req_cstr(name)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_is_cover_path(s: *const c_char) -> bool {
    vault::is_cover_path(req_cstr(s))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_is_edit_path(s: *const c_char) -> bool {
    vault::is_edit_path(req_cstr(s))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_clean_title(raw: *const c_char) -> AnnoteStr {
    out_opt(vault::clean_title(req_cstr(raw)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_is_available(v: *const AnnoteVault) -> bool {
    v.as_ref().is_some_and(|v| v.inner.is_available())
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_relocate(v: *mut AnnoteVault, to: *const c_char) {
    if let Some(v) = v.as_mut() {
        v.inner.relocate(req_cstr(to));
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_projects_json(v: *const AnnoteVault) -> AnnoteStr {
    let Some(v) = v.as_ref() else { return out_json(&Value::Array(vec![])) };
    out_json(&Value::Array(v.inner.projects().iter().map(project_to_json).collect()))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_items_json(v: *const AnnoteVault) -> AnnoteStr {
    let Some(v) = v.as_ref() else { return out_json(&Value::Array(vec![])) };
    out_json(&Value::Array(v.inner.items().iter().map(item_to_json).collect()))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_movable_entries_json(v: *const AnnoteVault) -> AnnoteStr {
    let Some(v) = v.as_ref() else { return out_json(&Value::Array(vec![])) };
    let arr = v
        .inner
        .movable_entries()
        .into_iter()
        .map(|p| Value::Str(p.to_string_lossy().into_owned()))
        .collect();
    out_json(&Value::Array(arr))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_move_everything(v: *const AnnoteVault, dest: *const c_char, out_err: *mut AnnoteStr) -> i32 {
    let Some(v) = v.as_ref() else { return 5 };
    match v.inner.move_everything(std::path::Path::new(req_cstr(dest))) {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_image_path(v: *const AnnoteVault, item_json: *const c_char) -> AnnoteStr {
    let Some(v) = v.as_ref() else { return AnnoteStr::none() };
    let Some(it) = json::parse(req_cstr(item_json)).as_ref().and_then(item_from_json) else {
        return AnnoteStr::none();
    };
    out_opt(v.inner.image_path(&it).map(|p| p.to_string_lossy().into_owned()))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_shown_image_path(v: *const AnnoteVault, item_json: *const c_char) -> AnnoteStr {
    let Some(v) = v.as_ref() else { return AnnoteStr::none() };
    let Some(it) = json::parse(req_cstr(item_json)).as_ref().and_then(item_from_json) else {
        return AnnoteStr::none();
    };
    out_opt(v.inner.shown_image_path(&it).map(|p| p.to_string_lossy().into_owned()))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_cover_path(v: *const AnnoteVault, project_json: *const c_char) -> AnnoteStr {
    let Some(v) = v.as_ref() else { return AnnoteStr::none() };
    let Some(p) = json::parse(req_cstr(project_json)).as_ref().and_then(project_from_json) else {
        return AnnoteStr::none();
    };
    out_opt(v.inner.cover_path(&p).map(|p| p.to_string_lossy().into_owned()))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_create_project(
    v: *mut AnnoteVault,
    name: *const c_char,
    out_project_json: *mut AnnoteStr,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.create_project(req_cstr(name)) {
        Ok(p) => {
            if !out_project_json.is_null() {
                *out_project_json = out_json(&project_to_json(&p));
            }
            0
        }
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_rename_project(
    v: *mut AnnoteVault,
    id: *const c_char,
    name: *const c_char,
    reserved_json: *const c_char,
    out_id: *mut AnnoteStr,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    let reserved: Vec<String> = match json::parse(req_cstr(reserved_json)) {
        Some(Value::Array(a)) => a.iter().filter_map(|x| x.as_str().map(String::from)).collect(),
        _ => Vec::new(),
    };
    let refs: Vec<&str> = reserved.iter().map(String::as_str).collect();
    match v.inner.rename_project(req_cstr(id), req_cstr(name), &refs) {
        Ok(new_id) => {
            if !out_id.is_null() {
                *out_id = out(new_id);
            }
            0
        }
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_set_about(
    v: *mut AnnoteVault,
    id: *const c_char,
    text_in: *const c_char,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.set_about(req_cstr(id), req_cstr(text_in)) {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_set_timeline_heading(
    v: *mut AnnoteVault,
    id: *const c_char,
    key: *const c_char,
    heading: *const c_char,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.set_timeline_heading(req_cstr(id), req_cstr(key), req_cstr(heading)) {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_timeline_heading(
    v: *const AnnoteVault,
    id: *const c_char,
    key: *const c_char,
) -> AnnoteStr {
    let Some(v) = v.as_ref() else { return AnnoteStr::none() };
    out_opt(v.inner.timeline_heading(req_cstr(id), req_cstr(key)).map(String::from))
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_set_cover(
    v: *mut AnnoteVault,
    id: *const c_char,
    path: *const c_char,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.set_cover(req_cstr(id), opt_cstr(path)) {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_set_cover_image(
    v: *mut AnnoteVault,
    id: *const c_char,
    png_ptr: *const u8,
    png_len: usize,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.set_cover_image(req_cstr(id), byte_slice(png_ptr, png_len)) {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_delete_project(
    v: *mut AnnoteVault,
    id: *const c_char,
    out_trashed: *mut AnnoteStr,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.delete_project(req_cstr(id)) {
        Ok(place) => {
            if !out_trashed.is_null() {
                *out_trashed = out_opt(place.map(|p| p.to_string_lossy().into_owned()));
            }
            0
        }
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_restore_project(
    v: *mut AnnoteVault,
    id: *const c_char,
    trashed_path: *const c_char,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.restore_project(req_cstr(id), std::path::Path::new(req_cstr(trashed_path))) {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_reload(v: *mut AnnoteVault, out_err: *mut AnnoteStr) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.reload() {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_take_next_id(v: *mut AnnoteVault, out_id: *mut i64, out_err: *mut AnnoteStr) -> i32 {
    // `take_next_id` is private on `Vault`, so we compute it via `add` or expose? Wait: `take_next_id` IS private in `core/src/vault.rs`.
    // Let's check if we can compute it or if `Vault.swift` `takeNextID` is only used by `add` and `AnnoteChecks`.
    // Let's check `core/src/vault.rs` lines 487-504: `take_next_id` is `fn take_next_id(&self) -> io::Result<i64>`.
    // We cannot call private `take_next_id` from `bindings/ffi` without touching `core/src/vault.rs` (outside file ownership).
    // Let's implement the exact 3-line counter read/write in `annote_vault_take_next_id` using `v.inner.root()` and `v.inner.items()`!
    let Some(v) = v.as_mut() else { return 5 };
    let counter_path = v.inner.root().join("vault.json");
    let stored = std::fs::read_to_string(&counter_path)
        .ok()
        .and_then(|s| json::parse(&s))
        .and_then(|val| val.as_object().and_then(|o| o.get("nextID")).and_then(Value::as_int))
        .unwrap_or(0);
    let max_item = v.inner.items().iter().map(|i| i.id).max().unwrap_or(100) + 1;
    let n = stored.max(max_item).max(101);
    let mut o = BTreeMap::new();
    o.insert("version".to_string(), Value::Int(1));
    o.insert("nextID".to_string(), Value::Int(n + 1));
    let payload = json::compact(&Value::Object(o));
    match std::fs::write(&counter_path, payload.as_bytes()) {
        Ok(()) => {
            if !out_id.is_null() {
                *out_id = n;
            }
            0
        }
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_add(
    v: *mut AnnoteVault,
    kind: *const c_char,
    title: *const c_char,
    props_json: *const c_char,
    image_ptr: *const u8,
    image_len: usize,
    has_image: bool,
    note: *const c_char,
    project: *const c_char,
    created: i64,
    out_item_json: *mut AnnoteStr,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    let Some(k) = Kind::parse(req_cstr(kind)) else {
        return err_code(&io::Error::new(ErrorKind::InvalidInput, "unknown kind"), out_err);
    };
    let props = json::parse(req_cstr(props_json)).as_ref().map(props_from_json).unwrap_or_default();
    let img = if has_image { Some(byte_slice(image_ptr, image_len)) } else { None };
    match v.inner.add(k, req_cstr(title), props, img, req_cstr(note), req_cstr(project), created) {
        Ok(it) => {
            if !out_item_json.is_null() {
                *out_item_json = out_json(&item_to_json(&it));
            }
            0
        }
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_set_note(
    v: *mut AnnoteVault,
    id: i64,
    note: *const c_char,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.set_note(id, req_cstr(note)) {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_attach_image(
    v: *mut AnnoteVault,
    id: i64,
    png_ptr: *const u8,
    png_len: usize,
    dropped: *const c_char,
    out_changed: *mut bool,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.attach_image(id, byte_slice(png_ptr, png_len), req_cstr(dropped)) {
        Ok(changed) => {
            if !out_changed.is_null() {
                *out_changed = changed;
            }
            0
        }
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_set_edited(
    v: *mut AnnoteVault,
    id: i64,
    png_ptr: *const u8,
    png_len: usize,
    has_png: bool,
    out_changed: *mut bool,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    let png = if has_png { Some(byte_slice(png_ptr, png_len)) } else { None };
    match v.inner.set_edited(id, png) {
        Ok(changed) => {
            if !out_changed.is_null() {
                *out_changed = changed;
            }
            0
        }
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_set_title(
    v: *mut AnnoteVault,
    id: i64,
    raw: *const c_char,
    out_changed: *mut bool,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.set_title(id, req_cstr(raw)) {
        Ok(changed) => {
            if !out_changed.is_null() {
                *out_changed = changed;
            }
            0
        }
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_set_starred(
    v: *mut AnnoteVault,
    id: i64,
    on: bool,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.set_starred(id, on) {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_move_item(
    v: *mut AnnoteVault,
    id: i64,
    project: *const c_char,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.move_item(id, req_cstr(project)) {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_restore_item(
    v: *mut AnnoteVault,
    item_json: *const c_char,
    from_project: *const c_char,
    image_ptr: *const u8,
    image_len: usize,
    has_image: bool,
    edited_ptr: *const u8,
    edited_len: usize,
    has_edited: bool,
    out_err: *mut AnnoteStr,
) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    let Some(it) = json::parse(req_cstr(item_json)).as_ref().and_then(item_from_json) else {
        return err_code(&io::Error::new(ErrorKind::InvalidInput, "invalid item"), out_err);
    };
    let img = if has_image { Some(byte_slice(image_ptr, image_len)) } else { None };
    let ed = if has_edited { Some(byte_slice(edited_ptr, edited_len)) } else { None };
    match v.inner.restore(&it, req_cstr(from_project), img, ed) {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_vault_trash_item(v: *mut AnnoteVault, id: i64, out_err: *mut AnnoteStr) -> i32 {
    let Some(v) = v.as_mut() else { return 5 };
    match v.inner.trash(id) {
        Ok(()) => 0,
        Err(e) => err_code(&e, out_err),
    }
}

// MARK: summary

#[no_mangle]
pub extern "C" fn annote_summary_week_from_secs(secs: i64) -> AnnoteWeekId {
    let w = WeekId::from_secs(secs);
    AnnoteWeekId { year: w.year, week: w.week }
}

#[no_mangle]
pub extern "C" fn annote_summary_week_label(year: i64, week: u32) -> AnnoteStr {
    out(WeekId::new(year, week).label())
}

#[no_mangle]
pub extern "C" fn annote_summary_week_file(year: i64, week: u32) -> AnnoteStr {
    out(WeekId::new(year, week).file())
}

#[no_mangle]
pub extern "C" fn annote_summary_week_shifted(year: i64, week: u32, weeks: i64) -> AnnoteWeekId {
    let w = WeekId::new(year, week).shifted(weeks);
    AnnoteWeekId { year: w.year, week: w.week }
}

#[no_mangle]
pub unsafe extern "C" fn annote_summary_digest_json(items_json: *const c_char) -> AnnoteStr {
    let items = items_from_json_str(req_cstr(items_json)).unwrap_or_default();
    let d = Digest::new(&items);
    out_json(&obj(vec![
        ("shipped", Value::Array(d.shipped.iter().map(item_to_json).collect())),
        ("decided", Value::Array(d.decided.iter().map(item_to_json).collect())),
        ("noNote", Value::Array(d.no_note.iter().map(item_to_json).collect())),
    ]))
}

#[no_mangle]
pub unsafe extern "C" fn annote_summary_cite(items_json: *const c_char) -> AnnoteStr {
    let items = items_from_json_str(req_cstr(items_json)).unwrap_or_default();
    out(Digest::cite(&items))
}

#[no_mangle]
pub unsafe extern "C" fn annote_summary_markdown(
    shipped_json: *const c_char,
    decided_json: *const c_char,
    no_note_json: *const c_char,
    year: i64,
    week: u32,
    project: *const c_char,
) -> AnnoteStr {
    let d = Digest {
        shipped: items_from_json_str(req_cstr(shipped_json)).unwrap_or_default(),
        decided: items_from_json_str(req_cstr(decided_json)).unwrap_or_default(),
        no_note: items_from_json_str(req_cstr(no_note_json)).unwrap_or_default(),
    };
    out(d.markdown(WeekId::new(year, week), req_cstr(project)))
}

// MARK: story

#[no_mangle]
pub unsafe extern "C" fn annote_story_clean_section(raw: *const c_char) -> AnnoteStr {
    out_opt(Story::clean_section(req_cstr(raw)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_item_ids_json(story_json: *const c_char) -> AnnoteStr {
    let s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    out_json(&Value::Array(s.item_ids().into_iter().map(Value::Int).collect()))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_contains(story_json: *const c_char, id: i64) -> bool {
    json::parse(req_cstr(story_json))
        .as_ref()
        .and_then(story_from_json)
        .is_some_and(|s| s.contains(id))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_place(story_json: *const c_char, id: i64, has_index: bool, index: i64) -> AnnoteStr {
    let mut s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    s.place(id, if has_index { Some(index) } else { None });
    out_json(&story_to_json(&s))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_remove(story_json: *const c_char, id: i64) -> AnnoteStr {
    let mut s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    s.remove(id);
    out_json(&story_to_json(&s))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_move(story_json: *const c_char, entry_json: *const c_char, steps: i64) -> AnnoteStr {
    let mut s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    if let Some(e) = json::parse(req_cstr(entry_json)).as_ref().and_then(story_entry_from_json) {
        s.move_entry(&e, steps);
    }
    out_json(&story_to_json(&s))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_add_section(
    story_json: *const c_char,
    raw: *const c_char,
    has_index: bool,
    index: i64,
    out_story_json: *mut AnnoteStr,
) -> bool {
    let mut s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    let ok = s.add_section(req_cstr(raw), if has_index { Some(index) } else { None });
    if !out_story_json.is_null() {
        *out_story_json = out_json(&story_to_json(&s));
    }
    ok
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_remove_section(story_json: *const c_char, index: i64) -> AnnoteStr {
    let mut s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    s.remove_section(index);
    out_json(&story_to_json(&s))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_group(
    story_json: *const c_char,
    row: i64,
    out_start: *mut i64,
    out_end: *mut i64,
) -> bool {
    let s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    match s.group(row) {
        Some(r) => {
            if !out_start.is_null() {
                *out_start = r.start as i64;
            }
            if !out_end.is_null() {
                *out_end = r.end as i64;
            }
            true
        }
        None => false,
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_move_group(
    story_json: *const c_char,
    row: i64,
    steps: i64,
    out_story_json: *mut AnnoteStr,
) -> i64 {
    let mut s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    let res = s.move_group(row, steps);
    if !out_story_json.is_null() {
        *out_story_json = out_json(&story_to_json(&s));
    }
    res
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_remove_heading_keeping_items(story_json: *const c_char, row: i64) -> AnnoteStr {
    let mut s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    s.remove_heading_keeping_items(row);
    out_json(&story_to_json(&s))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_rename_section(
    story_json: *const c_char,
    row: i64,
    raw: *const c_char,
    out_story_json: *mut AnnoteStr,
) -> bool {
    let mut s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    let ok = s.rename_section(row, req_cstr(raw));
    if !out_story_json.is_null() {
        *out_story_json = out_json(&story_to_json(&s));
    }
    ok
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_place_under_heading(story_json: *const c_char, id: i64, row: i64) -> AnnoteStr {
    let mut s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    s.place_under_heading(id, row);
    out_json(&story_to_json(&s))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_heading_row(story_json: *const c_char, row: i64) -> i64 {
    let s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    s.heading_row(row).unwrap_or(-1)
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_add_theme(story_json: *const c_char, name: *const c_char, items_json: *const c_char) -> AnnoteStr {
    let mut s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    let items = items_from_json_str(req_cstr(items_json)).unwrap_or_default();
    s.add_theme(req_cstr(name), &items);
    out_json(&story_to_json(&s))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_not_placed_json(story_json: *const c_char, items_json: *const c_char) -> AnnoteStr {
    let s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    let items = items_from_json_str(req_cstr(items_json)).unwrap_or_default();
    let out_items: Vec<Value> = s.not_placed(&items).into_iter().map(item_to_json).collect();
    out_json(&Value::Array(out_items))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_present(story_json: *const c_char, existing_ptr: *const i64, existing_len: usize) -> AnnoteStr {
    let s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    let existing: HashSet<i64> = raw_slice(existing_ptr, existing_len).iter().copied().collect();
    out_json(&story_to_json(&s.present(&existing)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_outline(story_json: *const c_char, items_json: *const c_char) -> AnnoteStr {
    let s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    let map: HashMap<i64, Item> = items_from_json_str(req_cstr(items_json))
        .unwrap_or_default()
        .into_iter()
        .map(|i| (i.id, i))
        .collect();
    out(s.outline(&map))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_relative_path(project: *const c_char, slug: *const c_char) -> AnnoteStr {
    out(story::relative_path(req_cstr(project), req_cstr(slug)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_encode(story_json: *const c_char) -> AnnoteStr {
    let s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    out(story::encode(&s))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_decode(text_in: *const c_char) -> AnnoteStr {
    let Some(s) = story::decode(req_cstr(text_in)) else {
        return AnnoteStr::none();
    };
    out_json(&story_to_json(&s))
}

#[no_mangle]
pub unsafe extern "C" fn annote_story_is_newer(text_in: *const c_char) -> bool {
    story::is_newer(req_cstr(text_in))
}

// MARK: story_rows

#[no_mangle]
pub unsafe extern "C" fn annote_story_row_ids_json(story_json: *const c_char) -> AnnoteStr {
    let s = json::parse(req_cstr(story_json)).as_ref().and_then(story_from_json).unwrap_or_default();
    let arr = s
        .row_ids()
        .into_iter()
        .map(|r| match r {
            StoryRowId::Item(n) => obj(vec![("item", Value::Int(n))]),
            StoryRowId::Section(t, occ) => obj(vec![("section", Value::Str(t)), ("occurrence", Value::Int(occ))]),
        })
        .collect();
    out_json(&Value::Array(arr))
}

// MARK: themes

#[no_mangle]
pub unsafe extern "C" fn annote_themes_library_theme_id(name: *const c_char, is_other: bool) -> AnnoteStr {
    let t = LibraryTheme::new(req_cstr(name), vec![], is_other);
    out(t.id())
}

#[no_mangle]
pub unsafe extern "C" fn annote_themes_group_json(items_json: *const c_char) -> AnnoteStr {
    let items = items_from_json_str(req_cstr(items_json)).unwrap_or_default();
    let out_themes: Vec<Value> = themes::group(&items).iter().map(theme_to_json).collect();
    out_json(&Value::Array(out_themes))
}

#[no_mangle]
pub unsafe extern "C" fn annote_themes_is_template_title(t: *const c_char) -> bool {
    themes::is_template_title(req_cstr(t))
}

#[no_mangle]
pub unsafe extern "C" fn annote_themes_texts_json(item_json: *const c_char) -> AnnoteStr {
    let Some(it) = json::parse(req_cstr(item_json)).as_ref().and_then(item_from_json) else {
        return out_json(&Value::Array(vec![]));
    };
    out_json(&Value::Array(themes::texts(&it).into_iter().map(Value::Str).collect()))
}

#[no_mangle]
pub unsafe extern "C" fn annote_themes_source(item_json: *const c_char) -> AnnoteStr {
    let Some(it) = json::parse(req_cstr(item_json)).as_ref().and_then(item_from_json) else {
        return AnnoteStr::none();
    };
    out_opt(themes::source(&it))
}

#[no_mangle]
pub unsafe extern "C" fn annote_themes_tokens_json(s: *const c_char) -> AnnoteStr {
    out_json(&Value::Array(themes::tokens(req_cstr(s)).into_iter().map(Value::Str).collect()))
}

#[no_mangle]
pub unsafe extern "C" fn annote_themes_stem(w: *const c_char) -> AnnoteStr {
    out(themes::stem(req_cstr(w)))
}

// MARK: item_relations

pub struct AnnoteItemRelations {
    inner: ItemRelations,
}

#[no_mangle]
pub unsafe extern "C" fn annote_relations_new(items_json: *const c_char, themes_json: *const c_char) -> *mut AnnoteItemRelations {
    let items = items_from_json_str(req_cstr(items_json)).unwrap_or_default();
    let themes = themes_from_json_str(req_cstr(themes_json)).unwrap_or_default();
    Box::into_raw(Box::new(AnnoteItemRelations {
        inner: ItemRelations::new(&items, &themes),
    }))
}

#[no_mangle]
pub unsafe extern "C" fn annote_relations_free(r: *mut AnnoteItemRelations) {
    if !r.is_null() {
        drop(Box::from_raw(r));
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_relations_why_json(r: *const AnnoteItemRelations, id: i64, other: i64) -> AnnoteStr {
    let Some(r) = r.as_ref() else { return out_json(&Value::Array(vec![])) };
    out_json(&Value::Array(r.inner.why(id, other).into_iter().map(Value::Str).collect()))
}

#[no_mangle]
pub unsafe extern "C" fn annote_relations_related_json(r: *const AnnoteItemRelations, id: i64) -> AnnoteStr {
    let Some(r) = r.as_ref() else { return out_json(&Value::Array(vec![])) };
    out_json(&Value::Array(r.inner.related(id).into_iter().map(Value::Int).collect()))
}

// MARK: theme_canvas

#[no_mangle]
pub extern "C" fn annote_canvas_view_to_screen(v: AnnoteCanvasView, p: AnnotePoint) -> AnnotePoint {
    CanvasView::from(v).to_screen(p.into()).into()
}

#[no_mangle]
pub extern "C" fn annote_canvas_view_to_world(v: AnnoteCanvasView, p: AnnotePoint) -> AnnotePoint {
    CanvasView::from(v).to_world(p.into()).into()
}

#[no_mangle]
pub extern "C" fn annote_canvas_view_to_screen_rect(v: AnnoteCanvasView, r: AnnoteRect) -> AnnoteRect {
    CanvasView::from(v).to_screen_rect(r.into()).into()
}

#[no_mangle]
pub extern "C" fn annote_canvas_view_panned(v: AnnoteCanvasView, d: AnnoteSize) -> AnnoteCanvasView {
    CanvasView::from(v).panned(d.into()).into()
}

#[no_mangle]
pub extern "C" fn annote_canvas_view_zoomed_to(
    v: AnnoteCanvasView,
    new_scale: f64,
    anchor: AnnotePoint,
    min_scale: f64,
) -> AnnoteCanvasView {
    CanvasView::from(v).zoomed_to(new_scale, anchor.into(), min_scale).into()
}

#[no_mangle]
pub extern "C" fn annote_canvas_view_zoomed_by(
    v: AnnoteCanvasView,
    factor: f64,
    anchor: AnnotePoint,
    min_scale: f64,
) -> AnnoteCanvasView {
    CanvasView::from(v).zoomed_by(factor, anchor.into(), min_scale).into()
}

#[no_mangle]
pub extern "C" fn annote_canvas_view_fit_scale(world: AnnoteRect, viewport: AnnoteSize, padding: f64) -> f64 {
    CanvasView::fit_scale(world.into(), viewport.into(), padding)
}

#[no_mangle]
pub extern "C" fn annote_canvas_view_home(world: AnnoteRect, viewport: AnnoteSize, padding: f64) -> AnnoteCanvasView {
    CanvasView::home(world.into(), viewport.into(), padding).into()
}

#[no_mangle]
pub extern "C" fn annote_canvas_view_stop_scale(k: i64, big: f64) -> f64 {
    CanvasView::stop_scale(k, big)
}

#[no_mangle]
pub extern "C" fn annote_canvas_view_nearest_stop(scale: f64, big: f64) -> i64 {
    CanvasView::nearest_stop(scale, big)
}

#[no_mangle]
pub extern "C" fn annote_canvas_view_blended(
    v: AnnoteCanvasView,
    target: AnnoteCanvasView,
    t: f64,
    viewport: AnnoteSize,
) -> AnnoteCanvasView {
    CanvasView::from(v).blended(&CanvasView::from(target), t, viewport.into()).into()
}

#[no_mangle]
pub extern "C" fn annote_canvas_view_keeping(
    v: AnnoteCanvasView,
    world: AnnoteRect,
    viewport: AnnoteSize,
    margin: f64,
) -> AnnoteCanvasView {
    CanvasView::from(v).keeping(world.into(), viewport.into(), margin).into()
}

#[no_mangle]
pub extern "C" fn annote_canvas_card_size(id: i64) -> AnnoteSize {
    theme_canvas::card_size(id).into()
}

#[no_mangle]
pub unsafe extern "C" fn annote_canvas_title_wrap(name: *const c_char, out_width: *mut f64, out_lines: *mut i64) {
    let (w, l) = theme_canvas::title_wrap(req_cstr(name));
    if !out_width.is_null() {
        *out_width = w;
    }
    if !out_lines.is_null() {
        *out_lines = l;
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_canvas_title_room(name: *const c_char) -> AnnoteSize {
    theme_canvas::title_room(req_cstr(name)).into()
}

#[no_mangle]
pub unsafe extern "C" fn annote_canvas_title_style(
    name: *const c_char,
    scale: f64,
    out_font: *mut f64,
    out_count_font: *mut f64,
    out_wrap: *mut f64,
) {
    let (f, cf, w) = theme_canvas::title_style(req_cstr(name), scale);
    if !out_font.is_null() {
        *out_font = f;
    }
    if !out_count_font.is_null() {
        *out_count_font = cf;
    }
    if !out_wrap.is_null() {
        *out_wrap = w;
    }
}

#[no_mangle]
pub unsafe extern "C" fn annote_canvas_edge_point(r: AnnoteRect, toward: AnnotePoint) -> AnnotePoint {
    theme_canvas::edge_point(r.into(), toward.into()).into()
}

#[no_mangle]
pub unsafe extern "C" fn annote_canvas_layout_make_json(themes_json: *const c_char) -> AnnoteStr {
    let themes = themes_from_json_str(req_cstr(themes_json))
        .unwrap_or_default()
        .into_iter()
        .map(|t| CanvasTheme { id: t.id(), name: t.name, items: t.items, is_other: t.is_other })
        .collect::<Vec<_>>();
    out_json(&layout_to_json(&ThemeCanvasLayout::make(&themes)))
}

#[no_mangle]
pub unsafe extern "C" fn annote_canvas_layout_links_json(
    layout_json: *const c_char,
    id: i64,
    others_ptr: *const i64,
    others_len: usize,
) -> AnnoteStr {
    let Some(l) = json::parse(req_cstr(layout_json)).as_ref().and_then(layout_from_json) else {
        return out_json(&Value::Array(vec![]));
    };
    let links = l
        .links(id, raw_slice(others_ptr, others_len))
        .into_iter()
        .map(|k| obj(vec![("id", Value::Int(k.id)), ("from", point_to_json(k.from)), ("to", point_to_json(k.to))]))
        .collect();
    out_json(&Value::Array(links))
}

#[no_mangle]
pub extern "C" fn annote_canvas_mix(a: i64, b: i64) -> u64 {
    annote_core::theme_canvas::mix(a, b)
}

#[no_mangle]
pub extern "C" fn annote_canvas_unit(a: i64, b: i64) -> f64 {
    annote_core::theme_canvas::unit(a, b)
}
