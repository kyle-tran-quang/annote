//! Writes the fixed UI strings as JSON for the Windows UI: `cargo run -p annote-core --example words_json > windows/ui/src/words.json`.
//! `strings` is `named_strings()`. `templates` are the strings with a hole, written with `{}` where user text goes.

use annote_core::words;

fn quote(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn object(pairs: &[(String, String)]) -> String {
    let body: Vec<String> = pairs.iter().map(|(k, v)| format!("    {}: {}", quote(k), quote(v))).collect();
    format!("{{\n{}\n  }}", body.join(",\n"))
}

/// The Windows wording for a string the Mac core words for macOS. Only strings that name a Mac thing are here, and each is within one
/// word of the Mac string, so the AGENTS.md budgets hold. `core/src/words.rs` stays the Mac source of truth.
fn windows_string(key: &str) -> Option<&'static str> {
    Some(match key {
        "show_in_finder" | "library.show_in_finder" => "Show in Explorer",
        "set_access" => "Screen access",
        "screen_off" => "Screen access is off, so Annote cannot save. Press the button to reset it and allow it again.",
        "capture_failed" => "Annote could not take the screenshot. Try again, or check screen access in Windows Settings.",
        "open_system_settings" | "library.open_apple_settings" => "Open Windows Settings",
        "login_approve" => "Windows needs your approval. Allow Annote under Startup apps in Windows Settings.",
        "login_failed" => "Annote could not change this. Open Windows Settings, then Startup apps, and turn Annote on or off.",
        "set_dock" => "Show in taskbar",
        "paused" => "Saving is paused, so nothing was saved. Choose Resume from the Annote icon in the system tray.",
        "hotkey_needs_modifier" => "Add Ctrl or Alt to the shortcut. Plain keys would block typing in other apps.",
        "notch" => "Top edge",
        "menu_gestures_on" => "Enable top edge gestures",
        "menu_gestures_off" => "Disable top edge gestures",
        "welcome_video_label" => "Annote demo. The island opens, a screenshot of a Figma frame is saved with a one line note, it appears in the project timeline, then the Handoff sheet opens the folder in Claude Code with the prompt.",
        "first_run_model_private" => "The model runs on this PC. Your notes stay here.",
        "perm_voice_why" => "Speak a note. Stays on this PC.",
        "welcome_private" => "Screenshots and notes are plain files on your PC. No account, no cloud, no analytics. It goes online only for feedback you send and updates you ask for.",
        "library.model_recommended" => "Suits this PC",
        "library.not_enough_space" => "There is not enough free space on this PC for that model. Free some space or pick a smaller one.",
        "hint_empty_cap" => "Esc",
        "hint_typing_cap" => "Enter",
        _ => return None,
    })
}

/// The Windows wording for a template with holes, or the Mac one.
fn windows_template(key: &str, mac: String) -> String {
    match key {
        "hotkey_macos" => "Windows uses this shortcut for {}. Pick another one.".to_string(),
        "corner_taken_row" => "{} in Windows".to_string(),
        "corner_taken" => "{} now runs {} in Windows. Annote's corner is off.".to_string(),
        _ => mac,
    }
}

fn main() {
    let mut strings: Vec<(String, String)> = words::named_strings().iter().map(|(k, v)| {
        let val = windows_string(k).unwrap_or(*v);
        (k.to_string(), val.to_string())
    }).collect();
    strings.push(("show_in_explorer".into(), "Show in Explorer".into()));
    strings.push(("library.show_in_explorer".into(), "Show in Explorer".into()));
    let templates: Vec<(String, String)> = vec![
        ("saved_to".into(), words::saved_to("{}")),
        ("nudge_line".into(), words::nudge_line("{}")),
        ("no_note_list".into(), words::no_note_list("{}")),
        ("linked_to".into(), words::linked_to("{}")),
        ("about_available".into(), words::about_available("{}")),
        ("about_ready".into(), words::about_ready("{}")),
        ("hotkey_macos".into(), words::hotkey_macos("{}")),
        ("guide_copied".into(), words::guide_copied("{}")),
        ("corner_taken_row".into(), words::corner_taken_row("{}")),
        ("corner_taken".into(), words::corner_taken("{}", "{}")),
        // `nudge::ago` says "1 minute", "45 minutes" or "4 hours". Each unit is cut from the core's own output.
        ("ago_minute".into(), annote_core::nudge::ago(1).replacen('1', "{}", 1)),
        ("ago_minutes".into(), annote_core::nudge::ago(2).replacen('2', "{}", 1)),
        ("ago_hours".into(), annote_core::nudge::ago(120).replacen('2', "{}", 1)),
    ];
    // The Library's templates (sub-task 8). A count is one hole, written as `{}`: `n(1)` and `n(2)` are the singular and plural forms, since
    // the core says "1 item" and "2 items". Two holes are filled in order by `t(name, a, b)`.
    use annote_core::words::library as l;
    let one = |s: String| s.replacen('1', "{}", 1);
    let two = |s: String| s.replacen('2', "{}", 1);
    let templates: Vec<(String, String)> = templates
        .into_iter()
        .map(|(k, v)| {
            let v = windows_template(&k, v);
            (k, v)
        })
        .chain([
            ("lib.item_count_one".into(), "1 item".to_string()),
            ("lib.item_count_many".into(), two(l::item_count(2))),
            ("lib.date_range".into(), l::date_range("{}", "{}")),
            ("lib.deleted_number".into(), l::deleted_number(1).replacen('1', "{}", 1)),
            ("lib.removed_number".into(), l::removed_number(1).replacen('1', "{}", 1)),
            ("lib.removed_name".into(), l::removed_name("{}")),
            ("lib.opened_in".into(), l::opened_in("{}")),
            ("lib.deleted_project".into(), l::deleted_project("{}")),
            ("lib.with_note_count".into(), l::with_note_count(1, 2).replacen('1', "{}", 1).replacen('2', "{}", 1)),
            ("lib.delete_project_ask_one".into(), l::delete_project_ask("{}", 1)),
            ("lib.delete_project_ask_many".into(), two(l::delete_project_ask("{}", 2))),
            ("lib.saves_will_go".into(), l::saves_will_go("{}")),
            ("lib.selected".into(), l::selected(1).replacen('1', "{}", 1)),
            ("lib.more_items".into(), one(l::more_items(1))),
            ("lib.ask_about_many".into(), two(l::ask_about(2))),
            ("lib.more_sources".into(), two(l::more_sources(2))),
            ("lib.percent_done".into(), l::percent_done(1).replacen('1', "{}", 1)),
            ("lib.move_ask_folder".into(), l::move_ask_folder("{}")),
            ("lib.no_note_on_one".into(), l::no_note_on(1)),
            ("lib.no_note_on_many".into(), two(l::no_note_on(2))),
        ])
        .collect();
    println!("{{\n  \"strings\": {},\n  \"templates\": {}\n}}", object(&strings), object(&templates));
}
