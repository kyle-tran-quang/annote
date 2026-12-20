//! annote-core
//!
//! Shared logic for Annote: item model, vault I/O, Copy templates, Summary.
//!
//! # Rules
//! - No OS calls. No UI. No third-party crates without an approved dependency discussion.
//!   Approved: `unicode-segmentation`, `image` (decode and encode only), and `serde_json` (tests only).
//! - Anything that touches the file system, clock or clipboard is behind a trait so tests
//!   can run with fakes (same pattern as `AnnoteChecks/Fakes.swift`).
//! - This crate compiles on every target the workspace supports (macOS, Windows, Linux CI).

mod alnum_table;
pub mod agent_setup;
pub mod background_library;
pub mod bitmap;
pub mod comment;
pub mod date;
pub mod item;
pub mod item_file;
pub mod image_import;
pub mod json;
pub mod text;
pub mod vault;
pub mod double_tap;
pub mod figma_link;
pub mod geometry;
pub mod grouping;
pub mod handoff;
pub mod hot_corner;
pub mod hotkey;
pub mod item_relations;
pub mod note_rules;
pub mod nudge;
pub mod picture;
pub mod render;
pub mod render_backdrop;
pub mod render_picture;
pub mod sha256;
pub mod story;
pub mod story_rows;
pub mod summary;
pub mod theme_canvas;
pub mod themes;
pub mod update;
pub mod words;

#[cfg(test)]
mod testkit;
#[cfg(test)]
mod tests_item_file;
#[cfg(test)]
mod tests_render;
#[cfg(test)]
mod tests_vault;

pub fn version() -> &'static str {
    env!("CARGO_PKG_VERSION")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn version_is_semver() {
        let v = version();
        // Expect "major.minor.patch" with three numeric parts.
        let parts: Vec<&str> = v.split('.').collect();
        assert_eq!(parts.len(), 3, "version should have three parts, got {v:?}");
        for part in &parts {
            part.parse::<u32>()
                .unwrap_or_else(|_| panic!("version part {part:?} is not a number"));
        }
    }
}
