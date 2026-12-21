// Annote Windows — Tauri backend entry point.
//
// Sub-task 5: `proto` holds platform prototypes and the Proto Lab commands. No product features yet (sub-task 6).

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

pub mod app;
pub mod proto;
pub mod win;

#[tauri::command]
fn proto_catalogue() -> Vec<(&'static str, Vec<&'static str>)> {
    proto::catalogue().into_iter().map(|(m, s)| (m, s.to_vec())).collect()
}

#[tauri::command]
fn proto_run(app: tauri::AppHandle, module: String, step: String) -> proto::Report {
    proto::run(&app, &module, &step)
}

/// `--proto <module> <step>`: runs one prototype step, prints the report as JSON on stdout and writes it to
/// `%TEMP%\annote-proto-<module>-<step>.json`, then exits. A release build has no console, so the file is the dependable copy.
/// Steps that keep state between calls (island, theme, shell) need the Proto Lab page: a second process cannot see them.
fn proto_cli_args() -> Option<(String, String)> {
    let args: Vec<String> = std::env::args().collect();
    let at = args.iter().position(|a| a == "--proto")?;
    Some((args.get(at + 1)?.clone(), args.get(at + 2).cloned().unwrap_or_default()))
}

fn run_proto_cli(app: tauri::AppHandle, module: String, step: String) {
    let report = proto::run(&app, &module, &step);
    let json = serde_json::to_string_pretty(&report).unwrap_or_else(|_| "{}".into());
    println!("{json}");
    let name = format!("annote-proto-{module}-{}.json", step.replace(':', "_"));
    let _ = std::fs::write(std::env::temp_dir().join(name), &json);
    app.exit(0);
}

pub fn run() {
    let app = tauri::Builder::default()
        .plugin(tauri_plugin_shell::init())
        .invoke_handler(tauri::generate_handler![
            proto_catalogue,
            proto_run,
            win::shell::app_command,
            win::shell::app_state,
            win::shell::island_size_report,
            win::shell::library_command,
            win::shell::library_state,
            win::shell::pick_folder
        ])
        .setup(|app| {
            use tauri::Manager;
            if let Some((module, step)) = proto_cli_args() {
                if let Some(w) = app.get_webview_window("main") {
                    let _ = w.hide();
                }
                let handle = app.handle().clone();
                // Off the main thread: a step may run a message loop or wait for a key press.
                // No controller in this mode: it would register the real hotkey and watchers under the prototype's feet.
                std::thread::spawn(move || run_proto_cli(handle, module, step));
            } else {
                let (inbox, reported) = win::shell::spawn_controller(app.handle().clone());
                app.manage(inbox.clone());
                app.manage(reported);
                win::shell::install_tray(app.handle(), inbox.clone())?;
                win::shell::show_library(app.handle(), inbox);
            }
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("error while building Annote");
    // Annote lives in the tray: closing the last window must not end it. Only an explicit `exit(code)` does (the tray's Quit,
    // the proto CLI). See `proto::shell::KEEP_ALIVE_SNIPPET`.
    app.run(|_app, event| {
        if let tauri::RunEvent::ExitRequested { code, api, .. } = event {
            if code.is_none() {
                api.prevent_exit();
            }
        }
    });
}
