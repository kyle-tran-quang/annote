//! A Figma link that points at one frame. Read from the clipboard once, in response to the hotkey (PRD 5.4).
//! The clipboard is untrusted: only a single-line https link on figma.com with a node-id is accepted.
//!
//! Ported from `FigmaLink.swift`. Swift uses Foundation's `URLComponents`; this is a hand-written copy of the
//! parts of its behaviour the rule can reach (measured on macOS, see the tests at the bottom).

use crate::text;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FigmaLink {
    pub file_key: String,
    /// From the link slug.
    pub file_name: String,
    /// "1:3". The link writes "1-3".
    pub node_id: String,
    /// Rebuilt, so the same frame always gives the same text.
    pub url: String,
}

/// Foundation `CharacterSet.whitespaces` (measured): tab, space, no-break space, Ogham space, the en/em spaces
/// U+2000 to U+200B (zero width space included), narrow no-break space, medium mathematical space, ideographic space.
fn is_inline_space(c: char) -> bool {
    matches!(c, '\t' | ' ' | '\u{a0}' | '\u{1680}' | '\u{2000}'..='\u{200b}' | '\u{202f}' | '\u{205f}' | '\u{3000}')
}

/// Foundation `CharacterSet.whitespacesAndNewlines` (measured): the set above plus LF, VT, FF, CR, NEL, LS, PS.
fn is_space_or_newline(c: char) -> bool {
    is_inline_space(c) || matches!(c, '\n' | '\u{b}' | '\u{c}' | '\r' | '\u{85}' | '\u{2028}' | '\u{2029}')
}

fn hex(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

/// True when a `%` is not followed by two hex digits.
fn has_bad_percent(s: &str) -> bool {
    let b = s.as_bytes();
    (0..b.len()).any(|i| b[i] == b'%' && !(i + 2 < b.len() && hex(b[i + 1]).is_some() && hex(b[i + 2]).is_some()))
}

/// Decodes every `%XX`. `None` when a `%` is not followed by two hex digits, or the bytes are not UTF-8.
/// Swift `String.removingPercentEncoding`.
fn remove_percent_encoding(s: &str) -> Option<String> {
    if !s.contains('%') {
        return Some(s.to_string());
    }
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%' {
            let h = b.get(i + 1).and_then(|c| hex(*c))?;
            let l = b.get(i + 2).and_then(|c| hex(*c))?;
            out.push(h * 16 + l);
            i += 3;
        } else {
            out.push(b[i]);
            i += 1;
        }
    }
    String::from_utf8(out).ok()
}

/// A URLComponents component, as the getter (`path`, a query item's name or value) answers it.
/// `URLComponents(string:)` percent-encodes what is not allowed, and a component with a `%` that is not an
/// escape is encoded as a whole (every `%` becomes `%25`), so reading it back gives the text as written.
/// A component whose escapes decode to bytes that are not UTF-8 reads as nil.
fn component(raw: &str) -> Option<String> {
    if has_bad_percent(raw) {
        Some(raw.to_string())
    } else {
        remove_percent_encoding(raw)
    }
}

fn all_digits(s: &str, min: usize) -> bool {
    s.len() >= min && s.bytes().all(|b| b.is_ascii_digit())
}

/// `^[0-9]+[-:][0-9]+$`
fn is_node_id(s: &str) -> bool {
    match s.find(['-', ':']) {
        Some(i) => all_digits(&s[..i], 1) && all_digits(&s[i + 1..], 1),
        None => false,
    }
}

/// `^[A-Za-z0-9]{10,40}$`
fn is_file_key(s: &str) -> bool {
    (10..=40).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_alphanumeric())
}

/// The host, port check and the rest (path, query) of an `https://` link, the way URLComponents splits them.
/// `None` when URLComponents refuses the string or the host is not figma.com or www.figma.com.
fn split_link(t: &str) -> Option<(String, Option<&str>)> {
    let rest = t.strip_prefix("https://")?;
    let end = rest.find(['/', '?', '#']).unwrap_or(rest.len());
    let (authority, after) = rest.split_at(end);
    let host_port = authority.rsplit_once('@').map_or(authority, |(_, h)| h);
    let host = match host_port.split_once(':') {
        Some((h, port)) => {
            if !all_digits(port, 0) {
                return None;
            }
            h
        }
        None => host_port,
    };
    let host = remove_percent_encoding(host)?.to_lowercase();
    if host != "figma.com" && host != "www.figma.com" {
        return None;
    }
    let path_end = after.find(['?', '#']).unwrap_or(after.len());
    let (path, tail) = after.split_at(path_end);
    let query = tail.strip_prefix('?').map(|q| &q[..q.find('#').unwrap_or(q.len())]);
    Some((component(path).unwrap_or_default(), query))
}

pub fn parse(raw: &str) -> Option<FigmaLink> {
    let t = raw.trim_matches(is_space_or_newline);
    if t.is_empty() || text::count(t) >= 2048 || t.chars().any(is_space_or_newline) {
        return None;
    }
    let (path, query) = split_link(t)?;
    let mut parts: Vec<&str> = path.split('/').filter(|p| !p.is_empty()).collect();
    if parts.len() < 2 || !["design", "file", "proto"].contains(&parts[0]) {
        return None; // not FigJam boards or Make
    }
    let mut kind = parts.remove(0);
    if kind == "file" {
        kind = "design";
    }
    // /design/:fileKey/branch/:branchKey/:name. The branch key names the frame's file, so it replaces the file key.
    if parts.len() >= 3 && parts[1] == "branch" {
        parts.drain(0..2);
    }
    let key = *parts.first()?;
    if !is_file_key(key) {
        return None;
    }
    let slug = parts.get(1).copied().unwrap_or("");
    let query = query?;
    let item = query.split('&').find(|i| component(i.split('=').next().unwrap_or("")).as_deref() == Some("node-id"))?;
    let value = component(item.split_once('=')?.1)?;
    if !is_node_id(&value) {
        return None;
    }
    let node = value.replace('-', ":");
    let decoded = remove_percent_encoding(slug).unwrap_or_else(|| slug.to_string());
    let name = decoded.replace('-', " ").trim_matches(is_inline_space).to_string();
    let slug_part = if slug.is_empty() { String::new() } else { format!("/{slug}") };
    let url = format!("https://www.figma.com/{kind}/{key}{slug_part}?node-id={}", node.replace(':', "-"));
    Some(FigmaLink { file_key: key.to_string(), file_name: name, node_id: node, url })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;

    #[test]
    fn fixture_parse() {
        let all = cases("figma-link/parse.json");
        assert_eq!(all.len(), 53);
        for c in &all {
            let got = parse(c["input"]["text"].as_str().unwrap());
            let e = &c["expected"];
            match got {
                None => assert!(e.is_null(), "{}: refused, Swift answered {e}", name(c)),
                Some(l) => {
                    assert!(!e.is_null(), "{}: accepted {l:?}, Swift refused", name(c));
                    assert_eq!(l.file_key, e["fileKey"].as_str().unwrap(), "{}", name(c));
                    assert_eq!(l.file_name, e["fileName"].as_str().unwrap(), "{}", name(c));
                    assert_eq!(l.node_id, e["nodeID"].as_str().unwrap(), "{}", name(c));
                    assert_eq!(l.url, e["url"].as_str().unwrap(), "{}", name(c));
                }
            }
        }
    }
}
