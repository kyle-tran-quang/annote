//! Real implementations of the services in `crate::app::services`, built on what passed in `crate::proto` (sub-task 5).
//! Lead-owned: do not edit without asking the lead.
//!
//! Every type exists on every target, so the crate checks on a Mac. The Windows calls are inside `#[cfg(windows)]`, and
//! on other targets a type is a harmless stand-in that does nothing (a read gives `None` or empty, a write is dropped).
//! Services are built ON THE CONTROLLER THREAD (`shell::spawn_controller`) because the model is not `Send`. A service that
//! needs to report back (a key press, a finished selection) keeps a clone of the `Inbox` it is given and posts `Msg::Event`.
//!
//! File ownership:
//! - `system.rs`: clipboard, frontmost app, screen capture      (agent: system)
//! - `input.rs`: hotkey, double tap, hot corner and autohide strip, input idle   (agent: input)
//! - `shell.rs`: store, clock, timers, the controller thread, island window, tray, Tauri commands   (agent: shell)

pub mod input;
pub mod net;
pub mod shell;
pub mod system;
