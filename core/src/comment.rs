//! The Copy comment (PRD 6). Built by template from where an item lives and what it is. No model.
//! The same item always gives the same text. Same rules as `Sources/AnnoteCore/Comment.swift`.

use crate::item::{Item, Kind};
use crate::text;

pub const NOTE_MAX: usize = 280;
pub const QUOTE_MAX: usize = 140;
pub const FIELD_MAX: usize = 60;
pub const FILE_MAX: usize = 40;
pub const FILES_MAX: usize = 4;
pub const FRAME_LINE: &str = "Read this frame with the Figma MCP.";
/// Measured from the worst case in the Swift checks, not guessed.
pub const WORST_CASE_MAX: usize = 640;

/// One line, whitespace collapsed, cut to `n` characters (grapheme clusters) with "..." when cut.
pub fn one_line(s: &str, n: usize) -> String {
    let t = text::collapse_ws(s);
    if text::count(&t) > n {
        format!("{}...", text::trim_inline(text::prefix(&t, n - 3)))
    } else {
        t
    }
}

fn field(s: &str) -> String {
    one_line(s, FIELD_MAX)
}

/// "Copy image and note" (PRD 5.17): `#112 Note: {note}`, cut at 280. None when there is no note.
pub fn image_note(i: &Item) -> Option<String> {
    i.has_note().then(|| format!("#{} Note: {}", i.id, one_line(&i.note, NOTE_MAX)))
}

/// `vault` is the save folder as a path with `/` separators. The image line is an absolute path, so a coding agent can open it.
pub fn make(i: &Item, vault: &str) -> String {
    let n = format!("#{}", i.id);
    let p = &i.props;
    let note = one_line(&i.note, NOTE_MAX);
    if i.kind == Kind::Note {
        return format!("{n} Note: {note}");
    }
    let mut lines: Vec<String> = vec![];
    match i.kind {
        Kind::Frame => {
            lines.push(format!("{n} Figma frame{}", p.file.as_deref().map_or(String::new(), |f| format!(" in {}", field(f)))));
            if let Some(l) = &p.link {
                lines.push(format!("Link: {l}"));
            }
        }
        Kind::Text => {
            lines.push(format!("{n} Text from {}", p.site.as_deref().map_or("a web page".to_string(), field)));
            if let Some(q) = &p.quote {
                lines.push(format!("Quote: \"{}\"", one_line(q, QUOTE_MAX)));
            }
        }
        Kind::Build => {
            let repo = p.repo.as_deref().map_or(String::new(), |r| format!(" in {}", field(r)));
            let branch = p.branch.as_deref().map_or(String::new(), |b| format!(" on {}", field(b)));
            lines.push(format!("{n} Claude session{repo}{branch}"));
            if let Some(f) = p.files.as_ref().filter(|f| !f.is_empty()) {
                let shown = f.iter().take(FILES_MAX).map(|x| one_line(x, FILE_MAX)).collect::<Vec<_>>().join(", ");
                let more = if f.len() > FILES_MAX { format!(" and {} more", f.len() - FILES_MAX) } else { String::new() };
                lines.push(format!("Changed: {shown}{more}"));
            }
        }
        Kind::Image => {
            if let Some(d) = &p.dropped {
                lines.push(format!("{n} Image file \"{}\"", field(d)));
            } else {
                let mut h = format!("{n} Screenshot of {}", p.app.as_deref().map_or("an app".to_string(), field));
                if let Some(w) = p.window.as_deref().filter(|w| !w.is_empty()) {
                    h.push_str(&format!(", window \"{}\"", field(w)));
                }
                if let Some(s) = &p.size {
                    h.push_str(&format!(" ({s})"));
                }
                lines.push(h);
            }
        }
        Kind::Note => {}
    }
    if matches!(i.kind, Kind::Frame | Kind::Image) {
        if let Some(img) = &i.image {
            lines.push(format!("Image: {}/{}/{}", vault.trim_end_matches('/'), i.project, img));
        }
    }
    if !note.is_empty() {
        lines.push(format!("Note: {note}"));
    }
    if i.kind == Kind::Frame {
        lines.push(FRAME_LINE.to_string());
    }
    lines.join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::json;

    #[test]
    fn one_line_matches_swift() {
        for c in cases("comment/oneline.json") {
            let got = one_line(c["input"]["text"].as_str().unwrap(), c["input"]["n"].as_u64().unwrap() as usize);
            assert_eq!(json!(got), c["expected"], "{}", name(&c));
        }
    }

    #[test]
    fn make_matches_swift() {
        let f = load("comment/make.json");
        let caps = &f["caps"];
        assert_eq!(NOTE_MAX as u64, caps["note"]);
        assert_eq!(QUOTE_MAX as u64, caps["quote"]);
        assert_eq!(FIELD_MAX as u64, caps["field"]);
        assert_eq!(FILE_MAX as u64, caps["file"]);
        assert_eq!(FILES_MAX as u64, caps["files"]);
        assert_eq!(WORST_CASE_MAX as u64, caps["worstCase"]);
        assert_eq!(json!(FRAME_LINE), caps["frameLine"]);
        for c in f["cases"].as_array().unwrap() {
            let it = item_from(&c["input"]["item"]);
            let text = make(&it, c["input"]["vault"].as_str().unwrap());
            let want = &c["expected"];
            assert_eq!(json!(text), want["comment"], "{}", name(c));
            assert_eq!(json!(crate::text::count(&text)), want["length"], "{} length", name(c));
            assert_eq!(image_note(&it).map_or(json!(null), |s| json!(s)), want["imageNote"], "{} imageNote", name(c));
        }
    }
}
