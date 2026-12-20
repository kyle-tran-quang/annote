//! Port of `ItemRelations.swift`: how items relate, for the lines on the Themes canvas.
//!
//! Two items are related when they share what the grouping reads (`themes::texts` and `themes::source`): the same
//! distinctive words, and the same source. Deterministic: the same items and themes give the same lines, in any input order.

use crate::item::Item;
use crate::themes::{self, LibraryTheme};
use std::collections::{BTreeMap, BTreeSet, HashMap};

pub const LIMIT: usize = 4;
pub const MIN_SCORE: f64 = 0.6;
pub const SOURCE_WEIGHT: f64 = 0.5;
pub const MIN_SHARED: usize = 2;
pub const KEEP_FRACTION: f64 = 0.55;

pub struct ItemRelations {
    terms: BTreeMap<i64, BTreeSet<String>>,
    weight: HashMap<String, f64>,
    posting: HashMap<String, Vec<i64>>,
    source: HashMap<i64, String>,
    by_source: HashMap<String, Vec<i64>>,
    own_terms: HashMap<i64, BTreeSet<String>>,
    own_source: HashMap<i64, String>,
}

impl ItemRelations {
    pub fn new(items: &[Item], themes: &[LibraryTheme]) -> ItemRelations {
        let n = items.len();
        let mut sorted: Vec<&Item> = items.iter().collect();
        sorted.sort_by_key(|i| i.id);
        let mut sets: BTreeMap<i64, BTreeSet<String>> = BTreeMap::new();
        let mut df: HashMap<String, usize> = HashMap::new();
        let mut src: HashMap<i64, String> = HashMap::new();
        let mut by_src: HashMap<String, Vec<i64>> = HashMap::new();
        for it in sorted {
            let mut set = BTreeSet::new();
            for raw in themes::texts(it) {
                for token in themes::tokens(&raw) {
                    set.insert(themes::stem(&token));
                }
            }
            for s in &set {
                *df.entry(s.clone()).or_insert(0) += 1;
            }
            sets.insert(it.id, set);
            if let Some(s) = themes::source(it).map(|s| crate::text::lowercased(&s)) {
                src.insert(it.id, s.clone());
                by_src.entry(s).or_default().push(it.id);
            }
        }
        let ceiling = themes::MIN_GROUP.max((n as f64 * themes::UBIQUITY).floor() as usize);
        let mut weight: HashMap<String, f64> = HashMap::new();
        for (t, d) in df {
            if d >= 2 && d <= ceiling {
                weight.insert(t, (n as f64 / d as f64).ln());
            }
        }
        let mut posting: HashMap<String, Vec<i64>> = HashMap::new();
        for (id, set) in &sets {
            for t in set {
                if weight.contains_key(t) {
                    posting.entry(t.clone()).or_default().push(*id);
                }
            }
        }
        let mut own_terms: HashMap<i64, BTreeSet<String>> = HashMap::new();
        let mut own_source: HashMap<i64, String> = HashMap::new();
        for theme in themes.iter().filter(|t| !t.is_other) {
            let name: BTreeSet<String> = themes::tokens(&theme.name).iter().map(|t| themes::stem(t)).collect();
            for id in &theme.items {
                own_terms.insert(*id, name.clone());
                own_source.insert(*id, crate::text::lowercased(&theme.name));
            }
        }
        ItemRelations { terms: sets, weight, posting, source: src, by_source: by_src, own_terms, own_source }
    }

    /// What ties two items, strongest first, as the words and the source that `related` counts, each with its weight to one decimal.
    pub fn why(&self, id: i64, other: i64) -> Vec<String> {
        let (Some(mine), Some(theirs)) = (self.terms.get(&id), self.terms.get(&other)) else { return Vec::new() };
        let empty = BTreeSet::new();
        let own = self.own_terms.get(&id).unwrap_or(&empty);
        let own_other = self.own_terms.get(&other).unwrap_or(&empty);
        let mut weighted: Vec<(&String, f64)> = Vec::new();
        for t in mine.intersection(theirs) {
            if !own.contains(t) && !own_other.contains(t) {
                if let Some(w) = self.weight.get(t) {
                    weighted.push((t, *w));
                }
            }
        }
        weighted.sort_by(|a, b| {
            if a.1 != b.1 {
                b.1.partial_cmp(&a.1).unwrap()
            } else {
                a.0.cmp(b.0)
            }
        });
        let mut out: Vec<String> = weighted.iter().map(|(t, w)| format!("{} {:.1}", t, w)).collect();
        if let Some(s) = self.source.get(&id) {
            if self.source.get(&other) == Some(s) && self.own_source.get(&id) != Some(s) && self.own_source.get(&other) != Some(s) {
                out.push(format!("source {} {}", s, SOURCE_WEIGHT));
            }
        }
        out
    }

    /// The items most related to `id`, strongest first. Empty for an item that is not here, or that shares nothing worth a line.
    pub fn related(&self, id: i64) -> Vec<i64> {
        let Some(mine) = self.terms.get(&id) else { return Vec::new() };
        let mut score: HashMap<i64, f64> = HashMap::new();
        let mut shared: HashMap<i64, usize> = HashMap::new();
        let empty = BTreeSet::new();
        let own = self.own_terms.get(&id).unwrap_or(&empty);
        // Sorted (a BTreeSet iterates in order), so the sum for each item is added in the same order every time.
        for t in mine.iter().filter(|t| !own.contains(*t)) {
            let (Some(w), Some(list)) = (self.weight.get(t), self.posting.get(t)) else { continue };
            for &other in list {
                if other != id && !self.own_terms.get(&other).is_some_and(|o| o.contains(t)) {
                    *score.entry(other).or_insert(0.0) += w;
                    *shared.entry(other).or_insert(0) += 1;
                }
            }
        }
        if let Some(s) = self.source.get(&id) {
            if self.own_source.get(&id) != Some(s) {
                if let Some(list) = self.by_source.get(s) {
                    for &other in list {
                        if other != id && self.own_source.get(&other) != Some(s) {
                            *score.entry(other).or_insert(0.0) += SOURCE_WEIGHT;
                            *shared.entry(other).or_insert(0) += 1;
                        }
                    }
                }
            }
        }
        let mut ranked: Vec<(i64, f64)> = score
            .into_iter()
            .filter(|&(k, v)| v >= MIN_SCORE && shared.get(&k).copied().unwrap_or(0) >= MIN_SHARED)
            .collect();
        ranked.sort_by(|a, b| if a.1 != b.1 { b.1.partial_cmp(&a.1).unwrap() } else { a.0.cmp(&b.0) });
        let Some(&(_, best)) = ranked.first() else { return Vec::new() };
        ranked.into_iter().take(LIMIT).filter(|&(_, v)| v >= best * KEEP_FRACTION).map(|(k, _)| k).collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::json;

    fn build(items: &[Item]) -> ItemRelations {
        ItemRelations::new(items, &themes::group(items))
    }

    #[test]
    fn constants_match() {
        let c = &load("themes/relations.json")["constants"];
        assert_eq!(LIMIT as u64, c["limit"]);
        assert_eq!(MIN_SCORE, c["minScore"].as_f64().unwrap());
        assert_eq!(SOURCE_WEIGHT, c["sourceWeight"].as_f64().unwrap());
        assert_eq!(MIN_SHARED as u64, c["minShared"]);
        assert_eq!(KEEP_FRACTION, c["keepFraction"].as_f64().unwrap());
    }

    #[test]
    fn relations_match_swift() {
        let f = load("themes/relations.json");
        let items: Vec<Item> = f["input"]["items"].as_array().unwrap().iter().map(item_from).collect();
        let rel = build(&items);
        let mut asked = 0;
        for c in f["cases"].as_array().unwrap() {
            let id = c["input"]["id"].as_i64().unwrap();
            let related = rel.related(id);
            assert_eq!(json!(related), c["expected"]["related"], "related {id}");
            let why: Vec<Vec<String>> = related.iter().map(|&o| rel.why(id, o)).collect();
            assert_eq!(json!(why), c["expected"]["why"], "why {id}");
            asked += 1;
        }
        assert!(asked > 0);
    }

    #[test]
    fn same_in_any_order() {
        assert_eq!(load("themes/relations-order.json")["sameInAnyOrder"], json!(true));
        let f = load("themes/relations.json");
        let items: Vec<Item> = f["input"]["items"].as_array().unwrap().iter().map(item_from).collect();
        let mut rev = items.clone();
        rev.reverse();
        let (a, b) = (build(&items), build(&rev));
        for it in &items {
            assert_eq!(a.related(it.id), b.related(it.id), "{}", it.id);
        }
    }
}
