//! AREA: themes. Owner: the themes agent. The Themes canvas: theme groups, layout and the camera, from core theme_canvas, themes and item_relations.
//! Replace the placeholders below. The names `State`, `View`, `Cmd`, `themes_cmd`, `themes_nav` and `fill_themes` are the contract with `mod.rs`: keep them.

use annote_core::item_relations::ItemRelations;
use annote_core::theme_canvas::{CanvasView, Point, Rect, Size, ThemeCanvasLayout};
use annote_core::themes::{self, LibraryTheme};
use serde::{Deserialize, Serialize};

use super::Nav;
use crate::app::model::AppModel;

// MARK: State

/// What this area remembers between commands. Lives in `Library`. Fields may be `pub(crate)`: other areas read, only this area writes.
pub struct State {
    /// The camera onto the canvas.
    pub(crate) view: CanvasView,
    /// Current zoom stop (0 = Close-up, 3 = Big picture). Matches Mac's `themeStop.rawValue - 1`.
    pub(crate) stop: i64,
    /// The viewport size that was last reported, so a re-layout can keep the view.
    pub(crate) viewport: Size,
    /// Cached (project id + item count + item text hash) → layout and relations. Recomputed only when items change.
    cached: Option<ThemeCache>,
    /// Whether the initial placement has been done for the current project.
    placed: bool,
}

struct ThemeCache {
    /// A key that changes when items change.
    key: (Option<String>, usize, u64),
    /// Theme list that produced the layout (kept for relations caching).
    #[allow(dead_code)]
    themes: Vec<LibraryTheme>,
    layout: ThemeCanvasLayout,
    /// Lazy: computed on first hover. None while no hover has been asked.
    #[allow(dead_code)]
    relations: Option<ItemRelations>,
}

impl Default for State {
    fn default() -> Self {
        State { view: CanvasView::default(), stop: 3, viewport: Size { width: 0.0, height: 0.0 }, cached: None, placed: false }
    }
}

// MARK: View

/// What the page draws for this area. Sent inside `LibState` as `{ "themes": { .. } }`. Mirror it in `windows/ui/src/library/themes/types.ts`.
#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct View {
    /// The theme groups, each with its title and the ids of its cards.
    pub groups: Vec<ViewGroup>,
    /// All cards (items) with their position and size in canvas units.
    pub cards: Vec<ViewCard>,
    /// The world bounds of the whole layout.
    pub bounds: ViewRect,
    /// Current camera scale.
    pub scale: f64,
    /// Pan offset in screen units.
    pub offset_x: f64,
    pub offset_y: f64,
    /// Zoom stop 0–3 (0 = Close-up, 3 = Big picture).
    pub stop: i64,
    /// True once a first placement has been done and there is something to draw.
    pub placed: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ViewGroup {
    pub theme_id: String,
    pub title: String,
    pub is_other: bool,
    /// Hub centre in canvas units.
    pub hub_x: f64,
    pub hub_y: f64,
    /// Canvas-unit bounding box.
    pub bounds: ViewRect,
    /// Title area in canvas units (the room kept clear).
    pub title_rect: ViewRect,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ViewCard {
    pub id: i64,
    pub theme_id: String,
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ViewRect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

// MARK: Cmd

/// Page to model. JSON: `{ "area": "themes", "op": "camelCaseVariant", ..camelCaseFields }`.
#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum Cmd {
    /// Jump to a zoom stop (0–3). The page sends this when a zoom button is pressed.
    SetThemeStop { stop: i64 },
    /// Step the zoom by a number of stops (positive = zoom in = smaller stop number).
    ZoomBy { steps: i64 },
    /// Pan the canvas (screen units). Clamped by `keeping`.
    Pan { dx: f64, dy: f64 },
    /// The page's viewport resized. The model recomputes home and clamps the view.
    SetView { width: f64, height: f64 },
    /// Return to the home (big picture) view.
    ResetCanvas,
}

// MARK: AppModel impl

impl AppModel {
    pub fn themes_cmd(&mut self, c: Cmd) {
        match c {
            Cmd::SetThemeStop { stop } => self.themes_set_stop(stop),
            Cmd::ZoomBy { steps } => {
                // Positive steps = zoom out (larger stop). Negative steps = zoom in (smaller stop).
                let new_stop = (self.library.themes.stop + steps).clamp(0, 3);
                self.themes_set_stop(new_stop);
            }
            Cmd::Pan { dx, dy } => {
                let st = &mut self.library.themes;
                if !st.placed {
                    return;
                }
                let new_view = st.view.panned(Size { width: dx, height: dy });
                let bounds = st.cached.as_ref().map(|c| c.layout.bounds).unwrap_or(Rect::ZERO);
                st.view = new_view.keeping(bounds, st.viewport, CanvasView::MARGIN);
            }
            Cmd::SetView { width, height } => {
                let st = &mut self.library.themes;
                st.viewport = Size { width, height };
                // If placed, clamp to keep the canvas visible.
                if st.placed {
                    let bounds = st.cached.as_ref().map(|c| c.layout.bounds).unwrap_or(Rect::ZERO);
                    st.view = st.view.keeping(bounds, st.viewport, CanvasView::MARGIN);
                } else {
                    self.themes_try_place();
                }
            }
            Cmd::ResetCanvas => {
                self.themes_reset_camera();
            }
        }
    }

    /// The shell moved: the project, the selected item, the mode, the page, or the window closed. Reset what belongs to the old place.
    pub fn themes_nav(&mut self, n: Nav) {
        match n {
            Nav::Project | Nav::Closed => {
                // A project change or close resets everything and returns to Big picture (stop 3), matching the Mac.
                let st = &mut self.library.themes;
                st.view = CanvasView::default();
                st.stop = 3;
                st.placed = false;
                st.cached = None;
            }
            _ => {}
        }
    }

    pub fn fill_themes(&self) -> View {
        let st = &self.library.themes;
        let Some(ref cache) = st.cached else {
            // No layout yet — still report the camera state.
            return View { stop: st.stop, placed: false, ..View::default() };
        };
        if cache.layout.clusters.is_empty() {
            return View { stop: st.stop, placed: false, ..View::default() };
        }
        let groups: Vec<ViewGroup> = cache
            .layout
            .clusters
            .iter()
            .map(|c| ViewGroup {
                theme_id: c.theme_id.clone(),
                title: c.title.clone(),
                is_other: c.is_other,
                hub_x: c.hub.x,
                hub_y: c.hub.y,
                bounds: rect_view(&c.bounds),
                title_rect: rect_view(&c.title_rect),
            })
            .collect();

        let cards: Vec<ViewCard> = cache
            .layout
            .clusters
            .iter()
            .flat_map(|c| {
                c.cards.iter().map(|card| ViewCard {
                    id: card.id,
                    theme_id: c.theme_id.clone(),
                    x: card.rect.x,
                    y: card.rect.y,
                    width: card.rect.width,
                    height: card.rect.height,
                })
            })
            .collect();

        View {
            groups,
            cards,
            bounds: rect_view(&cache.layout.bounds),
            scale: st.view.scale,
            offset_x: st.view.offset.x,
            offset_y: st.view.offset.y,
            stop: st.stop,
            placed: st.placed,
        }
    }
}

// MARK: private helpers on AppModel

impl AppModel {
    /// (Re)compute theme groups and layout if the project's items have changed.
    fn themes_ensure_layout(&mut self) {
        let project = self.library.frame.project.clone();
        let items: Vec<_> = match &project {
            Some(p) => self.items.iter().filter(|i| i.project == *p).cloned().collect(),
            None => return, // All projects: no Themes mode
        };
        let key = themes_cache_key(&project, &items);
        if self.library.themes.cached.as_ref().is_some_and(|c| c.key == key) {
            return; // Nothing changed.
        }
        let theme_list = themes::group(&items);
        let canvas_themes: Vec<_> = theme_list
            .iter()
            .map(|t| annote_core::theme_canvas::CanvasTheme { id: t.id(), name: t.name.clone(), items: t.items.clone(), is_other: t.is_other })
            .collect();
        let layout = if canvas_themes.is_empty() { ThemeCanvasLayout::empty() } else { ThemeCanvasLayout::make(&canvas_themes) };
        self.library.themes.cached = Some(ThemeCache { key, themes: theme_list, layout, relations: None });
        // After a re-layout, if already placed, clamp the view so it still shows content.
        let st = &mut self.library.themes;
        if st.placed && st.cached.as_ref().is_some_and(|c| c.layout.clusters.is_empty()) {
            st.placed = false;
        } else if st.placed {
            let bounds = st.cached.as_ref().map(|c| c.layout.bounds).unwrap_or(Rect::ZERO);
            st.view = st.view.keeping(bounds, st.viewport, CanvasView::MARGIN);
        }
    }

    /// Place the camera at the requested stop, if the viewport is known.
    fn themes_try_place(&mut self) {
        self.themes_ensure_layout();
        let st = &mut self.library.themes;
        if st.placed {
            return;
        }
        if st.viewport.width <= 0.0 || st.viewport.height <= 0.0 {
            return;
        }
        let bounds = match st.cached.as_ref() {
            Some(c) if !c.layout.clusters.is_empty() => c.layout.bounds,
            _ => return,
        };
        // Start at Big picture (stop 3), which is the whole canvas view, matching the Mac's initial `themeStop = .bigPicture`.
        let home = CanvasView::home(bounds, st.viewport, CanvasView::PADDING);
        st.view = home;
        st.stop = 3;
        st.placed = true;
    }

    fn themes_reset_camera(&mut self) {
        self.themes_ensure_layout();
        let st = &mut self.library.themes;
        if !st.placed {
            return;
        }
        let bounds = st.cached.as_ref().map(|c| c.layout.bounds).unwrap_or(Rect::ZERO);
        let home = CanvasView::home(bounds, st.viewport, CanvasView::PADDING);
        st.view = home;
        st.stop = 3;
    }

    fn themes_set_stop(&mut self, stop: i64) {
        let stop = stop.clamp(0, 3);
        self.themes_ensure_layout();
        let st = &mut self.library.themes;
        if !st.placed {
            return;
        }
        let bounds = st.cached.as_ref().map(|c| c.layout.bounds).unwrap_or(Rect::ZERO);
        let home = CanvasView::home(bounds, st.viewport, CanvasView::PADDING);
        let new_view = if stop >= 3 {
            home
        } else {
            let s = CanvasView::stop_scale(stop, home.scale);
            // Zoom into the current viewport centre.
            let centre = Point { x: st.viewport.width / 2.0, y: st.viewport.height / 2.0 };
            st.view.zoomed_to(s, centre, home.scale * 0.5).keeping(bounds, st.viewport, CanvasView::MARGIN)
        };
        st.view = new_view;
        st.stop = stop;
    }
}

// MARK: helpers

fn rect_view(r: &annote_core::theme_canvas::Rect) -> ViewRect {
    ViewRect { x: r.x, y: r.y, width: r.width, height: r.height }
}

fn themes_cache_key(project: &Option<String>, items: &[annote_core::item::Item]) -> (Option<String>, usize, u64) {
    // A key that changes whenever the text content of items changes (note, title, props).
    // Uses a simple FNV-style hash over what the grouping reads.
    let mut h: u64 = 14695981039346656037;
    for item in items {
        for text in themes::texts(item) {
            for b in text.bytes() {
                h = h.wrapping_mul(1099511628211).wrapping_add(b as u64);
            }
        }
        h = h.wrapping_mul(1099511628211).wrapping_add(item.id as u64);
    }
    (project.clone(), items.len(), h)
}

// MARK: Tests

#[cfg(test)]
mod tests {
    use crate::app::fakes::Rig;

    fn open_project(r: &mut Rig) -> String {
        let p = r.model.projects[0].id.clone();
        r.model.library_command_json(r#"{"area":"frame","op":"open","item":null}"#);
        r.model.library_command_json(&format!(r#"{{"area":"frame","op":"selectProject","project":"{p}"}}"#));
        p
    }

    fn state(r: &mut Rig, json: &str) -> serde_json::Value {
        serde_json::from_str(&r.model.library_command_json(json)).expect("state is valid JSON")
    }

    fn add_note(r: &mut Rig, project: &str, note: &str, t: i64) -> i64 {
        let it = r.model.sv.vault.add(annote_core::item::Kind::Note, note, Default::default(), None, note, project, t).unwrap();
        r.model.refresh();
        it.id
    }

    /// Add items so that `word` appears in MIN_GROUP (3) items but not all, so it passes the ceiling filter.
    /// We add `count` items sharing the word plus extra "noise" items to lift the ceiling above `count`.
    fn add_themed_items(r: &mut Rig, project: &str, word: &str, count: usize) -> Vec<i64> {
        let mut ids = Vec::new();
        // These share the keyword.
        for i in 0..count {
            let note = format!("{word} interface design iteration {i}");
            let id = add_note(r, project, &note, 1_797_681_600 + i as i64);
            ids.push(id);
        }
        // Add extra noise items so the UBIQUITY ceiling allows the shared word.
        // With count + extra items, ceiling = floor((count+extra) * 0.6). We need ceiling >= count.
        // extra = count * 2 gives ceiling = floor((3*count) * 0.6) = floor(count * 1.8) >= count for count>=2.
        for i in 0..(count * 2) {
            let note = format!("unrelated topic alpha beta gamma delta epsilon zeta {i}");
            add_note(r, project, &note, 1_797_681_700 + i as i64);
        }
        ids
    }

    #[test]
    fn groups_appear_when_items_share_words() {
        let mut r = Rig::new();
        let p = open_project(&mut r);
        // Need MIN_GROUP (3) items sharing enough distinctive words to form a theme.
        add_themed_items(&mut r, &p, "checkout", 4);
        // Provide a viewport so placement can happen.
        let s = state(&mut r, r#"{"area":"themes","op":"setView","width":1200,"height":800}"#);
        let groups = s["themes"]["groups"].as_array().unwrap();
        assert!(!groups.is_empty(), "expected at least one theme group, got none");
        r.cleanup();
    }

    #[test]
    fn layout_card_count_equals_item_count() {
        let mut r = Rig::new();
        let p = open_project(&mut r);
        let ids = add_themed_items(&mut r, &p, "checkout", 5);
        let s = state(&mut r, r#"{"area":"themes","op":"setView","width":1200,"height":800}"#);
        let cards = s["themes"]["cards"].as_array().unwrap();
        // Every added item that ended up in a theme should be in cards.
        // The canvas only contains items that are in a theme group.
        let card_ids: Vec<i64> = cards.iter().map(|c| c["id"].as_i64().unwrap()).collect();
        for id in &ids {
            assert!(card_ids.contains(id), "item {id} missing from canvas cards");
        }
        r.cleanup();
    }

    #[test]
    fn zoom_stops_clamp_at_both_ends() {
        let mut r = Rig::new();
        let p = open_project(&mut r);
        add_themed_items(&mut r, &p, "checkout", 4);
        state(&mut r, r#"{"area":"themes","op":"setView","width":1200,"height":800}"#);

        // Try to go below stop 0 (Close-up)
        let s = state(&mut r, r#"{"area":"themes","op":"setThemeStop","stop":-5}"#);
        assert_eq!(s["themes"]["stop"], 0, "stop should clamp to 0");

        // Try to go above stop 3 (Big picture)
        let s = state(&mut r, r#"{"area":"themes","op":"setThemeStop","stop":99}"#);
        assert_eq!(s["themes"]["stop"], 3, "stop should clamp to 3");

        r.cleanup();
    }

    #[test]
    fn zoom_by_clamps_at_ends() {
        let mut r = Rig::new();
        let p = open_project(&mut r);
        add_themed_items(&mut r, &p, "checkout", 4);
        state(&mut r, r#"{"area":"themes","op":"setView","width":1200,"height":800}"#);

        // We start at stop 3 (Big picture). ZoomBy steps=-100 should clamp to 0.
        let s = state(&mut r, r#"{"area":"themes","op":"zoomBy","steps":-100}"#);
        assert_eq!(s["themes"]["stop"], 0, "zoom_by should clamp to 0");

        // Now at stop 0. ZoomBy steps=100 should clamp to 3.
        let s = state(&mut r, r#"{"area":"themes","op":"zoomBy","steps":100}"#);
        assert_eq!(s["themes"]["stop"], 3, "zoom_by should clamp to 3");

        r.cleanup();
    }

    #[test]
    fn pan_stays_inside_content() {
        let mut r = Rig::new();
        let p = open_project(&mut r);
        add_themed_items(&mut r, &p, "checkout", 4);
        state(&mut r, r#"{"area":"themes","op":"setView","width":1200,"height":800}"#);

        // A very large pan should still keep the canvas reachable.
        let s = state(&mut r, r#"{"area":"themes","op":"pan","dx":999999,"dy":999999}"#);
        let scale = s["themes"]["scale"].as_f64().unwrap();
        let offset_x = s["themes"]["offsetX"].as_f64().unwrap();
        let offset_y = s["themes"]["offsetY"].as_f64().unwrap();
        let bounds_x = s["themes"]["bounds"]["x"].as_f64().unwrap();
        let bounds_w = s["themes"]["bounds"]["width"].as_f64().unwrap();
        let bounds_y = s["themes"]["bounds"]["y"].as_f64().unwrap();
        let _bounds_h = s["themes"]["bounds"]["height"].as_f64().unwrap();
        // The screen-space max_x of the bounds should be < viewport width (1200) + margin and > some minimum.
        let screen_max_x = (bounds_x + bounds_w) * scale + offset_x;
        let screen_min_y = bounds_y * scale + offset_y;
        assert!(screen_max_x >= 10.0, "canvas was panned completely off screen to the left: screen_max_x={screen_max_x}");
        assert!(screen_min_y <= 1200.0, "canvas was panned completely off screen to the bottom: screen_min_y={screen_min_y}");

        r.cleanup();
    }

    #[test]
    fn project_change_resets_camera() {
        let mut r = Rig::new();
        let p = open_project(&mut r);
        add_themed_items(&mut r, &p, "checkout", 4);
        state(&mut r, r#"{"area":"themes","op":"setView","width":1200,"height":800}"#);
        // Zoom in.
        state(&mut r, r#"{"area":"themes","op":"setThemeStop","stop":0}"#);

        // Switch to a different project (or back to All projects).
        let s = state(&mut r, r#"{"area":"frame","op":"selectProject","project":null}"#);
        assert_eq!(s["themes"]["stop"], 3, "stop should reset to Big picture on project change");
        assert_eq!(s["themes"]["placed"], false, "placed should reset on project change");

        r.cleanup();
    }

    #[test]
    fn reset_canvas_returns_to_big_picture() {
        let mut r = Rig::new();
        let p = open_project(&mut r);
        add_themed_items(&mut r, &p, "checkout", 4);
        state(&mut r, r#"{"area":"themes","op":"setView","width":1200,"height":800}"#);
        state(&mut r, r#"{"area":"themes","op":"setThemeStop","stop":0}"#);

        let s = state(&mut r, r#"{"area":"themes","op":"resetCanvas"}"#);
        assert_eq!(s["themes"]["stop"], 3, "resetCanvas should return to Big picture");

        r.cleanup();
    }

    #[test]
    fn empty_project_gives_no_groups() {
        let mut r = Rig::new();
        let p = open_project(&mut r);
        // Add fewer than MIN_GROUP items — no theme should form.
        add_note(&mut r, &p, "checkout alpha beta", 1_797_681_600);
        add_note(&mut r, &p, "checkout alpha gamma", 1_797_681_601);
        let s = state(&mut r, r#"{"area":"themes","op":"setView","width":1200,"height":800}"#);
        // With only 2 items there are no themes.
        let groups = s["themes"]["groups"].as_array().unwrap();
        assert!(groups.is_empty(), "expected no groups for fewer than MIN_GROUP items");
        r.cleanup();
    }

    #[test]
    fn window_close_resets_state() {
        let mut r = Rig::new();
        let p = open_project(&mut r);
        add_themed_items(&mut r, &p, "checkout", 4);
        state(&mut r, r#"{"area":"themes","op":"setView","width":1200,"height":800}"#);

        let s = state(&mut r, r#"{"area":"frame","op":"close"}"#);
        assert_eq!(s["themes"]["placed"], false, "placed should be false after window close");
        assert_eq!(s["themes"]["stop"], 3, "stop should be 3 after window close");
        r.cleanup();
    }
}
