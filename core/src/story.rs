//! Arrange (PRD 5.13): one ordered list of section lines and item numbers. Same rules as `Sources/AnnoteCore/Story.swift`.
//! The story file is text in, text out: the caller reads and writes the file (`StoryStore` in Swift does the I/O).

use crate::comment;
use crate::item::Item;
use crate::json;
use crate::text;
use std::collections::{HashMap, HashSet};
use std::ops::Range;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum StoryEntry {
    Section(String),
    Item(i64),
}

fn is_section(e: &StoryEntry) -> bool {
    matches!(e, StoryEntry::Section(_))
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Story {
    pub title: String,
    pub entries: Vec<StoryEntry>,
}

impl Default for Story {
    fn default() -> Story {
        Story { title: "Story".to_string(), entries: Vec::new() }
    }
}

/// The longest section line (assumed). A section is a heading of one line, not a paragraph.
pub const SECTION_MAX: usize = 60;
/// The story file version.
pub const VERSION: i64 = 1;
pub const SLUG: &str = "story";

/// Clamp `index` (default: the end) into `0...len`.
fn clamp_index(index: Option<i64>, len: usize) -> usize {
    let i = index.unwrap_or(len as i64);
    i.max(0).min(len as i64) as usize
}

impl Story {
    pub fn new(title: &str, entries: Vec<StoryEntry>) -> Story {
        Story { title: title.to_string(), entries }
    }

    pub fn item_ids(&self) -> Vec<i64> {
        self.entries
            .iter()
            .filter_map(|e| match e {
                StoryEntry::Item(n) => Some(*n),
                StoryEntry::Section(_) => None,
            })
            .collect()
    }

    pub fn contains(&self, id: i64) -> bool {
        self.entries.contains(&StoryEntry::Item(id))
    }

    /// Cleans one section line: one line, cut at `SECTION_MAX`. None when nothing is left.
    pub fn clean_section(raw: &str) -> Option<String> {
        let t = text::collapse_ws(raw);
        if t.is_empty() {
            None
        } else {
            Some(text::trim_inline(text::prefix(&t, SECTION_MAX)).to_string())
        }
    }

    // MARK: edits. An item is in the story once.

    /// Puts an item in the story at `index` (the end by default). Moves it if it is already there.
    pub fn place(&mut self, id: i64, index: Option<i64>) {
        self.remove(id);
        let i = clamp_index(index, self.entries.len());
        self.entries.insert(i, StoryEntry::Item(id));
    }

    pub fn remove(&mut self, id: i64) {
        self.entries.retain(|e| *e != StoryEntry::Item(id));
    }

    /// +1 moves one place later, -1 one place earlier. A section moves like an item. Stops at both ends.
    pub fn move_entry(&mut self, entry: &StoryEntry, steps: i64) {
        let Some(from) = self.entries.iter().position(|e| e == entry) else { return };
        let to = (from as i64 + steps).max(0).min(self.entries.len() as i64 - 1) as usize;
        if to == from {
            return;
        }
        let e = self.entries.remove(from);
        self.entries.insert(to, e);
    }

    pub fn add_section(&mut self, raw: &str, index: Option<i64>) -> bool {
        let Some(t) = Story::clean_section(raw) else { return false };
        let i = clamp_index(index, self.entries.len());
        self.entries.insert(i, StoryEntry::Section(t));
        true
    }

    pub fn remove_section(&mut self, index: i64) {
        if index < 0 || index as usize >= self.entries.len() || !is_section(&self.entries[index as usize]) {
            return;
        }
        self.entries.remove(index as usize);
    }

    // MARK: headings own their items

    /// The rows a heading owns: its own row, then the rows up to the next heading. None when `row` is not a heading.
    pub fn group(&self, row: i64) -> Option<Range<usize>> {
        if row < 0 || row as usize >= self.entries.len() || !is_section(&self.entries[row as usize]) {
            return None;
        }
        let row = row as usize;
        let mut end = row + 1;
        while end < self.entries.len() {
            if is_section(&self.entries[end]) {
                break;
            }
            end += 1;
        }
        Some(row..end)
    }

    fn heading_rows(&self) -> Vec<usize> {
        (0..self.entries.len()).filter(|&i| is_section(&self.entries[i])).collect()
    }

    /// Move a heading and its items one heading earlier or later. Stops at both ends. Returns where the heading is now.
    pub fn move_group(&mut self, row: i64, steps: i64) -> i64 {
        let Some(g) = self.group(row) else { return row };
        if steps == 0 {
            return row;
        }
        let headings = self.heading_rows();
        let Some(pos) = headings.iter().position(|&h| h as i64 == row) else { return row };
        let target = (pos as i64 + steps).max(0).min(headings.len() as i64 - 1) as usize;
        if target == pos {
            return row;
        }
        let moved: Vec<StoryEntry> = self.entries.drain(g).collect();
        let rest = self.heading_rows();
        let insert_at = if steps < 0 {
            rest[target]
        } else {
            let over = rest[target - 1];
            self.group(over as i64).unwrap().end
        };
        for (k, e) in moved.into_iter().enumerate() {
            self.entries.insert(insert_at + k, e);
        }
        insert_at as i64
    }

    /// Take a heading out and keep its items.
    pub fn remove_heading_keeping_items(&mut self, row: i64) {
        if row < 0 || row as usize >= self.entries.len() || !is_section(&self.entries[row as usize]) {
            return;
        }
        self.entries.remove(row as usize);
    }

    /// Rename the heading on `row`. False when it is not a heading or the new text is empty (then nothing changes).
    pub fn rename_section(&mut self, row: i64, raw: &str) -> bool {
        if row < 0 || row as usize >= self.entries.len() || !is_section(&self.entries[row as usize]) {
            return false;
        }
        let Some(t) = Story::clean_section(raw) else { return false };
        self.entries[row as usize] = StoryEntry::Section(t);
        true
    }

    /// Put an item at the END of the heading on `row`. Moves it if it is already in the story.
    pub fn place_under_heading(&mut self, id: i64, row: i64) {
        if row < 0 || row as usize >= self.entries.len() || !is_section(&self.entries[row as usize]) {
            return;
        }
        // Removing the item first can shift the heading's row up by one.
        let shift = if self.entries[..row as usize].contains(&StoryEntry::Item(id)) { 1 } else { 0 };
        self.remove(id);
        let r = row - shift;
        let Some(g) = self.group(r) else { return };
        self.entries.insert(g.end, StoryEntry::Item(id));
    }

    /// The heading an item sits under, as its row. None when it is above the first heading or not in the story.
    pub fn heading_row(&self, of_item_at: i64) -> Option<i64> {
        if of_item_at < 0 || of_item_at as usize >= self.entries.len() {
            return None;
        }
        let mut i = of_item_at;
        while i >= 0 {
            if is_section(&self.entries[i as usize]) {
                return Some(i);
            }
            i -= 1;
        }
        None
    }

    /// "Add theme": puts a theme's items under a section named for it, in date order. Items already in the story stay where they are.
    pub fn add_theme(&mut self, name: &str, items: &[Item]) {
        let mut fresh: Vec<&Item> = items.iter().filter(|i| !self.contains(i.id)).collect();
        fresh.sort_by_key(|a| (a.created, a.id));
        if fresh.is_empty() {
            return;
        }
        if let Some(t) = Story::clean_section(name) {
            self.entries.push(StoryEntry::Section(t));
        }
        self.entries.extend(fresh.iter().map(|i| StoryEntry::Item(i.id)));
    }

    /// Items of the project that are not in the story, newest first.
    pub fn not_placed<'a>(&self, all: &'a [Item]) -> Vec<&'a Item> {
        let in_story: HashSet<i64> = self.item_ids().into_iter().collect();
        let mut v: Vec<&Item> = all.iter().filter(|i| !in_story.contains(&i.id)).collect();
        v.sort_by_key(|a| std::cmp::Reverse((a.created, a.id)));
        v
    }

    /// Numbers of items that were deleted drop out when the story is read.
    pub fn present(&self, existing: &HashSet<i64>) -> Story {
        Story {
            title: self.title.clone(),
            entries: self
                .entries
                .iter()
                .filter(|e| match e {
                    StoryEntry::Item(n) => existing.contains(n),
                    StoryEntry::Section(_) => true,
                })
                .cloned()
                .collect(),
        }
    }

    // MARK: outputs

    /// "Copy outline": each section line, then one line per item with its number, title and note.
    pub fn outline(&self, items: &HashMap<i64, Item>) -> String {
        let mut out: Vec<String> = Vec::new();
        for e in &self.entries {
            match e {
                StoryEntry::Section(s) => out.push(format!("{}{}", if out.is_empty() { "" } else { "\n" }, s)),
                StoryEntry::Item(n) => {
                    let Some(it) = items.get(n) else { continue };
                    let title = if text::trim_ws(&it.title).is_empty() { it.kind.as_str() } else { it.title.as_str() };
                    let note = comment::one_line(&it.note, comment::NOTE_MAX);
                    let tail = if note.is_empty() { String::new() } else { format!(": {note}") };
                    out.push(format!("#{} {}{}", n, comment::one_line(title, 80), tail));
                }
            }
        }
        out.join("\n")
    }
}

// MARK: the story file (`stories/<slug>.md`)

/// Where the file lives under the vault folder: `<project>/stories/<slug>.md`.
pub fn relative_path(project: &str, slug: &str) -> String {
    format!("{project}/stories/{slug}.md")
}

/// Frontmatter `version`, `title`, then one entry per line: `# "Section"` or `#112`.
pub fn encode(s: &Story) -> String {
    let mut lines = vec!["---".to_string(), format!("version: {VERSION}"), format!("title: {}", json::string(&s.title)), "---".to_string()];
    for e in &s.entries {
        match e {
            StoryEntry::Section(t) => lines.push(format!("# {}", json::string(t))),
            StoryEntry::Item(n) => lines.push(format!("#{n}")),
        }
    }
    lines.join("\n") + "\n"
}

/// Text to story. None is "no story": no frontmatter, or a version this build does not read (older than 1 or newer than `VERSION`).
/// A bad line is skipped. A repeated item is kept once. Numbers whose item is gone are NOT dropped here (see `Story::present`).
pub fn decode(text: &str) -> Option<Story> {
    let lines: Vec<&str> = text.split('\n').collect();
    if lines.first() != Some(&"---") {
        return None;
    }
    let end = 1 + lines[1..].iter().position(|l| *l == "---")?;
    let mut version = 0;
    let mut title = "Story".to_string();
    for l in &lines[1..end] {
        let Some(c) = l.find(':') else { continue };
        let key = &l[..c];
        let val = text::trim_inline(&l[c + 1..]);
        let Some(o) = json::parse(val) else { continue };
        if key == "version" {
            if let Some(v) = o.as_int() {
                version = v;
            }
        }
        if key == "title" {
            if let Some(t) = o.as_str() {
                title = t.to_string();
            }
        }
    }
    if version < 1 || version > VERSION {
        return None;
    }
    let mut story = Story { title, entries: Vec::new() };
    let mut seen: HashSet<i64> = HashSet::new();
    for l in &lines[end + 1..] {
        if !l.starts_with('#') {
            continue;
        }
        if let Some(rest) = l.strip_prefix("# ") {
            if let Some(c) = json::parse(rest).as_ref().and_then(|v| v.as_str()).and_then(Story::clean_section) {
                story.entries.push(StoryEntry::Section(c));
            }
        } else if let Ok(n) = l[1..].parse::<i64>() {
            if seen.insert(n) {
                story.entries.push(StoryEntry::Item(n));
            }
        }
    }
    Some(story)
}

/// True when the text has a version this build does not know. The file is then left alone.
pub fn is_newer(text: &str) -> bool {
    for l in text.split('\n').take(6) {
        if let Some(rest) = l.strip_prefix("version:") {
            return text::trim_inline(rest).parse::<i64>().unwrap_or(0) > VERSION;
        }
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::{json, Value};

    fn story_from(v: &Value) -> Story {
        Story {
            title: v["title"].as_str().unwrap().into(),
            entries: v["entries"]
                .as_array()
                .unwrap()
                .iter()
                .map(entry_from)
                .collect(),
        }
    }
    fn entry_from(e: &Value) -> StoryEntry {
        match e.get("section") {
            Some(s) => StoryEntry::Section(s.as_str().unwrap().into()),
            None => StoryEntry::Item(e["item"].as_i64().unwrap()),
        }
    }
    fn story_to(s: &Story) -> Value {
        json!({
            "title": s.title,
            "entries": s.entries.iter().map(|e| match e {
                StoryEntry::Section(t) => json!({"section": t}),
                StoryEntry::Item(n) => json!({"item": n}),
            }).collect::<Vec<_>>(),
        })
    }

    /// The fixture's item pool for "add theme" (the generator's `items`).
    fn pool() -> Vec<Item> {
        let c = cases("story/outline.json").into_iter().find(|c| name(c) == "outline").unwrap();
        c["input"]["items"].as_array().unwrap().iter().map(item_from).collect()
    }

    #[test]
    fn edits_match_swift() {
        let file = load("story/edit.json");
        assert_eq!(SECTION_MAX as u64, file["constants"]["sectionMax"]);
        let pool = pool();
        for c in file["cases"].as_array().unwrap() {
            let n = name(c);
            let mut st = story_from(&c["input"]["story"]);
            let a = &c["input"]["args"];
            let id = a["id"].as_i64();
            let result: Value = if n.starts_with("place") && n.contains("under heading") {
                st.place_under_heading(id.unwrap(), a["row"].as_i64().unwrap());
                Value::Null
            } else if n.starts_with("place") {
                st.place(id.unwrap(), a["at"].as_i64());
                Value::Null
            } else if n.starts_with("remove section") {
                st.remove_section(a["index"].as_i64().unwrap());
                Value::Null
            } else if n.starts_with("remove heading") {
                st.remove_heading_keeping_items(a["row"].as_i64().unwrap());
                Value::Null
            } else if n.starts_with("remove") {
                st.remove(id.unwrap());
                Value::Null
            } else if n.starts_with("move ") && !n.starts_with("moveGroup") {
                st.move_entry(&entry_from(&a["entry"]), a["by"].as_i64().unwrap());
                Value::Null
            } else if n.starts_with("moveGroup") {
                json!(st.move_group(a["row"].as_i64().unwrap(), a["by"].as_i64().unwrap()))
            } else if n.starts_with("add section") || n.starts_with("add empty section") || n.starts_with("add long section") {
                json!(st.add_section(a["text"].as_str().unwrap(), a["at"].as_i64()))
            } else if n.starts_with("rename") {
                json!(st.rename_section(a["row"].as_i64().unwrap(), a["text"].as_str().unwrap()))
            } else if n.starts_with("add theme") {
                let items: Vec<Item> = a["items"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|i| pool.iter().find(|p| p.id == i.as_i64().unwrap()).unwrap().clone())
                    .collect();
                st.add_theme(a["name"].as_str().unwrap(), &items);
                Value::Null
            } else if n.starts_with("present") {
                let existing: HashSet<i64> = a["existing"].as_array().unwrap().iter().map(|v| v.as_i64().unwrap()).collect();
                st = st.present(&existing);
                Value::Null
            } else {
                panic!("unknown edit case {n}");
            };
            let e = &c["expected"];
            assert_eq!(story_to(&st), e["story"], "{n}: story");
            assert_eq!(result, e["result"], "{n}: result");
            assert_eq!(json!(st.item_ids()), e["itemIDs"], "{n}: itemIDs");
        }
    }

    #[test]
    fn groups_match_swift() {
        for c in cases("story/group.json") {
            let st = story_from(&c["input"]["story"]);
            let row = c["input"]["row"].as_i64().unwrap();
            let got = if name(&c).starts_with("group at") {
                st.group(row).map_or(Value::Null, |g| json!({"lower": g.start, "upper": g.end}))
            } else {
                st.heading_row(row).map_or(Value::Null, |r| json!(r))
            };
            assert_eq!(got, c["expected"], "{}", name(&c));
        }
    }

    #[test]
    fn outline_matches_swift() {
        for c in cases("story/outline.json") {
            let st = story_from(&c["input"]["story"]);
            let items: Vec<Item> = c["input"]["items"].as_array().unwrap().iter().map(item_from).collect();
            if name(&c) == "not placed" {
                let got: Vec<i64> = st.not_placed(&items).iter().map(|i| i.id).collect();
                assert_eq!(json!(got), c["expected"], "{}", name(&c));
            } else {
                let map: HashMap<i64, Item> = items.into_iter().map(|i| (i.id, i)).collect();
                assert_eq!(json!(st.outline(&map)), c["expected"], "{}", name(&c));
            }
        }
    }

    #[test]
    fn file_matches_swift() {
        let f = load("story/file.json");
        assert_eq!(VERSION, f["version"].as_i64().unwrap());
        for c in f["decode"].as_array().unwrap() {
            let text = c["input"]["text"].as_str().unwrap();
            let got = decode(text).map_or(Value::Null, |s| story_to(&s));
            assert_eq!(got, c["expected"]["story"], "{}", name(c));
            assert_eq!(is_newer(text), c["expected"]["isNewer"].as_bool().unwrap(), "{}", name(c));
        }
        for c in f["encode"].as_array().unwrap() {
            let s = story_from(&c["input"]["story"]);
            assert_eq!(json!(encode(&s)), c["expected"], "{}", name(c));
            // What is written reads back the same.
            assert_eq!(decode(&encode(&s)).as_ref(), Some(&s), "{} round trip", name(c));
        }
    }

    #[test]
    fn relative_path_is_stories_slug() {
        assert_eq!(relative_path("p", SLUG), "p/stories/story.md");
    }
}
