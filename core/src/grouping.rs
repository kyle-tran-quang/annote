//! Port of `Sources/AnnoteApp/Library/LibraryGrouping.swift`: the Library timeline's grouping, zoom stops, search and layout.
//! AREA: timeline. Owner: the timeline agent. Fixtures: `core/fixtures/grouping/`.
//!
//! Dates are whole seconds since the epoch. The calendar is the shell's: `Grouping::offset` is the local UTC offset in
//! seconds that the Mac gets from its time zone (the fixtures use 0).

// The fold table is `themes/fold_table.rs`, loaded again by path so the data is written once. `themes::fold` is private,
// so this file keeps a copy of that one function. When `themes::fold` is `pub(crate)`, delete both and call it.
#[path = "themes/fold_table.rs"]
#[allow(dead_code, clippy::duplicate_mod)]
mod fold_table;

use crate::date;
use crate::item::Item;
use crate::text;
use crate::words;
use fold_table::{FOLD, STRIP};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GroupBy {
    Day,
    Week,
    Month,
}

impl GroupBy {
    pub fn as_str(self) -> &'static str {
        match self {
            GroupBy::Day => "day",
            GroupBy::Week => "week",
            GroupBy::Month => "month",
        }
    }
}

/// The four zoom stops. One control, four stops (PRD 5.8).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ZoomStop {
    CloseUp = 1,
    Medium,
    Small,
    BigPicture,
}

impl ZoomStop {
    pub const ALL: [ZoomStop; 4] = [ZoomStop::CloseUp, ZoomStop::Medium, ZoomStop::Small, ZoomStop::BigPicture];

    pub fn raw(self) -> i64 {
        self as i64
    }

    fn from_raw(n: i64) -> Option<ZoomStop> {
        Self::ALL.into_iter().find(|s| s.raw() == n)
    }

    pub fn by(self) -> GroupBy {
        match self {
            ZoomStop::CloseUp | ZoomStop::Medium => GroupBy::Day,
            ZoomStop::Small => GroupBy::Week,
            ZoomStop::BigPicture => GroupBy::Month,
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            ZoomStop::CloseUp => words::library::CLOSE_UP,
            ZoomStop::Medium => words::library::MEDIUM,
            ZoomStop::Small => words::library::SMALL,
            ZoomStop::BigPicture => words::library::BIG_PICTURE,
        }
    }

    /// What a screen reader says: the name and what the groups are.
    pub fn spoken(self) -> String {
        let g = match self.by() {
            GroupBy::Day => words::library::BY_DAY,
            GroupBy::Week => words::library::BY_WEEK,
            GroupBy::Month => words::library::BY_MONTH,
        };
        format!("{}, {g}", self.name())
    }

    /// One step bigger picture is +1, one step closer is -1. Stops at both ends.
    pub fn moved(self, steps: i64) -> ZoomStop {
        Self::from_raw((self.raw().saturating_add(steps)).clamp(1, 4)).unwrap_or(self)
    }

    /// Where the stop sits on the bar, 0 to 1.
    pub fn fraction(self) -> f64 {
        (self.raw() - 1) as f64 / 3.0
    }

    /// The nearest stop to a position on the bar. A half rounds away from zero, as Swift's `rounded()` does.
    pub fn nearest(fraction: f64) -> ZoomStop {
        let f = if fraction.is_nan() { 0.0 } else { fraction.clamp(0.0, 1.0) };
        Self::from_raw((f * 3.0).round() as i64 + 1).unwrap_or(ZoomStop::CloseUp)
    }

    /// From a stored number. Anything outside 1 to 4 means Close-up.
    pub fn stored(n: i64) -> ZoomStop {
        Self::from_raw(n).unwrap_or(ZoomStop::CloseUp)
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Group {
    /// "2026-12-08", "2026-W49" or "2026-12". Sorts the same as time.
    pub key: String,
    /// "Dec 8", "Week 49", "December".
    pub label: String,
    /// A custom heading, or the date or date range.
    pub heading: String,
    /// Newest first.
    pub items: Vec<Item>,
}

const MONTHS: [&str; 12] = [
    "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December",
];

fn month_name(m: u32) -> &'static str {
    MONTHS[(m.clamp(1, 12) - 1) as usize]
}

#[derive(Debug, Clone, Copy)]
pub struct Grouping {
    pub now: i64,
    /// Local UTC offset in seconds.
    pub offset: i64,
}

impl Grouping {
    pub fn new(now: i64, offset: i64) -> Grouping {
        Grouping { now, offset }
    }

    fn local(&self, secs: i64) -> i64 {
        secs + self.offset
    }

    /// "Dec 8", or "Dec 8, 2025" when the year is not this year.
    pub fn short_date(&self, secs: i64) -> String {
        let (y, m, d, ..) = date::civil(self.local(secs));
        let same = y == date::civil(self.local(self.now)).0;
        let mut s = format!("{} {d}", &month_name(m)[..3]);
        if !same {
            s.push_str(&format!(", {y}"));
        }
        s
    }

    /// "Jun 12, 23:45": the day as `short_date` writes it, then the time on a 24 hour clock.
    pub fn capture_stamp(&self, secs: i64) -> String {
        let (_, _, _, h, mi, ..) = date::civil(self.local(secs));
        format!("{}, {h:02}:{mi:02}", self.short_date(secs))
    }

    pub fn key(&self, secs: i64, by: GroupBy) -> String {
        let l = self.local(secs);
        match by {
            GroupBy::Day => {
                let (y, m, d, ..) = date::civil(l);
                format!("{y:04}-{m:02}-{d:02}")
            }
            GroupBy::Month => {
                let (y, m, ..) = date::civil(l);
                format!("{y:04}-{m:02}")
            }
            GroupBy::Week => {
                let (y, w) = date::iso_week(l);
                format!("{y:04}-W{w:02}")
            }
        }
    }

    fn label(&self, secs: i64, by: GroupBy) -> String {
        let l = self.local(secs);
        match by {
            GroupBy::Day => self.short_date(secs),
            GroupBy::Week => format!("{} {}", words::WEEK, date::iso_week(l).1),
            GroupBy::Month => {
                let (y, m, ..) = date::civil(l);
                let mut s = month_name(m).to_string();
                if y != date::civil(self.local(self.now)).0 {
                    s.push_str(&format!(" {y}"));
                }
                s
            }
        }
    }

    /// Every item lands in exactly one group. Newest group first, newest item first (the higher number first on a tie).
    /// A day is headed by its date or a custom heading. A week or month by its date range, or its one day.
    pub fn groups(&self, items: &[Item], by: GroupBy, headings: &std::collections::BTreeMap<String, String>) -> Vec<Group> {
        let mut sorted: Vec<&Item> = items.iter().collect();
        sorted.sort_by_key(|a| std::cmp::Reverse((a.created, a.id)));
        let mut out: Vec<(String, Vec<Item>)> = Vec::new();
        for it in sorted {
            let k = self.key(it.created, by);
            match out.iter_mut().find(|(key, _)| *key == k) {
                Some((_, list)) => list.push(it.clone()),
                None => out.push((k, vec![it.clone()])),
            }
        }
        out.into_iter()
            .map(|(k, list)| {
                let newest = list[0].created;
                let oldest = list[list.len() - 1].created;
                let heading = match headings.get(&k) {
                    Some(custom) if !custom.is_empty() => custom.clone(),
                    _ if by == GroupBy::Day || self.key(oldest, GroupBy::Day) == self.key(newest, GroupBy::Day) => self.short_date(newest),
                    _ => words::library::date_range(&self.short_date(oldest), &self.short_date(newest)),
                };
                Group { key: k, label: self.label(newest, by), heading, items: list }
            })
            .collect()
    }
}

/// An item with no title (it should not happen) is named by its kind, so a heading is never blank.
pub fn title(i: &Item) -> String {
    let t = text::trim_ws(&i.title);
    if t.is_empty() { i.kind.as_str().to_string() } else { t.to_string() }
}

// MARK: search

/// `String.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: en_US_POSIX)` as `themes.rs` ports it.
fn fold(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for (i, c) in s.chars().enumerate() {
        let cp = c as u32;
        if i > 0 && STRIP.binary_search_by(|&(lo, hi)| if cp < lo { std::cmp::Ordering::Greater } else if cp > hi { std::cmp::Ordering::Less } else { std::cmp::Ordering::Equal }).is_ok() {
            continue;
        }
        match FOLD.binary_search_by_key(&cp, |e| e.0) {
            Ok(k) => out.push_str(FOLD[k].1),
            Err(_) => out.push(c),
        }
    }
    out
}

/// Every word of the query has to be found somewhere in the note, the title or the props text. Case and accents are ignored.
pub fn matches(i: &Item, query: &str) -> bool {
    let words = text::collapse_ws(query);
    if words.is_empty() {
        return true;
    }
    let p = &i.props;
    let mut parts: Vec<&str> = vec![&i.note, &i.title];
    for s in [&p.link, &p.file, &p.repo, &p.branch, &p.site, &p.quote, &p.app, &p.window, &p.size, &p.dropped].into_iter().flatten() {
        parts.push(s);
    }
    if let Some(files) = &p.files {
        parts.extend(files.iter().map(String::as_str));
    }
    let hay = fold(&parts.join("\n"));
    words.split(' ').all(|t| hay.contains(&fold(t)))
}

pub fn filter(items: &[Item], query: &str) -> Vec<Item> {
    items.iter().filter(|i| matches(i, query)).cloned().collect()
}

// MARK: layout

/// How many cards sit in a row at each stop, from the width the cards have.
pub mod layout {
    use super::{Group, Item, ZoomStop};

    pub fn gap(s: ZoomStop) -> f64 {
        match s {
            ZoomStop::CloseUp => 20.0,
            ZoomStop::Medium => 14.0,
            ZoomStop::Small => 10.0,
            ZoomStop::BigPicture => 6.0,
        }
    }

    /// Fixed cell widths at the three smaller stops. Close-up cells share the width instead.
    pub fn cell_width(s: ZoomStop) -> Option<f64> {
        match s {
            ZoomStop::CloseUp => None,
            ZoomStop::Medium => Some(150.0),
            ZoomStop::Small => Some(100.0),
            ZoomStop::BigPicture => Some(60.0),
        }
    }

    /// Close-up has no fixed cell: two columns from this width, one below it.
    pub fn two_columns_from(s: ZoomStop) -> Option<f64> {
        cell_width(s).is_none().then(|| 2.0 * 200.0 + gap(s))
    }

    /// The least a shared cell is ever wide.
    pub const MIN_WIDTH: f64 = 60.0;

    pub fn columns(s: ZoomStop, width: f64) -> usize {
        let g = gap(s);
        match (cell_width(s), two_columns_from(s)) {
            (Some(c), _) => ((width + g) / (c + g)).floor().max(1.0) as usize,
            (None, Some(two)) if width >= two => 2,
            _ => 1,
        }
    }

    pub fn width_of(s: ZoomStop, columns: usize, available: f64) -> f64 {
        if let Some(c) = cell_width(s) {
            return c;
        }
        MIN_WIDTH.max((available - gap(s) * (columns as f64 - 1.0)) / columns as f64)
    }

    /// The longest side, in pixels, to decode for a card at this stop (twice the width, for a Retina screen).
    pub fn pixels(s: ZoomStop) -> i64 {
        match s {
            ZoomStop::CloseUp => 720,
            ZoomStop::Medium => 320,
            ZoomStop::Small => 224,
            ZoomStop::BigPicture => 128,
        }
    }

    /// One row of the timeline. A group's first row carries its date, count and heading. The rest carry cards only.
    #[derive(Debug, Clone, PartialEq)]
    pub struct Row {
        pub id: String,
        pub group: String,
        pub items: Vec<Item>,
        pub is_first: bool,
        /// The first row of the whole timeline.
        pub is_top: bool,
        /// The last row of the whole timeline.
        pub is_last: bool,
    }

    /// Fewer than one column counts as one.
    pub fn rows(groups: &[Group], columns: i64) -> Vec<Row> {
        let cols = columns.max(1) as usize;
        let mut out = Vec::new();
        for (gi, g) in groups.iter().enumerate() {
            for (n, chunk) in g.items.chunks(cols).enumerate() {
                out.push(Row {
                    id: format!("{}#{n}", g.key),
                    group: g.key.clone(),
                    items: chunk.to_vec(),
                    is_first: n == 0,
                    is_top: gi == 0 && n == 0,
                    is_last: gi == groups.len() - 1 && n * cols + cols >= g.items.len(),
                });
            }
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::{cases, item_from, load, name};
    use serde_json::Value;
    use std::collections::BTreeMap;

    fn items(file: &str) -> Vec<Item> {
        load(file)["items"].as_array().unwrap().iter().map(item_from).collect()
    }

    fn pick(all: &[Item], ids: &Value) -> Vec<Item> {
        ids.as_array().unwrap().iter().map(|id| all.iter().find(|i| i.id == id.as_i64().unwrap()).unwrap().clone()).collect()
    }

    fn stop(v: &Value) -> ZoomStop {
        ZoomStop::stored(v.as_i64().unwrap())
    }

    fn by(v: &Value) -> GroupBy {
        match v.as_str().unwrap() {
            "day" => GroupBy::Day,
            "week" => GroupBy::Week,
            "month" => GroupBy::Month,
            other => panic!("{other}"),
        }
    }

    fn secs(v: &Value) -> i64 {
        date::parse_iso(v.as_str().unwrap()).unwrap()
    }

    fn near(a: f64, b: f64, what: &str) {
        assert!((a - b).abs() < 1e-9, "{what}: {a} against {b}");
    }

    #[test]
    fn groups_match_the_fixtures() {
        let all = items("grouping/groups.json");
        for c in cases("grouping/groups.json") {
            let i = &c["input"];
            let headings: BTreeMap<String, String> =
                i["headings"].as_object().unwrap().iter().map(|(k, v)| (k.clone(), v.as_str().unwrap().to_string())).collect();
            let g = Grouping::new(secs(&i["now"]), 0).groups(&pick(&all, &i["itemIds"]), by(&i["by"]), &headings);
            let want = c["expected"]["groups"].as_array().unwrap();
            assert_eq!(g.len(), want.len(), "{}", name(&c));
            for (got, w) in g.iter().zip(want) {
                assert_eq!(got.key, w["key"].as_str().unwrap(), "{}", name(&c));
                assert_eq!(got.label, w["label"].as_str().unwrap(), "{}", name(&c));
                assert_eq!(got.heading, w["heading"].as_str().unwrap(), "{}", name(&c));
                let ids: Vec<i64> = got.items.iter().map(|i| i.id).collect();
                let want_ids: Vec<i64> = w["items"].as_array().unwrap().iter().map(|v| v.as_i64().unwrap()).collect();
                assert_eq!(ids, want_ids, "{}", name(&c));
            }
        }
    }

    #[test]
    fn dates_match_the_fixtures() {
        for c in cases("grouping/dates.json") {
            let g = Grouping::new(secs(&c["input"]["now"]), 0);
            let d = secs(&c["input"]["date"]);
            let e = &c["expected"];
            assert_eq!(g.short_date(d), e["shortDate"].as_str().unwrap(), "{}", name(&c));
            assert_eq!(g.capture_stamp(d), e["captureStamp"].as_str().unwrap(), "{}", name(&c));
            assert_eq!(g.key(d, GroupBy::Day), e["keyDay"].as_str().unwrap(), "{}", name(&c));
            assert_eq!(g.key(d, GroupBy::Week), e["keyWeek"].as_str().unwrap(), "{}", name(&c));
            assert_eq!(g.key(d, GroupBy::Month), e["keyMonth"].as_str().unwrap(), "{}", name(&c));
        }
    }

    #[test]
    fn the_offset_moves_the_day() {
        let at = date::parse_iso("2026-12-08T23:30:00Z").unwrap();
        let g = Grouping::new(at, 3600);
        assert_eq!(g.key(at, GroupBy::Day), "2026-12-09");
        assert_eq!(g.capture_stamp(at), "Dec 9, 00:30");
        assert_eq!(Grouping::new(at, 0).key(at, GroupBy::Day), "2026-12-08");
    }

    #[test]
    fn titles_match_the_fixtures() {
        for c in cases("grouping/title.json") {
            assert_eq!(title(&item_from(&c["input"])), c["expected"]["title"].as_str().unwrap(), "{}", name(&c));
        }
    }

    #[test]
    fn matches_match_the_fixtures() {
        let all = items("grouping/matches.json");
        for c in cases("grouping/matches.json") {
            let it = all.iter().find(|i| i.id == c["input"]["itemId"].as_i64().unwrap()).unwrap();
            let got = matches(it, c["input"]["query"].as_str().unwrap());
            assert_eq!(got, c["expected"]["matches"].as_bool().unwrap(), "{}", name(&c));
        }
    }

    #[test]
    fn filters_match_the_fixtures() {
        let all = items("grouping/filter.json");
        for c in cases("grouping/filter.json") {
            let got: Vec<i64> = filter(&pick(&all, &c["input"]["itemIds"]), c["input"]["query"].as_str().unwrap()).iter().map(|i| i.id).collect();
            let want: Vec<i64> = c["expected"]["ids"].as_array().unwrap().iter().map(|v| v.as_i64().unwrap()).collect();
            assert_eq!(got, want, "{}", name(&c));
        }
    }

    #[test]
    fn stops_match_the_fixtures() {
        for c in cases("grouping/stops.json") {
            let s = stop(&c["input"]["stop"]);
            let e = &c["expected"];
            assert_eq!(s.by().as_str(), e["by"].as_str().unwrap(), "{}", name(&c));
            assert_eq!(s.name(), e["name"].as_str().unwrap(), "{}", name(&c));
            assert_eq!(s.spoken(), e["spoken"].as_str().unwrap(), "{}", name(&c));
            near(s.fraction(), e["fraction"].as_f64().unwrap(), &name(&c));
            near(layout::gap(s), e["gap"].as_f64().unwrap(), &name(&c));
            match (layout::cell_width(s), e["cellWidth"].as_f64()) {
                (Some(a), Some(b)) => near(a, b, &name(&c)),
                (None, None) => {}
                other => panic!("{}: {other:?}", name(&c)),
            }
            assert_eq!(layout::pixels(s), e["pixels"].as_i64().unwrap(), "{}", name(&c));
        }
    }

    #[test]
    fn zoom_moves_match_the_fixtures() {
        for c in cases("grouping/zoom-moved.json") {
            let got = stop(&c["input"]["stop"]).moved(c["input"]["steps"].as_i64().unwrap());
            assert_eq!(got.raw(), c["expected"]["stop"].as_i64().unwrap(), "{}", name(&c));
        }
        for c in cases("grouping/zoom-nearest.json") {
            let got = ZoomStop::nearest(c["input"]["fraction"].as_f64().unwrap());
            assert_eq!(got.raw(), c["expected"]["stop"].as_i64().unwrap(), "{}", name(&c));
        }
        for c in cases("grouping/zoom-stored.json") {
            let got = ZoomStop::stored(c["input"]["value"].as_i64().unwrap());
            assert_eq!(got.raw(), c["expected"]["stop"].as_i64().unwrap(), "{}", name(&c));
        }
    }

    #[test]
    fn layout_numbers_match_the_fixtures() {
        for c in cases("grouping/columns.json") {
            let got = layout::columns(stop(&c["input"]["stop"]), c["input"]["width"].as_f64().unwrap());
            assert_eq!(got as i64, c["expected"]["columns"].as_i64().unwrap(), "{}", name(&c));
        }
        for c in cases("grouping/card-width.json") {
            let i = &c["input"];
            let got = layout::width_of(stop(&i["stop"]), i["columns"].as_u64().unwrap() as usize, i["available"].as_f64().unwrap());
            near(got, c["expected"]["width"].as_f64().unwrap(), &name(&c));
        }
    }

    #[test]
    fn rows_match_the_fixtures() {
        let all = items("grouping/rows.json");
        for c in cases("grouping/rows.json") {
            let i = &c["input"];
            let s = stop(&i["stop"]);
            let groups = Grouping::new(secs(&i["now"]), 0).groups(&pick(&all, &i["itemIds"]), s.by(), &BTreeMap::new());
            let rows = layout::rows(&groups, i["columns"].as_i64().unwrap());
            let want = c["expected"]["rows"].as_array().unwrap();
            assert_eq!(rows.len(), want.len(), "{}", name(&c));
            for (got, w) in rows.iter().zip(want) {
                assert_eq!(got.id, w["id"].as_str().unwrap(), "{}", name(&c));
                assert_eq!(got.group, w["group"].as_str().unwrap(), "{}", name(&c));
                let ids: Vec<i64> = got.items.iter().map(|i| i.id).collect();
                let want_ids: Vec<i64> = w["items"].as_array().unwrap().iter().map(|v| v.as_i64().unwrap()).collect();
                assert_eq!(ids, want_ids, "{}", name(&c));
                assert_eq!((got.is_first, got.is_top, got.is_last), (w["isFirst"].as_bool().unwrap(), w["isTop"].as_bool().unwrap(), w["isLast"].as_bool().unwrap()), "{}", name(&c));
            }
        }
    }
}
