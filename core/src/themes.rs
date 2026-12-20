//! Port of `Themes.swift`: groups a project's items into themes with fixed rules (`ThemeGrouper`).
//!
//! The same items always give the same themes, in any input order. `ThemeGrouper.signature` is not ported: it hashes with
//! Swift's per-run random `Hasher`, so it has no stable value to match.

mod fold_table;

use crate::item::Item;
use crate::text;
use fold_table::{FOLD, STRIP, WORD};
use std::collections::{HashMap, HashSet};
use unicode_segmentation::UnicodeSegmentation;

/// A theme: a name and the numbers of the items in it. `is_other` marks the last group, which holds what fits no theme.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryTheme {
    pub name: String,
    pub items: Vec<i64>,
    pub is_other: bool,
}

impl LibraryTheme {
    pub fn new(name: &str, items: Vec<i64>, is_other: bool) -> LibraryTheme {
        LibraryTheme { name: name.to_string(), items, is_other }
    }

    /// A stable key for a view.
    pub fn id(&self) -> String {
        if self.is_other {
            "other".to_string()
        } else {
            format!("t:{}", text::lowercased(&self.name))
        }
    }
}

pub const MIN_GROUP: usize = 3;
pub const MAX_THEMES: usize = 12;
pub const UBIQUITY: f64 = 0.6;

/// `ThemeGrouper.group`.
pub fn group(input: &[Item]) -> Vec<LibraryTheme> {
    let mut items: Vec<&Item> = input.iter().collect();
    items.sort_by_key(|a| std::cmp::Reverse((a.created, a.id))); // newest first, ties by number
    let n = items.len();
    if n < MIN_GROUP {
        return Vec::new();
    }
    let cap = MAX_THEMES.min(1.max(n / MIN_GROUP));

    // 1. the terms of each item, and how each stem is usually written
    let mut terms: HashMap<i64, HashSet<String>> = HashMap::new();
    let mut forms: HashMap<String, HashMap<String, usize>> = HashMap::new();
    for it in &items {
        let mut set = HashSet::new();
        for raw in texts(it) {
            for token in tokens(&raw) {
                let s = stem(&token);
                set.insert(s.clone());
                *forms.entry(s).or_default().entry(token).or_insert(0) += 1;
            }
        }
        terms.insert(it.id, set);
    }

    // 2. words: a stem in enough items, and not in nearly all of them, takes the items no earlier theme took
    let mut df: HashMap<&str, usize> = HashMap::new();
    for set in terms.values() {
        for s in set {
            *df.entry(s.as_str()).or_insert(0) += 1;
        }
    }
    let ceiling = MIN_GROUP.max((n as f64 * UBIQUITY).floor() as usize);
    let mut ranked: Vec<(&str, usize)> = df.into_iter().filter(|&(_, v)| v >= MIN_GROUP && v <= ceiling).collect();
    ranked.sort_by(|a, b| {
        b.1.cmp(&a.1)
            .then_with(|| text::count(b.0).cmp(&text::count(a.0)))
            .then_with(|| a.0.cmp(b.0))
    });
    let mut taken: HashSet<i64> = HashSet::new();
    let mut out: Vec<LibraryTheme> = Vec::new();
    let mut names: HashSet<String> = HashSet::new();
    for (stem, _) in ranked {
        if out.len() >= cap {
            break;
        }
        let mine: Vec<&Item> = items
            .iter()
            .copied()
            .filter(|it| !taken.contains(&it.id) && terms.get(&it.id).is_some_and(|t| t.contains(stem)))
            .collect();
        if mine.len() < MIN_GROUP {
            continue;
        }
        let name = display(stem, forms.get(stem));
        if !names.insert(text::lowercased(&name)) {
            continue;
        }
        out.push(LibraryTheme { name, items: mine.iter().map(|i| i.id).collect(), is_other: false });
        for i in mine {
            taken.insert(i.id);
        }
    }

    // 3. source: what no word placed is grouped by where it came from (the site, the file, the repo, the app)
    let mut by_source: HashMap<String, Vec<&Item>> = HashMap::new();
    let mut source_name: HashMap<String, String> = HashMap::new();
    let mut order: Vec<String> = Vec::new();
    for it in items.iter().copied().filter(|i| !taken.contains(&i.id)) {
        let Some(s) = source(it) else { continue };
        let key = text::lowercased(&s);
        if !by_source.contains_key(&key) {
            order.push(key.clone());
            source_name.insert(key.clone(), s);
        }
        by_source.entry(key).or_default().push(it);
    }
    for key in order {
        if out.len() >= cap {
            break;
        }
        let Some(mine) = by_source.get(&key) else { continue };
        if mine.len() < MIN_GROUP {
            continue;
        }
        let Some(name) = source_name.get(&key) else { continue };
        if !names.insert(text::lowercased(name)) {
            continue;
        }
        out.push(LibraryTheme { name: name.clone(), items: mine.iter().map(|i| i.id).collect(), is_other: false });
        for i in mine {
            taken.insert(i.id);
        }
    }

    // 4. nothing formed: no themes, rather than one group holding everything
    if out.is_empty() {
        return Vec::new();
    }
    out.sort_by(|a, b| b.items.len().cmp(&a.items.len()).then_with(|| a.name.cmp(&b.name)));
    let rest: Vec<i64> = items.iter().filter(|i| !taken.contains(&i.id)).map(|i| i.id).collect();
    if !rest.is_empty() {
        out.push(LibraryTheme { name: String::new(), items: rest, is_other: true });
    }
    out
}

// MARK: reading an item

/// Annote's own titles ("Screenshot of Safari", "Figma frame") say where an item came from, not what it is about.
pub fn is_template_title(t: &str) -> bool {
    t == "Screenshot" || t == "Figma frame" || t.starts_with("Screenshot of ")
}

/// The texts the grouping reads: note, title (unless a template title), quote, window, file name, branch.
pub fn texts(it: &Item) -> Vec<String> {
    let p = &it.props;
    let mut out = vec![it.note.clone()];
    if !is_template_title(&it.title) {
        out.push(it.title.clone());
    }
    out.extend([&p.quote, &p.window, &p.file, &p.branch].into_iter().flatten().cloned());
    out
}

/// A source worth a theme: a site, a file, a repo or an app. The clipboard is not one.
pub fn source(it: &Item) -> Option<String> {
    let p = &it.props;
    for s in [&p.site, &p.file, &p.repo, &p.app] {
        let t = text::trim_ws(s.as_deref().unwrap_or(""));
        if !t.is_empty() && text::lowercased(t) != "clipboard" {
            return Some(t.to_string());
        }
    }
    None
}

// MARK: words

/// `String.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: en_US_POSIX)`, measured on macOS.
/// Every scalar is mapped on its own, and a mark (and a few other scalars, see `STRIP`) that follows another scalar is dropped.
/// The first scalar of the string is always kept.
fn fold(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for (i, c) in s.chars().enumerate() {
        let cp = c as u32;
        if i > 0 && in_ranges(STRIP, cp) {
            continue;
        }
        match FOLD.binary_search_by_key(&cp, |e| e.0) {
            Ok(k) => out.push_str(FOLD[k].1),
            Err(_) => out.push(c),
        }
    }
    out
}

fn in_ranges(table: &[(u32, u32)], cp: u32) -> bool {
    table
        .binary_search_by(|&(lo, hi)| {
            if cp < lo {
                std::cmp::Ordering::Greater
            } else if cp > hi {
                std::cmp::Ordering::Less
            } else {
                std::cmp::Ordering::Equal
            }
        })
        .is_ok()
}

/// `ThemeGrouper.tokens`: the words that count in a text.
pub fn tokens(s: &str) -> Vec<String> {
    let folded = fold(s);
    let mut out: Vec<String> = Vec::new();
    let mut cur = String::new();
    for ch in folded.chars() {
        if in_ranges(WORD, ch as u32) {
            cur.push(ch);
        } else if !cur.is_empty() {
            out.push(std::mem::take(&mut cur));
        }
    }
    if !cur.is_empty() {
        out.push(cur);
    }
    out.into_iter()
        .filter(|t| text::count(t) >= 3 && !t.graphemes(true).all(text::is_number) && !STOP.contains(&t.as_str()))
        .collect()
}

fn has_suffix(s: &[&str], suffix: &str) -> bool {
    let suf: Vec<&str> = suffix.graphemes(true).collect();
    s.len() >= suf.len() && s[s.len() - suf.len()..] == suf[..]
}

/// A light stem so plural and -ing forms meet. See `ThemeGrouper.stem`.
pub fn stem(w: &str) -> String {
    let mut g: Vec<&str> = w.graphemes(true).collect();
    if has_suffix(&g, "ies") && g.len() > 4 {
        g.truncate(g.len() - 3);
        return g.concat() + "y";
    }
    for suffix in ["ing", "ed"] {
        let k = suffix.len();
        if has_suffix(&g, suffix) && g.len() - k >= 4 {
            g.truncate(g.len() - k);
            if let Some(&last) = g.last() {
                if g.len() >= 2 && g[g.len() - 2] == last && !["l", "s", "z", "f"].contains(&last) && !["a", "e", "i", "o", "u"].contains(&last) {
                    g.pop();
                }
            }
            return g.concat();
        }
    }
    // "boxes", "fixes", "matches" lose the whole -es. "states", "tiles" lose only the s, so they meet "state" and "tile".
    if has_suffix(&g, "es") && g.len() >= 5 && ["sses", "xes", "zes", "ches", "shes"].iter().any(|x| has_suffix(&g, x)) {
        g.truncate(g.len() - 2);
        return g.concat();
    }
    if has_suffix(&g, "s") && g.len() >= 4 && !has_suffix(&g, "ss") && !has_suffix(&g, "us") && !has_suffix(&g, "is") {
        g.pop();
    }
    g.concat()
}

/// The commonest written form of a stem (ties: the shortest, then alphabetical), capitalised.
fn display(stem: &str, forms: Option<&HashMap<String, usize>>) -> String {
    let best: String = forms
        .and_then(|f| {
            f.iter()
                .min_by(|a, b| {
                    b.1.cmp(a.1)
                        .then_with(|| text::count(a.0).cmp(&text::count(b.0)))
                        .then_with(|| a.0.cmp(b.0))
                })
                .map(|(k, _)| k.clone())
        })
        .unwrap_or_else(|| stem.to_string());
    let first = text::prefix(&best, 1);
    format!("{}{}", first.to_uppercase(), &best[first.len()..])
}

/// English function words and Annote's own template words.
const STOP: &[&str] = &[
    "the", "and", "for", "are", "but", "not", "you", "your", "all", "any", "can", "had", "her", "was", "one", "our", "out", "has", "have",
    "him", "his", "how", "its", "let", "may", "new", "now", "old", "see", "she", "too", "use", "who", "why", "did", "get", "got", "off",
    "own", "per", "put", "say", "set", "yet", "also", "been", "both", "does", "done", "each", "else", "from", "into", "just", "like",
    "made", "make", "many", "more", "most", "much", "must", "only", "over", "same", "some", "such", "than", "that", "their", "them",
    "then", "there", "these", "they", "this", "those", "very", "want", "well", "were", "what", "when", "where", "which", "while", "will",
    "with", "would", "about", "after", "again", "being", "below", "could", "doing", "down", "during", "every", "first", "going", "other",
    "should", "still", "through", "under", "until", "using", "whose", "because", "before", "between", "another", "around", "across",
    "against", "along", "among", "almost", "already", "always", "anyway", "maybe", "might", "never", "often", "please", "quite", "rather",
    "really", "since", "something", "someone", "though", "today", "tomorrow", "together", "upon", "whether", "without", "within",
    "yesterday", "screenshot", "screenshots", "image", "images", "frame", "frames", "note", "notes", "build", "builds", "figma",
    "untitled", "clipboard", "window", "windows", "com", "www", "http", "https", "feat", "fix", "fixes", "fixed", "todo", "wip",
];

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::{json, Value};

    #[test]
    fn constants_match() {
        let f = load("themes/group.json");
        let c = &f["constants"];
        assert_eq!(MIN_GROUP as u64, c["minGroup"]);
        assert_eq!(MAX_THEMES as u64, c["maxThemes"]);
        assert_eq!(UBIQUITY, c["ubiquity"].as_f64().unwrap());
    }

    #[test]
    fn stop_list_is_the_swift_list() {
        // Same words as the Swift literal: no duplicates, all lower case, all at least 3 letters.
        let set: HashSet<&&str> = STOP.iter().collect();
        assert_eq!(set.len(), STOP.len());
        assert!(STOP.iter().all(|w| w.chars().count() >= 3 && **w == w.to_lowercase()));
    }

    #[test]
    fn stem_matches_swift() {
        for c in cases("themes/stem.json") {
            let got = stem(c["input"]["word"].as_str().unwrap());
            assert_eq!(json!(got), c["expected"], "{}", c["input"]["word"]);
        }
    }

    #[test]
    fn template_title_matches_swift() {
        for c in cases("themes/template-title.json") {
            let got = is_template_title(c["input"]["title"].as_str().unwrap());
            assert_eq!(json!(got), c["expected"], "{}", c["input"]["title"]);
        }
    }

    #[test]
    fn tokens_match_swift() {
        for c in cases("themes/tokens.json") {
            let got = tokens(c["input"]["text"].as_str().unwrap());
            assert_eq!(json!(got), c["expected"], "{}", c["input"]["text"]);
        }
    }

    #[test]
    fn reading_matches_swift() {
        for c in cases("themes/reading.json") {
            let it = item_from(&c["input"]["item"]);
            assert_eq!(json!(texts(&it)), c["expected"]["texts"], "{}", name(&c));
            assert_eq!(json!(source(&it)), c["expected"]["source"], "{}", name(&c));
        }
    }

    pub fn themes_json(themes: &[LibraryTheme]) -> Value {
        json!({ "themes": themes.iter().map(|t| json!({ "id": t.id(), "isOther": t.is_other, "items": t.items, "name": t.name })).collect::<Vec<_>>() })
    }

    #[test]
    fn group_matches_swift() {
        for c in cases("themes/group.json") {
            let items: Vec<Item> = c["input"]["items"].as_array().unwrap().iter().map(item_from).collect();
            assert_eq!(themes_json(&group(&items)), c["expected"], "{}", name(&c));
        }
    }
}
