//! The item model: `Kind`, `Props`, `Item`, `Project`. Same fields as `Sources/AnnoteCore/Item.swift`.

use crate::text;
use std::collections::BTreeMap;

/// PRD section 7.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Frame,
    Text,
    Build,
    Image,
    Note,
}

impl Kind {
    pub const ALL: [Kind; 5] = [Kind::Frame, Kind::Text, Kind::Build, Kind::Image, Kind::Note];

    pub fn as_str(self) -> &'static str {
        match self {
            Kind::Frame => "Frame",
            Kind::Text => "Text",
            Kind::Build => "Build",
            Kind::Image => "Image",
            Kind::Note => "Note",
        }
    }

    /// Exact, case sensitive: `"note"` is not a kind.
    pub fn parse(s: &str) -> Option<Kind> {
        Kind::ALL.into_iter().find(|k| k.as_str() == s)
    }
}

/// Only what the Copy templates need (AGENTS.md "Data format").
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Props {
    pub link: Option<String>,
    pub file: Option<String>,
    pub repo: Option<String>,
    pub branch: Option<String>,
    pub files: Option<Vec<String>>,
    pub site: Option<String>,
    pub quote: Option<String>,
    pub app: Option<String>,
    pub window: Option<String>,
    pub size: Option<String>,
    pub dropped: Option<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Item {
    pub id: i64,
    pub kind: Kind,
    pub title: String,
    /// Whole seconds since 1970-01-01 UTC.
    pub created: i64,
    /// "" means No note.
    pub note: String,
    pub props: Props,
    /// Path relative to the project folder, such as `images/112.png`.
    pub image: Option<String>,
    /// Project folder name. Derived from where the file is, not stored.
    pub project: String,
    /// File name inside `items/`. Derived, not stored.
    pub file_name: String,
    /// Written to the file only when true (that file is version 2).
    pub starred: bool,
    /// The styled picture, `images/<id>-edit-<8 hex>.png`. A file that carries this is version 3.
    pub edited: Option<String>,
}

impl Item {
    pub fn new(id: i64, kind: Kind, title: &str, created: i64) -> Item {
        Item {
            id,
            kind,
            title: title.to_string(),
            created,
            note: String::new(),
            props: Props::default(),
            image: None,
            project: String::new(),
            file_name: String::new(),
            starred: false,
            edited: None,
        }
    }

    pub fn has_note(&self) -> bool {
        !text::trim_ws(&self.note).is_empty()
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Project {
    /// Folder name.
    pub id: String,
    /// Display name, from project.json.
    pub name: String,
    /// One free text, from `about` in project.json. Empty when the key is absent.
    pub about: String,
    /// `images/<id>.png` or `cover-<hex>.png`. None means automatic.
    pub cover: Option<String>,
    /// Timeline headings per day or group key.
    pub timeline_headings: BTreeMap<String, String>,
}

impl Project {
    pub fn new(id: &str, name: &str) -> Project {
        Project { id: id.into(), name: name.into(), about: String::new(), cover: None, timeline_headings: BTreeMap::new() }
    }
}
