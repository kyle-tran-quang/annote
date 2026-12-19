//! annote-core
//!
//! Shared logic for Annote: item model, vault I/O, Copy templates, Summary.
//!
//! # Rules
//! - No OS calls. No UI. No third-party crates without an approved dependency discussion.
//! - Anything that touches the file system, clock or clipboard is behind a trait so tests
//!   can run with fakes (same pattern as `AnnoteChecks/Fakes.swift`).
//! - This crate compiles on every target the workspace supports (macOS, Windows, Linux CI).

/// Placeholder. Product types are added in sub-task 3.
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
