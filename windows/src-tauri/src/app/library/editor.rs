//! AREA: editor. Owner: the editor agent. The picture editor: styles, custom backgrounds, Save into the note and Save to Downloads, from core picture and render.
//! The names `State`, `View`, `Cmd`, `editor_cmd`, `editor_nav` and `fill_editor` are the contract with `mod.rs`: keep them.

use annote_core::background_library::BackgroundLibrary;
use annote_core::bitmap::Bitmap;
use annote_core::geometry::{Point, Size};
use annote_core::image_import;
use annote_core::picture::{PictureBackground, PictureSize, PictureStyle, PictureZoom, Preset, Rgb, SwipeTracker};
use serde::{Deserialize, Serialize};

use super::Nav;
use crate::app::model::AppModel;

// MARK: DTOs for the JSON channel

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum BackgroundDto {
    Preset { preset: String },
    Color { r: f64, g: f64, b: f64 },
    Image { name: String },
}

impl Default for BackgroundDto {
    fn default() -> Self {
        BackgroundDto::Preset { preset: Preset::Mist.raw().to_string() }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StyleDto {
    pub background: BackgroundDto,
    pub padding: f64,
    pub corners: f64,
    pub shadow: f64,
    pub softness: f64,
    pub distance: f64,
    pub size: String,
    pub custom_width: i64,
    pub custom_height: i64,
}

impl Default for StyleDto {
    fn default() -> Self {
        StyleDto::from(&PictureStyle::default())
    }
}

impl From<&PictureStyle> for StyleDto {
    fn from(s: &PictureStyle) -> Self {
        let bg = match &s.background {
            PictureBackground::Preset(p) => BackgroundDto::Preset { preset: p.raw().to_string() },
            PictureBackground::Color(c) => BackgroundDto::Color { r: c.r, g: c.g, b: c.b },
            PictureBackground::Image(name) => BackgroundDto::Image { name: name.clone() },
        };
        StyleDto {
            background: bg,
            padding: s.padding,
            corners: s.corners,
            shadow: s.shadow,
            softness: s.softness,
            distance: s.distance,
            size: s.size.raw().to_string(),
            custom_width: s.custom_width,
            custom_height: s.custom_height,
        }
    }
}

impl StyleDto {
    pub fn to_picture_style(&self) -> PictureStyle {
        let bg = match &self.background {
            BackgroundDto::Preset { preset } => PictureBackground::Preset(Preset::from_stored(preset)),
            BackgroundDto::Color { r, g, b } => PictureBackground::Color(Rgb::new(*r, *g, *b)),
            BackgroundDto::Image { name } => PictureBackground::Image(name.clone()),
        };
        let size = PictureSize::from_raw(&self.size).unwrap_or(PictureSize::Auto);
        PictureStyle {
            background: bg,
            padding: self.padding,
            corners: self.corners,
            shadow: self.shadow,
            softness: self.softness,
            distance: self.distance,
            size,
            custom_width: self.custom_width,
            custom_height: self.custom_height,
        }
        .clamped()
    }
}

// MARK: State and View

/// What this area remembers between commands. Lives in `Library`. Fields may be `pub(crate)`: other areas read, only this area writes.
pub struct State {
    pub open: bool,
    pub item_id: Option<i64>,
    pub style: PictureStyle,
    pub preview: Option<String>,
    pub preview_is_draft: bool,
    pub output_size: Option<String>,
    pub added: Vec<String>,
    pub add_failed: bool,
    pub has_edit: bool,
    pub is_saved: bool,
    pub unreadable: bool,
    pub zoom: PictureZoom,
    pub swipe: SwipeTracker,
    pub source: Option<Bitmap>,
    pub source_size: Size,
    pub generation: u64,
    /// The style and quality the current `preview` was drawn from. A render for the same pair is skipped.
    pub rendered: Option<(PictureStyle, bool)>,
}

impl Default for State {
    fn default() -> Self {
        State {
            open: false,
            item_id: None,
            style: PictureStyle::default(),
            preview: None,
            preview_is_draft: false,
            output_size: None,
            added: Vec::new(),
            add_failed: false,
            has_edit: false,
            is_saved: false,
            unreadable: false,
            zoom: PictureZoom::default(),
            swipe: SwipeTracker::default(),
            source: None,
            source_size: Size::ZERO,
            generation: 0,
            rendered: None,
        }
    }
}

/// What the page draws for this area. Sent inside `LibState` as `{ "editor": { .. } }`. Mirror it in `windows/ui/src/library/editor/types.ts`.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct View {
    /// True while the editor is open for `item_id`. The item page shows the editor in place of the picture.
    pub open: bool,
    pub item_id: Option<i64>,
    pub style: StyleDto,
    pub preview: Option<String>,
    pub preview_is_draft: bool,
    pub output_size: Option<String>,
    pub added: Vec<String>,
    pub add_failed: bool,
    pub has_edit: bool,
    pub can_save: bool,
    pub is_saved: bool,
    pub is_default: bool,
    pub unreadable: bool,
}

/// Page to model. JSON: `{ "area": "editor", "op": "camelCaseVariant", ..camelCaseFields }`.
#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum Cmd {
    /// The item page's Edit button. Opens the editor on `id`'s saved picture. Ignored for an item with no picture.
    Open { id: i64 },
    /// Leaves the editor without saving.
    Close,
    SetStyle { style: StyleDto },
    SetPadding { value: f64 },
    SetCorners { value: f64 },
    SetShadow { value: f64 },
    SetSoftness { value: f64 },
    SetDistance { value: f64 },
    SetSize { size: String, custom_width: Option<i64>, custom_height: Option<i64> },
    SetBackgroundPreset { preset: String },
    SetBackgroundColor { r: f64, g: f64, b: f64 },
    SetBackgroundImage { name: String },
    Reset,
    Render { quality: String },
    Zoom { scale: f64, x: Option<f64>, y: Option<f64> },
    Swipe { dx: f64, dy: f64, time: f64, began: bool, momentum: bool },
    AddBackground { name: String, data: String },
    RemoveBackground { name: String },
    Save,
    SaveToDownloads,
    Revert,
}

impl AppModel {
    pub fn editor_cmd(&mut self, c: Cmd) {
        match c {
            Cmd::Open { id } => self.editor_open(id),
            Cmd::Close => self.editor_close(),
            // No render here: the page always follows with a `render` command (draft while dragging, sharp on release).
            Cmd::SetStyle { style } => {
                if self.library.editor.open {
                    self.library.editor.style = style.to_picture_style();
                    self.library.editor.is_saved = false;
                }
            }
            Cmd::SetPadding { value } => {
                if self.library.editor.open {
                    self.library.editor.style.padding = value;
                    self.library.editor.style = self.library.editor.style.clamped();
                    self.library.editor.is_saved = false;
                    self.editor_render_preview(true);
                }
            }
            Cmd::SetCorners { value } => {
                if self.library.editor.open {
                    self.library.editor.style.corners = value;
                    self.library.editor.style = self.library.editor.style.clamped();
                    self.library.editor.is_saved = false;
                    self.editor_render_preview(true);
                }
            }
            Cmd::SetShadow { value } => {
                if self.library.editor.open {
                    self.library.editor.style.shadow = value;
                    self.library.editor.style = self.library.editor.style.clamped();
                    self.library.editor.is_saved = false;
                    self.editor_render_preview(true);
                }
            }
            Cmd::SetSoftness { value } => {
                if self.library.editor.open {
                    self.library.editor.style.softness = value;
                    self.library.editor.style = self.library.editor.style.clamped();
                    self.library.editor.is_saved = false;
                    self.editor_render_preview(true);
                }
            }
            Cmd::SetDistance { value } => {
                if self.library.editor.open {
                    self.library.editor.style.distance = value;
                    self.library.editor.style = self.library.editor.style.clamped();
                    self.library.editor.is_saved = false;
                    self.editor_render_preview(true);
                }
            }
            Cmd::SetSize { size, custom_width, custom_height } => {
                if self.library.editor.open {
                    if let Some(s) = PictureSize::from_raw(&size) {
                        self.library.editor.style.size = s;
                    }
                    if let Some(w) = custom_width {
                        self.library.editor.style.custom_width = w;
                    }
                    if let Some(h) = custom_height {
                        self.library.editor.style.custom_height = h;
                    }
                    self.library.editor.style = self.library.editor.style.clamped();
                    self.library.editor.is_saved = false;
                    self.editor_render_preview(false);
                }
            }
            Cmd::SetBackgroundPreset { preset } => {
                if self.library.editor.open {
                    let p = Preset::from_stored(&preset);
                    self.library.editor.style.background = PictureBackground::Preset(p);
                    self.library.editor.is_saved = false;
                    self.editor_render_preview(false);
                }
            }
            Cmd::SetBackgroundColor { r, g, b } => {
                if self.library.editor.open {
                    self.library.editor.style.background = PictureBackground::Color(Rgb::new(r, g, b));
                    self.library.editor.is_saved = false;
                    self.editor_render_preview(false);
                }
            }
            Cmd::SetBackgroundImage { name } => {
                if self.library.editor.open {
                    self.library.editor.style.background = PictureBackground::Image(name);
                    self.library.editor.is_saved = false;
                    self.editor_render_preview(false);
                }
            }
            Cmd::Reset => {
                if self.library.editor.open {
                    self.library.editor.style = PictureStyle::default();
                    self.library.editor.is_saved = false;
                    self.editor_render_preview(false);
                }
            }
            Cmd::Render { quality } => {
                if self.library.editor.open {
                    let draft = quality == "draft";
                    self.editor_render_preview(draft);
                }
            }
            Cmd::Zoom { scale, x, y } => {
                if self.library.editor.open {
                    self.library.editor.zoom = PictureZoom {
                        scale,
                        offset: Point::new(x.unwrap_or(0.0), y.unwrap_or(0.0)),
                    };
                }
            }
            Cmd::Swipe { dx, dy, time, began, momentum } => {
                if self.library.editor.open {
                    let _ = self.library.editor.swipe.feed(dx, dy, time, began, momentum);
                }
            }
            Cmd::AddBackground { name, data } => self.editor_add_background(name, data),
            Cmd::RemoveBackground { name } => self.editor_remove_background(name),
            Cmd::Save => self.editor_save(),
            Cmd::SaveToDownloads => self.editor_save_to_downloads(),
            Cmd::Revert => self.editor_revert(),
        }
    }

    pub fn editor_open(&mut self, id: i64) {
        let Some(it) = self.item(id).cloned() else { return };
        let Some(image_path) = self.sv.vault.image_path(&it) else { return };
        if !image_path.exists() {
            return;
        }
        let Ok(data) = std::fs::read(&image_path) else { return };
        let Some(bmp) = Bitmap::from_png(&data).or_else(|| image_import::png_from_bytes(&data).and_then(|p| Bitmap::from_png(&p))) else {
            self.library.editor.open = true;
            self.library.editor.item_id = Some(id);
            self.library.editor.unreadable = true;
            self.library.editor.source = None;
            self.library.editor.preview = None;
            return;
        };

        let source_size = Size::new(bmp.width as f64, bmp.height as f64);
        let style = PictureStyle::default();
        let bg_lib = BackgroundLibrary::new(BackgroundLibrary::folder_in(self.sv.vault.root()));
        let added = bg_lib.names();

        self.library.editor.open = true;
        self.library.editor.item_id = Some(id);
        self.library.editor.style = style;
        self.library.editor.source = Some(bmp);
        self.library.editor.source_size = source_size;
        self.library.editor.added = added;
        self.library.editor.add_failed = false;
        self.library.editor.has_edit = it.edited.is_some();
        self.library.editor.is_saved = false;
        self.library.editor.unreadable = false;
        self.library.editor.zoom = PictureZoom::default();
        self.library.editor.swipe = SwipeTracker::default();
        self.library.editor.rendered = None;

        self.editor_render_preview(false);
    }

    pub fn editor_close(&mut self) {
        self.library.editor.open = false;
        self.library.editor.item_id = None;
        self.library.editor.source = None;
        self.library.editor.preview = None;
        self.library.editor.preview_is_draft = false;
        self.library.editor.is_saved = false;
        self.library.editor.rendered = None;
    }

    fn editor_render_preview(&mut self, draft: bool) {
        let ed = &self.library.editor;
        if !ed.open || ed.unreadable {
            return;
        }
        let Some(ref source) = ed.source else { return };
        let true_size = ed.source_size;
        let style = ed.style.clone();
        if ed.rendered.as_ref() == Some(&(style.clone(), draft)) && ed.preview.is_some() {
            return;
        }
        let layout = style.layout(true_size);

        let canvas = layout.canvas;
        let fit = f64::min(
            1.0,
            f64::min(
                2.0 * f64::min(900.0 / canvas.w, 600.0 / canvas.h),
                2400.0 / f64::max(canvas.w, canvas.h),
            ),
        );
        let scale = if draft { fit * 0.5 } else { fit };

        let backdrop_img = match &style.background {
            PictureBackground::Image(name) => {
                let bg_lib = BackgroundLibrary::new(BackgroundLibrary::folder_in(self.sv.vault.root()));
                bg_lib.path_for(name).and_then(|p| std::fs::read(p).ok()).and_then(|b| Bitmap::from_png(&b))
            }
            _ => None,
        };

        if let Some(rendered) = annote_core::render::render(source, true_size, &style, scale, backdrop_img.as_ref()) {
            if let Some(png) = rendered.to_png() {
                let ed = &mut self.library.editor;
                ed.preview = Some(super::png_data_url(&png));
                ed.preview_is_draft = draft;
                ed.output_size = Some(annote_core::picture::readout(layout.canvas));
                ed.generation += 1;
                ed.rendered = Some((style, draft));
            }
        }
    }

    fn editor_save(&mut self) {
        let ed = &self.library.editor;
        if !ed.open || ed.unreadable {
            return;
        }
        let Some(id) = ed.item_id else { return };
        let Some(ref source) = ed.source else { return };
        let true_size = ed.source_size;
        let style = ed.style.clone();

        let backdrop_img = match &style.background {
            PictureBackground::Image(name) => {
                let bg_lib = BackgroundLibrary::new(BackgroundLibrary::folder_in(self.sv.vault.root()));
                bg_lib.path_for(name).and_then(|p| std::fs::read(p).ok()).and_then(|b| Bitmap::from_png(&b))
            }
            _ => None,
        };

        let Some(rendered) = annote_core::render::render(source, true_size, &style, 1.0, backdrop_img.as_ref()) else {
            self.lib_notice(annote_core::words::library::PICTURE_NOTE_FAILED);
            return;
        };
        let Some(png) = rendered.to_png() else {
            self.lib_notice(annote_core::words::library::PICTURE_NOTE_FAILED);
            return;
        };

        match self.sv.vault.set_edited(id, Some(&png)) {
            Ok(true) => {
                self.refresh();
                self.editor_close();
            }
            _ => {
                self.lib_notice(annote_core::words::library::PICTURE_NOTE_FAILED);
            }
        }
    }

    fn editor_save_to_downloads(&mut self) {
        let ed = &self.library.editor;
        if !ed.open || ed.unreadable {
            return;
        }
        let Some(id) = ed.item_id else { return };
        let Some(ref source) = ed.source else { return };
        let true_size = ed.source_size;
        let style = ed.style.clone();

        let backdrop_img = match &style.background {
            PictureBackground::Image(name) => {
                let bg_lib = BackgroundLibrary::new(BackgroundLibrary::folder_in(self.sv.vault.root()));
                bg_lib.path_for(name).and_then(|p| std::fs::read(p).ok()).and_then(|b| Bitmap::from_png(&b))
            }
            _ => None,
        };

        let Some(rendered) = annote_core::render::render(source, true_size, &style, 1.0, backdrop_img.as_ref()) else {
            self.lib_notice(annote_core::words::library::PICTURE_SAVE_FAILED);
            return;
        };
        let Some(png) = rendered.to_png() else {
            self.lib_notice(annote_core::words::library::PICTURE_SAVE_FAILED);
            return;
        };

        let downloads = self.sv.files.downloads_dir();
        let file_name = annote_core::picture::export_file_name(id, |name| downloads.join(name).exists());
        let target = downloads.join(&file_name);

        if std::fs::create_dir_all(&downloads).is_ok() && std::fs::write(&target, &png).is_ok() {
            self.library.editor.is_saved = true;
            self.lib_notice(annote_core::words::library::SAVED_TO_DOWNLOADS);
        } else {
            self.lib_notice(annote_core::words::library::PICTURE_SAVE_FAILED);
        }
    }

    fn editor_revert(&mut self) {
        let ed = &self.library.editor;
        if !ed.open {
            return;
        }
        let Some(id) = ed.item_id else { return };
        if self.sv.vault.set_edited(id, None).unwrap_or(false) {
            self.refresh();
            self.library.editor.has_edit = false;
        }
    }

    fn editor_add_background(&mut self, _name: String, data: String) {
        let ed = &mut self.library.editor;
        if !ed.open {
            return;
        }
        let Some(bytes) = super::b64_decode(&data) else {
            self.library.editor.add_failed = true;
            self.lib_notice(annote_core::words::library::BACKGROUND_REFUSED);
            return;
        };

        let png = annote_core::image_import::png_from_bytes(&bytes);
        let Some(png_bytes) = png else {
            self.library.editor.add_failed = true;
            self.lib_notice(annote_core::words::library::BACKGROUND_REFUSED);
            return;
        };

        let bg_lib = BackgroundLibrary::new(BackgroundLibrary::folder_in(self.sv.vault.root()));
        match bg_lib.add_png(&png_bytes) {
            Ok(bg_name) => {
                self.library.editor.add_failed = false;
                self.library.editor.style.background = PictureBackground::Image(bg_name);
                self.library.editor.added = bg_lib.names();
                self.editor_render_preview(false);
            }
            Err(_) => {
                self.library.editor.add_failed = true;
                self.lib_notice(annote_core::words::library::BACKGROUND_REFUSED);
            }
        }
    }

    fn editor_remove_background(&mut self, name: String) {
        let ed = &mut self.library.editor;
        if !ed.open {
            return;
        }
        let bg_lib = BackgroundLibrary::new(BackgroundLibrary::folder_in(self.sv.vault.root()));
        let removed = bg_lib.remove(&name, |p| (self.sv.vault.trasher)(p).map(|_| ()));
        if removed {
            if self.library.editor.style.background == PictureBackground::Image(name) {
                self.library.editor.style.background = PictureStyle::default().background;
            }
            self.library.editor.added = bg_lib.names();
            self.editor_render_preview(false);
        }
    }

    /// The shell moved: the project, the selected item, the mode, the page, or the window closed. Reset what belongs to the old place.
    pub fn editor_nav(&mut self, n: Nav) {
        match n {
            Nav::Item | Nav::Page | Nav::Project | Nav::Closed => {
                if self.library.editor.open {
                    self.editor_close();
                }
            }
            Nav::Mode | Nav::Query => {}
        }
    }

    pub fn fill_editor(&self) -> View {
        let ed = &self.library.editor;
        View {
            open: ed.open,
            item_id: ed.item_id,
            style: StyleDto::from(&ed.style),
            preview: ed.preview.clone(),
            preview_is_draft: ed.preview_is_draft,
            output_size: ed.output_size.clone(),
            added: ed.added.clone(),
            add_failed: ed.add_failed,
            has_edit: ed.has_edit,
            can_save: ed.open && !ed.unreadable && ed.source.is_some(),
            is_saved: ed.is_saved,
            is_default: ed.style == PictureStyle::default(),
            unreadable: ed.unreadable,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::app::fakes::Rig;
    use crate::app::services::Files;
    use annote_core::item::{Kind, Props};
    use serde_json::Value;

    fn state(r: &mut Rig, json: &str) -> Value {
        serde_json::from_str(&r.model.library_command_json(json)).expect("state is JSON")
    }

    fn make_test_png(w: usize, h: usize) -> Vec<u8> {
        let mut b = Bitmap::new(w, h);
        for y in 0..h {
            for x in 0..w {
                if y < h / 2 {
                    b.set_px(x, y, [220, 40, 40, 255]);
                } else {
                    b.set_px(x, y, [40, 100, 220, 255]);
                }
            }
        }
        b.to_png().unwrap()
    }

    fn add_image_item(r: &mut Rig, w: usize, h: usize) -> i64 {
        let p = r.model.projects[0].id.clone();
        let png = make_test_png(w, h);
        let it = r
            .model
            .sv
            .vault
            .add(Kind::Image, "A shot", Props::default(), Some(&png), "a note", &p, 1_797_681_600)
            .unwrap();
        r.model.refresh();
        it.id
    }

    fn add_note_item(r: &mut Rig) -> i64 {
        let p = r.model.projects[0].id.clone();
        let it = r.model
            .sv
            .vault
            .add(Kind::Note, "A note", Props::default(), None, "a note", &p, 1_797_681_600)
            .unwrap();
        r.model.refresh();
        it.id
    }

    #[test]
    fn open_only_with_a_picture() {
        let mut r = Rig::new();
        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);

        let note_id = add_note_item(&mut r);
        let s = state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{note_id}}}"#));
        assert_eq!(s["editor"]["open"], false, "opening a note item does nothing");

        let img_id = add_image_item(&mut r, 100, 80);
        let s = state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{img_id}}}"#));
        assert_eq!(s["editor"]["open"], true);
        assert_eq!(s["editor"]["itemId"], img_id);
        assert!(s["editor"]["preview"].is_string());
        assert_eq!(s["editor"]["unreadable"], false);
        assert_eq!(s["editor"]["canSave"], true);

        r.cleanup();
    }

    #[test]
    fn style_change_changes_the_preview() {
        let mut r = Rig::new();
        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let id = add_image_item(&mut r, 120, 80);

        let s1 = state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{id}}}"#));
        let prev1 = s1["editor"]["preview"].as_str().unwrap().to_string();

        let s2 = state(&mut r, r#"{"area":"editor","op":"setPadding","value":80}"#);
        let prev2 = s2["editor"]["preview"].as_str().unwrap().to_string();
        assert_ne!(prev1, prev2, "padding change updates preview");

        let s3 = state(&mut r, r#"{"area":"editor","op":"setBackgroundPreset","preset":"midnight"}"#);
        let prev3 = s3["editor"]["preview"].as_str().unwrap().to_string();
        assert_ne!(prev2, prev3, "preset change updates preview");

        let s4 = state(&mut r, r#"{"area":"editor","op":"reset"}"#);
        assert_eq!(s4["editor"]["isDefault"], true);

        r.cleanup();
    }

    #[test]
    fn save_writes_an_edit_file_and_sets_edited_and_leaves_original() {
        let mut r = Rig::new();
        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let id = add_image_item(&mut r, 100, 80);

        let it_before = r.model.item(id).unwrap().clone();
        let orig_path = r.model.sv.vault.image_path(&it_before).unwrap();
        let orig_bytes = std::fs::read(&orig_path).unwrap();

        state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{id}}}"#));
        state(&mut r, r#"{"area":"editor","op":"setPadding","value":60}"#);
        let s = state(&mut r, r#"{"area":"editor","op":"save"}"#);

        assert_eq!(s["editor"]["open"], false, "save closes the editor");
        let it_after = r.model.item(id).unwrap();
        assert!(it_after.edited.is_some(), "edited path is set");
        assert_eq!(std::fs::read(&orig_path).unwrap(), orig_bytes, "original image is unchanged");

        let edited_path = r.model.sv.vault.shown_image_path(it_after).unwrap();
        assert!(edited_path.exists(), "edit file exists");
        assert_ne!(edited_path, orig_path, "edit file is distinct from original");

        r.cleanup();
    }

    #[test]
    fn save_twice_replaces_with_one_edit_file_left() {
        let mut r = Rig::new();
        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let id = add_image_item(&mut r, 100, 80);

        state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{id}}}"#));
        state(&mut r, r#"{"area":"editor","op":"setPadding","value":50}"#);
        state(&mut r, r#"{"area":"editor","op":"save"}"#);

        let it1 = r.model.item(id).unwrap();
        let edit1 = it1.edited.clone().unwrap();

        state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{id}}}"#));
        state(&mut r, r#"{"area":"editor","op":"setPadding","value":90}"#);
        state(&mut r, r#"{"area":"editor","op":"save"}"#);

        let it2 = r.model.item(id).unwrap();
        let edit2 = it2.edited.clone().unwrap();

        assert_ne!(edit1, edit2, "second save produces a new edit file");
        let project_dir = r.model.sv.vault.root().join(&it2.project);
        assert!(!project_dir.join(&edit1).exists(), "old edit file was removed/trashed");
        assert!(project_dir.join(&edit2).exists(), "new edit file exists");

        r.cleanup();
    }

    #[test]
    fn save_to_downloads_writes_into_downloads_and_second_save_makes_different_name() {
        let mut r = Rig::new();
        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let id = add_image_item(&mut r, 100, 80);

        state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{id}}}"#));
        let s1 = state(&mut r, r#"{"area":"editor","op":"saveToDownloads"}"#);
        assert_eq!(s1["editor"]["open"], true, "editor remains open after saveToDownloads");
        assert_eq!(s1["editor"]["isSaved"], true);

        let dl = r.files.downloads_dir();
        let file1 = dl.join(format!("Annote {id}.png"));
        assert!(file1.exists(), "first download file exists: {:?}", file1);

        let s2 = state(&mut r, r#"{"area":"editor","op":"saveToDownloads"}"#);
        assert_eq!(s2["editor"]["isSaved"], true);
        let file2 = dl.join(format!("Annote {id} 2.png"));
        assert!(file2.exists(), "second download file has distinct name: {:?}", file2);

        r.cleanup();
    }

    #[test]
    fn revert_clears_edited() {
        let mut r = Rig::new();
        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let id = add_image_item(&mut r, 100, 80);

        state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{id}}}"#));
        state(&mut r, r#"{"area":"editor","op":"save"}"#);
        assert!(r.model.item(id).unwrap().edited.is_some());

        state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{id}}}"#));
        let s = state(&mut r, r#"{"area":"editor","op":"revert"}"#);
        assert_eq!(s["editor"]["hasEdit"], false);
        assert!(r.model.item(id).unwrap().edited.is_none(), "revert clears edited property");

        r.cleanup();
    }

    #[test]
    fn custom_background_add_and_remove() {
        let mut r = Rig::new();
        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let id = add_image_item(&mut r, 100, 80);

        state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{id}}}"#));
        let bg_png = make_test_png(40, 40);
        let bg_b64 = super::super::b64_encode(&bg_png);

        let s = state(
            &mut r,
            &format!(r#"{{"area":"editor","op":"addBackground","name":"custom.png","data":"{bg_b64}"}}"#),
        );
        assert_eq!(s["editor"]["addFailed"], false);
        let added = s["editor"]["added"].as_array().unwrap();
        assert_eq!(added.len(), 1);
        let bg_name = added[0].as_str().unwrap().to_string();
        assert!(bg_name.starts_with("bg-"));

        let s_rem = state(&mut r, &format!(r#"{{"area":"editor","op":"removeBackground","name":"{bg_name}"}}"#));
        let added_after = s_rem["editor"]["added"].as_array().unwrap();
        assert_eq!(added_after.len(), 0);

        r.cleanup();
    }

    #[test]
    fn close_drops_the_draft_and_leaving_the_item_closes_the_editor() {
        let mut r = Rig::new();
        state(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        let id1 = add_image_item(&mut r, 100, 80);
        let id2 = add_image_item(&mut r, 120, 90);

        state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{id1}}}"#));
        assert!(r.model.library.editor.open);

        // Close command
        let s = state(&mut r, r#"{"area":"editor","op":"close"}"#);
        assert_eq!(s["editor"]["open"], false);

        // Reopen, then leave item
        state(&mut r, &format!(r#"{{"area":"editor","op":"open","id":{id1}}}"#));
        assert!(r.model.library.editor.open);

        // Selecting another item sends Nav::Item, which closes editor
        let s2 = state(&mut r, &format!(r#"{{"area":"frame","op":"selectItem","id":{id2}}}"#));
        assert_eq!(s2["editor"]["open"], false);

        r.cleanup();
    }

    #[test]
    fn timing_sharp_render_1600x1000() {
        let src_png = make_test_png(1600, 1000);
        let bmp = Bitmap::from_png(&src_png).unwrap();
        let size = Size::new(1600.0, 1000.0);
        let style = PictureStyle::default();

        let start = std::time::Instant::now();
        let rendered = annote_core::render::render(&bmp, size, &style, 1.0, None).expect("render succeeds");
        let duration = start.elapsed();
        assert!(rendered.width > 0);
        println!("Checked on the Mac: sharp render of 1600x1000 took {:?}", duration);
    }
}
