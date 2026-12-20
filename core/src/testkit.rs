//! Test helpers: read `core/fixtures/*.json` and turn its JSON into the core's types.
//! `serde_json` is a dev-dependency, so none of this is in the shipped library.

use crate::item::{Item, Kind, Props};
use crate::date;
use serde_json::Value;
use std::path::PathBuf;

pub fn fixtures_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("fixtures")
}

pub fn load(rel: &str) -> Value {
    let p = fixtures_dir().join(rel);
    let s = std::fs::read_to_string(&p).unwrap_or_else(|e| panic!("{}: {e}", p.display()));
    serde_json::from_str(&s).unwrap_or_else(|e| panic!("{}: {e}", p.display()))
}

pub fn cases(rel: &str) -> Vec<Value> {
    load(rel)["cases"].as_array().unwrap_or_else(|| panic!("{rel}: no cases")).clone()
}

pub fn name(c: &Value) -> String {
    c["name"].as_str().unwrap_or("").to_string()
}

fn opt(v: &Value, k: &str) -> Option<String> {
    v.get(k).and_then(Value::as_str).map(String::from)
}

pub fn props_from(v: &Value) -> Props {
    Props {
        link: opt(v, "link"),
        file: opt(v, "file"),
        repo: opt(v, "repo"),
        branch: opt(v, "branch"),
        files: v.get("files").and_then(Value::as_array).map(|a| a.iter().map(|s| s.as_str().unwrap().to_string()).collect()),
        site: opt(v, "site"),
        quote: opt(v, "quote"),
        app: opt(v, "app"),
        window: opt(v, "window"),
        size: opt(v, "size"),
        dropped: opt(v, "dropped"),
    }
}

/// An item as the fixtures write it (`FixtureWriter.item` in Swift).
pub fn item_from(v: &Value) -> Item {
    Item {
        id: v["id"].as_i64().unwrap(),
        kind: Kind::parse(v["kind"].as_str().unwrap()).unwrap(),
        title: v["title"].as_str().unwrap().into(),
        created: date::parse_iso(v["created"].as_str().unwrap()).unwrap(),
        note: v["note"].as_str().unwrap().into(),
        props: props_from(&v["props"]),
        image: opt(v, "image"),
        project: v["project"].as_str().unwrap().into(),
        file_name: v["fileName"].as_str().unwrap().into(),
        starred: v["starred"].as_bool().unwrap(),
        edited: opt(v, "edited"),
    }
}

/// An item in the fixture shape, for comparing with `expected`.
pub fn item_to_json(i: &Item) -> Value {
    let p = &i.props;
    let mut props = serde_json::Map::new();
    let mut put = |k: &str, v: &Option<String>| {
        if let Some(s) = v {
            props.insert(k.into(), Value::String(s.clone()));
        }
    };
    put("link", &p.link);
    put("file", &p.file);
    put("repo", &p.repo);
    put("branch", &p.branch);
    put("site", &p.site);
    put("quote", &p.quote);
    put("app", &p.app);
    put("window", &p.window);
    put("size", &p.size);
    put("dropped", &p.dropped);
    if let Some(f) = &p.files {
        props.insert("files".into(), Value::Array(f.iter().map(|s| Value::String(s.clone())).collect()));
    }
    let o = |s: &Option<String>| s.clone().map_or(Value::Null, Value::String);
    serde_json::json!({
        "id": i.id, "kind": i.kind.as_str(), "title": i.title, "created": date::format_iso(i.created), "note": i.note,
        "props": props, "image": o(&i.image), "project": i.project, "fileName": i.file_name, "starred": i.starred, "edited": o(&i.edited),
    })
}
