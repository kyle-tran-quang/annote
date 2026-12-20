//! Sub-task 5: Windows platform prototypes. Throwaway-quality probes that answer one question each with PASS, FAIL or MANUAL.
//! Nothing here is product code. Sub-task 6 reuses what passed. Every prototype is Windows only: on other targets it reports `Skipped`.
//!
//! Contract (the lead owns this file): each module exposes `pub fn run(app: &tauri::AppHandle, step: &str) -> Report`.
//! `step` is a name the module lists in `STEPS`, so a person can run each check on its own from the Proto Lab page or from
//! `annote-windows.exe --proto <module> <step>`. `Report` is plain data and is printed as JSON.

use serde::Serialize;

pub mod capture;
pub mod clipboard;
pub mod dictation;
pub mod double_tap;
pub mod frontmost;
pub mod hot_corner;
pub mod hotkey;
pub mod island;
pub mod shell;
pub mod theme;

#[derive(Serialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Outcome {
    /// The API call did what the product needs, observed by the code itself.
    Pass,
    /// The API call failed or did the wrong thing.
    Fail,
    /// The code did its part but a person has to look (focus, appearance, a second display). `detail` says what to look at.
    Manual,
    /// Not run: not Windows, or a precondition is missing. `detail` says which.
    Skipped,
}

#[derive(Serialize, Clone, Debug)]
pub struct Report {
    pub module: &'static str,
    pub step: String,
    pub outcome: Outcome,
    /// One or two plain sentences. What was done, what was seen.
    pub detail: String,
    /// Numbers worth keeping (milliseconds, pixels, counts). Free form.
    pub data: serde_json::Value,
}

impl Report {
    pub fn new(module: &'static str, step: &str, outcome: Outcome, detail: impl Into<String>) -> Report {
        Report { module, step: step.to_string(), outcome, detail: detail.into(), data: serde_json::Value::Null }
    }
    pub fn skipped_not_windows(module: &'static str, step: &str) -> Report {
        Report::new(module, step, Outcome::Skipped, "Not a Windows build.")
    }
    pub fn with_data(mut self, data: serde_json::Value) -> Report {
        self.data = data;
        self
    }
}

/// `(module, steps)` for every prototype. The Proto Lab page is built from this.
pub fn catalogue() -> Vec<(&'static str, &'static [&'static str])> {
    vec![
        ("island", island::STEPS),
        ("hotkey", hotkey::STEPS),
        ("double_tap", double_tap::STEPS),
        ("hot_corner", hot_corner::STEPS),
        ("capture", capture::STEPS),
        ("frontmost", frontmost::STEPS),
        ("clipboard", clipboard::STEPS),
        ("shell", shell::STEPS),
        ("dictation", dictation::STEPS),
        ("theme", theme::STEPS),
    ]
}

pub fn run(app: &tauri::AppHandle, module: &str, step: &str) -> Report {
    match module {
        "island" => island::run(app, step),
        "hotkey" => hotkey::run(app, step),
        "double_tap" => double_tap::run(app, step),
        "hot_corner" => hot_corner::run(app, step),
        "capture" => capture::run(app, step),
        "frontmost" => frontmost::run(app, step),
        "clipboard" => clipboard::run(app, step),
        "shell" => shell::run(app, step),
        "dictation" => dictation::run(app, step),
        "theme" => theme::run(app, step),
        _ => Report::new("proto", step, Outcome::Skipped, format!("No prototype called {module}.")),
    }
}
