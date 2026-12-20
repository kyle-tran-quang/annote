//! `<save folder>/<project>/` on disk. Plain files are the source of truth. `items` is an index that `reload` rebuilds.
//! Same rules as `Sources/AnnoteCore/Vault.swift`: item numbers are unique across projects and never reused, and
//! `vault.json` holds the next number (rebuilt from the highest id on disk when it is missing or behind).

use crate::item::{Item, Kind, Project, Props};
use crate::json::{self, Value};
use crate::{date, item_file, text};
use std::collections::BTreeMap;
use std::fs;
use std::io::{self, ErrorKind};
use std::path::{Path, PathBuf};
use unicode_segmentation::UnicodeSegmentation;

/// The folder of added picture backgrounds, inside the save folder (Swift `BackgroundLibrary.folderName`).
pub const BACKGROUNDS_FOLDER: &str = "Custom backgrounds";
/// The longest title a rename keeps (PRD 5.16, assumed).
pub const TITLE_MAX: usize = 80;

/// Moves a file or folder to the system trash and says where it went (None when that is not known). The shell
/// supplies the real one (Recycle Bin). `Vault::removing` deletes for good, and is what the tests use.
pub type Trasher = Box<dyn Fn(&Path) -> io::Result<Option<PathBuf>>>;

pub struct Vault {
    root: PathBuf,
    projects: Vec<Project>,
    items: Vec<Item>,
    pub trasher: Trasher,
    /// Seconds east of UTC, for the local time in a new item's file name. The shell sets it. Default 0.
    pub utc_offset: i64,
}

fn err(kind: ErrorKind, what: &str) -> io::Error {
    io::Error::new(kind, what.to_string())
}

/// Write to a temp name and rename, so a reader never sees half a file.
fn write_atomic(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let tmp = path.with_extension(format!("{}.tmp", random_hex(8)));
    fs::write(&tmp, bytes)?;
    fs::rename(&tmp, path).inspect_err(|_| {
        let _ = fs::remove_file(&tmp);
    })
}

/// `n` lower case hex digits. `RandomState` is seeded by the system, so no crate is needed.
pub fn random_hex(n: usize) -> String {
    use std::hash::{BuildHasher, Hasher};
    let mut out = String::new();
    while out.len() < n {
        let mut h = std::collections::hash_map::RandomState::new().build_hasher();
        h.write_usize(out.len());
        out.push_str(&format!("{:016x}", h.finish()));
    }
    out.truncate(n);
    out
}

fn sort_items(items: &mut [Item]) {
    items.sort_by_key(|i| std::cmp::Reverse((i.created, i.id)));
}

fn all_numbers(s: &str) -> bool {
    s.graphemes(true).all(text::is_number)
}

fn is_hex8(s: &str) -> bool {
    s.chars().count() == 8 && s.chars().all(|c| c.is_ascii_digit() || ('a'..='f').contains(&c))
}

// MARK: pure rules

/// A folder name from a project name: letters, digits and dashes. Never a path.
pub fn folder_name(name: &str) -> String {
    let mapped: String = text::lowercased(name).chars().map(|c| if text::is_alphanumeric(c) { c } else { '-' }).collect();
    let joined = mapped.split('-').filter(|s| !s.is_empty()).collect::<Vec<_>>().join("-");
    if joined.is_empty() {
        "project".into()
    } else {
        text::prefix(&joined, 48).to_string()
    }
}

fn slug(s: &str) -> String {
    text::prefix(&folder_name(s), 40).to_string()
}

/// Only two shapes are ever written, so a hand-edited project.json can never point outside the project folder.
pub fn is_cover_path(s: &str) -> bool {
    if let Some(n) = s.strip_prefix("images/") {
        return n.ends_with(".png") && text::count(n) > 4 && all_numbers(&n[..n.len() - 4]);
    }
    s.starts_with("cover-") && s.ends_with(".png") && !s.contains('/') && !s.contains("..")
}

/// The one shape of name an edited picture has: `images/<id>-edit-<8 lower case hex>.png`.
pub fn is_edit_path(s: &str) -> bool {
    let Some(name) = s.strip_prefix("images/").and_then(|n| n.strip_suffix(".png")) else { return false };
    let parts: Vec<&str> = name.split("-edit-").collect();
    parts.len() == 2 && !parts[0].is_empty() && all_numbers(parts[0]) && is_hex8(parts[1])
}

/// `bg-` and eight lower case hex digits, then `.png`.
pub fn is_background_name(name: &str) -> bool {
    name.strip_prefix("bg-").and_then(|n| n.strip_suffix(".png")).is_some_and(is_hex8)
}

/// A title is one line. Runs of whitespace become one space and the text is cut at `TITLE_MAX`. None means "keep the old one".
pub fn clean_title(raw: &str) -> Option<String> {
    let t = text::collapse_ws(raw);
    if t.is_empty() {
        None
    } else {
        Some(text::trim_inline(text::prefix(&t, TITLE_MAX)).to_string())
    }
}

// MARK: vault

impl Vault {
    pub fn new(root: impl Into<PathBuf>) -> Vault {
        Vault { root: root.into(), projects: vec![], items: vec![], trasher: Vault::removing(), utc_offset: 0 }
    }

    /// Deletes for good and reports no place.
    pub fn removing() -> Trasher {
        Box::new(|p| {
            if p.is_dir() {
                fs::remove_dir_all(p)?;
            } else {
                fs::remove_file(p)?;
            }
            Ok(None)
        })
    }

    pub fn root(&self) -> &Path {
        &self.root
    }
    pub fn projects(&self) -> &[Project] {
        &self.projects
    }
    pub fn items(&self) -> &[Item] {
        &self.items
    }
    pub fn items_in(&self, project: &str) -> Vec<&Item> {
        self.items.iter().filter(|i| i.project == project).collect()
    }
    pub fn item(&self, id: i64) -> Option<&Item> {
        self.items.iter().find(|i| i.id == id)
    }

    /// False when the folder is gone and so is the place it would be made in, such as an unplugged drive.
    pub fn is_available(&self) -> bool {
        if self.root.exists() {
            return self.root.is_dir();
        }
        self.root.parent().is_some_and(Path::exists)
    }

    /// Points the vault at another folder and forgets what was loaded. The caller reloads.
    pub fn relocate(&mut self, to: impl Into<PathBuf>) {
        self.root = to.into();
        self.projects.clear();
        self.items.clear();
    }

    fn dir(&self, p: &str) -> PathBuf {
        self.root.join(p)
    }
    fn items_dir(&self, p: &str) -> PathBuf {
        self.dir(p).join("items")
    }
    fn images_dir(&self, p: &str) -> PathBuf {
        self.dir(p).join("images")
    }
    fn counter(&self) -> PathBuf {
        self.root.join("vault.json")
    }

    /// The saved picture's file.
    pub fn image_path(&self, i: &Item) -> Option<PathBuf> {
        i.image.as_ref().map(|r| self.dir(&i.project).join(r))
    }

    /// The picture to show: the styled one when there is one and its file is there, otherwise the saved one.
    pub fn shown_image_path(&self, i: &Item) -> Option<PathBuf> {
        if let Some(e) = i.edited.as_deref().filter(|e| is_edit_path(e)) {
            let u = self.dir(&i.project).join(e);
            if u.exists() {
                return Some(u);
            }
        }
        self.image_path(i)
    }

    // MARK: moving the whole folder

    /// The names a move would take: every project folder, `vault.json` and the folder of added backgrounds.
    pub fn movable_entries(&self) -> Vec<PathBuf> {
        let Ok(rd) = fs::read_dir(&self.root) else { return vec![] };
        rd.flatten()
            .map(|e| e.path())
            .filter(|u| {
                let n = u.file_name().and_then(|n| n.to_str()).unwrap_or("");
                n == "vault.json" || n == BACKGROUNDS_FOLDER || u.join("project.json").exists()
            })
            .collect()
    }

    /// Moves every project and the counter into `dest`. Refuses, and moves nothing, if a name is already there.
    /// If one move fails the ones done are moved back. Deletes nothing.
    pub fn move_everything(&self, dest: &Path) -> io::Result<()> {
        fs::create_dir_all(dest)?;
        let entries = self.movable_entries();
        for u in &entries {
            if dest.join(u.file_name().unwrap()).exists() {
                return Err(err(ErrorKind::AlreadyExists, "a name is already there"));
            }
        }
        let mut done: Vec<(PathBuf, PathBuf)> = vec![];
        for u in &entries {
            let to = dest.join(u.file_name().unwrap());
            if let Err(e) = fs::rename(u, &to) {
                for (from, to) in done.iter().rev() {
                    let _ = fs::rename(to, from);
                }
                return Err(e);
            }
            done.push((u.clone(), to));
        }
        Ok(())
    }

    // MARK: project.json

    fn read_project_file(&self, id: &str) -> io::Result<BTreeMap<String, Value>> {
        let raw = fs::read(self.dir(id).join("project.json"))?;
        let s = String::from_utf8(raw).map_err(|_| err(ErrorKind::InvalidData, "project.json"))?;
        match json::parse(&s) {
            Some(Value::Object(o)) => Ok(o),
            _ => Err(err(ErrorKind::InvalidData, "project.json is not a JSON object")),
        }
    }

    /// Reads project.json, lets `change` edit it, and writes it back. Every key the change does not touch stays.
    /// `version` is written as 1 only when the file has none. Writes nothing if the file is missing or not an object.
    fn update_project_file(&self, id: &str, change: impl FnOnce(&mut BTreeMap<String, Value>)) -> io::Result<()> {
        let mut o = self.read_project_file(id)?;
        o.entry("version".into()).or_insert(Value::Int(1));
        change(&mut o);
        write_atomic(&self.dir(id).join("project.json"), json::pretty(&Value::Object(o)).as_bytes())
    }

    // MARK: projects

    pub fn create_project(&mut self, name: &str) -> io::Result<Project> {
        let display = text::trim_ws(name);
        let mut id = folder_name(display);
        let mut n = 2;
        while self.dir(&id).exists() {
            id = format!("{}-{n}", folder_name(display));
            n += 1;
        }
        fs::create_dir_all(self.items_dir(&id))?;
        fs::create_dir_all(self.images_dir(&id))?;
        let mut o = BTreeMap::new();
        o.insert("version".to_string(), Value::Int(1));
        o.insert("name".to_string(), Value::Str(if display.is_empty() { "My project".into() } else { display.into() }));
        write_atomic(&self.dir(&id).join("project.json"), json::pretty(&Value::Object(o)).as_bytes())?;
        self.reload()?;
        self.projects.iter().find(|p| p.id == id).cloned().ok_or_else(|| err(ErrorKind::NotFound, "project"))
    }

    /// Renames a project and its folder together (PRD 5.18). Returns the project's id afterwards.
    /// A clash gets `-2`, `-3`. Names in `reserved` are skipped. The same folder keeps its id and only the name is written.
    /// An empty name changes nothing. If the folder cannot be moved nothing changes, and if project.json cannot be written the folder is put back.
    pub fn rename_project(&mut self, id: &str, name: &str, reserved: &[&str]) -> io::Result<String> {
        let display = text::trim_ws(name);
        if display.is_empty() {
            return Ok(id.into());
        }
        self.read_project_file(id)?; // a project.json that cannot be read throws before anything is moved
        let base = folder_name(display);
        let (mut target, mut n) = (base.clone(), 2);
        loop {
            // Folder names are lower case and the disk may compare them without case, so "Harbor" and "harbor" are one folder.
            if text::lowercased(&target) == text::lowercased(id) {
                target = id.into();
                break;
            }
            if !self.dir(&target).exists() && !reserved.contains(&target.as_str()) {
                break;
            }
            target = format!("{base}-{n}");
            n += 1;
        }
        let set_name = |o: &mut BTreeMap<String, Value>| {
            o.insert("name".into(), Value::Str(display.into()));
        };
        if target == id {
            self.update_project_file(id, set_name)?;
            self.reload()?;
            return Ok(id.into());
        }
        fs::rename(self.dir(id), self.dir(&target))?;
        if let Err(e) = self.update_project_file(&target, set_name) {
            let _ = fs::rename(self.dir(&target), self.dir(id));
            return Err(e);
        }
        self.reload()?;
        Ok(target)
    }

    /// The About text (PRD 5.14). Trimmed. An empty text removes the key. An unknown project, or an unchanged text, writes nothing.
    pub fn set_about(&mut self, id: &str, text_in: &str) -> io::Result<()> {
        let t = text::trim_ws(text_in).to_string();
        let Some(i) = self.projects.iter().position(|p| p.id == id) else { return Ok(()) };
        if self.projects[i].about == t {
            return Ok(());
        }
        self.update_project_file(id, |o| {
            if t.is_empty() {
                o.remove("about");
            } else {
                o.insert("about".into(), Value::Str(t.clone()));
            }
        })?;
        self.projects[i].about = t;
        Ok(())
    }

    /// Sets or removes a custom timeline heading for a day or group key.
    pub fn set_timeline_heading(&mut self, id: &str, key: &str, heading: &str) -> io::Result<()> {
        let t = text::collapse_ws(heading);
        let Some(i) = self.projects.iter().position(|p| p.id == id) else { return Ok(()) };
        self.update_project_file(id, |o| {
            let mut h = o
                .get("timelineHeadings")
                .and_then(Value::as_string_map)
                .or_else(|| o.get("dayHeadings").and_then(Value::as_string_map))
                .unwrap_or_default();
            if t.is_empty() {
                h.remove(key);
            } else {
                h.insert(key.into(), t.clone());
            }
            if h.is_empty() {
                o.remove("timelineHeadings");
                o.remove("dayHeadings");
            } else {
                o.insert("timelineHeadings".into(), Value::Object(h.into_iter().map(|(k, v)| (k, Value::Str(v))).collect()));
            }
        })?;
        if t.is_empty() {
            self.projects[i].timeline_headings.remove(key);
        } else {
            self.projects[i].timeline_headings.insert(key.into(), t);
        }
        Ok(())
    }

    pub fn timeline_heading(&self, id: &str, key: &str) -> Option<&str> {
        self.projects.iter().find(|p| p.id == id)?.timeline_headings.get(key).map(String::as_str)
    }

    // MARK: thumbnail

    /// The chosen thumbnail's file, or None when none was chosen, the path is not one of the two shapes, or the file is gone.
    /// A chosen item picture is that item's picture as shown, so the cover and the item's own page never disagree.
    pub fn cover_path(&self, p: &Project) -> Option<PathBuf> {
        let c = p.cover.as_deref().filter(|c| is_cover_path(c))?;
        if c.starts_with("images/") {
            if let Some(it) = self.items.iter().find(|i| i.project == p.id && i.image.as_deref() == Some(c)) {
                if let Some(shown) = self.shown_image_path(it).filter(|s| s.exists()) {
                    return Some(shown);
                }
            }
        }
        Some(self.dir(&p.id).join(c)).filter(|u| u.exists())
    }

    /// Chooses the thumbnail, or None for automatic. Writes only `cover`. Errors, and writes nothing, for a path of another shape.
    pub fn set_cover(&mut self, id: &str, to: Option<&str>) -> io::Result<()> {
        let i = self.projects.iter().position(|p| p.id == id).ok_or_else(|| err(ErrorKind::NotFound, "project"))?;
        if to.is_some_and(|p| !is_cover_path(p)) {
            return Err(err(ErrorKind::InvalidInput, "not a cover path"));
        }
        if self.projects[i].cover.as_deref() == to {
            return Ok(());
        }
        self.update_project_file(id, |o| match to {
            Some(p) => {
                o.insert("cover".into(), Value::Str(p.into()));
            }
            None => {
                o.remove("cover");
            }
        })?;
        self.projects[i].cover = to.map(String::from);
        Ok(())
    }

    /// A custom thumbnail under a new name each time. The one it replaces goes to the trash.
    pub fn set_cover_image(&mut self, id: &str, png: &[u8]) -> io::Result<()> {
        let i = self.projects.iter().position(|p| p.id == id).ok_or_else(|| err(ErrorKind::NotFound, "project"))?;
        let name = format!("cover-{}.png", random_hex(8));
        let url = self.dir(id).join(&name);
        write_atomic(&url, png)?;
        let old = self.projects[i].cover.clone();
        if let Err(e) = self.set_cover(id, Some(&name)) {
            let _ = fs::remove_file(&url);
            return Err(e);
        }
        if let Some(old) = old.filter(|o| o.starts_with("cover-") && *o != name) {
            let _ = (self.trasher)(&self.dir(id).join(old));
        }
        Ok(())
    }

    /// The whole project folder to the trash in one move (PRD 5.18). Returns where it went. The counter is written first, so the
    /// highest number of the deleted project is never handed out again.
    pub fn delete_project(&mut self, id: &str) -> io::Result<Option<PathBuf>> {
        if !self.projects.iter().any(|p| p.id == id) {
            return Err(err(ErrorKind::NotFound, "project"));
        }
        write_atomic(&self.counter(), counter_json(self.next_number()).as_bytes())?;
        let place = (self.trasher)(&self.dir(id))?;
        self.reload()?;
        Ok(place)
    }

    /// Moves a deleted project folder back. Refuses if a folder of that name is there again.
    pub fn restore_project(&mut self, id: &str, from: &Path) -> io::Result<()> {
        if self.dir(id).exists() {
            return Err(err(ErrorKind::AlreadyExists, "a project of that name is there"));
        }
        fs::rename(from, self.dir(id))?;
        self.reload()
    }

    // MARK: index

    /// Rebuilds the whole index from disk. A file that cannot be read is skipped, never fatal.
    pub fn reload(&mut self) -> io::Result<()> {
        fs::create_dir_all(&self.root)?;
        let (mut ps, mut all): (Vec<Project>, Vec<Item>) = (vec![], vec![]);
        for e in fs::read_dir(&self.root)?.flatten() {
            let url = e.path();
            let Some(pid) = url.file_name().and_then(|n| n.to_str()).map(String::from) else { continue };
            let Some(Value::Object(o)) = fs::read_to_string(url.join("project.json")).ok().and_then(|s| json::parse(&s)) else { continue };
            let Some(name) = o.get("name").and_then(Value::as_str) else { continue };
            let headings = o
                .get("timelineHeadings")
                .and_then(Value::as_string_map)
                .or_else(|| o.get("dayHeadings").and_then(Value::as_string_map))
                .unwrap_or_default();
            ps.push(Project {
                id: pid.clone(),
                name: name.into(),
                about: o.get("about").and_then(Value::as_str).unwrap_or("").into(),
                cover: o.get("cover").and_then(Value::as_str).map(String::from),
                timeline_headings: headings,
            });
            let Ok(rd) = fs::read_dir(self.items_dir(&pid)) else { continue };
            for f in rd.flatten() {
                let path = f.path();
                if path.extension().and_then(|x| x.to_str()) != Some("md") {
                    continue;
                }
                let fname = path.file_name().and_then(|n| n.to_str()).unwrap_or("").to_string();
                if let Some(it) = fs::read_to_string(&path).ok().and_then(|s| item_file::decode(&s, &pid, &fname)) {
                    all.push(it);
                }
            }
        }
        // Swift: localizedCaseInsensitiveCompare over directory order. Same for ASCII names. Two projects with one name are
        // ordered by folder here, because directory order is not defined and the list must not change between runs.
        ps.sort_by_key(|p| (text::lowercased(&p.name), p.id.clone()));
        sort_items(&mut all);
        self.projects = ps;
        self.items = all;
        Ok(())
    }

    // MARK: numbers

    fn stored_next(&self) -> i64 {
        fs::read_to_string(self.counter())
            .ok()
            .and_then(|s| json::parse(&s))
            .and_then(|v| v.as_object().and_then(|o| o.get("nextID")).and_then(Value::as_int))
            .unwrap_or(0)
    }

    /// The number the next item gets. The first is 101, to match the wireframe and the examples in the docs.
    fn next_number(&self) -> i64 {
        self.stored_next().max(self.items.iter().map(|i| i.id).max().unwrap_or(100) + 1).max(101)
    }

    fn take_next_id(&self) -> io::Result<i64> {
        let n = self.next_number();
        write_atomic(&self.counter(), counter_json(n + 1).as_bytes())?;
        Ok(n)
    }

    // MARK: write

    fn write(&self, i: &Item) -> io::Result<()> {
        write_atomic(&self.items_dir(&i.project).join(&i.file_name), item_file::encode(i).as_bytes())
    }

    /// Writes the item first: nothing the user does afterward can lose it.
    #[allow(clippy::too_many_arguments)]
    pub fn add(&mut self, kind: Kind, title: &str, props: Props, image: Option<&[u8]>, note: &str, project: &str, created: i64) -> io::Result<Item> {
        if !self.projects.iter().any(|p| p.id == project) {
            return Err(err(ErrorKind::NotFound, "project"));
        }
        let id = self.take_next_id()?;
        let mut image_path = None;
        if let Some(bytes) = image {
            let rel = format!("images/{id}.png");
            write_atomic(&self.dir(project).join(&rel), bytes)?;
            image_path = Some(rel);
        }
        let mut it = Item::new(id, kind, title, created);
        it.note = note.into();
        it.props = props;
        it.image = image_path;
        it.project = project.into();
        it.file_name = format!("{}-{id}-{}.md", date::stamp(created, self.utc_offset), slug(title));
        self.write(&it)?;
        self.items.insert(0, it.clone());
        Ok(it)
    }

    pub fn set_note(&mut self, id: i64, note: &str) -> io::Result<()> {
        let Some(k) = self.items.iter().position(|i| i.id == id) else { return Ok(()) };
        self.items[k].note = text::trim_ws(note).into();
        self.write(&self.items[k])
    }

    /// Puts a picture on an existing Note that has none (PRD 5.16). The item becomes an Image. False, and nothing changed,
    /// for an item that is not a Note or already has a picture. The picture is removed again if the item file cannot be written.
    pub fn attach_image(&mut self, id: i64, png: &[u8], dropped: &str) -> io::Result<bool> {
        let Some(k) = self.items.iter().position(|i| i.id == id && i.kind == Kind::Note && i.image.is_none()) else { return Ok(false) };
        let mut it = self.items[k].clone();
        let path = format!("images/{id}.png");
        let file = self.dir(&it.project).join(&path);
        fs::create_dir_all(self.images_dir(&it.project))?;
        write_atomic(&file, png)?;
        it.kind = Kind::Image;
        it.image = Some(path);
        it.props.dropped = Some(dropped.into());
        if let Err(e) = self.write(&it) {
            let _ = fs::remove_file(&file);
            return Err(e);
        }
        self.items[k] = it;
        Ok(true)
    }

    /// The picture as the person styled it (PRD 5.24). The saved picture is not touched. None clears it. False, and nothing
    /// changed, for an unknown item or one with no picture of its own. Item files that carry an edit are version 3.
    pub fn set_edited(&mut self, id: i64, png: Option<&[u8]>) -> io::Result<bool> {
        let Some(k) = self.items.iter().position(|i| i.id == id && i.image.is_some()) else { return Ok(false) };
        let mut it = self.items[k].clone();
        let old = it.edited.clone();
        let mut new_file = None;
        match png {
            Some(bytes) => {
                let rel = format!("images/{id}-edit-{}.png", random_hex(8));
                let file = self.dir(&it.project).join(&rel);
                fs::create_dir_all(self.images_dir(&it.project))?;
                write_atomic(&file, bytes)?;
                new_file = Some(file);
                it.edited = Some(rel);
            }
            None => {
                if old.is_none() {
                    return Ok(true);
                }
                it.edited = None;
            }
        }
        if let Err(e) = self.write(&it) {
            if let Some(f) = new_file {
                let _ = fs::remove_file(f);
            }
            return Err(e);
        }
        let (project, edited) = (it.project.clone(), it.edited.clone());
        self.items[k] = it;
        if let Some(old) = old.filter(|o| Some(o) != edited.as_ref()) {
            let _ = (self.trasher)(&self.dir(&project).join(old));
        }
        Ok(true)
    }

    /// Rename (PRD 5.16). Writes only `title`. The file keeps its name. False when nothing was written.
    pub fn set_title(&mut self, id: i64, raw: &str) -> io::Result<bool> {
        let Some(k) = self.items.iter().position(|i| i.id == id) else { return Ok(false) };
        let Some(t) = clean_title(raw).filter(|t| *t != self.items[k].title) else { return Ok(false) };
        self.items[k].title = t;
        self.write(&self.items[k])?;
        Ok(true)
    }

    /// Star (PRD 5.17). A starred file is version 2. Unstarring writes it back as version 1.
    pub fn set_starred(&mut self, id: i64, on: bool) -> io::Result<()> {
        let Some(k) = self.items.iter().position(|i| i.id == id && i.starred != on) else { return Ok(()) };
        self.items[k].starred = on;
        self.write(&self.items[k])
    }

    /// Moves one item to another project (PRD 5.2: "this item only"). The pictures go first and are put back if the item file cannot move.
    pub fn move_item(&mut self, id: i64, project: &str) -> io::Result<()> {
        let Some(k) = self.items.iter().position(|i| i.id == id && i.project != project) else { return Ok(()) };
        if !self.projects.iter().any(|p| p.id == project) {
            return Ok(());
        }
        let mut it = self.items[k].clone();
        let from = it.project.clone();
        fs::create_dir_all(self.items_dir(project))?;
        fs::create_dir_all(self.images_dir(project))?;
        let mut moved: Vec<(PathBuf, PathBuf)> = vec![];
        let undo = |moved: &[(PathBuf, PathBuf)]| {
            for (a, b) in moved.iter().rev() {
                let _ = fs::rename(b, a);
            }
        };
        for img in [it.image.as_ref(), it.edited.as_ref()].into_iter().flatten() {
            let (a, b) = (self.dir(&from).join(img), self.dir(project).join(img));
            if a.exists() {
                if b.exists() {
                    undo(&moved);
                    return Err(io::Error::new(io::ErrorKind::AlreadyExists, "destination image exists"));
                }
                if let Err(e) = fs::rename(&a, &b) {
                    undo(&moved);
                    return Err(e);
                }
                moved.push((a, b));
            }
        }
        let dst_item = self.items_dir(project).join(&it.file_name);
        if dst_item.exists() {
            undo(&moved);
            return Err(io::Error::new(io::ErrorKind::AlreadyExists, "destination item exists"));
        }
        if let Err(e) = fs::rename(self.items_dir(&from).join(&it.file_name), &dst_item) {
            undo(&moved);
            return Err(e);
        }
        it.project = project.into();
        self.items[k] = it;
        Ok(())
    }

    /// Puts a just-deleted item back from memory. The picture is lost to Undo unless its bytes are given.
    pub fn restore(&mut self, i: &Item, from: &str, image: Option<&[u8]>, edited: Option<&[u8]>) -> io::Result<()> {
        fs::create_dir_all(self.items_dir(from))?;
        if let (Some(img), Some(d)) = (&i.image, image) {
            write_atomic(&self.dir(from).join(img), d)?;
        }
        if let (Some(e), Some(d)) = (&i.edited, edited) {
            write_atomic(&self.dir(from).join(e), d)?;
        }
        self.write(i)?;
        self.items.push(i.clone());
        sort_items(&mut self.items);
        Ok(())
    }

    /// To the trash. The number is not reused. Undo for 6 seconds is the caller's timer.
    pub fn trash(&mut self, id: i64) -> io::Result<()> {
        let Some(it) = self.item(id).cloned() else { return Ok(()) };
        (self.trasher)(&self.items_dir(&it.project).join(&it.file_name))?;
        for r in [it.image.as_ref(), it.edited.as_ref()].into_iter().flatten() {
            let _ = (self.trasher)(&self.dir(&it.project).join(r));
        }
        self.items.retain(|i| i.id != id);
        Ok(())
    }
}

fn counter_json(next: i64) -> String {
    let mut o = BTreeMap::new();
    o.insert("version".to_string(), Value::Int(1));
    o.insert("nextID".to_string(), Value::Int(next));
    json::compact(&Value::Object(o))
}
