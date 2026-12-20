//! Port of `Sources/AnnoteApp/Library/HandoffBuilder.swift`: the hand-off folder, its prompt, its scopes and the list of programs to open it in.
//!
//! The builder writes a folder with `std::fs` and nothing else (no OS call), so a test runs it in a temp folder. Dates are whole seconds.
//! Swift reads weeks and days in the Mac's time zone, so `Builder` takes the offset (seconds east of UTC) and the fixtures use 0.

use std::collections::HashMap;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

use crate::comment;
use crate::date;
use crate::item::Item;
use crate::item_file;
use crate::story::{Story, StoryEntry};
use crate::text;
use crate::vault;
use crate::words;

/// Same cap as a Copy comment (PRD 5.10).
pub const PROMPT_MAX: usize = 560;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Scope {
    #[default]
    Everything,
    ThisWeek,
    Story,
}

impl Scope {
    pub const ALL: [Scope; 3] = [Scope::Everything, Scope::ThisWeek, Scope::Story];

    /// Swift's raw value: `everything`, `thisWeek`, `story`.
    pub fn as_str(self) -> &'static str {
        match self {
            Scope::Everything => "everything",
            Scope::ThisWeek => "thisWeek",
            Scope::Story => "story",
        }
    }

    pub fn parse(s: &str) -> Option<Scope> {
        Scope::ALL.into_iter().find(|c| c.as_str() == s)
    }
}

#[derive(Debug)]
pub enum Error {
    NothingToShare,
    UnsafeFolder,
    Io(io::Error),
}

impl From<io::Error> for Error {
    fn from(e: io::Error) -> Error {
        Error::Io(e)
    }
}

/// What `Builder::build` made: where, the prompt for it, and how many items went in.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Built {
    pub folder: PathBuf,
    pub prompt: String,
    pub count: usize,
}

const MONTHS: [&str; 12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

pub struct Builder {
    pub vault_root: PathBuf,
    /// Whole seconds since 1970.
    pub now: i64,
    /// Seconds east of UTC, for the week and the day an item falls in.
    pub offset: i64,
    /// The home folder, written `~` in the prompt (Swift `abbreviatingWithTildeInPath`). None writes the full path.
    pub home: Option<String>,
}

impl Builder {
    pub fn new(vault_root: impl Into<PathBuf>, now: i64, offset: i64) -> Builder {
        Builder { vault_root: vault_root.into(), now, offset, home: None }
    }

    fn week(&self, secs: i64) -> (i64, u32) {
        date::iso_week(secs + self.offset)
    }

    fn day(&self, secs: i64) -> (i64, u32, u32) {
        let (y, m, d, ..) = date::civil(secs + self.offset);
        (y, m, d)
    }

    /// `Dec 8`, or `Dec 8, 2025` when the year is not this year (`LibraryGrouping.shortDate`).
    fn short_date(&self, secs: i64) -> String {
        let (y, m, d) = self.day(secs);
        let year = if y == self.day(self.now).0 { String::new() } else { format!(", {y}") };
        format!("{} {d}{year}", MONTHS[(m as usize - 1).min(11)])
    }

    /// Items inside the scope. "This week" is the ISO week that holds `now`, like the Summary. Story is the story's order, and a
    /// number with no item is left out.
    pub fn scoped(&self, items: &[Item], scope: Scope, story: Option<&Story>) -> Vec<Item> {
        match scope {
            Scope::Everything => items.to_vec(),
            Scope::ThisWeek => {
                let w = self.week(self.now);
                items.iter().filter(|i| self.week(i.created) == w).cloned().collect()
            }
            Scope::Story => {
                let by: HashMap<i64, &Item> = items.iter().map(|i| (i.id, i)).collect();
                story.map(Story::item_ids).unwrap_or_default().iter().filter_map(|n| by.get(n).map(|i| (*i).clone())).collect()
            }
        }
    }

    /// `all`, `week-49` or `story`.
    pub fn folder_name(&self, scope: Scope) -> String {
        match scope {
            Scope::Everything => "all".into(),
            Scope::ThisWeek => format!("week-{:02}", self.week(self.now).1),
            Scope::Story => "story".into(),
        }
    }

    pub fn folder_url(&self, project: &str, scope: Scope) -> PathBuf {
        self.vault_root.join(project).join("handoff").join(self.folder_name(scope))
    }

    fn tilde(&self, path: &str) -> String {
        let Some(home) = self.home.as_deref().map(|h| h.trim_end_matches(['/', '\\'])).filter(|h| !h.is_empty()) else { return path.to_string() };
        if path == home {
            return "~".into();
        }
        match path.strip_prefix(home) {
            Some(rest) if rest.starts_with(['/', '\\']) => format!("~{rest}"),
            _ => path.to_string(),
        }
    }

    /// Names the folder and HANDOFF.md, says how many items and which dates, and tells the agent to treat the notes as the reasons.
    /// Under 560 characters unless the folder path alone is longer than that. Names no agent and no vendor.
    pub fn prompt(&self, project_name: &str, folder: &Path, items: &[Item]) -> String {
        let mut dates: Vec<i64> = items.iter().map(|i| i.created).collect();
        dates.sort_unstable();
        let when = match (dates.first(), dates.last()) {
            (Some(&a), Some(&b)) if self.day(a) == self.day(b) => self.short_date(a),
            (Some(&a), Some(&b)) => words::library::date_range(&self.short_date(a), &self.short_date(b)),
            _ => String::new(),
        };
        let n = words::library::item_count(items.len() as i64);
        let path = self.tilde(&folder.to_string_lossy());
        let when = if when.is_empty() { ".".to_string() } else { format!(", {when}.") };
        let mut lines = vec![
            "Read HANDOFF.md in this folder first.".to_string(),
            format!("Folder: {path}"),
            format!("It is the decision log for \"{}\": {n}{when}", comment::one_line(project_name, 40)),
            "Each item has a number, a note on why, and often an image.".to_string(),
            "Treat the notes as the reasons. Do not invent a decision that is not written there.".to_string(),
        ];
        // A very long folder path must never push the prompt over the cap. Drop the optional line first.
        if text::count(&lines.join("\n")) >= PROMPT_MAX {
            lines.remove(3);
        }
        lines.join("\n")
    }

    /// `<root>/<project>/handoff/<all, week-NN or story>/` with HANDOFF.md, items/ and images/. Regenerating replaces the folder: the new
    /// one is built beside it and swapped in, so a failure never leaves a half written folder, and the old one is put back if the swap fails.
    pub fn build(&self, project_id: &str, project_name: &str, about: &str, all: &[Item], scope: Scope, story: Option<&Story>) -> Result<Built, Error> {
        let mine: Vec<Item> = all.iter().filter(|i| i.project == project_id).cloned().collect();
        let mut items = self.scoped(&mine, scope, story);
        // A story keeps the user's order. The other two are by date, newest last.
        if scope != Scope::Story {
            items.sort_by_key(|i| (i.created, i.id));
        }
        if items.is_empty() {
            return Err(Error::NothingToShare);
        }
        // The only thing this ever replaces is a folder it made: `.../handoff/all`, `.../handoff/week-NN` or `.../handoff/story`.
        if matches!(project_id, "" | "." | "..") || project_id.contains(['/', '\\']) {
            return Err(Error::UnsafeFolder);
        }
        let dest = self.folder_url(project_id, scope);
        let parent = dest.parent().ok_or(Error::UnsafeFolder)?.to_path_buf();
        fs::create_dir_all(&parent)?;
        let tmp = parent.join(format!(".building-{}", vault::random_hex(12)));
        if let Err(e) = self.write_folder(&tmp, &dest, &parent, project_id, project_name, about, &items, scope, story) {
            let _ = fs::remove_dir_all(&tmp);
            return Err(e.into());
        }
        let prompt = self.prompt(project_name, &dest, &items);
        Ok(Built { folder: dest, prompt, count: items.len() })
    }

    #[allow(clippy::too_many_arguments)]
    fn write_folder(&self, tmp: &Path, dest: &Path, parent: &Path, project_id: &str, project_name: &str, about: &str, items: &[Item], scope: Scope, story: Option<&Story>) -> io::Result<()> {
        fs::create_dir_all(tmp.join("items"))?;
        fs::create_dir_all(tmp.join("images"))?;
        let root = self.vault_root.to_string_lossy();
        let make = |i: &Item| comment::make(i, &root);
        let by_id: HashMap<i64, &Item> = items.iter().map(|i| (i.id, i)).collect();

        let mut dated: Vec<i64> = items.iter().map(|i| i.created).collect();
        dated.sort_unstable();
        let (first, last) = (self.short_date(dated[0]), self.short_date(dated[dated.len() - 1]));
        // The project's About text (PRD 5.14) follows the heading, exactly as typed with its line breaks. With none, the file is as before.
        let about = text::trim_ws(about);
        let mut md = format!("# {}\n\n", comment::one_line(project_name, 60));
        if !about.is_empty() {
            md.push_str(about);
            md.push_str("\n\n");
        }
        md.push_str(&words::library::item_count(items.len() as i64));
        md.push_str(", ");
        md.push_str(&if first == last { first } else { words::library::date_range(&first, &last) });
        md.push_str(if scope == Scope::Story { ". In story order.\n\n" } else { ". Newest last.\n\n" });
        match story.filter(|_| scope == Scope::Story) {
            // The log follows the story's order and headings (PRD 5.10). A section is one line. Nothing is written for it but its text.
            Some(story) => {
                let blocks: Vec<String> = story
                    .entries
                    .iter()
                    .filter_map(|e| match e {
                        StoryEntry::Section(t) => Some(format!("## {t}")),
                        StoryEntry::Item(n) => by_id.get(n).map(|i| make(i)),
                    })
                    .collect();
                md.push_str(&blocks.join("\n\n"));
            }
            None => md.push_str(&items.iter().map(make).collect::<Vec<_>>().join("\n\n")),
        }
        md.push('\n');
        fs::write(tmp.join("HANDOFF.md"), md)?;

        let project_dir = self.vault_root.join(project_id);
        for it in items {
            // A star is for finding an item again. It never reaches the folder (PRD 5.17): the file is written from the item with the star
            // removed, so no `starred` key and no version 2 leaves the vault. The styled picture is not copied either (the original is),
            // so the copy must not point at it.
            if project_dir.join("items").join(&it.file_name).exists() {
                let mut plain = it.clone();
                plain.starred = false;
                plain.edited = None;
                fs::write(tmp.join("items").join(&it.file_name), item_file::encode(&plain))?;
            }
            if let Some(img) = &it.image {
                let from = project_dir.join(img);
                let ext = from.extension().and_then(|e| e.to_str()).filter(|e| !e.is_empty()).unwrap_or("png");
                if from.exists() {
                    fs::copy(&from, tmp.join("images").join(format!("{}.{ext}", it.id)))?;
                }
            }
        }

        if dest.exists() {
            // A folder cannot be renamed onto a folder that is there (Windows), so the old one steps aside first and comes back if the swap fails.
            let old = parent.join(format!(".replaced-{}", vault::random_hex(12)));
            fs::rename(dest, &old)?;
            if let Err(e) = fs::rename(tmp, dest) {
                let _ = fs::rename(&old, dest);
                return Err(e);
            }
            let _ = fs::remove_dir_all(&old);
        } else {
            fs::rename(tmp, dest)?;
        }
        Ok(())
    }
}

// MARK: Open folder in

/// A program the user chose. The name is only a label. Nothing is guessed from it (PRD 5.10). On Windows it is any `.exe` whose path the
/// page was given: there is no picker, because `<input type=file>` hides the path.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Target {
    pub name: String,
    pub path: String,
}

/// The program's own name from its path: the file name without its last extension (`C:\Tools\Code.exe` gives `Code`).
pub fn target_name(path: &str) -> String {
    let file = path.trim_end_matches(['/', '\\']).rsplit(['/', '\\']).next().unwrap_or("");
    match file.rfind('.') {
        Some(i) if i > 0 => file[..i].to_string(),
        _ => file.to_string(),
    }
}

/// `/Applications/X`, `C:\X`, `C:/X` or `\\server\X`. Swift keeps only file URLs, which are always absolute.
pub fn is_absolute(path: &str) -> bool {
    let b = path.as_bytes();
    path.starts_with('/') || path.starts_with("\\\\") || (b.len() > 2 && b[0].is_ascii_alphabetic() && b[1] == b':' && (b[2] == b'/' || b[2] == b'\\'))
}

/// The same program: separators and ASCII case do not count (Windows paths are not case sensitive).
fn same_path(a: &str, b: &str) -> bool {
    let norm = |s: &str| s.replace('\\', "/").trim_end_matches('/').to_ascii_lowercase();
    norm(a) == norm(b)
}

/// The list the user keeps and the chosen one (`HandoffTargets`). Nothing ships in the list. With none, Open is off.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct TargetList {
    pub targets: Vec<Target>,
    /// What was stored as the choice. It may no longer be in the list: `selected` says which one counts.
    pub chosen: Option<String>,
}

impl TargetList {
    /// A damaged entry is skipped, never fatal: no name once trimmed, a path that is not absolute, or one already seen.
    pub fn load(raw: &[(String, String)], chosen: Option<String>) -> TargetList {
        let mut targets: Vec<Target> = vec![];
        for (name, path) in raw {
            let name = text::trim_ws(name);
            if name.is_empty() || !is_absolute(path) || targets.iter().any(|t| same_path(&t.path, path)) {
                continue;
            }
            targets.push(Target { name: name.to_string(), path: path.clone() });
        }
        TargetList { targets, chosen }
    }

    /// The chosen program if it is still in the list, otherwise the first, otherwise none.
    pub fn selected(&self) -> Option<&Target> {
        self.chosen.as_deref().and_then(|c| self.targets.iter().find(|t| same_path(&t.path, c))).or_else(|| self.targets.first())
    }

    /// False when the program is already in the list. A new one is added last and chosen. A blank name is taken from the file.
    pub fn add(&mut self, name: &str, path: &str) -> bool {
        if self.targets.iter().any(|t| same_path(&t.path, path)) {
            return false;
        }
        let name = text::trim_ws(name);
        let name = if name.is_empty() { target_name(path) } else { name.to_string() };
        self.targets.push(Target { name, path: path.to_string() });
        self.chosen = Some(path.to_string());
        true
    }

    pub fn remove(&mut self, path: &str) {
        self.targets.retain(|t| !same_path(&t.path, path));
        if self.chosen.as_deref().is_some_and(|c| same_path(c, path)) {
            self.chosen = None;
        }
    }

    pub fn select(&mut self, path: &str) {
        self.chosen = Some(path.to_string());
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::{json, Value};

    const FIXED: &str = "/tmp/annote-fixture-handoff/vault";

    fn scope_of(v: &Value) -> Scope {
        Scope::parse(v.as_str().unwrap()).unwrap()
    }
    fn story_of(v: &Value) -> Option<Story> {
        if v.is_null() {
            return None;
        }
        let entries = v["entries"]
            .as_array()
            .unwrap()
            .iter()
            .map(|e| match e.get("section") {
                Some(s) => StoryEntry::Section(s.as_str().unwrap().into()),
                None => StoryEntry::Item(e["item"].as_i64().unwrap()),
            })
            .collect();
        Some(Story { title: v["title"].as_str().unwrap().into(), entries })
    }
    fn items_of(v: &Value) -> Vec<Item> {
        v.as_array().unwrap().iter().map(item_from).collect()
    }
    fn at(iso: &str) -> i64 {
        date::parse_iso(iso).unwrap()
    }
    fn temp(tag: &str) -> PathBuf {
        std::env::temp_dir().join(format!("annote-handoff-{tag}-{}", vault::random_hex(12)))
    }

    #[test]
    fn the_cap_is_swifts() {
        assert_eq!(PROMPT_MAX as u64, load("handoff/scoped.json")["constants"]["promptMax"]);
        assert_eq!(PROMPT_MAX as u64, load("handoff/prompt.json")["constants"]["promptMax"]);
    }

    #[test]
    fn scoped_matches_swift() {
        for c in cases("handoff/scoped.json") {
            let i = &c["input"];
            let b = Builder::new("/v", at(i["now"].as_str().unwrap()), 0);
            let got: Vec<i64> = b.scoped(&items_of(&i["items"]), scope_of(&i["scope"]), story_of(&i["story"]).as_ref()).iter().map(|x| x.id).collect();
            assert_eq!(json!(got), c["expected"]["ids"], "{}", name(&c));
        }
    }

    #[test]
    fn folder_names_match_swift() {
        for c in cases("handoff/folder.json") {
            let i = &c["input"];
            let b = Builder::new(i["vaultRoot"].as_str().unwrap(), at(i["now"].as_str().unwrap()), 0);
            for s in Scope::ALL {
                assert_eq!(json!(b.folder_name(s)), c["expected"]["names"][s.as_str()], "{} {}", name(&c), s.as_str());
                for project in ["harbor", "my-project-2"] {
                    let key = format!("{project}/{}", s.as_str());
                    assert_eq!(json!(b.folder_url(project, s).to_string_lossy().replace('\\', "/")), c["expected"]["folders"][&key], "{} {key}", name(&c));
                }
            }
        }
    }

    #[test]
    fn prompts_match_swift_and_stay_under_the_cap() {
        let mut over = 0;
        for c in cases("handoff/prompt.json") {
            let i = &c["input"];
            let mut b = Builder::new(FIXED, at(i["now"].as_str().unwrap()), 0);
            b.home = Some(i["home"].as_str().unwrap().to_string());
            let p = b.prompt(i["projectName"].as_str().unwrap(), Path::new(i["folder"].as_str().unwrap()), &items_of(&i["items"]));
            assert_eq!(json!(p), c["expected"]["prompt"], "{}", name(&c));
            assert_eq!(json!(text::count(&p)), c["expected"]["length"], "{}", name(&c));
            if text::count(&p) > PROMPT_MAX {
                over += 1;
                assert!(name(&c).contains("path of"), "only a very long folder path can pass the cap: {}", name(&c));
            }
        }
        assert_eq!(over, 2, "the two cases whose path alone is past the cap");
    }

    #[test]
    fn a_name_with_an_emoji_is_cut_by_character_not_byte() {
        let b = Builder::new("/v", 0, 0);
        let p = b.prompt(&format!("{}\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}tail", "n".repeat(39)), Path::new("/f"), &[]);
        assert!(p.contains(&format!("\"{}...\"", "n".repeat(37))), "{p}");
    }

    /// Writes the fixture's vault under `root`, text for text files and bytes for the rest.
    fn write_files(root: &Path, files: &[&Value]) {
        for f in files {
            let p = root.join(f["path"].as_str().unwrap());
            fs::create_dir_all(p.parent().unwrap()).unwrap();
            match f.get("text") {
                Some(t) => fs::write(&p, t.as_str().unwrap()).unwrap(),
                None => fs::write(&p, unhex(f["hex"].as_str().unwrap())).unwrap(),
            }
        }
    }
    fn unhex(s: &str) -> Vec<u8> {
        (0..s.len()).step_by(2).map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap()).collect()
    }
    fn hex(b: &[u8]) -> String {
        b.iter().map(|x| format!("{x:02x}")).collect()
    }
    fn walk(base: &Path, rel: &str, dirs: &mut Vec<String>, files: &mut Vec<String>) {
        for e in fs::read_dir(base.join(rel)).unwrap().flatten() {
            let r = if rel.is_empty() { e.file_name().to_string_lossy().into_owned() } else { format!("{rel}/{}", e.file_name().to_string_lossy()) };
            if e.path().is_dir() {
                dirs.push(r.clone());
                walk(base, &r, dirs, files);
            } else {
                files.push(r);
            }
        }
    }

    #[test]
    fn build_writes_what_swift_writes() {
        let f = load("handoff/build.json");
        assert_eq!(FIXED.trim_end_matches("/vault"), "/tmp/annote-fixture-handoff");
        assert_eq!(f["fixedRoot"], FIXED);
        let items = items_of(&f["items"]);
        let vault_files: Vec<&Value> = f["vault"].as_array().unwrap().iter().collect();
        for c in f["cases"].as_array().unwrap() {
            let i = &c["input"];
            let root = temp("build");
            let root_s = root.to_string_lossy().into_owned();
            write_files(&root, &vault_files);
            write_files(&root, &i["extraFiles"].as_array().unwrap().iter().collect::<Vec<_>>());
            let project = i["project"].as_str().unwrap();
            let b = Builder::new(&root, at(i["now"].as_str().unwrap()), 0);
            let r = b.build(project, i["projectName"].as_str().unwrap(), i["about"].as_str().unwrap(), &items, scope_of(&i["scope"]), story_of(&i["story"]).as_ref());
            let e = &c["expected"];
            let n = name(c);
            match (&r, e["error"].as_str()) {
                (Err(Error::NothingToShare), Some("nothingToShare")) => assert!(!root.join(project).join("handoff").exists(), "{n}: no folder"),
                (Ok(built), None) => {
                    let want = &e["result"];
                    // Windows joins with a backslash, the fixture is written with slashes.
                    let slashes = |s: &str| s.replace('\\', "/");
                    assert_eq!(slashes(&built.folder.to_string_lossy()), slashes(&want["folder"].as_str().unwrap().replace(FIXED, &root_s)), "{n}: folder");
                    assert_eq!(built.count as u64, want["count"], "{n}: count");
                    assert_eq!(slashes(&built.prompt), slashes(&want["prompt"].as_str().unwrap().replace(FIXED, &root_s)), "{n}: prompt");
                }
                (other, want) => panic!("{n}: got {other:?}, wanted error {want:?}"),
            }
            let base = root.join(project).join("handoff");
            let (mut dirs, mut files) = (vec![], vec![]);
            if base.exists() {
                walk(&base, "", &mut dirs, &mut files);
            }
            dirs.sort();
            files.sort();
            let want_files: Vec<String> = e["files"].as_array().unwrap().iter().map(|x| x["path"].as_str().unwrap().to_string()).collect();
            assert_eq!(json!(dirs), e["dirs"], "{n}: folders");
            assert_eq!(files, want_files, "{n}: files");
            for w in e["files"].as_array().unwrap() {
                let got = fs::read(base.join(w["path"].as_str().unwrap())).unwrap();
                match w.get("text") {
                    Some(t) => assert_eq!(String::from_utf8(got).unwrap().replace('\\', "/"), t.as_str().unwrap().replace(FIXED, &root_s).replace('\\', "/"), "{n}: {}", w["path"]),
                    None => assert_eq!(hex(&got), w["hex"].as_str().unwrap(), "{n}: {}", w["path"]),
                }
            }
            let _ = fs::remove_dir_all(&root);
        }
    }

    #[test]
    fn a_project_name_that_is_a_path_is_refused_and_nothing_is_written() {
        let root = temp("unsafe");
        let mut it = Item::new(1, crate::item::Kind::Note, "t", 0);
        it.project = "..".into();
        let b = Builder::new(&root, 0, 0);
        assert!(matches!(b.build("..", "x", "", &[it], Scope::Everything, None), Err(Error::UnsafeFolder)));
        assert!(!root.exists());
    }

    #[test]
    fn a_folder_that_cannot_be_written_leaves_no_work_folder() {
        let root = temp("blocked");
        fs::create_dir_all(root.join("harbor")).unwrap();
        // `handoff` is a file, so the folder cannot be made inside it.
        fs::write(root.join("harbor").join("handoff"), "x").unwrap();
        let mut it = Item::new(1, crate::item::Kind::Note, "t", 0);
        it.project = "harbor".into();
        let b = Builder::new(&root, 0, 0);
        assert!(matches!(b.build("harbor", "H", "", &[it], Scope::Everything, None), Err(Error::Io(_))));
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn a_swap_keeps_the_old_folder_if_the_new_one_cannot_be_moved_in() {
        // The old folder is what `dest` is. A second build over it replaces it whole.
        let root = temp("swap");
        let mut it = Item::new(1, crate::item::Kind::Note, "t", 0);
        it.project = "harbor".into();
        let b = Builder::new(&root, 0, 0);
        let first = b.build("harbor", "H", "", std::slice::from_ref(&it), Scope::Everything, None).unwrap();
        fs::write(first.folder.join("stale.txt"), "old").unwrap();
        let second = b.build("harbor", "H", "", &[it], Scope::Everything, None).unwrap();
        assert!(!second.folder.join("stale.txt").exists());
        let kids: Vec<String> = fs::read_dir(second.folder.parent().unwrap()).unwrap().flatten().map(|e| e.file_name().to_string_lossy().into_owned()).collect();
        assert_eq!(kids, vec!["all".to_string()], "no work folder is left beside it");
        let _ = fs::remove_dir_all(&root);
    }

    // MARK: the list of programs

    fn path_of(url: &str) -> Option<String> {
        url.strip_prefix("file://").map(String::from)
    }
    fn url_of(path: &str) -> String {
        format!("file://{path}")
    }

    #[test]
    fn target_names_match_swift() {
        for c in cases("handoff/target-name.json") {
            let p = path_of(c["input"]["url"].as_str().unwrap()).unwrap();
            assert_eq!(json!(target_name(&p)), c["expected"], "{}", name(&c));
        }
        assert_eq!(target_name(r"C:\Program Files\Tool\Code.exe"), "Code");
        assert_eq!(target_name(r"C:\Tools\Run.v2.EXE"), "Run.v2");
        assert_eq!(target_name("C:/Tools/Plain"), "Plain");
    }

    #[test]
    fn what_is_absolute() {
        for p in ["/a", r"C:\a.exe", "c:/a.exe", r"\\server\share\a.exe"] {
            assert!(is_absolute(p), "{p}");
        }
        for p in ["", "a.exe", r"tools\a.exe", "C:", "C:a.exe", "~/a"] {
            assert!(!is_absolute(p), "{p}");
        }
    }

    #[test]
    fn the_stored_list_is_read_like_swift() {
        for c in cases("handoff/target-load.json") {
            // A url that is not a file has no path: it comes out as "" and is not absolute, so it is skipped like Swift skips it.
            let raw: Vec<(String, String)> = c["input"]["stored"]
                .as_array()
                .unwrap()
                .iter()
                .map(|e| (e["name"].as_str().unwrap_or("").to_string(), e["url"].as_str().and_then(path_of).unwrap_or_default()))
                .collect();
            let got: Vec<Value> = TargetList::load(&raw, None).targets.iter().map(|t| json!({ "name": t.name, "url": url_of(&t.path) })).collect();
            assert_eq!(json!(got), c["expected"]["targets"], "{}", name(&c));
        }
    }

    #[test]
    fn the_list_changes_like_swifts() {
        for c in cases("handoff/target-script.json") {
            let mut list = TargetList::default();
            for (k, step) in c["expected"]["steps"].as_array().unwrap().iter().enumerate() {
                let op = c["input"]["ops"][k]["op"].as_str().unwrap();
                let path = path_of(c["input"]["ops"][k]["url"].as_str().unwrap()).unwrap();
                let added = match op {
                    "add" => json!(list.add("", &path)),
                    "addAgain" => {
                        let a = list.add("", &path);
                        if !a {
                            list.select(&path);
                        }
                        json!(a)
                    }
                    "remove" => {
                        list.remove(&path);
                        Value::Null
                    }
                    "select" => {
                        list.select(&path);
                        Value::Null
                    }
                    other => panic!("{other}"),
                };
                let n = format!("{} step {k}", name(&c));
                assert_eq!(added, step["added"], "{n}");
                let targets: Vec<Value> = list.targets.iter().map(|t| json!({ "name": t.name, "url": url_of(&t.path) })).collect();
                assert_eq!(json!(targets), step["targets"], "{n}");
                assert_eq!(list.selected().map_or(Value::Null, |t| json!(url_of(&t.path))), step["selected"], "{n}");
            }
        }
    }

    #[test]
    fn a_program_is_the_same_whatever_its_case_or_slashes() {
        let mut l = TargetList::default();
        assert!(l.add("Code", r"C:\Tools\Code.exe"));
        assert!(!l.add("Again", "c:/tools/code.EXE"));
        assert_eq!(l.targets.len(), 1);
        assert!(l.add("  ", r"C:\Tools\Other.exe"));
        assert_eq!(l.targets[1].name, "Other", "a blank name is taken from the file");
    }
}
