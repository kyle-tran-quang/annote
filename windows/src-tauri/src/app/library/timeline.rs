//! AREA: timeline. Owner: the timeline agent. Grouping by day, week or month, zoom stops, search, the Starred toggle, picks and headings.
//! The names `State`, `View`, `Cmd`, `timeline_cmd`, `timeline_nav` and `fill_timeline` are the contract with `mod.rs`: keep them.
//!
//! Ported from `LibraryState` (zoom, starred only, picks, headings) and `ItemSelection`. The rules of grouping and layout are in
//! `annote_core::grouping`, which the fixtures in `core/fixtures/grouping/` hold to the Swift code.

use std::collections::{BTreeMap, BTreeSet};

use annote_core::grouping::{self, layout, Group, GroupBy, Grouping, ZoomStop};
use annote_core::item::Item;
use annote_core::text;
use annote_core::words;
use serde::{Deserialize, Serialize};

use super::{Mode, Nav, Page};
use crate::app::model::AppModel;

/// The preferences key the Mac app uses for the zoom stop (`LibraryState.zoomKey`).
const ZOOM_KEY: &str = "libraryZoom";

/// Swift `ItemSelection`: which items are picked, and where a Shift range starts.
#[derive(Default)]
struct Picks {
    ids: BTreeSet<i64>,
    anchor: Option<i64>,
}

impl Picks {
    fn toggle(&mut self, id: i64) {
        if !self.ids.remove(&id) {
            self.ids.insert(id);
        }
        self.anchor = Some(id);
    }

    /// Everything from the anchor to `id` in reading order, added to what is picked. With no anchor on screen it picks `id` alone.
    /// The anchor stays, so a second Shift-click ranges from the same place.
    fn extend(&mut self, id: i64, order: &[i64]) {
        let ends = self.anchor.and_then(|a| Some((order.iter().position(|x| *x == a)?, order.iter().position(|x| *x == id)?)));
        match ends {
            Some((i, j)) => self.ids.extend(order[i.min(j)..=i.max(j)].iter().copied()),
            None => {
                self.ids.insert(id);
                self.anchor = Some(id);
            }
        }
    }

    fn only(&mut self, id: i64) {
        self.ids = BTreeSet::from([id]);
        self.anchor = Some(id);
    }

    fn select_all(&mut self, order: &[i64]) {
        self.ids = order.iter().copied().collect();
        self.anchor = order.first().copied();
    }

    fn prune(&mut self, shown: &BTreeSet<i64>) {
        self.ids.retain(|i| shown.contains(i));
        if self.anchor.is_some_and(|a| !self.ids.contains(&a) && !shown.contains(&a)) {
            self.anchor = None;
        }
    }

    fn clear(&mut self) {
        self.ids.clear();
        self.anchor = None;
    }
}

/// What this area remembers between commands. Lives in `Library`. Fields may be `pub(crate)`: other areas read, only this area writes.
#[derive(Default)]
pub struct State {
    /// None until read from the preferences or set.
    zoom: Option<ZoomStop>,
    /// The Starred toggle (PRD 5.17). Off when the Library opens, reset on a project switch.
    pub(crate) starred_only: bool,
    /// Items un-starred while the toggle is on stay in view until the toggle, project or zoom changes.
    starred_keep: BTreeSet<i64>,
    picks: Picks,
}

/// Why the Timeline has nothing to draw.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Empty {
    /// The project (or the whole vault) has no item.
    Nothing,
    /// There are items, and the search or the Starred toggle hides them all.
    NoMatch,
}

/// One zoom stop and its numbers. Order is Close-up first.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StopView {
    pub stop: i64,
    /// "day", "week" or "month".
    pub by: &'static str,
    pub name: &'static str,
    /// The name and what the groups are, for a screen reader.
    pub spoken: String,
    /// Where the stop sits on the bar, 1 at the left (Big picture) to 4 at the right (Close-up).
    pub slider: i64,
    pub gap: f64,
    /// None at Close-up, where the cells share the width.
    pub cell_width: Option<f64>,
    /// The longest side to decode for a card at this stop.
    pub pixels: i64,
}

/// The numbers the page needs to cut the measured width into columns, so it holds no table of its own.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Layout {
    pub stops: Vec<StopView>,
    /// Close-up has two columns from this width and one below it.
    pub two_columns_from: f64,
    /// A shared cell is never narrower than this.
    pub min_cell_width: f64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GroupView {
    pub key: String,
    pub label: String,
    pub heading: String,
    /// Only a day can be renamed.
    pub can_rename: bool,
    /// Newest first. The page looks the items up in `LibState.items`.
    pub item_ids: Vec<i64>,
}

/// The two texts a card shows that come from rules: when it was saved, and its title (or its kind when the title is empty).
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CardText {
    pub stamp: String,
    pub title: String,
}

/// What the page draws for this area. Sent inside `LibState` as `{ "timeline": { .. } }`. Mirror it in `windows/ui/src/library/timeline/types.ts`.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct View {
    /// 1 Close-up, 2 Medium, 3 Small, 4 Big picture.
    pub zoom: i64,
    /// The zoom control is off for a project with nothing in it.
    pub zoom_enabled: bool,
    pub starred_only: bool,
    /// The Starred toggle works in a project's Timeline that has items.
    pub can_filter_starred: bool,
    pub layout: Layout,
    /// Empty while the Timeline is not what is on screen.
    pub groups: Vec<GroupView>,
    /// By item id, for every item in `groups`.
    pub cards: BTreeMap<i64, CardText>,
    /// Picked items in the order the cards are drawn.
    pub picks: Vec<i64>,
    pub picked_count: usize,
    /// How many shown items have no note.
    pub no_note: usize,
    pub empty: Option<Empty>,
}

#[derive(Debug, Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PickMode {
    /// Ctrl-click and the box on a card.
    Toggle,
    /// Shift-click: from the last pick to this card.
    Range,
    /// Only this card.
    Only,
}

/// Page to model. JSON: `{ "area": "timeline", "op": "camelCaseVariant", ..camelCaseFields }`.
#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum Cmd {
    /// 1 to 4. Anything else changes nothing.
    SetZoom { stop: i64 },
    /// +1 is one stop toward Big picture, -1 one stop toward Close-up.
    ZoomBy { steps: i64 },
    SetStarredOnly { on: bool },
    ToggleStar { id: i64 },
    /// A day's heading. Empty restores the date.
    SetHeading { key: String, text: String },
    Pick { id: i64, mode: PickMode },
    PickAll,
    ClearPicks,
    /// The note typed on a card. Trimmed. Empty or unchanged writes nothing.
    SetNote { id: i64, text: String },
    CopyItem { id: i64 },
}

impl AppModel {
    fn tl_stop(&self) -> ZoomStop {
        self.library.timeline.zoom.unwrap_or_else(|| ZoomStop::stored(self.sv.store.get(ZOOM_KEY).and_then(|v| v.trim().parse().ok()).unwrap_or(0)))
    }

    fn tl_scope(&self) -> Vec<&Item> {
        let project = self.library.frame.project.as_deref();
        self.items.iter().filter(|i| project.is_none_or(|p| i.project == p)).collect()
    }

    /// Swift `shownItems`: the project (or every project) filtered by the search, then by the Starred toggle.
    fn tl_shown(&self) -> Vec<Item> {
        let scope: Vec<Item> = self.tl_scope().into_iter().cloned().collect();
        let found = grouping::filter(&scope, &self.library.frame.query);
        let t = &self.library.timeline;
        if t.starred_only && self.library.frame.mode == Mode::Timeline {
            found.into_iter().filter(|i| i.starred || t.starred_keep.contains(&i.id)).collect()
        } else {
            found
        }
    }

    fn tl_groups(&self, items: &[Item]) -> Vec<Group> {
        let headings = self.library.frame.project.as_ref().and_then(|p| self.projects.iter().find(|x| &x.id == p)).map(|p| p.timeline_headings.clone()).unwrap_or_default();
        Grouping::new(self.now(), self.sv.clock.utc_offset()).groups(items, self.tl_stop().by(), &headings)
    }

    /// Swift `canPick`: the Timeline's cards are what is on screen.
    fn tl_can_pick(&self) -> bool {
        let f = &self.library.frame;
        f.page == Page::Library && f.mode == Mode::Timeline && f.selected.is_none() && !f.shows_project_grid()
    }

    fn tl_reading_order(&self) -> Vec<i64> {
        self.tl_groups(&self.tl_shown()).iter().flat_map(|g| g.items.iter().map(|i| i.id)).collect()
    }

    /// Swift `prunePicks`: what is no longer shown leaves the pick.
    fn tl_prune_picks(&mut self) {
        if self.library.timeline.picks.ids.is_empty() {
            return;
        }
        if self.library.frame.shows_project_grid() {
            self.library.timeline.picks.clear();
        } else {
            let shown: BTreeSet<i64> = self.tl_shown().iter().map(|i| i.id).collect();
            self.library.timeline.picks.prune(&shown);
        }
    }

    fn tl_set_stop(&mut self, s: ZoomStop) {
        if s == self.tl_stop() || self.tl_scope().is_empty() {
            return;
        }
        self.library.timeline.zoom = Some(s);
        self.library.timeline.starred_keep.clear();
        self.sv.store.set(ZOOM_KEY, &s.raw().to_string());
    }

    pub fn timeline_cmd(&mut self, c: Cmd) {
        match c {
            Cmd::SetZoom { stop } => {
                if let Some(s) = ZoomStop::ALL.into_iter().find(|s| s.raw() == stop) {
                    self.tl_set_stop(s);
                }
            }
            Cmd::ZoomBy { steps } => {
                let s = self.tl_stop().moved(steps);
                self.tl_set_stop(s);
            }
            Cmd::SetStarredOnly { on } => {
                let f = &self.library.frame;
                if on && !(f.page == Page::Library && f.mode == Mode::Timeline && f.project.is_some() && !self.tl_scope().is_empty()) {
                    return;
                }
                if on {
                    self.library.timeline.starred_keep.clear();
                }
                self.library.timeline.starred_only = on;
            }
            Cmd::ToggleStar { id } => {
                let Some(it) = self.item(id).cloned() else { return };
                if self.library.timeline.starred_only && it.starred {
                    self.library.timeline.starred_keep.insert(id);
                }
                if self.sv.vault.set_starred(id, !it.starred).is_ok() {
                    self.refresh();
                } else {
                    self.lib_notice(words::SAVE_FAILED);
                }
            }
            Cmd::SetHeading { key, text } => {
                let Some(project) = self.library.frame.project.clone().filter(|p| self.project_exists(p)) else { return };
                if self.tl_stop().by() != GroupBy::Day || !self.tl_groups(&self.tl_shown()).iter().any(|g| g.key == key) {
                    return;
                }
                if self.sv.vault.set_timeline_heading(&project, &key, &text).is_ok() {
                    self.refresh();
                } else {
                    self.lib_notice(words::SAVE_FAILED);
                }
            }
            Cmd::Pick { id, mode } => {
                if !self.tl_can_pick() {
                    return;
                }
                let order = self.tl_reading_order();
                if !order.contains(&id) {
                    return;
                }
                let p = &mut self.library.timeline.picks;
                match mode {
                    PickMode::Toggle => p.toggle(id),
                    PickMode::Range => p.extend(id, &order),
                    PickMode::Only => p.only(id),
                }
            }
            Cmd::PickAll => {
                if self.tl_can_pick() {
                    let order = self.tl_reading_order();
                    self.library.timeline.picks.select_all(&order);
                }
            }
            Cmd::ClearPicks => self.library.timeline.picks.clear(),
            Cmd::SetNote { id, text } => {
                // Swift `AppModel.setNote`: trimmed, and an empty or unchanged note writes nothing, so a note cannot be cleared here.
                let t = text::trim_ws(&text);
                let Some(it) = self.item(id) else { return };
                if t.is_empty() || it.note == t {
                    return;
                }
                if self.sv.vault.set_note(id, t).is_ok() {
                    self.refresh();
                } else {
                    self.lib_notice(words::SAVE_FAILED);
                }
            }
            Cmd::CopyItem { id } => {
                if let Some(it) = self.item(id).cloned() {
                    let text = self.comment(&it);
                    self.sv.clipboard.write_text(&text);
                }
            }
        }
        // A zoom, a Starred toggle or a delete can hide what was picked.
        self.tl_prune_picks();
    }

    /// The shell moved: the project, the selected item, the mode, the page, or the window closed. Reset what belongs to the old place.
    pub fn timeline_nav(&mut self, n: Nav) {
        let t = &mut self.library.timeline;
        match n {
            Nav::Project => {
                t.picks.clear();
                t.starred_only = false;
                t.starred_keep.clear();
            }
            Nav::Page | Nav::Mode | Nav::Item => t.picks.clear(),
            Nav::Closed => {
                t.picks.clear();
                t.starred_only = false;
                t.starred_keep.clear();
            }
            Nav::Query => self.tl_prune_picks(),
        }
    }

    pub fn fill_timeline(&self) -> View {
        let stop = self.tl_stop();
        let f = &self.library.frame;
        let scope_empty = self.tl_scope().is_empty();
        let showing = f.page == Page::Library && f.mode == Mode::Timeline && !f.shows_project_grid() && f.selected.is_none();
        let shown = if showing { self.tl_shown() } else { vec![] };
        let groups = self.tl_groups(&shown);
        let g = Grouping::new(self.now(), self.sv.clock.utc_offset());
        let by_id: BTreeMap<i64, &Item> = shown.iter().map(|i| (i.id, i)).collect();

        let picks: Vec<i64> = groups.iter().flat_map(|g| g.items.iter().map(|i| i.id)).filter(|id| self.library.timeline.picks.ids.contains(id)).collect();
        View {
            zoom: stop.raw(),
            zoom_enabled: !scope_empty,
            starred_only: self.library.timeline.starred_only,
            can_filter_starred: f.page == Page::Library && f.mode == Mode::Timeline && f.project.is_some() && !scope_empty,
            layout: Layout {
                stops: ZoomStop::ALL
                    .into_iter()
                    .map(|s| StopView {
                        stop: s.raw(),
                        by: s.by().as_str(),
                        name: s.name(),
                        spoken: s.spoken(),
                        slider: (4.0 - 3.0 * s.fraction()).round() as i64,
                        gap: layout::gap(s),
                        cell_width: layout::cell_width(s),
                        pixels: layout::pixels(s),
                    })
                    .collect(),
                two_columns_from: layout::two_columns_from(ZoomStop::CloseUp).unwrap_or(0.0),
                min_cell_width: layout::MIN_WIDTH,
            },
            groups: groups
                .iter()
                .map(|x| GroupView {
                    key: x.key.clone(),
                    label: x.label.clone(),
                    heading: x.heading.clone(),
                    can_rename: stop.by() == GroupBy::Day,
                    item_ids: x.items.iter().map(|i| i.id).collect(),
                })
                .collect(),
            cards: by_id.values().map(|i| (i.id, CardText { stamp: g.capture_stamp(i.created), title: grouping::title(i) })).collect(),
            picked_count: picks.len(),
            picks,
            no_note: shown.iter().filter(|i| !i.has_note()).count(),
            empty: if !showing {
                None
            } else if scope_empty {
                Some(Empty::Nothing)
            } else if shown.is_empty() {
                Some(Empty::NoMatch)
            } else {
                None
            },
        }
    }
}

#[cfg(test)]
mod tests {
    use crate::app::fakes::Rig;
    use annote_core::date;
    use annote_core::item::Kind;
    use serde_json::Value;

    fn s(r: &mut Rig, json: &str) -> Value {
        serde_json::from_str(&r.model.library_command_json(json)).expect("state is JSON")
    }

    fn tl(r: &mut Rig, json: &str) -> Value {
        s(r, json)["timeline"].clone()
    }

    fn at(iso: &str) -> i64 {
        date::parse_iso(iso).unwrap()
    }

    fn add(r: &mut Rig, project: &str, title: &str, note: &str, iso: &str) -> i64 {
        let it = r.model.sv.vault.add(Kind::Note, title, Default::default(), None, note, project, at(iso)).unwrap();
        r.model.refresh();
        it.id
    }

    fn ids(v: &Value) -> Vec<i64> {
        v.as_array().unwrap().iter().map(|x| x.as_i64().unwrap()).collect()
    }

    /// A rig in its first project's Timeline with items on three days of two weeks and two months. Returns the project and the ids,
    /// newest first: Dec 18, Dec 18 earlier, Dec 15, Nov 30.
    fn rig() -> (Rig, String, Vec<i64>) {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        let d = add(&mut r, &p, "Nov thirty", "", "2026-11-30T09:00:00Z");
        let c = add(&mut r, &p, "Dec fifteen", "A decision", "2026-12-15T09:00:00Z");
        let b = add(&mut r, &p, "Dec eighteen early", "", "2026-12-18T08:00:00Z");
        let a = add(&mut r, &p, "Dec eighteen late", "", "2026-12-18T17:30:00Z");
        s(&mut r, &format!(r#"{{"area":"frame","op":"selectProject","project":"{p}"}}"#));
        (r, p, vec![a, b, c, d])
    }

    fn group_keys(t: &Value) -> Vec<String> {
        t["groups"].as_array().unwrap().iter().map(|g| g["key"].as_str().unwrap().to_string()).collect()
    }

    // MARK: grouping and zoom

    #[test]
    fn a_project_is_grouped_by_day_at_close_up_and_carries_the_texts_of_its_cards() {
        let (mut r, _, id) = rig();
        let t = tl(&mut r, r#"{"area":"timeline","op":"clearPicks"}"#);
        assert_eq!(t["zoom"], 1);
        assert_eq!(group_keys(&t), ["2026-12-18", "2026-12-15", "2026-11-30"]);
        assert_eq!(ids(&t["groups"][0]["itemIds"]), [id[0], id[1]], "newest first");
        assert_eq!(t["groups"][0]["label"], "Dec 18");
        assert_eq!(t["groups"][0]["heading"], "Dec 18");
        assert_eq!(t["groups"][0]["canRename"], true);
        assert_eq!(t["cards"][id[0].to_string()]["stamp"], "Dec 18, 17:30");
        assert_eq!(t["cards"][id[2].to_string()]["title"], "Dec fifteen");
        assert_eq!(t["noNote"], 3);
        assert_eq!(t["empty"], Value::Null);
        r.cleanup();
    }

    #[test]
    fn zoom_moves_between_four_stops_groups_by_week_and_month_and_is_remembered() {
        let (mut r, _, _) = rig();
        let t = tl(&mut r, r#"{"area":"timeline","op":"setZoom","stop":3}"#);
        assert_eq!(group_keys(&t), ["2026-W51", "2026-W49"]);
        assert_eq!(t["groups"][0]["label"], "Week 51");
        assert_eq!(t["groups"][0]["canRename"], false);
        assert_eq!(r.store.0.borrow().get("libraryZoom").map(String::as_str), Some("3"));
        let t = tl(&mut r, r#"{"area":"timeline","op":"setZoom","stop":4}"#);
        assert_eq!(group_keys(&t), ["2026-12", "2026-11"]);
        assert_eq!(t["groups"][0]["label"], "December");
        assert_eq!(t["groups"][0]["heading"], "Dec 15 to Dec 18");
        let mut again = r.relaunch();
        assert!(again.model.library_command_json(r#"{"area":"timeline","op":"clearPicks"}"#).contains(r#""zoom":4"#), "read back from the preferences");
        again.cleanup();
    }

    #[test]
    fn zoom_by_steps_and_stops_at_both_ends_and_a_bad_stop_changes_nothing() {
        let (mut r, _, _) = rig();
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"zoomBy","steps":1}"#)["zoom"], 2);
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"zoomBy","steps":5}"#)["zoom"], 4);
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"zoomBy","steps":-2}"#)["zoom"], 2);
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"zoomBy","steps":-9}"#)["zoom"], 1);
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"setZoom","stop":9}"#)["zoom"], 1);
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"setZoom","stop":0}"#)["zoom"], 1);
        r.cleanup();
    }

    #[test]
    fn a_stored_number_outside_one_to_four_means_close_up() {
        let mut r = Rig::new();
        r.store.0.borrow_mut().insert("libraryZoom".into(), "9".into());
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"clearPicks"}"#)["zoom"], 1);
        r.store.0.borrow_mut().insert("libraryZoom".into(), "text".into());
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"clearPicks"}"#)["zoom"], 1);
        r.store.0.borrow_mut().insert("libraryZoom".into(), "2".into());
        let mut again = r.relaunch();
        assert_eq!(serde_json::from_str::<Value>(&again.model.library_command_json(r#"{"area":"timeline","op":"clearPicks"}"#)).unwrap()["timeline"]["zoom"], 2);
        again.cleanup();
        r.cleanup();
    }

    #[test]
    fn the_zoom_is_off_for_a_project_with_nothing_in_it() {
        let mut r = Rig::new();
        let p = r.model.projects[0].id.clone();
        s(&mut r, &format!(r#"{{"area":"frame","op":"selectProject","project":"{p}"}}"#));
        let t = tl(&mut r, r#"{"area":"timeline","op":"setZoom","stop":2}"#);
        assert_eq!(t["zoom"], 1, "refused");
        assert_eq!(t["zoomEnabled"], false);
        assert_eq!(t["empty"], "nothing");
        assert!(r.store.0.borrow().get("libraryZoom").is_none(), "nothing was stored");
        r.cleanup();
    }

    #[test]
    fn the_layout_carries_the_numbers_of_every_stop() {
        let (mut r, _, _) = rig();
        let l = tl(&mut r, r#"{"area":"timeline","op":"clearPicks"}"#)["layout"].clone();
        let stops = l["stops"].as_array().unwrap();
        assert_eq!(stops.len(), 4);
        assert_eq!((stops[0]["name"].as_str(), stops[0]["gap"].as_f64(), stops[0]["cellWidth"].as_f64(), stops[0]["pixels"].as_i64()), (Some("Close-up"), Some(20.0), None, Some(720)));
        assert_eq!((stops[1]["cellWidth"].as_f64(), stops[2]["cellWidth"].as_f64(), stops[3]["cellWidth"].as_f64()), (Some(150.0), Some(100.0), Some(60.0)));
        assert_eq!(stops[2]["spoken"], "Small, by week");
        assert_eq!((stops[0]["slider"].as_i64(), stops[3]["slider"].as_i64()), (Some(4), Some(1)), "Big picture at the left");
        assert_eq!((l["twoColumnsFrom"].as_f64(), l["minCellWidth"].as_f64()), (Some(420.0), Some(60.0)));
        r.cleanup();
    }

    // MARK: Starred only

    #[test]
    fn starred_only_shows_starred_items_and_an_unstarred_card_stays_until_the_zoom_changes() {
        let (mut r, _, id) = rig();
        s(&mut r, &format!(r#"{{"area":"timeline","op":"toggleStar","id":{}}}"#, id[2]));
        s(&mut r, &format!(r#"{{"area":"timeline","op":"toggleStar","id":{}}}"#, id[3]));
        let t = tl(&mut r, r#"{"area":"timeline","op":"setStarredOnly","on":true}"#);
        assert_eq!(t["starredOnly"], true);
        assert_eq!(group_keys(&t), ["2026-12-15", "2026-11-30"]);
        let t = tl(&mut r, &format!(r#"{{"area":"timeline","op":"toggleStar","id":{}}}"#, id[2]));
        assert_eq!(group_keys(&t), ["2026-12-15", "2026-11-30"], "the card that lost its star stays in view");
        let t = tl(&mut r, r#"{"area":"timeline","op":"setZoom","stop":2}"#);
        assert_eq!(group_keys(&t), ["2026-11-30"], "a zoom lets it go");
        let t = tl(&mut r, r#"{"area":"timeline","op":"setStarredOnly","on":false}"#);
        assert_eq!(t["groups"].as_array().unwrap().len(), 3);
        r.cleanup();
    }

    #[test]
    fn toggle_star_writes_the_item_and_a_second_toggle_takes_it_back() {
        let (mut r, _, id) = rig();
        let st = s(&mut r, &format!(r#"{{"area":"timeline","op":"toggleStar","id":{}}}"#, id[0]));
        assert_eq!(st["items"].as_array().unwrap().iter().find(|i| i["id"] == id[0]).unwrap()["starred"], true);
        assert!(r.model.sv.vault.items().iter().find(|i| i.id == id[0]).unwrap().starred, "written to the vault");
        let st = s(&mut r, &format!(r#"{{"area":"timeline","op":"toggleStar","id":{}}}"#, id[0]));
        assert_eq!(st["items"].as_array().unwrap().iter().find(|i| i["id"] == id[0]).unwrap()["starred"], false);
        s(&mut r, r#"{"area":"timeline","op":"toggleStar","id":999999}"#);
        r.cleanup();
    }

    #[test]
    fn starred_only_resets_on_a_project_switch_and_is_refused_on_all_projects() {
        let (mut r, p, id) = rig();
        s(&mut r, &format!(r#"{{"area":"timeline","op":"toggleStar","id":{}}}"#, id[0]));
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"setStarredOnly","on":true}"#)["starredOnly"], true);
        let other = r.model.sv.vault.create_project("Other").unwrap().id;
        r.model.refresh();
        let t = tl(&mut r, &format!(r#"{{"area":"frame","op":"selectProject","project":"{other}"}}"#));
        assert_eq!(t["starredOnly"], false);
        s(&mut r, &format!(r#"{{"area":"frame","op":"selectProject","project":"{p}"}}"#));
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"clearPicks"}"#)["starredOnly"], false, "still off when the project comes back");
        s(&mut r, r#"{"area":"frame","op":"selectProject","project":null}"#);
        let t = tl(&mut r, r#"{"area":"timeline","op":"setStarredOnly","on":true}"#);
        assert_eq!(t["starredOnly"], false, "All projects has no Starred toggle");
        assert_eq!(t["canFilterStarred"], false);
        r.cleanup();
    }

    #[test]
    fn nothing_starred_with_the_toggle_on_says_nothing_matches() {
        let (mut r, _, _) = rig();
        let t = tl(&mut r, r#"{"area":"timeline","op":"setStarredOnly","on":true}"#);
        assert_eq!(t["empty"], "noMatch");
        assert_eq!(t["groups"].as_array().unwrap().len(), 0);
        r.cleanup();
    }

    // MARK: search

    #[test]
    fn a_search_filters_the_groups_and_all_projects_with_a_search_shows_every_project() {
        let (mut r, p, id) = rig();
        let other = r.model.sv.vault.create_project("Other").unwrap().id;
        r.model.refresh();
        let o = add(&mut r, &other, "Decision log", "decision", "2026-12-17T10:00:00Z");
        let t = tl(&mut r, r#"{"area":"frame","op":"setQuery","text":"DECISION"}"#);
        assert_eq!(group_keys(&t), ["2026-12-15"], "this project only, case folded");
        assert_eq!(ids(&t["groups"][0]["itemIds"]), [id[2]]);
        s(&mut r, r#"{"area":"frame","op":"selectProject","project":null}"#);
        let t = tl(&mut r, r#"{"area":"frame","op":"setQuery","text":"decision"}"#);
        assert_eq!(group_keys(&t), ["2026-12-17", "2026-12-15"], "items of both projects");
        assert_eq!(ids(&t["groups"][0]["itemIds"]), [o]);
        let t = tl(&mut r, r#"{"area":"frame","op":"setQuery","text":"zzz"}"#);
        assert_eq!(t["empty"], "noMatch");
        s(&mut r, &format!(r#"{{"area":"frame","op":"selectProject","project":"{p}"}}"#));
        r.cleanup();
    }

    #[test]
    fn plain_all_projects_is_the_grid_and_draws_no_cards() {
        let (mut r, _, _) = rig();
        s(&mut r, r#"{"area":"frame","op":"selectProject","project":null}"#);
        let t = tl(&mut r, r#"{"area":"timeline","op":"clearPicks"}"#);
        assert_eq!(t["groups"].as_array().unwrap().len(), 0);
        assert_eq!(t["empty"], Value::Null);
        r.cleanup();
    }

    // MARK: headings

    #[test]
    fn a_day_heading_is_renamed_and_an_empty_one_restores_the_date() {
        let (mut r, p, _) = rig();
        let t = tl(&mut r, r#"{"area":"timeline","op":"setHeading","key":"2026-12-18","text":"  Launch   day  "}"#);
        assert_eq!(t["groups"][0]["heading"], "Launch day", "spaces collapsed");
        assert_eq!(t["groups"][0]["label"], "Dec 18", "the date label is not the heading");
        assert_eq!(r.model.projects.iter().find(|x| x.id == p).unwrap().timeline_headings["2026-12-18"], "Launch day");
        let t = tl(&mut r, r#"{"area":"timeline","op":"setHeading","key":"2026-12-18","text":"   "}"#);
        assert_eq!(t["groups"][0]["heading"], "Dec 18");
        assert!(r.model.projects.iter().find(|x| x.id == p).unwrap().timeline_headings.is_empty());
        r.cleanup();
    }

    #[test]
    fn a_heading_is_refused_on_a_week_a_missing_group_and_all_projects() {
        let (mut r, p, _) = rig();
        let before = r.model.projects.iter().find(|x| x.id == p).unwrap().timeline_headings.clone();
        tl(&mut r, r#"{"area":"timeline","op":"setHeading","key":"2026-12-99","text":"Nope"}"#);
        tl(&mut r, r#"{"area":"timeline","op":"setZoom","stop":3}"#);
        tl(&mut r, r#"{"area":"timeline","op":"setHeading","key":"2026-W51","text":"Nope"}"#);
        s(&mut r, r#"{"area":"frame","op":"setQuery","text":"decision"}"#);
        s(&mut r, r#"{"area":"frame","op":"selectProject","project":null}"#);
        tl(&mut r, r#"{"area":"timeline","op":"setZoom","stop":1}"#);
        tl(&mut r, r#"{"area":"timeline","op":"setHeading","key":"2026-12-15","text":"Nope"}"#);
        assert_eq!(r.model.projects.iter().find(|x| x.id == p).unwrap().timeline_headings, before);
        r.cleanup();
    }

    #[test]
    fn a_custom_heading_shows_at_its_stop_only() {
        let (mut r, _, _) = rig();
        tl(&mut r, r#"{"area":"timeline","op":"setHeading","key":"2026-12-18","text":"Launch day"}"#);
        let t = tl(&mut r, r#"{"area":"timeline","op":"setZoom","stop":3}"#);
        assert_eq!(t["groups"][0]["heading"], "Dec 15 to Dec 18", "a week shows its date range, not the day heading");
        r.cleanup();
    }

    // MARK: picks

    #[test]
    fn picks_toggle_range_and_only_and_come_back_in_the_order_of_the_cards() {
        let (mut r, _, id) = rig();
        let pick = |r: &mut Rig, id: i64, mode: &str| tl(r, &format!(r#"{{"area":"timeline","op":"pick","id":{id},"mode":"{mode}"}}"#));
        let t = pick(&mut r, id[3], "toggle");
        assert_eq!((ids(&t["picks"]), t["pickedCount"].as_i64()), (vec![id[3]], Some(1)));
        let t = pick(&mut r, id[1], "range");
        assert_eq!(ids(&t["picks"]), [id[1], id[2], id[3]], "from the last pick to this card, in reading order");
        let t = pick(&mut r, id[2], "toggle");
        assert_eq!(ids(&t["picks"]), [id[1], id[3]]);
        let t = pick(&mut r, id[0], "range");
        assert_eq!(ids(&t["picks"]), [id[0], id[1], id[2], id[3]], "a range keeps what was picked and starts from the last toggle");
        let t = pick(&mut r, id[1], "only");
        assert_eq!(ids(&t["picks"]), [id[1]]);
        let t = pick(&mut r, id[1], "toggle");
        assert_eq!(t["pickedCount"], 0, "a second toggle lets go");
        r.cleanup();
    }

    #[test]
    fn a_range_with_nothing_picked_picks_that_card_alone() {
        let (mut r, _, id) = rig();
        let t = tl(&mut r, &format!(r#"{{"area":"timeline","op":"pick","id":{},"mode":"range"}}"#, id[2]));
        assert_eq!(ids(&t["picks"]), [id[2]]);
        r.cleanup();
    }

    #[test]
    fn pick_all_picks_what_is_shown_and_clear_lets_go() {
        let (mut r, _, id) = rig();
        let t = tl(&mut r, r#"{"area":"timeline","op":"pickAll"}"#);
        assert_eq!(ids(&t["picks"]), id);
        assert_eq!(t["pickedCount"], 4);
        let t = tl(&mut r, r#"{"area":"timeline","op":"clearPicks"}"#);
        assert_eq!((t["pickedCount"].as_i64(), t["picks"].as_array().unwrap().len()), (Some(0), 0));
        s(&mut r, r#"{"area":"frame","op":"setQuery","text":"decision"}"#);
        let t = tl(&mut r, r#"{"area":"timeline","op":"pickAll"}"#);
        assert_eq!(t["pickedCount"], 1, "only what the search shows");
        r.cleanup();
    }

    #[test]
    fn a_pick_of_an_item_that_is_not_shown_or_not_there_is_refused() {
        let (mut r, _, id) = rig();
        s(&mut r, r#"{"area":"frame","op":"setQuery","text":"decision"}"#);
        assert_eq!(tl(&mut r, &format!(r#"{{"area":"timeline","op":"pick","id":{},"mode":"toggle"}}"#, id[0]))["pickedCount"], 0);
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"pick","id":424242,"mode":"only"}"#)["pickedCount"], 0);
        r.cleanup();
    }

    #[test]
    fn picks_are_refused_off_the_timeline() {
        let (mut r, _, id) = rig();
        s(&mut r, &format!(r#"{{"area":"frame","op":"selectItem","id":{}}}"#, id[0]));
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"pickAll"}"#)["pickedCount"], 0, "an item page is open");
        s(&mut r, r#"{"area":"frame","op":"selectItem","id":null}"#);
        s(&mut r, r#"{"area":"frame","op":"setMode","mode":"themes"}"#);
        assert_eq!(s(&mut r, &format!(r#"{{"area":"timeline","op":"pick","id":{},"mode":"only"}}"#, id[0]))["timeline"]["pickedCount"], 0, "Themes is up");
        s(&mut r, r#"{"area":"frame","op":"setMode","mode":"timeline"}"#);
        s(&mut r, r#"{"area":"frame","op":"selectProject","project":null}"#);
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"pickAll"}"#)["pickedCount"], 0, "the project grid is up");
        r.cleanup();
    }

    #[test]
    fn picks_are_dropped_when_the_project_view_page_item_or_window_changes() {
        let (mut r, p, id) = rig();
        let picked = |r: &mut Rig| tl(r, &format!(r#"{{"area":"timeline","op":"pick","id":{},"mode":"only"}}"#, id[0]))["pickedCount"].as_i64();
        assert_eq!(picked(&mut r), Some(1));
        assert_eq!(tl(&mut r, r#"{"area":"frame","op":"setMode","mode":"arrange"}"#)["pickedCount"], 0, "view");
        s(&mut r, r#"{"area":"frame","op":"setMode","mode":"timeline"}"#);
        assert_eq!(picked(&mut r), Some(1));
        assert_eq!(tl(&mut r, r#"{"area":"frame","op":"showProjectSettings"}"#)["pickedCount"], 0, "page");
        s(&mut r, r#"{"area":"frame","op":"leaveProjectSettings"}"#);
        assert_eq!(picked(&mut r), Some(1));
        assert_eq!(tl(&mut r, &format!(r#"{{"area":"frame","op":"selectItem","id":{}}}"#, id[1]))["pickedCount"], 0, "item");
        s(&mut r, r#"{"area":"frame","op":"selectItem","id":null}"#);
        assert_eq!(picked(&mut r), Some(1));
        let other = r.model.sv.vault.create_project("Other").unwrap().id;
        r.model.refresh();
        assert_eq!(tl(&mut r, &format!(r#"{{"area":"frame","op":"selectProject","project":"{other}"}}"#))["pickedCount"], 0, "project");
        s(&mut r, &format!(r#"{{"area":"frame","op":"selectProject","project":"{p}"}}"#));
        assert_eq!(picked(&mut r), Some(1));
        s(&mut r, r#"{"area":"frame","op":"open","item":null}"#);
        assert_eq!(picked(&mut r), Some(1));
        s(&mut r, r#"{"area":"frame","op":"close"}"#);
        assert_eq!(r.model.library.timeline.picks.ids.len(), 0, "window");
        r.cleanup();
    }

    #[test]
    fn a_search_or_a_zoom_that_hides_a_pick_drops_it_and_a_search_that_still_shows_it_keeps_it() {
        let (mut r, _, id) = rig();
        s(&mut r, &format!(r#"{{"area":"timeline","op":"pick","id":{},"mode":"toggle"}}"#, id[2]));
        s(&mut r, &format!(r#"{{"area":"timeline","op":"pick","id":{},"mode":"toggle"}}"#, id[3]));
        assert_eq!(tl(&mut r, r#"{"area":"frame","op":"setQuery","text":"nov"}"#)["pickedCount"], 1, "Dec fifteen is hidden");
        assert_eq!(ids(&tl(&mut r, r#"{"area":"frame","op":"setQuery","text":""}"#)["picks"]), [id[3]], "and does not come back");
        s(&mut r, &format!(r#"{{"area":"timeline","op":"toggleStar","id":{}}}"#, id[3]));
        s(&mut r, r#"{"area":"timeline","op":"setStarredOnly","on":true}"#);
        s(&mut r, &format!(r#"{{"area":"timeline","op":"pick","id":{},"mode":"only"}}"#, id[3]));
        s(&mut r, &format!(r#"{{"area":"timeline","op":"toggleStar","id":{}}}"#, id[3]));
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"clearPicks"}"#)["pickedCount"], 0);
        s(&mut r, &format!(r#"{{"area":"timeline","op":"toggleStar","id":{}}}"#, id[3]));
        s(&mut r, &format!(r#"{{"area":"timeline","op":"pick","id":{},"mode":"only"}}"#, id[3]));
        s(&mut r, &format!(r#"{{"area":"timeline","op":"toggleStar","id":{}}}"#, id[3]));
        assert_eq!(tl(&mut r, r#"{"area":"timeline","op":"setZoom","stop":2}"#)["pickedCount"], 0, "an un-starred card that stayed in view goes with the zoom, and so does its pick");
        r.cleanup();
    }

    #[test]
    fn a_picked_item_that_is_deleted_is_not_in_the_picks() {
        let (mut r, _, id) = rig();
        let t = tl(&mut r, r#"{"area":"timeline","op":"pickAll"}"#);
        let all = t["pickedCount"].as_i64().unwrap();
        assert!(all >= 2);
        assert!(r.model.delete(id[1]));
        let t = tl(&mut r, r#"{"area":"timeline","op":"setStarredOnly","on":false}"#);
        assert_eq!(t["pickedCount"].as_i64().unwrap(), all - 1);
        assert!(!t["picks"].as_array().unwrap().iter().any(|v| v.as_i64() == Some(id[1])));
        r.cleanup();
    }

    // MARK: a note and Copy on a card

    #[test]
    fn a_note_is_trimmed_an_empty_or_unchanged_one_writes_nothing() {
        let (mut r, _, id) = rig();
        let note = |r: &Rig, i: i64| r.model.item(i).unwrap().note.clone();
        s(&mut r, &format!(r#"{{"area":"timeline","op":"setNote","id":{},"text":"  Moved the button \n"}}"#, id[0]));
        assert_eq!(note(&r, id[0]), "Moved the button");
        s(&mut r, &format!(r#"{{"area":"timeline","op":"setNote","id":{},"text":"   "}}"#, id[0]));
        assert_eq!(note(&r, id[0]), "Moved the button", "a note cannot be cleared here");
        s(&mut r, &format!(r#"{{"area":"timeline","op":"setNote","id":{},"text":"Moved the button"}}"#, id[0]));
        assert_eq!(note(&r, id[0]), "Moved the button");
        let t = tl(&mut r, r#"{"area":"timeline","op":"setNote","id":987654,"text":"x"}"#);
        assert_eq!(t["noNote"], 2, "a missing item changes nothing");
        r.cleanup();
    }

    #[test]
    fn copy_item_puts_the_copy_text_on_the_clipboard() {
        let (mut r, _, id) = rig();
        s(&mut r, &format!(r#"{{"area":"timeline","op":"copyItem","id":{}}}"#, id[2]));
        let want = r.model.comment(r.model.item(id[2]).unwrap());
        assert_eq!(r.clip.0.borrow().text.as_deref(), Some(want.as_str()));
        assert!(want.contains("A decision"));
        let writes = r.clip.0.borrow().writes.len();
        s(&mut r, r#"{"area":"timeline","op":"copyItem","id":424242}"#);
        assert_eq!(r.clip.0.borrow().writes.len(), writes, "a missing item writes nothing");
        r.cleanup();
    }

    #[test]
    fn a_command_the_timeline_does_not_know_is_an_error_and_changes_nothing() {
        let (mut r, _, _) = rig();
        for bad in [
            r#"{"area":"timeline","op":"nope"}"#,
            r#"{"area":"timeline","op":"pick","id":1,"mode":"sideways"}"#,
            r#"{"area":"timeline","op":"setZoom"}"#,
        ] {
            let out: Value = serde_json::from_str(&r.model.library_command_json(bad)).unwrap();
            assert!(out["error"].is_string(), "{bad}");
        }
        r.cleanup();
    }
}
