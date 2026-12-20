//! Vault rules and the scripted scenario against the fixtures Swift wrote (`core/fixtures/vault/`).

use crate::item::Kind;
use crate::testkit::*;
use crate::vault::{self, Vault};
use crate::{date, item_file};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

fn string_cases(rel: &str, key: &str, f: impl Fn(&str) -> Value) {
    for c in cases(rel) {
        let input = c["input"][key].as_str().unwrap();
        assert_eq!(f(input), c["expected"], "{rel}: {}", name(&c));
    }
}

#[test]
fn background_names() {
    string_cases("vault/background-name.json", "name", |s| json!(vault::is_background_name(s)));
}

#[test]
fn cover_paths() {
    string_cases("vault/is-cover-path.json", "path", |s| json!(vault::is_cover_path(s)));
}

#[test]
fn edit_paths() {
    string_cases("vault/is-edit-path.json", "path", |s| json!(vault::is_edit_path(s)));
}

#[test]
fn clean_titles() {
    string_cases("vault/clean-title.json", "text", |s| vault::clean_title(s).map_or(Value::Null, Value::String));
}

#[test]
fn folder_names() {
    string_cases("vault/folder-name.json", "name", |s| json!(vault::folder_name(s)));
}

// MARK: scenario

struct Tmp(PathBuf);
impl Tmp {
    fn new() -> Tmp {
        let p = std::env::temp_dir().join(format!("annote-core-test-{}", vault::random_hex(16)));
        fs::create_dir_all(&p).unwrap();
        Tmp(p)
    }
}
impl Drop for Tmp {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// Every file under `root`: its text for md and json, `<N bytes>` for anything else (the Swift `snapshot`).
fn snapshot(root: &Path) -> BTreeMap<String, String> {
    fn walk(base: &Path, dir: &Path, out: &mut BTreeMap<String, String>) {
        for e in fs::read_dir(dir).unwrap().flatten() {
            let p = e.path();
            if p.is_dir() {
                walk(base, &p, out);
                continue;
            }
            let rel = p.strip_prefix(base).unwrap().to_string_lossy().replace('\\', "/");
            let ext = p.extension().and_then(|x| x.to_str()).unwrap_or("");
            let text = if ["md", "json"].contains(&ext) { fs::read_to_string(&p).ok() } else { None };
            out.insert(rel, text.unwrap_or_else(|| format!("<{} bytes>", fs::read(&p).map_or(-1, |b| b.len() as i64))));
        }
    }
    let mut out = BTreeMap::new();
    walk(root, root, &mut out);
    out
}

const PNG: [u8; 11] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3];
const EDITED: [u8; 12] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 9, 9, 9, 9];

fn s<'a>(v: &'a Value, k: &str) -> &'a str {
    v[k].as_str().unwrap_or_else(|| panic!("op has no text {k}: {v}"))
}

/// Runs one op. Returns the result in the fixture's shape.
fn run(v: &mut Vault, root: &Path, final_files: &Value, op: &Value) -> Value {
    let id = op["id"].as_i64().unwrap_or(0);
    match s(op, "do") {
        "createProject" => json!(v.create_project(s(op, "name")).unwrap().id),
        "add" => {
            let kind = Kind::parse(s(op, "kind")).unwrap();
            let image = op["image"].as_bool().unwrap().then_some(&PNG[..]);
            let created = date::parse_iso(s(op, "created")).unwrap();
            let it = v.add(kind, s(op, "title"), props_from(&op["props"]), image, s(op, "note"), s(op, "project"), created).unwrap();
            json!({"id": it.id, "fileName": it.file_name, "imagePath": it.image})
        }
        "setNote" => ok(v.set_note(id, s(op, "note"))),
        "setStarred" => ok(v.set_starred(id, op["on"].as_bool().unwrap())),
        "setTitle" => json!(v.set_title(id, s(op, "text")).unwrap()),
        "attachImage" => json!(v.attach_image(id, &PNG, s(op, "dropped")).unwrap()),
        "setEdited" => {
            let before = v.item(id).cloned();
            let r = v.set_edited(id, Some(&EDITED)).unwrap();
            match (before, v.item(id)) {
                (Some(b), Some(a)) if r => json!({
                    "ok": r,
                    "pathIsEditShape": a.edited.as_deref().is_some_and(vault::is_edit_path),
                    "versionAfter": item_file::version_of(a), "versionBefore": item_file::version_of(&b)}),
                _ => json!(r),
            }
        }
        "clearEdited" => {
            let r = v.set_edited(id, None).unwrap();
            let a = v.item(id).unwrap();
            json!({"ok": r, "editedAfter": a.edited, "versionAfter": item_file::version_of(a)})
        }
        "move" => ok(v.move_item(id, s(op, "to"))),
        "setAbout" => ok(v.set_about(s(op, "project"), s(op, "text"))),
        "setTimelineHeading" => ok(v.set_timeline_heading(s(op, "project"), s(op, "key"), s(op, "heading"))),
        "setCover" => ok(v.set_cover(s(op, "project"), op["path"].as_str())),
        "renameProject" => json!(v.rename_project(s(op, "id"), s(op, "name"), &[]).unwrap()),
        "trash" => ok(v.trash(id)),
        "deleteProject" => {
            v.delete_project(s(op, "id")).unwrap();
            json!("ok")
        }
        "deleteFile" => {
            fs::remove_file(root.join(s(op, "path"))).unwrap();
            json!("ok")
        }
        "writeFile" => {
            fs::write(root.join(s(op, "path")), s(op, "text")).unwrap();
            json!("ok")
        }
        "writeFiles" => {
            for (path, text) in op["files"].as_object().unwrap() {
                // The orphan's text is described, not given: its real text is in finalFiles.
                let text = if path.starts_with("not-a-project/") { final_files[path].as_str().unwrap() } else { text.as_str().unwrap() };
                let full = root.join(path);
                fs::create_dir_all(full.parent().unwrap()).unwrap();
                fs::write(full, text).unwrap();
            }
            v.reload().unwrap();
            json!("ok")
        }
        "check" => json!(fs::read_to_string(root.join("harbor/items/20261220-100000-5000-from-the-future.md")).is_ok_and(|t| t.contains("version: 4"))),
        "restore" => {
            let it = item_from(&op["item"]);
            v.restore(&it, s(op, "project"), None, None).unwrap();
            json!("ok")
        }
        other => panic!("unknown op {other}"),
    }
}

/// Project order is by name. Two projects with one name come in directory order in Swift, which nothing promises, so the names must
/// match in order and projects that share a name are compared as a set (the Rust side orders them by folder).
fn assert_projects(got: &[Value], want: &Value, label: &str) {
    let want = want.as_array().unwrap();
    let names = |a: &[Value]| a.iter().map(|p| p["name"].as_str().unwrap().to_lowercase()).collect::<Vec<_>>();
    assert_eq!(names(got), names(want), "{label}: project order");
    let key = |p: &Value| (p["name"].as_str().unwrap().to_lowercase(), p["id"].as_str().unwrap().to_string());
    let (mut a, mut b) = (got.to_vec(), want.clone());
    a.sort_by_key(key);
    b.sort_by_key(key);
    assert_eq!(a, b, "{label}: projects");
}

fn ok(r: std::io::Result<()>) -> Value {
    r.unwrap();
    json!("ok")
}

#[test]
fn the_scripted_vault_gives_the_same_files() {
    let scenario = load("vault/scenario.json");
    let final_files = &scenario["finalFiles"];
    let tmp = Tmp::new();
    let root = tmp.0.join("vault");
    fs::create_dir_all(&root).unwrap();
    let mut v = Vault::new(&root);
    let mut last = snapshot(&root);

    for (n, step) in scenario["steps"].as_array().unwrap().iter().enumerate() {
        let op = &step["op"];
        let label = format!("step {n} {}", op);
        let label = &label[..label.len().min(160)];
        let result = run(&mut v, &root, final_files, op);
        assert_eq!(result, step["result"], "{label}: result");

        let ids: Vec<i64> = v.items().iter().map(|i| i.id).collect();
        assert_eq!(json!(ids), step["items"], "{label}: items");

        let now = snapshot(&root);
        if step["skipSnapshot"].as_bool() != Some(true) {
            let mut changed = serde_json::Map::new();
            for (k, val) in &now {
                if last.get(k) != Some(val) {
                    changed.insert(k.clone(), json!(val));
                }
            }
            let removed: Vec<&String> = last.keys().filter(|k| !now.contains_key(*k)).collect();
            assert_eq!(Value::Object(changed), step["filesChanged"], "{label}: files changed");
            assert_eq!(json!(removed), step["filesRemoved"], "{label}: files removed");
            let projects: Vec<Value> = v
                .projects()
                .iter()
                .map(|p| json!({"id": p.id, "name": p.name, "about": p.about, "cover": p.cover}))
                .collect();
            assert_projects(&projects, &step["projects"], label);
        }
        last = now;
    }

    // The whole folder, once more, at the end. Files with a random name are not in the fixture's tree.
    let end = snapshot(&root);
    let want: BTreeMap<String, String> = final_files.as_object().unwrap().iter().map(|(k, v)| (k.clone(), v.as_str().unwrap().to_string())).collect();
    assert_eq!(end.keys().collect::<Vec<_>>(), want.keys().collect::<Vec<_>>(), "final file list");
    for (k, want) in &want {
        assert_eq!(&end[k], want, "final {k}");
    }
}

#[test]
fn a_new_vault_reads_back_the_same() {
    let scenario = load("vault/scenario.json");
    let tmp = Tmp::new();
    let root = tmp.0.join("vault");
    let mut v = Vault::new(&root);
    for step in scenario["steps"].as_array().unwrap() {
        run(&mut v, &root, &scenario["finalFiles"], &step["op"]);
    }
    let mut fresh = Vault::new(&root);
    fresh.reload().unwrap();
    let a: Vec<i64> = v.items().iter().map(|i| i.id).collect();
    let b: Vec<i64> = fresh.items().iter().map(|i| i.id).collect();
    assert_eq!(a, b, "the index rebuilt from disk is the index in memory");
    assert_eq!(v.projects(), fresh.projects());
}
