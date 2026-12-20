//! One item as a markdown file with frontmatter. Every value after the colon is JSON, so strings with quotes,
//! colons, newlines or `---` in them round trip without a YAML parser. The body is unused.
//! Same rules as `Sources/AnnoteCore/ItemFile.swift`. Changing the format needs a new `version` and a migration.

use crate::item::{Item, Kind, Props};
use crate::json::{self, Value};
use crate::{date, text, vault};
use std::collections::BTreeMap;

/// What an item without a star says.
pub const VERSION: i64 = 1;
/// A starred item is version 2. Unstarring writes it back as version 1.
pub const STARRED_VERSION: i64 = 2;
/// An item whose picture was styled carries `edited`. It is version 3 whether or not it is starred. A build that
/// does not know `edited` skips a version 3 file instead of rewriting it, so it can never drop the key.
pub const EDITED_VERSION: i64 = 3;
/// The highest version this build reads. A file above it is skipped and never rewritten.
pub const NEWEST: i64 = 3;

pub fn version_of(i: &Item) -> i64 {
    if i.edited.is_some() {
        EDITED_VERSION
    } else if i.starred {
        STARRED_VERSION
    } else {
        VERSION
    }
}

fn props_value(p: &Props) -> Value {
    let mut o = BTreeMap::new();
    let mut put = |k: &str, v: &Option<String>| {
        if let Some(s) = v {
            o.insert(k.to_string(), Value::Str(s.clone()));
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
        o.insert("files".into(), Value::Array(f.iter().map(|s| Value::Str(s.clone())).collect()));
    }
    Value::Object(o)
}

pub fn encode(i: &Item) -> String {
    let mut lines = vec![
        "---".to_string(),
        format!("version: {}", version_of(i)),
        format!("id: {}", i.id),
        format!("kind: {}", json::string(i.kind.as_str())),
        format!("title: {}", json::string(&i.title)),
        format!("created: {}", json::string(&date::format_iso(i.created))),
        format!("note: {}", json::string(&i.note)),
        format!("props: {}", json::compact(&props_value(&i.props))),
    ];
    if let Some(img) = &i.image {
        lines.push(format!("image: {}", json::string(img)));
    }
    if let Some(e) = &i.edited {
        lines.push(format!("edited: {}", json::string(e)));
    }
    if i.starred {
        lines.push("starred: true".into());
    }
    lines.push("---".into());
    lines.push(String::new());
    lines.join("\n")
}

/// Swift decodes `Props` with `JSONDecoder`: a value of the wrong type fails the whole thing, and the props stay empty.
fn props_from(v: &Value) -> Props {
    let Some(o) = v.as_object() else { return Props::default() };
    let text_of = |k: &str| -> Result<Option<String>, ()> {
        match o.get(k) {
            None | Some(Value::Null) => Ok(None),
            Some(Value::Str(s)) => Ok(Some(s.clone())),
            Some(_) => Err(()),
        }
    };
    let build = || -> Result<Props, ()> {
        let files = match o.get("files") {
            None | Some(Value::Null) => None,
            Some(Value::Array(a)) => Some(a.iter().map(|x| x.as_str().map(String::from).ok_or(())).collect::<Result<Vec<_>, _>>()?),
            Some(_) => return Err(()),
        };
        Ok(Props {
            link: text_of("link")?,
            file: text_of("file")?,
            repo: text_of("repo")?,
            branch: text_of("branch")?,
            files,
            site: text_of("site")?,
            quote: text_of("quote")?,
            app: text_of("app")?,
            window: text_of("window")?,
            size: text_of("size")?,
            dropped: text_of("dropped")?,
        })
    };
    build().unwrap_or_default()
}

/// None means the file is skipped: not an item, a version this build does not read, or a field that is missing or the wrong type.
pub fn decode(text_in: &str, project: &str, file_name: &str) -> Option<Item> {
    let lines: Vec<&str> = text_in.split('\n').collect();
    if lines.first() != Some(&"---") {
        return None;
    }
    let end = 1 + lines[1..].iter().position(|l| *l == "---")?;
    let mut f: BTreeMap<&str, Value> = BTreeMap::new();
    for line in &lines[1..end] {
        let Some(c) = line.find(':') else { continue };
        let key = &line[..c];
        let val = text::trim_inline(&line[c + 1..]);
        if let Some(v) = json::parse(val) {
            f.insert(key, v);
        }
    }
    let v = f.get("version")?.as_int()?;
    if v > NEWEST {
        return None; // a newer file is skipped, never half read
    }
    let id = f.get("id")?.as_int()?;
    let kind = Kind::parse(f.get("kind")?.as_str()?)?;
    let created = date::parse_iso(f.get("created")?.as_str()?)?;
    let props = f.get("props").map(props_from).unwrap_or_default();
    // A version 1 file reads as not starred, even with a stray `starred` key.
    let starred = v >= STARRED_VERSION && f.get("starred").and_then(Value::as_bool) == Some(true);
    // `edited` is read only from a version 3 file, and only in the shape this build writes.
    let edited = if v >= EDITED_VERSION {
        f.get("edited").and_then(Value::as_str).filter(|s| vault::is_edit_path(s)).map(String::from)
    } else {
        None
    };
    Some(Item {
        id,
        kind,
        title: f.get("title").and_then(Value::as_str).unwrap_or("").to_string(),
        created,
        note: f.get("note").and_then(Value::as_str).unwrap_or("").to_string(),
        props,
        image: f.get("image").and_then(Value::as_str).map(String::from),
        project: project.to_string(),
        file_name: file_name.to_string(),
        starred,
        edited,
    })
}
