//! Hot corners and the autohide zone (`HotCorner.swift`, plus `CornerGeometry` and `RevealGeometry` from `Geometry.swift`).
//!
//! The list of corners comes from the OS, never from the app: the shell reads the `com.apple.dock` value and passes it in.
//! Rectangles use Cocoa coordinates (origin at the bottom left, y up). The Windows shell converts its own first.

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Corner {
    Tl,
    Tr,
    Bl,
    Br,
}

impl Corner {
    pub const ALL: [Corner; 4] = [Corner::Tl, Corner::Tr, Corner::Bl, Corner::Br];

    pub fn raw(self) -> &'static str {
        match self {
            Corner::Tl => "tl",
            Corner::Tr => "tr",
            Corner::Bl => "bl",
            Corner::Br => "br",
        }
    }

    pub fn from_raw(s: &str) -> Option<Corner> {
        Corner::ALL.into_iter().find(|c| c.raw() == s)
    }

    pub fn title(self) -> &'static str {
        match self {
            Corner::Tl => "Top left",
            Corner::Tr => "Top right",
            Corner::Bl => "Bottom left",
            Corner::Br => "Bottom right",
        }
    }

    /// `defaults read com.apple.dock wvous-<tl|tr|bl|br>-corner`
    pub fn defaults_key(self) -> String {
        format!("wvous-{}-corner", self.raw())
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CornerStatus {
    pub corner: Corner,
    /// None means the OS leaves the corner free.
    pub mac_action: Option<String>,
}

impl CornerStatus {
    pub fn is_free(&self) -> bool {
        self.mac_action.is_none()
    }
}

/// ASSUMED except 14 (see `HotCorner.swift`). A value that is not in this table counts as taken, because guessing
/// "free" would take over a real macOS action.
fn action(v: i64) -> Option<&'static str> {
    Some(match v {
        2 => "Mission Control",
        3 => "Application Windows",
        4 => "Desktop",
        5 => "Start Screen Saver",
        6 => "Disable Screen Saver",
        7 => "Dashboard",
        10 => "Put Display to Sleep",
        11 => "Launchpad",
        12 => "Notification Center",
        13 => "Lock Screen",
        14 => "Quick Note",
        _ => return None,
    })
}

/// ASSUMED: unset, 0 and 1 mean free.
pub fn status(corner: Corner, value: Option<i64>) -> CornerStatus {
    match value {
        Some(v) if v != 0 && v != 1 => CornerStatus { corner, mac_action: Some(action(v).unwrap_or("another action").to_string()) },
        _ => CornerStatus { corner, mac_action: None },
    }
}

/// The four corners in the order tl, tr, bl, br. `value` gives what the OS holds for a corner.
pub fn all(value: impl Fn(Corner) -> Option<i64>) -> Vec<CornerStatus> {
    Corner::ALL.iter().map(|&c| status(c, value(c))).collect()
}

/// On Windows no corner is taken by the OS.
pub fn all_free() -> Vec<CornerStatus> {
    all(|_| None)
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
}

impl Rect {
    pub fn new(x: f64, y: f64, w: f64, h: f64) -> Rect {
        Rect { x, y, w, h }
    }
    pub fn min_x(&self) -> f64 {
        self.x
    }
    pub fn min_y(&self) -> f64 {
        self.y
    }
    pub fn max_x(&self) -> f64 {
        self.x + self.w
    }
    pub fn max_y(&self) -> f64 {
        self.y + self.h
    }
    pub fn mid_x(&self) -> f64 {
        self.x + self.w / 2.0
    }
    /// `CGRect.contains(point)`: the right and top edges are outside.
    pub fn contains(&self, px: f64, py: f64) -> bool {
        px >= self.min_x() && px < self.max_x() && py >= self.min_y() && py < self.max_y()
    }
    /// `CGRect.insetBy(dx:dy:)`.
    pub fn inset_by(&self, dx: f64, dy: f64) -> Rect {
        Rect { x: self.x + dx, y: self.y + dy, w: self.w - 2.0 * dx, h: self.h - 2.0 * dy }
    }
}

/// Which corner a pointer is in. The pointer can sit exactly on the top or right edge, which `contains` excludes, so frames
/// are grown by 1. `inset` is how near a corner counts.
pub fn corner_at(px: f64, py: f64, frames: &[Rect], inset: f64) -> Option<Corner> {
    let f = frames.iter().find(|f| f.inset_by(-1.0, -1.0).contains(px, py))?;
    let left = px <= f.min_x() + inset;
    let right = px >= f.max_x() - inset;
    let bottom = py <= f.min_y() + inset;
    let top = py >= f.max_y() - inset;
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

/// Autohide on a screen with no notch.
pub mod reveal {
    use super::Rect;

    pub const ZONE_WIDTH: f64 = 80.0;
    pub const ZONE_HEIGHT: f64 = 4.0;
    pub const MARGIN: f64 = 8.0;

    /// A thin strip flush with the top edge, reaching 1 pt past it.
    pub fn zone(screen: Rect) -> Rect {
        Rect { x: screen.mid_x() - ZONE_WIDTH / 2.0, y: screen.max_y() - ZONE_HEIGHT, w: ZONE_WIDTH, h: ZONE_HEIGHT + 1.0 }
    }

    /// The live island, a margin around it, and the gap up to the top edge. Inside it the island stays.
    pub fn keep(screen: Rect, panel: Rect) -> Rect {
        let bottom = panel.min_y() - MARGIN;
        Rect { x: panel.min_x() - MARGIN, y: bottom, w: panel.w + 2.0 * MARGIN, h: screen.max_y() + 1.0 - bottom }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::Value as J;

    fn corner(v: &J) -> Corner {
        Corner::from_raw(v.as_str().unwrap()).unwrap()
    }

    fn rect(v: &J) -> Rect {
        Rect::new(v["x"].as_f64().unwrap(), v["y"].as_f64().unwrap(), v["w"].as_f64().unwrap(), v["h"].as_f64().unwrap())
    }

    fn near(a: Rect, b: Rect, n: &str) {
        for (x, y) in [(a.x, b.x), (a.y, b.y), (a.w, b.w), (a.h, b.h)] {
            assert!((x - y).abs() < 1e-9, "{n}: {a:?} vs {b:?}");
        }
    }

    #[test]
    fn status_cases() {
        let f = load("hot-corner/status.json");
        let cs = f["cases"].as_array().unwrap();
        assert!(!cs.is_empty());
        for c in cs {
            let got = status(corner(&c["input"]["corner"]), c["input"]["value"].as_i64());
            assert_eq!(got.mac_action.as_deref(), c["expected"]["macAction"].as_str(), "{}", name(c));
            assert_eq!(got.is_free(), c["expected"]["isFree"].as_bool().unwrap(), "{}", name(c));
        }
        for t in f["cornerTitles"].as_array().unwrap() {
            let k = corner(&t["corner"]);
            assert_eq!(k.title(), t["title"].as_str().unwrap());
            assert_eq!(k.defaults_key(), t["defaultsKey"].as_str().unwrap());
        }
    }

    #[test]
    fn all_cases() {
        for c in cases("hot-corner/all.json") {
            let vals = &c["input"]["values"];
            let got = all(|k| vals[k.raw()].as_i64());
            let e = c["expected"].as_array().unwrap();
            assert_eq!(got.len(), e.len());
            for (g, e) in got.iter().zip(e) {
                assert_eq!(g.corner, corner(&e["corner"]), "{}", name(&c));
                assert_eq!(g.mac_action.as_deref(), e["macAction"].as_str(), "{}", name(&c));
                assert_eq!(g.is_free(), e["isFree"].as_bool().unwrap(), "{}", name(&c));
            }
        }
    }

    #[test]
    fn nothing_is_taken_on_windows() {
        let s = all_free();
        assert_eq!(s.len(), 4);
        assert!(s.iter().all(CornerStatus::is_free));
    }

    #[test]
    fn pointer_cases() {
        let cs = cases("hot-corner/pointer.json");
        assert!(!cs.is_empty());
        for c in cs {
            let i = &c["input"];
            let frames: Vec<Rect> = i["frames"].as_array().unwrap().iter().map(rect).collect();
            let got = corner_at(i["point"]["x"].as_f64().unwrap(), i["point"]["y"].as_f64().unwrap(), &frames, i["inset"].as_f64().unwrap());
            assert_eq!(got.map(Corner::raw), c["expected"].as_str(), "{}", name(&c));
        }
    }

    #[test]
    fn reveal_cases() {
        let f = load("hot-corner/reveal.json");
        let k = &f["constants"];
        assert_eq!(reveal::ZONE_WIDTH, k["zoneWidth"].as_f64().unwrap());
        assert_eq!(reveal::ZONE_HEIGHT, k["zoneHeight"].as_f64().unwrap());
        assert_eq!(reveal::MARGIN, k["margin"].as_f64().unwrap());
        for c in f["cases"].as_array().unwrap() {
            let screen = rect(&c["input"]["screen"]);
            let panel = rect(&c["input"]["panel"]);
            near(reveal::zone(screen), rect(&c["expected"]["zone"]), &name(c));
            near(reveal::keep(screen, panel), rect(&c["expected"]["keep"]), &name(c));
        }
    }
}
