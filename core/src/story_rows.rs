//! A stable identity for one row of the story. Same rules as `Sources/AnnoteCore/StoryRows.swift`.
//! An item is its number. A heading is its words plus how many headings with the same words sit above it.

use crate::story::{Story, StoryEntry};
use std::collections::HashMap;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum StoryRowId {
    Item(i64),
    Section(String, i64),
}

impl Story {
    /// One identity per entry, in the same order as `entries`.
    pub fn row_ids(&self) -> Vec<StoryRowId> {
        let mut seen: HashMap<&str, i64> = HashMap::new();
        let mut ids = Vec::with_capacity(self.entries.len());
        for entry in &self.entries {
            match entry {
                StoryEntry::Item(n) => ids.push(StoryRowId::Item(*n)),
                StoryEntry::Section(t) => {
                    let k = seen.entry(t.as_str()).or_insert(0);
                    ids.push(StoryRowId::Section(t.clone(), *k));
                    *k += 1;
                }
            }
        }
        ids
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::json;

    #[test]
    fn row_ids_match_swift() {
        for c in cases("story/row-ids.json") {
            let s = &c["input"]["story"];
            let story = Story {
                title: s["title"].as_str().unwrap().into(),
                entries: s["entries"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|e| match e.get("section") {
                        Some(t) => StoryEntry::Section(t.as_str().unwrap().into()),
                        None => StoryEntry::Item(e["item"].as_i64().unwrap()),
                    })
                    .collect(),
            };
            let got: Vec<_> = story
                .row_ids()
                .iter()
                .map(|r| match r {
                    StoryRowId::Item(n) => json!({"item": n}),
                    StoryRowId::Section(t, k) => json!({"section": t, "occurrence": k}),
                })
                .collect();
            assert_eq!(json!(got), c["expected"], "{}", name(&c));
        }
    }
}
