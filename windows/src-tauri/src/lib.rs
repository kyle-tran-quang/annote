// Annote Windows — Tauri backend entry point.
//
// This is the skeleton for sub-task 1. No product features are built here yet.
// The state machine, hotkeys, capture and tray are added in sub-tasks 5 and 6.

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_shell::init())
        .run(tauri::generate_context!())
        .expect("error while running Annote");
}
