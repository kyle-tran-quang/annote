//! The Themes canvas (PRD 5.9). Pure geometry. Same rules as `Sources/AnnoteCore/ThemeCanvas.swift`.
//!
//! Three pieces: where things sit (`ThemeCanvasLayout`), how the window looks at them (`CanvasView`), and what the pointer is on
//! (`ThemeFocus`). The placement order, the loop structure and the comparison operators follow Swift exactly, because the order in
//! which spots are tried decides which one is free.

use crate::text;
use crate::words::library::OTHER_THEME;
use std::collections::BTreeMap;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Point {
    pub x: f64,
    pub y: f64,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Size {
    pub width: f64,
    pub height: f64,
}

/// `CGRect`: origin and size. `max_x` is `x + width`, `mid_x` is `x + width / 2`, as in CoreGraphics.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl Point {
    pub const ZERO: Point = Point { x: 0.0, y: 0.0 };
}

impl Rect {
    pub const ZERO: Rect = Rect { x: 0.0, y: 0.0, width: 0.0, height: 0.0 };

    pub fn new(x: f64, y: f64, width: f64, height: f64) -> Rect {
        Rect { x, y, width, height }
    }
    pub fn min_x(&self) -> f64 {
        self.x
    }
    pub fn min_y(&self) -> f64 {
        self.y
    }
    pub fn max_x(&self) -> f64 {
        self.x + self.width
    }
    pub fn max_y(&self) -> f64 {
        self.y + self.height
    }
    pub fn mid_x(&self) -> f64 {
        self.x + self.width / 2.0
    }
    pub fn mid_y(&self) -> f64 {
        self.y + self.height / 2.0
    }
    /// True when the two overlap by more than an edge. Fine for rectangles with a width and a height, which is all the canvas holds.
    pub fn intersects(&self, o: &Rect) -> bool {
        !(self.max_x() <= o.min_x() || o.max_x() <= self.min_x() || self.max_y() <= o.min_y() || o.max_y() <= self.min_y())
    }
    pub fn union(&self, o: &Rect) -> Rect {
        let x0 = self.min_x().min(o.min_x());
        let y0 = self.min_y().min(o.min_y());
        let x1 = self.max_x().max(o.max_x());
        let y1 = self.max_y().max(o.max_y());
        Rect { x: x0, y: y0, width: x1 - x0, height: y1 - y0 }
    }
    pub fn offset_by(&self, dx: f64, dy: f64) -> Rect {
        Rect { x: self.x + dx, y: self.y + dy, width: self.width, height: self.height }
    }
    pub fn inset_by(&self, dx: f64, dy: f64) -> Rect {
        Rect { x: self.x + dx, y: self.y + dy, width: self.width - 2.0 * dx, height: self.height - 2.0 * dy }
    }
    /// `applying(CGAffineTransform(translationX:y:))`: the corners move, and the size is worked out from them.
    fn translated(&self, tx: f64, ty: f64) -> Rect {
        let x0 = self.x + tx;
        let x1 = self.max_x() + tx;
        let y0 = self.y + ty;
        let y1 = self.max_y() + ty;
        Rect { x: x0, y: y0, width: x1 - x0, height: y1 - y0 }
    }
}

// MARK: the window onto the canvas

/// Zoom and pan. Screen = world * scale + offset.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct CanvasView {
    pub scale: f64,
    pub offset: Point,
}

impl CanvasView {
    pub const MAX_SCALE: f64 = 3.0;
    /// The smallest scale anything may use, whatever the content size.
    pub const FLOOR_SCALE: f64 = 0.04;
    pub const CLOSE_UP_SCALE: f64 = 1.5;
    pub const BIG_PICTURE_CAP: f64 = 0.7;
    /// Swift's default `padding`.
    pub const PADDING: f64 = 60.0;
    /// Swift's default `margin` of `keeping`.
    pub const MARGIN: f64 = 140.0;

    pub fn new(scale: f64, offset: Point) -> CanvasView {
        CanvasView { scale, offset }
    }

    pub fn to_screen(&self, p: Point) -> Point {
        Point { x: p.x * self.scale + self.offset.x, y: p.y * self.scale + self.offset.y }
    }
    pub fn to_world(&self, p: Point) -> Point {
        Point { x: (p.x - self.offset.x) / self.scale, y: (p.y - self.offset.y) / self.scale }
    }
    pub fn to_screen_rect(&self, r: Rect) -> Rect {
        Rect {
            x: r.min_x() * self.scale + self.offset.x,
            y: r.min_y() * self.scale + self.offset.y,
            width: r.width * self.scale,
            height: r.height * self.scale,
        }
    }
    pub fn panned(&self, d: Size) -> CanvasView {
        CanvasView { scale: self.scale, offset: Point { x: self.offset.x + d.width, y: self.offset.y + d.height } }
    }

    /// A new scale that keeps the world point under `anchor` where it is.
    pub fn zoomed_to(&self, new_scale: f64, anchor: Point, min_scale: f64) -> CanvasView {
        let s = Self::MAX_SCALE.min(min_scale.max(Self::FLOOR_SCALE).max(new_scale));
        let w = self.to_world(anchor);
        CanvasView { scale: s, offset: Point { x: anchor.x - w.x * s, y: anchor.y - w.y * s } }
    }
    pub fn zoomed_by(&self, factor: f64, anchor: Point, min_scale: f64) -> CanvasView {
        self.zoomed_to(self.scale * factor, anchor, min_scale)
    }

    /// The scale at which `world` fits in `viewport` with `padding` all round. Never above 1.
    pub fn fit_scale(world: Rect, viewport: Size, padding: f64) -> f64 {
        if !(world.width > 0.0 && world.height > 0.0 && viewport.width > 0.0 && viewport.height > 0.0) {
            return 1.0;
        }
        let s = ((viewport.width - 2.0 * padding) / world.width).min((viewport.height - 2.0 * padding) / world.height);
        1.0_f64.min(Self::FLOOR_SCALE.max(s))
    }

    /// The view that shows the whole canvas, centred.
    pub fn home(world: Rect, viewport: Size, padding: f64) -> CanvasView {
        let s = Self::BIG_PICTURE_CAP.min(Self::fit_scale(world, viewport, padding));
        CanvasView { scale: s, offset: Point { x: viewport.width / 2.0 - world.mid_x() * s, y: viewport.height / 2.0 - world.mid_y() * s } }
    }

    /// The scale of stop `k` (0 to 3), where `big` is the scale of `home`.
    pub fn stop_scale(k: i64, big: f64) -> f64 {
        let c = Self::CLOSE_UP_SCALE;
        let b = big.min(c);
        c * (b / c).powf(k.clamp(0, 3) as f64 / 3.0)
    }
    /// The stop a scale is nearest to.
    pub fn nearest_stop(scale: f64, big: f64) -> i64 {
        let c = Self::CLOSE_UP_SCALE;
        let b = big.min(c);
        if !(scale > 0.0 && b < c) {
            return 0;
        }
        (1.0_f64.min(0.0_f64.max((scale / c).ln() / (b / c).ln())) * 3.0).round() as i64
    }

    /// A view between this one and `target`. The scale moves evenly in its log. `t` 0 is this view and 1 is `target`.
    pub fn blended(&self, target: &CanvasView, t: f64, viewport: Size) -> CanvasView {
        let c = Point { x: viewport.width / 2.0, y: viewport.height / 2.0 };
        let a = self.to_world(c);
        let b = target.to_world(c);
        let s = (self.scale.ln() * (1.0 - t) + target.scale.ln() * t).exp();
        let w = Point { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t };
        CanvasView { scale: s, offset: Point { x: c.x - w.x * s, y: c.y - w.y * s } }
    }

    /// Moves the view just enough that at least `margin` points of `world` stay on screen.
    pub fn keeping(&self, world: Rect, viewport: Size, margin: f64) -> CanvasView {
        if !(world.width > 0.0 && world.height > 0.0) {
            return *self;
        }
        let r = self.to_screen_rect(world);
        let m = margin.min(viewport.width / 3.0).min(viewport.height / 3.0).min(r.width).min(r.height);
        let mut dx = 0.0;
        let mut dy = 0.0;
        if r.max_x() < m {
            dx = m - r.max_x();
        } else if r.min_x() > viewport.width - m {
            dx = (viewport.width - m) - r.min_x();
        }
        if r.max_y() < m {
            dy = m - r.max_y();
        } else if r.min_y() > viewport.height - m {
            dy = (viewport.height - m) - r.min_y();
        }
        if dx == 0.0 && dy == 0.0 {
            *self
        } else {
            self.panned(Size { width: dx, height: dy })
        }
    }
}

impl Default for CanvasView {
    fn default() -> CanvasView {
        CanvasView { scale: 1.0, offset: Point::ZERO }
    }
}

// MARK: the layout

/// The part of `LibraryTheme` the canvas reads.
#[derive(Clone, Debug, PartialEq)]
pub struct CanvasTheme {
    pub id: String,
    pub name: String,
    pub items: Vec<i64>,
    pub is_other: bool,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Card {
    pub id: i64,
    pub rect: Rect,
}

impl Card {
    pub fn center(&self) -> Point {
        Point { x: self.rect.mid_x(), y: self.rect.mid_y() }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Cluster {
    pub theme_id: String,
    /// What the title says: the theme's name, or "Other".
    pub title: String,
    pub is_other: bool,
    pub hub: Point,
    /// Room kept clear for the title, so no card sits under it.
    pub title_rect: Rect,
    pub cards: Vec<Card>,
    pub bounds: Rect,
}

/// A line from one item to a related one, from the edge of one card to the edge of the other.
#[derive(Clone, Debug, PartialEq)]
pub struct Link {
    /// The item at the far end.
    pub id: i64,
    pub from: Point,
    pub to: Point,
}

#[derive(Clone, Debug, PartialEq)]
pub struct ThemeCanvasLayout {
    pub clusters: Vec<Cluster>,
    pub bounds: Rect,
    /// The theme each item is in.
    pub owner: BTreeMap<i64, String>,
}

pub const CARD_WIDTH: f64 = 200.0;
pub const ASPECT: f64 = 1.6;
const SIZE_CLASSES: [f64; 3] = [0.85, 1.0, 1.15];
const CARD_GAP: f64 = 26.0;
const CLUSTER_GAP: f64 = 110.0;
const SPIRAL_STEP: f64 = 34.0;
const CLUSTER_STEP: f64 = 60.0;
const GOLDEN: f64 = 2.399963229728653;
const TITLE_FONT: f64 = 40.0;
const MIN_TITLE_FONT: f64 = 9.0;
const MAX_TITLE_FONT: f64 = 22.0;
const WRAP_CHARS: i64 = 14;

/// The integer mix behind the sizes and the spiral. Wraps like Swift's `&*` and `&+`.
pub fn mix(a: i64, b: i64) -> u64 {
    let mut z = (a as u64).wrapping_mul(0x9E3779B97F4A7C15).wrapping_add((b as u64).wrapping_mul(0xBF58476D1CE4E5B9));
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
    z ^ (z >> 31)
}

pub fn unit(a: i64, b: i64) -> f64 {
    (mix(a, b) >> 11) as f64 / (1u64 << 53) as f64
}

/// Items differ a little in size. Fixed by the item's number.
pub fn card_size(id: i64) -> Size {
    let w = CARD_WIDTH * SIZE_CLASSES[(mix(id, 7) % SIZE_CLASSES.len() as u64) as usize];
    Size { width: w, height: w / ASPECT }
}

/// How a name is broken over lines: the width it wraps to and the number of lines, in canvas points at the title font.
pub fn title_wrap(name: &str) -> (f64, i64) {
    let letter = TITLE_FONT * 0.58;
    let collapsed = text::collapse_ws(name);
    let longest = collapsed.split(' ').filter(|w| !w.is_empty()).map(text::count).max().unwrap_or(1) as f64;
    let wrap = longest.max(WRAP_CHARS as f64) * letter;
    let total = text::count(name).max(1) as f64 * letter;
    (wrap.min((total * 1.25).max(letter * 3.0)), 1.max(3.min((total / wrap).ceil() as i64)))
}

/// The room kept clear for a title and its count, in canvas points.
pub fn title_room(name: &str) -> Size {
    let (width, lines) = title_wrap(name);
    Size { width: width * 1.1 + 2.0 * CARD_GAP, height: lines as f64 * TITLE_FONT * 1.2 + TITLE_FONT * 0.6 + 2.0 * CARD_GAP }
}

/// How a title is set at `scale`: the type size, the count's size, and the width its name wraps to, in screen points.
pub fn title_style(name: &str, scale: f64) -> (f64, f64, f64) {
    let font = MAX_TITLE_FONT.min(MIN_TITLE_FONT.max(TITLE_FONT * scale));
    (font, 10.0_f64.min(8.0_f64.max(font * 0.42)), title_wrap(name).0 * font / TITLE_FONT)
}

fn arrange(theme: &CanvasTheme, name: &str) -> (Rect, Vec<Card>) {
    let room = title_room(name);
    let title = Rect { x: -room.width / 2.0, y: -room.height / 2.0, width: room.width, height: room.height };
    let avoid = title;
    let mut cards: Vec<Card> = Vec::new();
    let mut t: i64 = 0;
    let mut ids = theme.items.clone();
    ids.sort();
    for id in ids {
        let size = card_size(id);
        loop {
            let a = t as f64 * GOLDEN + (unit(id, t) - 0.5) * 0.5;
            let r = SPIRAL_STEP * (t as f64).sqrt() * (0.94 + 0.12 * unit(id, t + 1000));
            t += 1;
            let rect = Rect { x: a.cos() * r * 1.25 - size.width / 2.0, y: a.sin() * r - size.height / 2.0, width: size.width, height: size.height };
            if rect.intersects(&avoid) {
                continue;
            }
            if cards.iter().any(|c| c.rect.inset_by(-CARD_GAP, -CARD_GAP).intersects(&rect)) {
                continue;
            }
            cards.push(Card { id, rect });
            break;
        }
    }
    (title, cards)
}

/// True when a cluster's obstacles, moved to `q`, keep `CLUSTER_GAP` from every cluster already placed.
fn clear(obstacles: &[Rect], bounds: &Rect, q: Point, placed: &[Cluster]) -> bool {
    let moved = bounds.offset_by(q.x, q.y).inset_by(-CLUSTER_GAP, -CLUSTER_GAP);
    for c in placed.iter().filter(|c| moved.intersects(&c.bounds)) {
        let theirs: Vec<Rect> = std::iter::once(c.title_rect).chain(c.cards.iter().map(|k| k.rect)).collect();
        for o in obstacles {
            let r = o.offset_by(q.x, q.y).inset_by(-CLUSTER_GAP, -CLUSTER_GAP);
            if theirs.iter().any(|t| t.intersects(&r)) {
                return false;
            }
        }
    }
    true
}

/// Where a line from the middle of `r` toward `p` leaves `r`.
pub fn edge_point(r: Rect, p: Point) -> Point {
    let dx = p.x - r.mid_x();
    let dy = p.y - r.mid_y();
    if dx == 0.0 && dy == 0.0 {
        return Point { x: r.mid_x(), y: r.mid_y() };
    }
    let tx = if dx == 0.0 { f64::INFINITY } else { (r.width / 2.0) / dx.abs() };
    let ty = if dy == 0.0 { f64::INFINITY } else { (r.height / 2.0) / dy.abs() };
    let t = tx.min(ty);
    Point { x: r.mid_x() + dx * t, y: r.mid_y() + dy * t }
}

impl ThemeCanvasLayout {
    pub fn empty() -> ThemeCanvasLayout {
        ThemeCanvasLayout { clusters: Vec::new(), bounds: Rect::ZERO, owner: BTreeMap::new() }
    }

    pub fn make(themes: &[CanvasTheme]) -> ThemeCanvasLayout {
        let mut placed: Vec<Cluster> = Vec::new();
        let mut owner: BTreeMap<i64, String> = BTreeMap::new();
        for theme in themes.iter().filter(|t| !t.items.is_empty()) {
            let name: &str = if theme.is_other { OTHER_THEME } else { &theme.name };
            let (title, cards) = arrange(theme, name);
            let mut obstacles = vec![title];
            obstacles.extend(cards.iter().map(|c| c.rect));
            let local_bounds = obstacles.iter().skip(1).fold(title, |acc, r| acc.union(r));
            let mut p = Point::ZERO;
            if !placed.is_empty() {
                let mut t: i64 = 1;
                loop {
                    let a = t as f64 * GOLDEN;
                    let r = CLUSTER_STEP * (t as f64).sqrt();
                    let q = Point { x: a.cos() * r * 1.4, y: a.sin() * r };
                    t += 1;
                    if clear(&obstacles, &local_bounds, q, &placed) {
                        p = q;
                        break;
                    }
                }
            }
            placed.push(Cluster {
                theme_id: theme.id.clone(),
                title: name.to_string(),
                is_other: theme.is_other,
                hub: p,
                title_rect: title.translated(p.x, p.y),
                cards: cards.iter().map(|c| Card { id: c.id, rect: c.rect.translated(p.x, p.y) }).collect(),
                bounds: local_bounds.translated(p.x, p.y),
            });
            for id in &theme.items {
                owner.insert(*id, theme.id.clone());
            }
        }
        let first = placed.first().map_or(Rect::ZERO, |c| c.bounds);
        let all = placed.iter().skip(1).fold(first, |acc, c| acc.union(&c.bounds));
        ThemeCanvasLayout { clusters: placed, bounds: all, owner }
    }

    /// The lines from item `id` to each of `others`, in the order given. An item that is not on the canvas, or `id` itself, is skipped.
    pub fn links(&self, id: i64, others: &[i64]) -> Vec<Link> {
        let Some(home) = self.card(id) else { return Vec::new() };
        others
            .iter()
            .filter_map(|&o| {
                if o == id {
                    return None;
                }
                let other = self.card(o)?;
                Some(Link { id: o, from: edge_point(home.rect, other.center()), to: edge_point(other.rect, home.center()) })
            })
            .collect()
    }

    pub fn card(&self, id: i64) -> Option<&Card> {
        let t = self.owner.get(&id)?;
        self.cluster(t)?.cards.iter().find(|c| c.id == id)
    }

    pub fn cluster(&self, theme: &str) -> Option<&Cluster> {
        self.clusters.iter().find(|c| c.theme_id == theme)
    }
}

// MARK: what the pointer is on

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ThemeFocus {
    None,
    Item(i64),
}

impl ThemeFocus {
    /// The item under the pointer, or None when it is on nothing, or on an item that is no longer on the canvas.
    pub fn focused(&self, layout: &ThemeCanvasLayout) -> Option<i64> {
        match self {
            ThemeFocus::Item(id) if layout.owner.contains_key(id) => Some(*id),
            _ => None,
        }
    }
    pub fn is_focused(&self, id: i64, layout: &ThemeCanvasLayout) -> bool {
        self.focused(layout) == Some(id)
    }
    /// The lines to draw now: none unless the pointer is on an item.
    pub fn links(&self, layout: &ThemeCanvasLayout, related: impl Fn(i64) -> Vec<i64>) -> Vec<Link> {
        self.focused(layout).map_or_else(Vec::new, |id| layout.links(id, &related(id)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::Value;

    const EPS: f64 = 1e-9;

    fn near(a: f64, b: f64, what: &str) {
        assert!((a - b).abs() <= EPS, "{what}: got {a}, want {b}");
    }
    fn f(v: &Value) -> f64 {
        v.as_f64().unwrap_or_else(|| panic!("not a number: {v}"))
    }
    fn pt(v: &Value) -> Point {
        Point { x: f(&v["x"]), y: f(&v["y"]) }
    }
    fn size(v: &Value) -> Size {
        Size { width: f(&v["w"]), height: f(&v["h"]) }
    }
    fn rect(v: &Value) -> Rect {
        Rect { x: f(&v["x"]), y: f(&v["y"]), width: f(&v["w"]), height: f(&v["h"]) }
    }
    fn view(v: &Value) -> CanvasView {
        CanvasView { scale: f(&v["scale"]), offset: pt(&v["offset"]) }
    }
    fn same_pt(got: Point, want: &Value, what: &str) {
        near(got.x, f(&want["x"]), &format!("{what} x"));
        near(got.y, f(&want["y"]), &format!("{what} y"));
    }
    fn same_rect(got: Rect, want: &Value, what: &str) {
        near(got.x, f(&want["x"]), &format!("{what} x"));
        near(got.y, f(&want["y"]), &format!("{what} y"));
        near(got.width, f(&want["w"]), &format!("{what} w"));
        near(got.height, f(&want["h"]), &format!("{what} h"));
    }
    fn same_view(got: CanvasView, want: &Value, what: &str) {
        near(got.scale, f(&want["scale"]), &format!("{what} scale"));
        same_pt(got.offset, &want["offset"], what);
    }
    fn themes(v: &Value) -> Vec<CanvasTheme> {
        v.as_array()
            .unwrap()
            .iter()
            .map(|t| CanvasTheme {
                id: t["id"].as_str().unwrap().into(),
                name: t["name"].as_str().unwrap().into(),
                items: t["items"].as_array().unwrap().iter().map(|n| n.as_i64().unwrap()).collect(),
                is_other: t["isOther"].as_bool().unwrap(),
            })
            .collect()
    }
    fn layout_named(n: &str) -> ThemeCanvasLayout {
        let c = cases("canvas/layout.json").into_iter().find(|c| name(c) == n).unwrap();
        ThemeCanvasLayout::make(&themes(&c["input"]["themes"]))
    }

    #[test]
    fn layout_matches_swift() {
        let file = load("canvas/layout.json");
        assert_eq!(CARD_WIDTH, f(&file["constants"]["cardWidth"]));
        assert_eq!(ASPECT, f(&file["constants"]["aspect"]));
        for c in file["cases"].as_array().unwrap() {
            let n = name(c);
            let l = ThemeCanvasLayout::make(&themes(&c["input"]["themes"]));
            let e = &c["expected"];
            let want = e["clusters"].as_array().unwrap();
            assert_eq!(l.clusters.len(), want.len(), "{n}: clusters");
            for (i, (got, w)) in l.clusters.iter().zip(want).enumerate() {
                let at = format!("{n} cluster {i}");
                assert_eq!(got.theme_id, w["themeID"].as_str().unwrap(), "{at}");
                assert_eq!(got.title, w["title"].as_str().unwrap(), "{at}");
                assert_eq!(got.is_other, w["isOther"].as_bool().unwrap(), "{at}");
                same_pt(got.hub, &w["hub"], &format!("{at} hub"));
                same_rect(got.title_rect, &w["titleRect"], &format!("{at} titleRect"));
                same_rect(got.bounds, &w["bounds"], &format!("{at} bounds"));
                let wc = w["cards"].as_array().unwrap();
                assert_eq!(got.cards.len(), wc.len(), "{at}: cards");
                for (k, (gc, wk)) in got.cards.iter().zip(wc).enumerate() {
                    assert_eq!(gc.id, wk["id"].as_i64().unwrap(), "{at} card {k}");
                    same_rect(gc.rect, &wk["rect"], &format!("{at} card {k}"));
                }
            }
            same_rect(l.bounds, &e["bounds"], &format!("{n} bounds"));
            let owners: Vec<(i64, String)> = l.owner.iter().map(|(k, v)| (*k, v.clone())).collect();
            let want_owner: Vec<(i64, String)> =
                e["owner"].as_array().unwrap().iter().map(|o| (o["id"].as_i64().unwrap(), o["theme"].as_str().unwrap().to_string())).collect();
            assert_eq!(owners, want_owner, "{n}: owner");
        }
    }

    #[test]
    fn card_size_matches_swift() {
        for c in cases("canvas/card-size.json") {
            let s = card_size(c["input"]["id"].as_i64().unwrap());
            near(s.width, f(&c["expected"]["w"]), &name(&c));
            near(s.height, f(&c["expected"]["h"]), &name(&c));
        }
    }

    #[test]
    fn mix_matches_swift() {
        for c in cases("canvas/mix.json") {
            let (a, b) = (c["input"]["a"].as_i64().unwrap(), c["input"]["b"].as_i64().unwrap());
            let want: u64 = c["expected"]["mix"].as_str().unwrap().parse().unwrap();
            assert_eq!(mix(a, b), want, "{}", name(&c));
            near(unit(a, b), f(&c["expected"]["unit"]), &name(&c));
        }
    }

    #[test]
    fn title_matches_swift() {
        for c in cases("canvas/title.json") {
            let n = c["input"]["name"].as_str().unwrap();
            let e = &c["expected"];
            let (w, lines) = title_wrap(n);
            near(w, f(&e["wrap"]), &name(&c));
            assert_eq!(lines, e["lines"].as_i64().unwrap(), "{}", name(&c));
            let room = title_room(n);
            near(room.width, f(&e["room"]["w"]), &name(&c));
            near(room.height, f(&e["room"]["h"]), &name(&c));
            for s in e["style"].as_array().unwrap() {
                let (font, count, wrap) = title_style(n, f(&s["scale"]));
                near(font, f(&s["font"]), &name(&c));
                near(count, f(&s["countFont"]), &name(&c));
                near(wrap, f(&s["wrap"]), &name(&c));
            }
        }
    }

    #[test]
    fn links_match_swift() {
        let l = layout_named("four themes");
        for c in cases("canvas/links.json") {
            let to: Vec<i64> = c["input"]["to"].as_array().unwrap().iter().map(|n| n.as_i64().unwrap()).collect();
            let got = l.links(c["input"]["from"].as_i64().unwrap(), &to);
            let want = c["expected"].as_array().unwrap();
            assert_eq!(got.len(), want.len(), "{}", name(&c));
            for (g, w) in got.iter().zip(want) {
                assert_eq!(g.id, w["id"].as_i64().unwrap(), "{}", name(&c));
                same_pt(g.from, &w["from"], &name(&c));
                same_pt(g.to, &w["to"], &name(&c));
            }
        }
    }

    #[test]
    fn edge_point_matches_swift() {
        for c in cases("canvas/edge-point.json") {
            same_pt(edge_point(rect(&c["input"]["rect"]), pt(&c["input"]["toward"])), &c["expected"], &name(&c));
        }
    }

    #[test]
    fn focus_matches_swift() {
        let l = layout_named("four themes");
        for c in cases("canvas/focus.json") {
            let focus = match c["input"]["focus"].as_str().unwrap() {
                "none" => ThemeFocus::None,
                "item on canvas" => ThemeFocus::Item(101),
                "item not on canvas" => ThemeFocus::Item(9999),
                other => panic!("{other}"),
            };
            let e = &c["expected"];
            assert_eq!(focus.focused(&l), e["focused"].as_i64(), "{}", name(&c));
            assert_eq!(focus.is_focused(101, &l), e["isFocused101"].as_bool().unwrap(), "{}", name(&c));
            let got: Vec<i64> = focus.links(&l, |id| if id == 101 { vec![105, 121] } else { vec![] }).iter().map(|k| k.id).collect();
            let want: Vec<i64> = e["links"].as_array().unwrap().iter().map(|n| n.as_i64().unwrap()).collect();
            assert_eq!(got, want, "{}", name(&c));
        }
    }

    #[test]
    fn view_matches_swift() {
        let file = load("canvas/view.json");
        let k = &file["constants"];
        assert_eq!(CanvasView::MAX_SCALE, f(&k["maxScale"]));
        assert_eq!(CanvasView::FLOOR_SCALE, f(&k["floorScale"]));
        assert_eq!(CanvasView::CLOSE_UP_SCALE, f(&k["closeUpScale"]));
        assert_eq!(CanvasView::BIG_PICTURE_CAP, f(&k["bigPictureCap"]));
        for c in file["cases"].as_array().unwrap() {
            let n = name(c);
            let i = &c["input"];
            let e = &c["expected"];
            let has = |k: &str| i.get(k).is_some();
            if n.starts_with("home") {
                same_view(CanvasView::home(rect(&i["world"]), size(&i["viewport"]), CanvasView::PADDING), e, &n);
            } else if n.starts_with("fit") {
                near(CanvasView::fit_scale(rect(&i["world"]), size(&i["viewport"]), CanvasView::PADDING), f(e), &n);
            } else if n == "toScreen" {
                same_pt(view(&i["view"]).to_screen(pt(&i["world"])), e, &n);
            } else if n == "toWorld" {
                same_pt(view(&i["view"]).to_world(pt(&i["screen"])), e, &n);
            } else if n == "toScreen rect" {
                same_rect(view(&i["view"]).to_screen_rect(rect(&i["rect"])), e, &n);
            } else if n == "panned" {
                same_view(view(&i["view"]).panned(size(&i["by"])), e, &n);
            } else if n.starts_with("zoomed by") {
                same_view(view(&i["view"]).zoomed_by(f(&i["factor"]), pt(&i["anchor"]), f(&i["minScale"])), e, &n);
            } else if n.starts_with("zoomed to") {
                same_view(view(&i["view"]).zoomed_to(f(&i["to"]), pt(&i["anchor"]), f(&i["minScale"])), e, &n);
            } else if n.starts_with("stops") {
                let want = e.as_array().unwrap();
                for (k, w) in want.iter().enumerate() {
                    near(CanvasView::stop_scale(k as i64, f(&i["big"])), f(w), &format!("{n} {k}"));
                }
            } else if n == "stopScale clamps k" {
                near(CanvasView::stop_scale(-1, f(&i["big"])), f(&e[0]), &n);
                near(CanvasView::stop_scale(7, f(&i["big"])), f(&e[1]), &n);
            } else if n.starts_with("nearestStop") {
                assert_eq!(CanvasView::nearest_stop(f(&i["scale"]), f(&i["big"])), e.as_i64().unwrap(), "{n}");
            } else if n.starts_with("blended") {
                same_view(view(&i["from"]).blended(&view(&i["to"]), f(&i["t"]), size(&i["viewport"])), e, &n);
            } else if n.starts_with("keeping") {
                let margin = if has("margin") { f(&i["margin"]) } else { CanvasView::MARGIN };
                same_view(view(&i["view"]).keeping(rect(&i["world"]), size(&i["viewport"]), margin), e, &n);
            } else {
                panic!("unknown view case {n}");
            }
        }
    }
}
