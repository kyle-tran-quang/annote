//! Text rules that Swift gets from Foundation and the standard library. Each one says which.
//!
//! Swift counts and cuts `String` by `Character`, a grapheme cluster. Rust counts bytes. Everything here that
//! measures text goes through `unicode-segmentation` so a cut never splits an emoji or an accent.

use crate::alnum_table::ALPHANUMERIC;
use unicode_segmentation::UnicodeSegmentation;

/// Swift `Character.isWhitespace`: the first scalar has the White_Space property. Includes newlines.
pub fn is_ws(g: &str) -> bool {
    g.chars().next().is_some_and(char::is_whitespace)
}

/// Swift `Character.isNumber`: the first scalar is numeric. Rust has Nd, Nl and No, Swift also counts a few
/// ideographs such as one, two, three. Not reachable from the shapes this app writes.
pub fn is_number(g: &str) -> bool {
    g.chars().next().is_some_and(char::is_numeric)
}

/// Foundation `CharacterSet.whitespaces`: space separators and tab. Not newlines.
pub fn is_inline_space(c: char) -> bool {
    c == '\t' || (c.is_whitespace() && !matches!(c, '\n' | '\u{b}' | '\u{c}' | '\r' | '\u{85}' | '\u{2028}' | '\u{2029}'))
}

/// Foundation `trimmingCharacters(in: .whitespaces)`.
pub fn trim_inline(s: &str) -> &str {
    s.trim_matches(is_inline_space)
}

/// Foundation `trimmingCharacters(in: .whitespacesAndNewlines)`. Same set as `char::is_whitespace`.
pub fn trim_ws(s: &str) -> &str {
    s.trim_matches(char::is_whitespace)
}

/// Swift `String.count`.
pub fn count(s: &str) -> usize {
    s.graphemes(true).count()
}

/// Swift `String.prefix(n)`.
pub fn prefix(s: &str, n: usize) -> &str {
    match s.grapheme_indices(true).nth(n) {
        Some((i, _)) => &s[..i],
        None => s,
    }
}

/// `s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")`.
pub fn collapse_ws(s: &str) -> String {
    let mut out = String::new();
    let mut word = false;
    for g in s.graphemes(true) {
        if is_ws(g) {
            word = false;
        } else {
            if !word && !out.is_empty() {
                out.push(' ');
            }
            word = true;
            out.push_str(g);
        }
    }
    out
}

/// Foundation `CharacterSet.alphanumerics`: general categories L, M and N. The table is Unicode 17, Swift's
/// may be newer or older, so a character added in between can differ.
pub fn is_alphanumeric(c: char) -> bool {
    let c = c as u32;
    ALPHANUMERIC
        .binary_search_by(|&(lo, hi)| {
            if c < lo {
                std::cmp::Ordering::Greater
            } else if c > hi {
                std::cmp::Ordering::Less
            } else {
                std::cmp::Ordering::Equal
            }
        })
        .is_ok()
}

/// Swift `String.lowercased()`: scalar by scalar, with no context. `str::to_lowercase` would turn a final
/// capital sigma into the final form, Swift does not.
pub fn lowercased(s: &str) -> String {
    s.chars().flat_map(char::to_lowercase).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn counts_graphemes_not_bytes() {
        assert_eq!(count("e\u{301}"), 1);
        assert_eq!(count("\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"), 1);
        assert_eq!(count("\r\n"), 1);
        assert_eq!(prefix("ab\u{1F600}cd", 3), "ab\u{1F600}");
        assert_eq!(prefix("ab", 5), "ab");
    }

    #[test]
    fn collapse_matches_split_join() {
        assert_eq!(collapse_ws("  a \n\t b  "), "a b");
        assert_eq!(collapse_ws(""), "");
        assert_eq!(collapse_ws("\r\n"), "");
    }

    #[test]
    fn sigma_has_no_context() {
        assert_eq!(lowercased("\u{3a3}A\u{3a3}"), "\u{3c3}a\u{3c3}");
    }

    #[test]
    fn alphanumeric_follows_foundation() {
        assert!(is_alphanumeric('a') && is_alphanumeric('\u{301}') && is_alphanumeric('\u{b2}'));
        assert!(!is_alphanumeric('_') && !is_alphanumeric('\u{24b6}') && !is_alphanumeric(' '));
    }
}
