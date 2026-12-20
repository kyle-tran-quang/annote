//! Port of `Summary.swift`: the weekly summary (PRD 5.7). Shipped, Decided, No note. Each line cites item numbers.
//!
//! Weeks are ISO 8601 weeks (Monday first, week 1 holds the first Thursday), decided in UTC. Swift reads them in the
//! Mac's time zone, so the Mac app and the fixtures agree only because the fixtures run with `TZ=UTC`. A shell that
//! wants local weeks passes a date already shifted by its offset.

use crate::comment;
use crate::date;
use crate::item::{Item, Kind};
use crate::words;

const DAY: i64 = 86_400;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct WeekId {
    pub year: i64,
    pub week: u32,
}

impl WeekId {
    pub fn new(year: i64, week: u32) -> WeekId {
        WeekId { year, week }
    }

    /// The week an instant (seconds since 1970) falls in.
    pub fn from_secs(secs: i64) -> WeekId {
        let (year, week) = date::iso_week(secs);
        WeekId { year, week }
    }

    /// `Week 51`
    pub fn label(&self) -> String {
        format!("Week {}", self.week)
    }

    /// `2026-W51`, the name of the summary file.
    pub fn file(&self) -> String {
        format!("{:04}-W{:02}", self.year, self.week)
    }

    /// The Monday 00:00 UTC that starts this week.
    fn monday(&self) -> i64 {
        // 4 January is always in week 1.
        let jan4 = date::parse_iso(&format!("{:04}-01-04T00:00:00Z", self.year)).expect("valid date");
        let (_, _, _, _, _, _, wd) = date::civil(jan4);
        jan4 - (i64::from(wd) - 1) * DAY + (i64::from(self.week) - 1) * 7 * DAY
    }

    /// The week `weeks` weeks later (negative: earlier).
    pub fn shifted(&self, weeks: i64) -> WeekId {
        WeekId::from_secs(self.monday() + weeks * 7 * DAY)
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Digest {
    pub shipped: Vec<Item>,
    pub decided: Vec<Item>,
    pub no_note: Vec<Item>,
}

impl Digest {
    pub fn new(items: &[Item]) -> Digest {
        let mut sorted: Vec<&Item> = items.iter().collect();
        sorted.sort_by_key(|i| i.id);
        let pick = |f: &dyn Fn(&Item) -> bool| sorted.iter().filter(|i| f(i)).map(|i| (*i).clone()).collect::<Vec<Item>>();
        Digest {
            shipped: pick(&|i| i.has_note() && i.kind == Kind::Build),
            decided: pick(&|i| i.has_note() && i.kind != Kind::Build),
            no_note: pick(&|i| !i.has_note()),
        }
    }

    pub fn is_empty(&self) -> bool {
        self.shipped.is_empty() && self.decided.is_empty() && self.no_note.is_empty()
    }

    /// `#110, #111, #112`
    pub fn cite(l: &[Item]) -> String {
        l.iter().map(|i| format!("#{}", i.id)).collect::<Vec<_>>().join(", ")
    }

    pub fn markdown(&self, week: WeekId, project: &str) -> String {
        fn sec(h: &str, l: &[Item]) -> String {
            if l.is_empty() {
                return String::new();
            }
            let lines: Vec<String> = l
                .iter()
                .map(|i| {
                    let link = i.props.link.as_ref().map(|k| format!(", {k}")).unwrap_or_default();
                    format!("- {} (#{}{})", comment::one_line(&i.note, comment::NOTE_MAX), i.id, link)
                })
                .collect();
            format!("**{}**\n{}\n\n", h, lines.join("\n"))
        }
        let no_note = if self.no_note.is_empty() { String::new() } else { words::no_note_list(&Digest::cite(&self.no_note)) + "\n" };
        format!("{}, {}\n\n", week.label(), project) + &sec(words::SHIPPED, &self.shipped) + &sec(words::DECIDED, &self.decided) + &no_note
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::json;

    fn ids(l: &[Item]) -> Vec<i64> {
        l.iter().map(|i| i.id).collect()
    }

    #[test]
    fn digest_matches_swift() {
        for c in cases("summary/digest.json") {
            let items: Vec<Item> = c["input"]["items"].as_array().unwrap().iter().map(item_from).collect();
            let w = &c["input"]["week"];
            let week = WeekId::new(w["year"].as_i64().unwrap(), w["week"].as_u64().unwrap() as u32);
            let d = Digest::new(&items);
            let e = &c["expected"];
            assert_eq!(json!(ids(&d.shipped)), e["shipped"], "{}", name(&c));
            assert_eq!(json!(ids(&d.decided)), e["decided"], "{}", name(&c));
            assert_eq!(json!(ids(&d.no_note)), e["noNote"], "{}", name(&c));
            assert_eq!(json!(d.is_empty()), e["isEmpty"], "{}", name(&c));
            assert_eq!(json!(Digest::cite(&d.no_note)), e["cite"], "{}", name(&c));
            let md = d.markdown(week, c["input"]["project"].as_str().unwrap());
            assert_eq!(json!(md), e["markdown"], "{}", name(&c));
            // The .md file next to the fixture holds the same bytes.
            let file = std::fs::read_to_string(fixtures_dir().join("summary").join(format!("{}.md", name(&c)))).unwrap();
            assert_eq!(md, file, "{}", name(&c));
        }
    }

    fn week_json(w: WeekId) -> serde_json::Value {
        json!({ "file": w.file(), "label": w.label(), "week": w.week, "year": w.year })
    }

    #[test]
    fn week_id_matches_swift() {
        for c in cases("summary/week-id.json") {
            let secs = date::parse_iso(c["input"]["date"].as_str().unwrap()).unwrap();
            assert_eq!(week_json(WeekId::from_secs(secs)), c["expected"], "{}", name(&c));
        }
    }

    #[test]
    fn week_shift_matches_swift() {
        for c in cases("summary/week-shift.json") {
            let i = &c["input"];
            let w = WeekId::new(i["year"].as_i64().unwrap(), i["week"].as_u64().unwrap() as u32);
            assert_eq!(week_json(w.shifted(i["by"].as_i64().unwrap())), c["expected"], "{}", name(&c));
        }
    }
}
