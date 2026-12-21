//! AREA: settings. Owner: settings agent.
//! Settings page inside the Library window (sub-task 9).
//! Ported from `Sources/AnnoteApp/Settings/SettingsView.swift` and `SettingsLogic.swift`.

use std::path::PathBuf;

use annote_core::agent_setup;
use annote_core::update::{self, PackageKind, UpdatePackage, UpdateResult};
use annote_core::hot_corner::{self, Corner};
use annote_core::hotkey::Hotkey;
use annote_core::vault::Vault;
use serde::{Deserialize, Serialize};

use super::Nav;
use crate::app::api::CornerView;
use crate::app::api::Effect;
use crate::app::feedback::{self, FeedbackStatus, Prepared};
use crate::app::model::AppModel;
use crate::app::types::DisplayStyle;
use crate::app::updater::UpdateState;

#[derive(Default)]
pub struct State {
    pub recording_hotkey: bool,
    pub pending_folder_change: Option<PathBuf>,
    pub pending_folder_name: Option<String>,
    pub feedback_status: FeedbackStatus,
    pub update_state: UpdateState,
    /// The installer the latest release offers. Set by a check that finds one, forgotten when the download fails.
    pub update_package: Option<UpdatePackage>,
    /// The version and release page found, for `InstallFailed` after `Preparing` (which carries neither).
    pub update_version: String,
    pub update_page: String,
    /// The downloaded installer, set while `update_state` is `Ready`.
    pub update_installer: Option<PathBuf>,
    pub guide_agent: Option<String>,
    pub open_at_login: bool,
    pub show_in_dock: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct View {
    pub hotkey: String,
    pub hotkey_caps: Vec<String>,
    pub hotkey_problem: Option<String>,
    pub hotkey_recording: bool,
    pub corner: Option<String>,
    pub corners: Vec<CornerView>,
    pub display: String,
    pub notch_gestures: bool,
    pub nudge_on: bool,
    pub hide_when_idle: bool,
    pub open_at_login: bool,
    pub show_in_dock: bool,
    pub screen_access: bool,
    pub save_folder: String,
    pub save_folder_missing: bool,
    pub can_use_default_folder: bool,
    pub pending_move_folder: Option<String>,
    pub guide_agent: Option<String>,
    pub feedback_status: FeedbackStatus,
    pub current_version: String,
    pub update_state: UpdateState,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum Cmd {
    SetHotkeyRecording { recording: bool },
    AssignHotkey { key_code: u32, modifiers: u32, key: String, double_tap: bool },
    ResetHotkey,
    SetCorner { corner: Option<String> },
    SetNudge { on: bool },
    SetDisplay { display: String },
    SetNotchGestures { on: bool },
    SetHideWhenIdle { on: bool },
    SetLogin { on: bool },
    SetDock { on: bool },
    ResetScreenAccess,
    OpenSystemSettings,
    ChooseSaveFolder { path: String },
    FinishFolderChange { move_files: bool },
    CancelFolderChange,
    UseDefaultFolder,
    ShowInExplorer,
    CopyAgentSetup { agent: String },
    OpenGuide { agent: Option<String> },
    CloseGuide,
    SendFeedback { message: String, email: String },
    ClearFeedback,
    ViewTutorial,
    CheckForUpdates,
    InstallUpdate,
    RestartToUpdate,
    OpenReleasePage,
}

impl AppModel {
    pub fn settings_nav(&mut self, _nav: Nav) {
        // Reset transient states when navigating
        self.library.settings.recording_hotkey = false;
    }

    pub fn fill_settings_view(&self) -> View {
        let s = &self.settings;
        let st = &self.library.settings;
        let root = self.sv.vault.root();
        let default_root = dirs_fallback().join("Annote");
        let is_custom_root = root != default_root;
        let save_folder_missing = !root.exists();

        let statuses = if s.corner_statuses.is_empty() { hot_corner::all_free() } else { s.corner_statuses.clone() };
        let corners = statuses
            .into_iter()
            .map(|st| CornerView {
                corner: st.corner.raw().to_string(),
                title: st.corner.title().to_string(),
                free: st.is_free(),
                taken_by: st.mac_action,
            })
            .collect();

        View {
            hotkey: crate::app::settings::win_display(&s.hotkey),
            hotkey_caps: crate::app::settings::win_caps(&s.hotkey),
            hotkey_problem: s.hotkey_problem.as_ref().map(crate::app::settings::win_problem_message),
            hotkey_recording: st.recording_hotkey,
            corner: s.corner.map(|c| c.raw().to_string()),
            corners,
            display: s.display.raw().to_string(),
            notch_gestures: s.notch_gestures,
            nudge_on: s.nudge_on,
            hide_when_idle: s.hide_when_idle,
            open_at_login: st.open_at_login,
            show_in_dock: st.show_in_dock,
            screen_access: self.sv.capture.has_permission(),
            save_folder: root.display().to_string(),
            save_folder_missing,
            can_use_default_folder: is_custom_root,
            pending_move_folder: st.pending_folder_name.clone(),
            guide_agent: st.guide_agent.clone(),
            feedback_status: st.feedback_status,
            current_version: self.sv.app_version.clone(),
            update_state: st.update_state.clone(),
        }
    }

    pub fn settings_cmd(&mut self, cmd: Cmd) {
        match cmd {
            Cmd::SetHotkeyRecording { recording } => {
                self.library.settings.recording_hotkey = recording;
            }
            Cmd::AssignHotkey { key_code, modifiers, key, double_tap } => {
                self.library.settings.recording_hotkey = false;
                if let Some(h) = if double_tap { Hotkey::double_tap(modifiers) } else { Some(Hotkey::new(key_code, modifiers, &key)) } {
                    let _ = self.assign_hotkey(&h);
                }
            }
            Cmd::ResetHotkey => {
                self.library.settings.recording_hotkey = false;
                let _ = self.reset_hotkey();
            }
            Cmd::SetCorner { corner } => {
                let c = corner.as_deref().and_then(Corner::from_raw);
                self.set_corner(c);
            }
            Cmd::SetNudge { on } => {
                self.set_nudge(on);
            }
            Cmd::SetDisplay { display } => {
                if let Some(d) = DisplayStyle::from_raw(&display) {
                    self.set_display(d);
                }
            }
            Cmd::SetNotchGestures { on } => {
                self.set_notch_gestures(on);
            }
            Cmd::SetHideWhenIdle { on } => {
                self.set_hide_when_idle(on);
            }
            Cmd::SetLogin { on } => {
                self.library.settings.open_at_login = on;
            }
            Cmd::SetDock { on } => {
                self.library.settings.show_in_dock = on;
            }
            Cmd::ResetScreenAccess => {
                self.sv.capture.reset_permission();
            }
            Cmd::OpenSystemSettings => {
                self.sv.capture.request_permission();
            }
            Cmd::ChooseSaveFolder { path } => {
                let p = PathBuf::from(path.trim());
                if !p.as_os_str().is_empty() {
                    let name = p.file_name().and_then(|n| n.to_str()).unwrap_or("folder").to_string();
                    self.library.settings.pending_folder_change = Some(p);
                    self.library.settings.pending_folder_name = Some(name);
                }
            }
            Cmd::FinishFolderChange { move_files } => {
                if let Some(target) = self.library.settings.pending_folder_change.take() {
                    self.library.settings.pending_folder_name = None;
                    if move_files {
                        let _ = self.sv.vault.move_everything(&target);
                    }
                    self.sv.vault = Vault::new(&target);
                    let _ = self.sv.vault.reload();
                    self.refresh();
                }
            }
            Cmd::CancelFolderChange => {
                self.library.settings.pending_folder_change = None;
                self.library.settings.pending_folder_name = None;
            }
            Cmd::UseDefaultFolder => {
                let default_root = dirs_fallback().join("Annote");
                self.sv.vault = Vault::new(&default_root);
                let _ = self.sv.vault.reload();
                self.refresh();
            }
            Cmd::ShowInExplorer => {
                let root = self.sv.vault.root().to_path_buf();
                self.sv.files.reveal(&root);
            }
            Cmd::CopyAgentSetup { agent } => {
                if let Some(entry) = agent_setup::entry_named(&agent) {
                    self.sv.clipboard.write_text(entry.text);
                }
            }
            Cmd::OpenGuide { agent } => {
                self.library.settings.guide_agent = agent.or_else(|| Some("Figma".to_string()));
            }
            Cmd::CloseGuide => {
                self.library.settings.guide_agent = None;
            }
            Cmd::SendFeedback { message, email } => {
                if self.library.settings.feedback_status == FeedbackStatus::Sending {
                    return;
                }
                match feedback::prepare(&message, &email) {
                    Prepared::Idle => self.library.settings.feedback_status = FeedbackStatus::Idle,
                    Prepared::BadEmail => self.library.settings.feedback_status = FeedbackStatus::BadEmail,
                    Prepared::Failed => self.library.settings.feedback_status = FeedbackStatus::Failed,
                    Prepared::Post(body) => {
                        self.library.settings.feedback_status = FeedbackStatus::Sending;
                        self.sv.net.post_feedback(body);
                    }
                }
            }
            Cmd::ClearFeedback => {
                self.library.settings.feedback_status = FeedbackStatus::Idle;
            }
            Cmd::ViewTutorial => {
                self.first_run.replay = true;
                self.first_run.active = true;
                self.first_run.step = crate::app::firstrun::FirstRunStep::Welcome;
            }
            Cmd::CheckForUpdates => {
                if matches!(self.library.settings.update_state, UpdateState::Checking | UpdateState::Preparing | UpdateState::Restarting) {
                    return;
                }
                let st = &mut self.library.settings;
                st.update_state = UpdateState::Checking;
                st.update_package = None;
                st.update_installer = None;
                st.update_version.clear();
                st.update_page.clear();
                self.sv.net.fetch_latest();
            }
            Cmd::InstallUpdate => {
                let st = &mut self.library.settings;
                if let (UpdateState::Available { can_install: true, .. }, Some(pkg)) = (&st.update_state, st.update_package.clone()) {
                    st.update_state = UpdateState::Preparing;
                    self.sv.net.download_update(pkg);
                }
            }
            Cmd::RestartToUpdate => {
                let st = &self.library.settings;
                let (UpdateState::Ready { version }, Some(path)) = (&st.update_state, st.update_installer.clone()) else {
                    return;
                };
                let version = version.clone();
                match self.sv.net.start_installer(&path) {
                    Ok(()) => {
                        self.library.settings.update_state = UpdateState::Restarting;
                        self.push_effect(Effect::Exit);
                    }
                    Err(_) => self.install_failed(version),
                }
            }
            Cmd::OpenReleasePage => {
                let url = match &self.library.settings.update_state {
                    UpdateState::Available { page, .. } | UpdateState::InstallFailed { page, .. } => page.clone(),
                    _ => update::RELEASES_PAGE.to_string(),
                };
                self.sv.net.open_page(&url);
            }
        }
    }

    /// The download or the start of the installer did not work: the old app is untouched and the page offers Download.
    fn install_failed(&mut self, version: String) {
        let st = &mut self.library.settings;
        st.update_state = UpdateState::InstallFailed { version, page: st.update_page.clone() };
        st.update_package = None;
        st.update_installer = None;
    }

    /// The answer to `Net::fetch_latest`. Only read while Checking.
    pub(crate) fn on_update_fetched(&mut self, r: Result<String, String>) {
        if self.library.settings.update_state != UpdateState::Checking {
            return;
        }
        let result = match r {
            Ok(body) => update::result_for(&self.sv.app_version, &body, PackageKind::WindowsSetup),
            Err(_) => UpdateResult::Failed,
        };
        let state = match result {
            UpdateResult::Failed => UpdateState::Failed,
            UpdateResult::UpToDate => UpdateState::UpToDate,
            UpdateResult::Available { version, page, package } => {
                let can_install = package.is_some() && self.sv.net.can_replace_self();
                let st = &mut self.library.settings;
                st.update_package = package;
                st.update_version = version.clone();
                st.update_page = page.clone();
                UpdateState::Available { version, page, can_install }
            }
        };
        self.library.settings.update_state = state;
    }

    /// The answer to `Net::download_update`. Only read while Preparing.
    pub(crate) fn on_update_downloaded(&mut self, r: Result<PathBuf, String>) {
        let st = &mut self.library.settings;
        if st.update_state != UpdateState::Preparing {
            return;
        }
        let version = st.update_version.clone();
        match r {
            Ok(path) => {
                st.update_installer = Some(path);
                st.update_state = UpdateState::Ready { version };
            }
            Err(_) => self.install_failed(version),
        }
    }

    /// The answer to `Net::post_feedback`. Only read while Sending.
    pub(crate) fn on_feedback_posted(&mut self, r: Result<u16, String>) {
        if self.library.settings.feedback_status == FeedbackStatus::Sending {
            self.library.settings.feedback_status = feedback::status_for(r);
        }
    }
}

fn dirs_fallback() -> PathBuf {
    std::env::var_os("USERPROFILE")
        .or_else(|| std::env::var_os("HOME"))
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::app::api::{Command, Event};
    use crate::app::fakes::Rig;
    use serde_json::{json, Value};

    const PAGE: &str = "https://github.com/kyle-tran-quang/annote/releases/tag/v0.2.0";
    const SETUP: &str = "https://github.com/kyle-tran-quang/annote/releases/download/v0.2.0/Annote-0.2.0-windows-x64-setup.exe";

    fn release(tag: &str, asset: Option<&str>) -> String {
        let assets = match asset {
            Some(name) => format!(r#","assets":[{{"name":"{name}","state":"uploaded","size":5000000,"digest":"sha256:{}"}}]"#, "ab".repeat(32)),
            None => String::new(),
        };
        format!(r#"{{"tag_name":"{tag}","html_url":"https://github.com/kyle-tran-quang/annote/releases/tag/{tag}"{assets}}}"#)
    }
    fn newer() -> String {
        release("v0.2.0", Some("Annote-0.2.0-windows-x64-setup.exe"))
    }
    fn cmd(r: &mut Rig, op: &str) -> Value {
        serde_json::from_str(&r.model.library_command_json(&format!(r#"{{"area":"settings","op":"{op}"}}"#))).unwrap()
    }
    fn send_feedback(r: &mut Rig, message: &str, email: &str) {
        r.model.settings_cmd(Cmd::SendFeedback { message: message.into(), email: email.into() });
    }
    fn up(r: &Rig) -> UpdateState {
        r.model.library.settings.update_state.clone()
    }
    fn fb(r: &Rig) -> FeedbackStatus {
        r.model.library.settings.feedback_status
    }
    fn available(version: &str, can_install: bool) -> UpdateState {
        UpdateState::Available { version: version.into(), page: format!("https://github.com/kyle-tran-quang/annote/releases/tag/v{version}"), can_install }
    }
    /// Check and answer with a newer release that has an installer.
    fn to_available(r: &mut Rig) {
        r.model.settings_cmd(Cmd::CheckForUpdates);
        r.send(Event::UpdateFetched(Ok(newer())));
        assert_eq!(up(r), available("0.2.0", true));
    }
    fn to_ready(r: &mut Rig) {
        to_available(r);
        r.model.settings_cmd(Cmd::InstallUpdate);
        r.send(Event::UpdateDownloaded(Ok(PathBuf::from("C:/tmp/setup.exe"))));
        assert_eq!(up(r), UpdateState::Ready { version: "0.2.0".into() });
    }

    #[test]
    fn nothing_reaches_the_network_until_a_button_is_pressed() {
        let mut r = Rig::new();
        assert_eq!(r.net.0.borrow().calls(), 0, "startup");
        for json in [
            r#"{"area":"frame","op":"showSettings"}"#,
            r#"{"area":"settings","op":"setHotkeyRecording","recording":true}"#,
            r#"{"area":"settings","op":"resetHotkey"}"#,
            r#"{"area":"settings","op":"setCorner","corner":"tl"}"#,
            r#"{"area":"settings","op":"setNudge","on":false}"#,
            r#"{"area":"settings","op":"setDisplay","display":"notch"}"#,
            r#"{"area":"settings","op":"setLogin","on":true}"#,
            r#"{"area":"settings","op":"openGuide","agent":null}"#,
            r#"{"area":"settings","op":"closeGuide"}"#,
            r#"{"area":"settings","op":"clearFeedback"}"#,
            r#"{"area":"settings","op":"viewTutorial"}"#,
            r#"{"area":"settings","op":"installUpdate"}"#,
            r#"{"area":"settings","op":"restartToUpdate"}"#,
            r#"{"area":"frame","op":"leaveSettings"}"#,
        ] {
            r.model.library_command_json(json);
            assert_eq!(r.net.0.borrow().calls(), 0, "{json}");
        }
        r.model.settings_cmd(Cmd::SendFeedback { message: "  ".into(), email: String::new() });
        r.model.settings_cmd(Cmd::SendFeedback { message: "hi".into(), email: "nope".into() });
        r.cmd(Command::PointerEntered);
        r.cmd(Command::SetNudge { on: true });
        r.send(Event::Hotkey);
        assert_eq!(r.net.0.borrow().calls(), 0);
        assert_eq!(up(&r), UpdateState::Idle);
        assert_eq!(fb(&r), FeedbackStatus::BadEmail);
        r.cleanup();
    }

    #[test]
    fn check_install_restart_happy_path() {
        let mut r = Rig::new();
        r.model.settings_cmd(Cmd::CheckForUpdates);
        assert_eq!(up(&r), UpdateState::Checking);
        assert_eq!(r.net.0.borrow().fetches, 1);

        r.send(Event::UpdateFetched(Ok(newer())));
        assert_eq!(up(&r), available("0.2.0", true));

        r.model.settings_cmd(Cmd::InstallUpdate);
        assert_eq!(up(&r), UpdateState::Preparing);
        {
            let n = r.net.0.borrow();
            assert_eq!(n.downloads.len(), 1);
            assert_eq!(n.downloads[0].url, SETUP);
            assert_eq!((n.downloads[0].bytes, n.downloads[0].sha256.len()), (5_000_000, 64));
        }

        r.send(Event::UpdateDownloaded(Ok(PathBuf::from("C:/tmp/setup.exe"))));
        assert_eq!(up(&r), UpdateState::Ready { version: "0.2.0".into() });
        assert!(r.net.0.borrow().installers.is_empty(), "download alone starts nothing");
        assert!(r.model.take_effects().is_empty());

        r.model.settings_cmd(Cmd::RestartToUpdate);
        assert_eq!(up(&r), UpdateState::Restarting);
        assert_eq!(r.net.0.borrow().installers, vec![PathBuf::from("C:/tmp/setup.exe")]);
        assert_eq!(r.model.take_effects(), vec![Effect::Exit]);
        assert_eq!(r.net.0.borrow().opened.len(), 0);
        r.cleanup();
    }

    #[test]
    fn up_to_date_and_failed_fetches() {
        let mut r = Rig::new();
        r.model.settings_cmd(Cmd::CheckForUpdates);
        r.send(Event::UpdateFetched(Ok(release("v0.1.0", None))));
        assert_eq!(up(&r), UpdateState::UpToDate);

        r.model.settings_cmd(Cmd::CheckForUpdates);
        r.send(Event::UpdateFetched(Err("offline".into())));
        assert_eq!(up(&r), UpdateState::Failed);

        r.model.settings_cmd(Cmd::CheckForUpdates);
        r.send(Event::UpdateFetched(Ok("not json".into())));
        assert_eq!(up(&r), UpdateState::Failed);
        assert_eq!(r.net.0.borrow().fetches, 3);
        r.cleanup();
    }

    #[test]
    fn a_release_without_an_installer_offers_only_the_page() {
        let mut r = Rig::new();
        r.model.settings_cmd(Cmd::CheckForUpdates);
        r.send(Event::UpdateFetched(Ok(release("v0.2.0", Some("Annote-0.2.0.zip")))));
        assert_eq!(up(&r), available("0.2.0", false));
        r.model.settings_cmd(Cmd::InstallUpdate);
        assert_eq!(up(&r), available("0.2.0", false));
        assert!(r.net.0.borrow().downloads.is_empty());
        r.cleanup();
    }

    #[test]
    fn a_copy_that_cannot_replace_itself_cannot_install() {
        let mut r = Rig::new();
        r.net.0.borrow_mut().can_replace = false;
        r.model.settings_cmd(Cmd::CheckForUpdates);
        r.send(Event::UpdateFetched(Ok(newer())));
        assert_eq!(up(&r), available("0.2.0", false));
        r.model.settings_cmd(Cmd::InstallUpdate);
        assert_eq!(up(&r), available("0.2.0", false));
        assert!(r.net.0.borrow().downloads.is_empty());
        r.model.settings_cmd(Cmd::OpenReleasePage);
        assert_eq!(r.net.0.borrow().opened, vec![PAGE.to_string()]);
        r.cleanup();
    }

    #[test]
    fn a_failed_download_offers_the_release_page() {
        let mut r = Rig::new();
        to_available(&mut r);
        r.model.settings_cmd(Cmd::InstallUpdate);
        r.send(Event::UpdateDownloaded(Err("size differs".into())));
        let failed = UpdateState::InstallFailed { version: "0.2.0".into(), page: PAGE.into() };
        assert_eq!(up(&r), failed);
        // The package is forgotten: Install does nothing now.
        r.model.settings_cmd(Cmd::InstallUpdate);
        r.model.settings_cmd(Cmd::RestartToUpdate);
        assert_eq!(up(&r), failed);
        assert_eq!(r.net.0.borrow().downloads.len(), 1);
        assert!(r.net.0.borrow().installers.is_empty());
        r.model.settings_cmd(Cmd::OpenReleasePage);
        assert_eq!(r.net.0.borrow().opened, vec![PAGE.to_string()]);
        // A new check starts over.
        r.model.settings_cmd(Cmd::CheckForUpdates);
        assert_eq!(up(&r), UpdateState::Checking);
        r.cleanup();
    }

    #[test]
    fn an_installer_that_will_not_start_leaves_the_app_running() {
        let mut r = Rig::new();
        to_ready(&mut r);
        r.net.0.borrow_mut().installer_fails = true;
        r.model.settings_cmd(Cmd::RestartToUpdate);
        assert_eq!(up(&r), UpdateState::InstallFailed { version: "0.2.0".into(), page: PAGE.into() });
        assert!(r.model.take_effects().is_empty(), "no Exit");
        assert_eq!(r.net.0.borrow().installers.len(), 1);
        r.cleanup();
    }

    #[test]
    fn open_release_page_opens_only_a_release_page() {
        let mut r = Rig::new();
        r.model.settings_cmd(Cmd::OpenReleasePage);
        assert_eq!(r.net.0.borrow().opened, vec![update::RELEASES_PAGE.to_string()]);
        to_available(&mut r);
        r.model.settings_cmd(Cmd::OpenReleasePage);
        assert_eq!(r.net.0.borrow().opened.last().map(String::as_str), Some(PAGE));
        // A page from a body is the one `result_for` built, never another address.
        r.model.settings_cmd(Cmd::InstallUpdate);
        r.model.settings_cmd(Cmd::OpenReleasePage);
        assert_eq!(r.net.0.borrow().opened.last().map(String::as_str), Some(update::RELEASES_PAGE));
        for url in r.net.0.borrow().opened.iter() {
            assert!(url.starts_with(update::RELEASES_PAGE), "{url}");
        }
        r.cleanup();
    }

    #[test]
    fn late_and_duplicate_answers_are_ignored() {
        let mut r = Rig::new();
        // Answers with nothing asked.
        r.send(Event::UpdateFetched(Ok(newer())));
        r.send(Event::UpdateDownloaded(Ok(PathBuf::from("x.exe"))));
        r.send(Event::FeedbackPosted(Ok(200)));
        assert_eq!((up(&r), fb(&r)), (UpdateState::Idle, FeedbackStatus::Idle));

        // A second check press while Checking asks nothing more. A second answer changes nothing.
        r.model.settings_cmd(Cmd::CheckForUpdates);
        r.model.settings_cmd(Cmd::CheckForUpdates);
        assert_eq!(r.net.0.borrow().fetches, 1);
        r.send(Event::UpdateFetched(Ok(newer())));
        r.send(Event::UpdateFetched(Ok(release("v0.1.0", None))));
        r.send(Event::UpdateFetched(Err("late".into())));
        assert_eq!(up(&r), available("0.2.0", true));
        // A download answer without an install press does nothing.
        r.send(Event::UpdateDownloaded(Ok(PathBuf::from("x.exe"))));
        assert_eq!(up(&r), available("0.2.0", true));

        // While Preparing, check and install do nothing, and a stale fetch does not overwrite.
        r.model.settings_cmd(Cmd::InstallUpdate);
        r.model.settings_cmd(Cmd::InstallUpdate);
        r.model.settings_cmd(Cmd::CheckForUpdates);
        r.send(Event::UpdateFetched(Err("late".into())));
        assert_eq!(up(&r), UpdateState::Preparing);
        assert_eq!((r.net.0.borrow().downloads.len(), r.net.0.borrow().fetches), (1, 1));
        r.send(Event::UpdateDownloaded(Ok(PathBuf::from("a.exe"))));
        r.send(Event::UpdateDownloaded(Err("duplicate".into())));
        assert_eq!(up(&r), UpdateState::Ready { version: "0.2.0".into() });

        // Restart once. A second press and a late download change nothing.
        r.model.settings_cmd(Cmd::RestartToUpdate);
        r.model.settings_cmd(Cmd::RestartToUpdate);
        r.model.settings_cmd(Cmd::CheckForUpdates);
        r.send(Event::UpdateDownloaded(Err("late".into())));
        r.send(Event::UpdateFetched(Ok(release("v0.1.0", None))));
        assert_eq!(up(&r), UpdateState::Restarting);
        assert_eq!(r.net.0.borrow().installers.len(), 1);
        assert_eq!(r.model.take_effects(), vec![Effect::Exit]);
        r.cleanup();
    }

    #[test]
    fn update_state_json_is_what_the_page_reads() {
        let mut r = Rig::new();
        let state = |r: &Rig| serde_json::to_value(r.model.library_state().settings).unwrap()["updateState"].clone();
        assert_eq!(state(&r), json!({"type": "idle"}));
        r.model.settings_cmd(Cmd::CheckForUpdates);
        assert_eq!(state(&r), json!({"type": "checking"}));
        r.send(Event::UpdateFetched(Ok(newer())));
        assert_eq!(state(&r), json!({"type": "available", "version": "0.2.0", "page": PAGE, "canInstall": true}));
        // Also through the page's own JSON entry point.
        let all = cmd(&mut r, "installUpdate");
        assert_eq!(all["settings"]["updateState"], json!({"type": "preparing"}));
        r.send(Event::UpdateDownloaded(Err("x".into())));
        assert_eq!(state(&r), json!({"type": "installFailed", "version": "0.2.0", "page": PAGE}));
        r.model.settings_cmd(Cmd::CheckForUpdates);
        r.send(Event::UpdateFetched(Ok(release("v0.1.0", None))));
        assert_eq!(state(&r), json!({"type": "upToDate"}));
        r.model.settings_cmd(Cmd::CheckForUpdates);
        r.send(Event::UpdateFetched(Err("x".into())));
        assert_eq!(state(&r), json!({"type": "failed"}));
        r.cleanup();

        let mut r = Rig::new();
        to_ready(&mut r);
        assert_eq!(serde_json::to_value(r.model.library_state().settings).unwrap()["updateState"], json!({"type": "ready", "version": "0.2.0"}));
        r.model.settings_cmd(Cmd::RestartToUpdate);
        assert_eq!(serde_json::to_value(r.model.library_state().settings).unwrap()["updateState"], json!({"type": "restarting"}));
        r.cleanup();
    }

    #[test]
    fn open_release_page_parses_from_the_pages_json() {
        let mut r = Rig::new();
        let out = cmd(&mut r, "openReleasePage");
        assert!(out.get("error").is_none(), "{out}");
        assert_eq!(r.net.0.borrow().opened, vec![update::RELEASES_PAGE.to_string()]);
        r.cleanup();
    }

    #[test]
    fn feedback_with_nothing_or_a_bad_address_sends_nothing() {
        let mut r = Rig::new();
        send_feedback(&mut r, "   ", "a@b.co");
        assert_eq!(fb(&r), FeedbackStatus::Idle);
        send_feedback(&mut r, "Hello", "not an email");
        assert_eq!(fb(&r), FeedbackStatus::BadEmail);
        assert!(r.net.0.borrow().posted.is_empty());
        // A good press after a bad one goes through.
        send_feedback(&mut r, "Hello", "");
        assert_eq!(fb(&r), FeedbackStatus::Sending);
        assert_eq!(r.net.0.borrow().posted.len(), 1);
        r.cleanup();
    }

    #[test]
    fn feedback_is_sent_on_a_2xx_answer() {
        let mut r = Rig::new();
        send_feedback(&mut r, " Great app ", " me@example.com ");
        assert_eq!(fb(&r), FeedbackStatus::Sending);
        r.send(Event::FeedbackPosted(Ok(200)));
        assert_eq!(fb(&r), FeedbackStatus::Sent);
        let posted = r.net.0.borrow().posted.clone();
        assert_eq!(posted.len(), 1);
        let body: Value = serde_json::from_str(&posted[0]).unwrap();
        assert_eq!(body, json!({"message": "Great app", "email": "me@example.com", "source": "Annote app", "_subject": "Annote feedback (app)"}));
        let keys: Vec<&String> = body.as_object().unwrap().keys().collect();
        assert_eq!(keys.len(), 4, "only message, email, source and _subject");
        // Without an address the email key is absent.
        r.model.settings_cmd(Cmd::ClearFeedback);
        send_feedback(&mut r, "Again", "");
        let body: Value = serde_json::from_str(&r.net.0.borrow().posted[1]).unwrap();
        assert_eq!(body, json!({"message": "Again", "source": "Annote app", "_subject": "Annote feedback (app)"}));
        r.cleanup();
    }

    #[test]
    fn feedback_fails_on_500_and_on_a_network_error_and_can_be_sent_again() {
        let mut r = Rig::new();
        send_feedback(&mut r, "Hello", "");
        r.send(Event::FeedbackPosted(Ok(500)));
        assert_eq!(fb(&r), FeedbackStatus::Failed);
        send_feedback(&mut r, "Hello", "");
        assert_eq!(fb(&r), FeedbackStatus::Sending);
        r.send(Event::FeedbackPosted(Err("offline".into())));
        assert_eq!(fb(&r), FeedbackStatus::Failed);
        assert_eq!(r.net.0.borrow().posted.len(), 2);
        r.cleanup();
    }

    #[test]
    fn a_second_press_while_sending_sends_nothing_and_late_answers_are_ignored() {
        let mut r = Rig::new();
        r.send(Event::FeedbackPosted(Ok(200)));
        assert_eq!(fb(&r), FeedbackStatus::Idle, "an answer with nothing sent");
        send_feedback(&mut r, "Hello", "");
        send_feedback(&mut r, "Hello again", "");
        assert_eq!(r.net.0.borrow().posted.len(), 1);
        r.send(Event::FeedbackPosted(Ok(200)));
        r.send(Event::FeedbackPosted(Ok(500)));
        assert_eq!(fb(&r), FeedbackStatus::Sent);
        // The page clears the status, then a stale answer does not bring it back.
        r.model.settings_cmd(Cmd::ClearFeedback);
        r.send(Event::FeedbackPosted(Ok(500)));
        assert_eq!(fb(&r), FeedbackStatus::Idle);
        r.cleanup();
    }
}

