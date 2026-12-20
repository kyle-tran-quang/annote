//! The Windows app state machine (sub-task 6). A port of `Sources/AnnoteApp/App/AppModel.swift` that touches nothing outside
//! `annote-core`: every system call goes through a trait in `services`, so it is checked with the fakes in `fakes` the way
//! `Sources/AnnoteChecks/Fakes.swift` checks the Mac one.
//!
//! File ownership (one owner per file, see `README.md` in this folder):
//! - lead:   `types`, `services`, `api`, `model`, `fakes`, `mod`
//! - island: `island` (what the island shows, timers, pointer, errors, autohide)
//! - card:   `card` (the save flow, the note card, delete and undo, copy, screen access)
//! - panel:  `panel`, `projects` (panel, Timeline and Summary, notes, projects)
//! - settings: `settings` (shortcut, corner, display, pause, nudge, preferences)
//! - library: `library/` (sub-task 8): `mod` is the lead's, each area file has one owner, see `library/README.md`

pub mod api;
pub mod card;
#[cfg(test)]
pub mod fakes;
pub mod feedback;
pub mod firstrun;
pub mod island;
pub mod library;
pub mod model;
pub mod panel;
pub mod projects;
pub mod services;
pub mod settings;
pub mod types;
pub mod updater;

pub use api::{Command, Effect, Event, Inbox, Msg, UiState};
pub use model::AppModel;
pub use services::Services;
pub use types::*;
