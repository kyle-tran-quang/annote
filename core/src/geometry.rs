//! Port of `Geometry.swift`: notch width, Cocoa/Quartz conversion, window snapping, the reveal zone and the corner test.
//! `Point`, `Size` and `Rect` stand in for `CGPoint`, `CGSize` and `CGRect`. All maths is `f64`, in Swift's operation order.
//!
//! `ItemSelection.swift` is not ported: no fixture folder covers it.

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Point {
    pub x: f64,
    pub y: f64,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Size {
    pub w: f64,
    pub h: f64,
}

/// `CGRect`. `w` and `h` may be negative as in Swift; the accessors read the standardized rectangle, like `CGRect.minX` and `.width`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
}

impl Point {
    pub const ZERO: Point = Point { x: 0.0, y: 0.0 };
    pub fn new(x: f64, y: f64) -> Point {
        Point { x, y }
    }
}

impl Size {
    pub const ZERO: Size = Size { w: 0.0, h: 0.0 };
    pub fn new(w: f64, h: f64) -> Size {
        Size { w, h }
    }
}

impl Rect {
    pub fn new(x: f64, y: f64, w: f64, h: f64) -> Rect {
        Rect { x, y, w, h }
    }
    /// `CGRect.width`: always the absolute value.
    pub fn width(&self) -> f64 {
        self.w.abs()
    }
    pub fn height(&self) -> f64 {
        self.h.abs()
    }
    pub fn min_x(&self) -> f64 {
        if self.w < 0.0 { self.x + self.w } else { self.x }
    }
    pub fn min_y(&self) -> f64 {
        if self.h < 0.0 { self.y + self.h } else { self.y }
    }
    pub fn max_x(&self) -> f64 {
        if self.w < 0.0 { self.x } else { self.x + self.w }
    }
    pub fn max_y(&self) -> f64 {
        if self.h < 0.0 { self.y } else { self.y + self.h }
    }
    pub fn mid_x(&self) -> f64 {
        self.min_x() + self.width() / 2.0
    }
    pub fn mid_y(&self) -> f64 {
        self.min_y() + self.height() / 2.0
    }
    /// `CGRect.contains(_ point:)`: left and top edges are inside, right and bottom edges are not.
    pub fn contains(&self, p: Point) -> bool {
        p.x >= self.min_x() && p.x < self.max_x() && p.y >= self.min_y() && p.y < self.max_y()
    }
    /// `CGRect.insetBy(dx:dy:)`.
    pub fn inset_by(&self, dx: f64, dy: f64) -> Rect {
        Rect::new(self.min_x() + dx, self.min_y() + dy, self.width() - 2.0 * dx, self.height() - 2.0 * dy)
    }
}

/// `NotchGeometry.width`.
pub fn notch_width(screen_width: f64, left: f64, right: f64) -> f64 {
    f64::max(0.0, screen_width - left - right)
}

/// `Quartz.fromCocoa`.
pub fn from_cocoa(p: Point, primary_height: f64) -> Point {
    Point::new(p.x, primary_height - p.y)
}

/// `Quartz.toCocoa`.
pub fn to_cocoa(r: Rect, primary_height: f64) -> Rect {
    Rect::new(r.min_x(), primary_height - r.max_y(), r.width(), r.height())
}

#[derive(Clone, Debug, PartialEq)]
pub struct WindowInfo {
    pub id: u32,
    pub pid: i32,
    pub app: String,
    pub title: String,
    /// Quartz coordinates, points.
    pub frame: Rect,
    pub layer: i64,
    pub alpha: f64,
}

/// `WindowSnap.topWindow`. `windows` is front to back.
pub fn top_window(p: Point, windows: &[WindowInfo], excluding_pid: i32) -> Option<&WindowInfo> {
    windows.iter().find(|w| {
        w.pid != excluding_pid
            && w.layer == 0
            && w.alpha > 0.05
            && w.frame.width() >= 40.0
            && w.frame.height() >= 40.0
            && w.frame.contains(p)
    })
}

/// `WindowSnap.label`: the app and window title under a point.
pub fn window_label(p: Point, windows: &[WindowInfo], excluding_pid: i32) -> Option<(&str, &str)> {
    top_window(p, windows, excluding_pid).map(|w| (w.app.as_str(), w.title.as_str()))
}

/// `WindowSnap.isDrag` with the default threshold of 4.
pub fn is_drag(a: Point, b: Point) -> bool {
    is_drag_with(a, b, 4.0)
}

pub fn is_drag_with(a: Point, b: Point, threshold: f64) -> bool {
    (a.x - b.x).hypot(a.y - b.y) >= threshold
}

/// `WindowSnap.rect`.
pub fn selection_rect(a: Point, b: Point) -> Rect {
    Rect::new(a.x.min(b.x), a.y.min(b.y), (a.x - b.x).abs(), (a.y - b.y).abs())
}

/// `WindowSnap.sizeText`: "1586 x 1026", no thousands separator.
pub fn size_text(r: Rect) -> String {
    format!("{} x {}", r.width().round() as i64, r.height().round() as i64)
}

pub const REVEAL_ZONE_WIDTH: f64 = 80.0;
pub const REVEAL_ZONE_HEIGHT: f64 = 4.0;
pub const REVEAL_MARGIN: f64 = 8.0;

/// `RevealGeometry.zone`: a strip flush with the top edge, reaching 1 pt past it.
pub fn reveal_zone(screen: Rect) -> Rect {
    Rect::new(screen.mid_x() - REVEAL_ZONE_WIDTH / 2.0, screen.max_y() - REVEAL_ZONE_HEIGHT, REVEAL_ZONE_WIDTH, REVEAL_ZONE_HEIGHT + 1.0)
}

/// `RevealGeometry.keep`.
pub fn reveal_keep(screen: Rect, panel: Rect) -> Rect {
    let bottom = panel.min_y() - REVEAL_MARGIN;
    Rect::new(panel.min_x() - REVEAL_MARGIN, bottom, panel.width() + 2.0 * REVEAL_MARGIN, screen.max_y() + 1.0 - bottom)
}

/// A screen corner, as `CornerGeometry.corner` answers it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Corner {
    Tl,
    Tr,
    Bl,
    Br,
}

/// `CornerGeometry.corner`. `p` and `frames` are Cocoa coordinates; frames are grown by 1 so the top and right edges count.
pub fn corner_at(p: Point, frames: &[Rect], inset: f64) -> Option<Corner> {
    let f = frames.iter().find(|f| f.inset_by(-1.0, -1.0).contains(p))?;
    let left = p.x <= f.min_x() + inset;
    let right = p.x >= f.max_x() - inset;
    let bottom = p.y <= f.min_y() + inset;
    let top = p.y >= f.max_y() - inset;
    if left && top {
        Some(Corner::Tl)
    } else if right && top {
        Some(Corner::Tr)
    } else if left && bottom {
        Some(Corner::Bl)
    } else if right && bottom {
        Some(Corner::Br)
    } else {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::Value;

    fn pt(v: &Value) -> Point {
        Point::new(v["x"].as_f64().unwrap(), v["y"].as_f64().unwrap())
    }
    fn rc(v: &Value) -> Rect {
        Rect::new(v["x"].as_f64().unwrap(), v["y"].as_f64().unwrap(), v["w"].as_f64().unwrap(), v["h"].as_f64().unwrap())
    }
    fn near(a: f64, b: f64) -> bool {
        (a - b).abs() <= 1e-9
    }
    fn assert_rect(got: Rect, exp: &Value, what: &str) {
        let e = rc(exp);
        assert!(near(got.x, e.x) && near(got.y, e.y) && near(got.w, e.w) && near(got.h, e.h), "{what}: {got:?} vs {e:?}");
    }

    #[test]
    fn notch() {
        for c in cases("geometry/notch-width.json") {
            let i = &c["input"];
            let got = notch_width(i["screenWidth"].as_f64().unwrap(), i["left"].as_f64().unwrap(), i["right"].as_f64().unwrap());
            assert!(near(got, c["expected"].as_f64().unwrap()), "{}", name(&c));
        }
    }

    #[test]
    fn quartz() {
        let d = load("geometry/quartz.json");
        for c in d["fromCocoa"].as_array().unwrap() {
            let i = &c["input"];
            let got = from_cocoa(pt(&i["p"]), i["primaryHeight"].as_f64().unwrap());
            assert_eq!(got, pt(&c["expected"]), "{}", name(c));
        }
        for c in d["toCocoa"].as_array().unwrap() {
            let i = &c["input"];
            let got = to_cocoa(rc(&i["rect"]), i["primaryHeight"].as_f64().unwrap());
            assert_rect(got, &c["expected"], &name(c));
        }
    }

    #[test]
    fn drag() {
        for c in cases("geometry/is-drag.json") {
            let i = &c["input"];
            assert_eq!(is_drag(pt(&i["from"]), pt(&i["to"])), c["expected"].as_bool().unwrap(), "{}", name(&c));
        }
    }

    #[test]
    fn selection() {
        for c in cases("geometry/selection-rect.json") {
            let i = &c["input"];
            assert_rect(selection_rect(pt(&i["from"]), pt(&i["to"])), &c["expected"], &name(&c));
        }
    }

    #[test]
    fn sizes() {
        for c in cases("geometry/size-text.json") {
            assert_eq!(size_text(rc(&c["input"]["rect"])), c["expected"].as_str().unwrap(), "{}", name(&c));
        }
    }

    #[test]
    fn snap() {
        let d = load("geometry/window-snap.json");
        let windows: Vec<WindowInfo> = d["windows"]
            .as_array()
            .unwrap()
            .iter()
            .map(|w| WindowInfo {
                id: w["id"].as_u64().unwrap() as u32,
                pid: w["pid"].as_i64().unwrap() as i32,
                app: w["app"].as_str().unwrap().into(),
                title: w["title"].as_str().unwrap().into(),
                frame: rc(&w["frame"]),
                layer: w["layer"].as_i64().unwrap(),
                alpha: w["alpha"].as_f64().unwrap(),
            })
            .collect();
        for c in d["cases"].as_array().unwrap() {
            let i = &c["input"];
            let p = pt(&i["point"]);
            let pid = i["excludingPID"].as_i64().unwrap() as i32;
            let top = top_window(p, &windows, pid).map(|w| w.id);
            assert_eq!(top.map(i64::from), c["expected"]["topWindowID"].as_i64(), "{}", name(c));
            let label = window_label(p, &windows, pid);
            match &c["expected"]["label"] {
                Value::Null => assert!(label.is_none(), "{}", name(c)),
                l => assert_eq!(label, Some((l["app"].as_str().unwrap(), l["window"].as_str().unwrap())), "{}", name(c)),
            }
        }
    }

    #[test]
    fn reveal_and_corner_share_the_hot_corner_fixtures() {
        for c in cases("hot-corner/reveal.json") {
            let i = &c["input"];
            let (screen, panel) = (rc(&i["screen"]), rc(&i["panel"]));
            assert_rect(reveal_zone(screen), &c["expected"]["zone"], &name(&c));
            assert_rect(reveal_keep(screen, panel), &c["expected"]["keep"], &name(&c));
        }
        for c in cases("hot-corner/pointer.json") {
            let i = &c["input"];
            let frames: Vec<Rect> = i["frames"].as_array().unwrap().iter().map(rc).collect();
            let got = corner_at(pt(&i["point"]), &frames, i["inset"].as_f64().unwrap()).map(|k| match k {
                Corner::Tl => "tl",
                Corner::Tr => "tr",
                Corner::Bl => "bl",
                Corner::Br => "br",
            });
            assert_eq!(got, c["expected"].as_str(), "{}", name(&c));
        }
    }
}
