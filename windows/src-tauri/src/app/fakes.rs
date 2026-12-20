//! Fakes for every service, and a `Rig` that builds a model on a temporary folder. The Rust version of `AnnoteChecks/Fakes.swift`.
//! Lead-owned: do not edit without asking the lead. Compiled in tests only.
//!
//! Each fake is a cheap handle (`Rc<RefCell<..>>`). The model owns one clone, the test keeps another and reads or sets it.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::rc::Rc;

use annote_core::hot_corner::Corner;
use annote_core::hotkey::{Hotkey, HotkeyProblem, SystemShortcut};
use annote_core::vault::Vault;

use super::api::*;
use super::model::AppModel;
use super::services::*;
use super::types::*;

#[derive(Default)]
pub struct ClipboardData {
    pub text: Option<String>,
    pub image: Option<Vec<u8>>,
    pub reads: usize,
    pub writes: Vec<String>,
    pub pngs: Vec<(Vec<u8>, Option<String>)>,
}
#[derive(Clone, Default)]
pub struct FakeClipboard(pub Rc<RefCell<ClipboardData>>);
impl Clipboard for FakeClipboard {
    fn read_string(&mut self) -> Option<String> {
        let mut d = self.0.borrow_mut();
        d.reads += 1;
        d.text.clone()
    }
    fn read_image(&mut self) -> Option<Vec<u8>> {
        self.0.borrow().image.clone()
    }
    fn write_text(&mut self, text: &str) {
        let mut d = self.0.borrow_mut();
        d.text = Some(text.to_string());
        d.writes.push(text.to_string());
    }
    fn write_png(&mut self, png: &[u8], text: Option<&str>) {
        self.0.borrow_mut().pngs.push((png.to_vec(), text.map(str::to_string)));
    }
}

#[derive(Clone)]
pub struct FakeFront(pub Rc<RefCell<FrontInfo>>);
impl Default for FakeFront {
    fn default() -> Self {
        FakeFront(Rc::new(RefCell::new(FrontInfo { is_figma: false, name: "Notes".into(), window_title: "Untitled".into() })))
    }
}
impl FrontApp for FakeFront {
    fn read(&mut self) -> FrontInfo {
        self.0.borrow().clone()
    }
}

pub struct CaptureData {
    pub has_permission: bool,
    pub requested: usize,
    pub resets: usize,
    /// The requests `begin` was given. The test then sends `Event::CaptureDone(..)` itself.
    pub begins: Vec<SelectionRequest>,
}
#[derive(Clone)]
pub struct FakeCapture(pub Rc<RefCell<CaptureData>>);
impl Default for FakeCapture {
    fn default() -> Self {
        FakeCapture(Rc::new(RefCell::new(CaptureData { has_permission: true, requested: 0, resets: 0, begins: vec![] })))
    }
}
impl ScreenCapture for FakeCapture {
    fn begin(&mut self, req: &SelectionRequest) {
        self.0.borrow_mut().begins.push(req.clone());
    }
    fn has_permission(&self) -> bool {
        self.0.borrow().has_permission
    }
    fn request_permission(&mut self) {
        self.0.borrow_mut().requested += 1;
    }
    fn reset_permission(&mut self) {
        let mut d = self.0.borrow_mut();
        d.resets += 1;
        d.requested += 1;
    }
}

#[derive(Default)]
pub struct HotkeyData {
    pub registered: Vec<Hotkey>,
    pub current: Option<Hotkey>,
    /// Set to make the next `register` fail.
    pub refuse: Option<HotkeyProblem>,
}
#[derive(Clone, Default)]
pub struct FakeHotkeys(pub Rc<RefCell<HotkeyData>>);
impl HotkeyRegistrar for FakeHotkeys {
    fn register(&mut self, h: &Hotkey) -> Option<HotkeyProblem> {
        let mut d = self.0.borrow_mut();
        d.registered.push(h.clone());
        if let Some(r) = d.refuse.clone() {
            return Some(r);
        }
        d.current = Some(h.clone());
        None
    }
    fn unregister(&mut self) {
        self.0.borrow_mut().current = None;
    }
}

#[derive(Clone, Default)]
pub struct FakeSystem(pub Rc<RefCell<Vec<SystemShortcut>>>);
impl SystemShortcutReader for FakeSystem {
    fn read(&mut self) -> Vec<SystemShortcut> {
        self.0.borrow().clone()
    }
}

#[derive(Clone, Default)]
pub struct FakeCorners(pub Rc<RefCell<HashMap<Corner, i64>>>);
impl CornerReader for FakeCorners {
    fn read(&mut self) -> HashMap<Corner, i64> {
        self.0.borrow().clone()
    }
}

/// Timers run when the test says so, so nothing waits on a clock.
#[derive(Clone, Default)]
pub struct FakeScheduler(pub Rc<RefCell<HashMap<Timer, f64>>>);
impl Scheduler for FakeScheduler {
    fn after(&mut self, seconds: f64, t: Timer) {
        self.0.borrow_mut().insert(t, seconds);
    }
    fn cancel(&mut self, t: Timer) {
        self.0.borrow_mut().remove(&t);
    }
}
impl FakeScheduler {
    pub fn is_pending(&self, t: Timer) -> bool {
        self.0.borrow().contains_key(&t)
    }
    pub fn seconds(&self, t: Timer) -> Option<f64> {
        self.0.borrow().get(&t).copied()
    }
}

#[derive(Clone, Default)]
pub struct FakeStore(pub Rc<RefCell<HashMap<String, String>>>);
impl Store for FakeStore {
    fn get(&self, key: &str) -> Option<String> {
        self.0.borrow().get(key).cloned()
    }
    fn set(&mut self, key: &str, value: &str) {
        self.0.borrow_mut().insert(key.into(), value.into());
    }
    fn remove(&mut self, key: &str) {
        self.0.borrow_mut().remove(key);
    }
}

/// 2026-12-19 12:00:00 UTC. A test moves time by setting `.0`.
#[derive(Clone)]
pub struct FakeClock(pub Rc<Cell<i64>>);
impl Default for FakeClock {
    fn default() -> Self {
        FakeClock(Rc::new(Cell::new(1_797_681_600)))
    }
}
impl Clock for FakeClock {
    fn now(&self) -> i64 {
        self.0.get()
    }
    fn utc_offset(&self) -> i64 {
        0
    }
}

/// Seconds since a key and since any input. Large by default: nobody is typing.
#[derive(Clone)]
pub struct FakeIdle(pub Rc<Cell<(f64, f64)>>);
impl Default for FakeIdle {
    fn default() -> Self {
        FakeIdle(Rc::new(Cell::new((1000.0, 1000.0))))
    }
}
impl InputIdle for FakeIdle {
    fn seconds_since_key(&self) -> f64 {
        self.0.get().0
    }
    fn seconds_since_input(&self) -> f64 {
        self.0.get().1
    }
}

/// Every `configure` call that reached it, so a check can see that a no-change call was dropped by the model.
pub type PointerCall = (Option<Corner>, bool);
#[derive(Clone, Default)]
pub struct FakePointer(pub Rc<RefCell<Vec<PointerCall>>>);
impl PointerWatch for FakePointer {
    fn configure(&mut self, corner: Option<Corner>, watch_reveal: bool) {
        self.0.borrow_mut().push((corner, watch_reveal));
    }
}

/// Where Downloads is, and what was revealed or opened. The test reads and sets it.
pub struct FilesData {
    pub downloads: PathBuf,
    pub revealed: Vec<PathBuf>,
    pub opened: Vec<(PathBuf, PathBuf)>,
    /// Set to make the next `reveal` or `open_with` fail.
    pub refuse: bool,
}
#[derive(Clone)]
pub struct FakeFiles(pub Rc<RefCell<FilesData>>);
impl FakeFiles {
    pub fn in_folder(downloads: PathBuf) -> FakeFiles {
        FakeFiles(Rc::new(RefCell::new(FilesData { downloads, revealed: vec![], opened: vec![], refuse: false })))
    }
}
impl Files for FakeFiles {
    fn downloads_dir(&self) -> PathBuf {
        self.0.borrow().downloads.clone()
    }
    fn reveal(&mut self, path: &Path) -> bool {
        let mut d = self.0.borrow_mut();
        d.revealed.push(path.to_path_buf());
        !d.refuse
    }
    fn open_with(&mut self, app: &Path, folder: &Path) -> bool {
        let mut d = self.0.borrow_mut();
        d.opened.push((app.to_path_buf(), folder.to_path_buf()));
        !d.refuse
    }
}

/// Every call the model made to `Net`, and the switches that make it refuse. The test sends the answering `Event` itself.
pub struct NetData {
    pub fetches: usize,
    pub posted: Vec<String>,
    pub downloads: Vec<annote_core::update::UpdatePackage>,
    pub installers: Vec<PathBuf>,
    pub opened: Vec<String>,
    /// What `can_replace_self` answers.
    pub can_replace: bool,
    /// Set to make `start_installer` fail.
    pub installer_fails: bool,
    /// Set to make `open_page` fail.
    pub open_fails: bool,
}
impl NetData {
    /// How many calls of any kind reached `Net`, except the read-only `can_replace_self`.
    pub fn calls(&self) -> usize {
        self.fetches + self.posted.len() + self.downloads.len() + self.installers.len() + self.opened.len()
    }
}
#[derive(Clone)]
pub struct FakeNet(pub Rc<RefCell<NetData>>);
impl Default for FakeNet {
    fn default() -> Self {
        FakeNet(Rc::new(RefCell::new(NetData {
            fetches: 0,
            posted: vec![],
            downloads: vec![],
            installers: vec![],
            opened: vec![],
            can_replace: true,
            installer_fails: false,
            open_fails: false,
        })))
    }
}
impl Net for FakeNet {
    fn fetch_latest(&mut self) {
        self.0.borrow_mut().fetches += 1;
    }
    fn post_feedback(&mut self, body: String) {
        self.0.borrow_mut().posted.push(body);
    }
    fn download_update(&mut self, pkg: annote_core::update::UpdatePackage) {
        self.0.borrow_mut().downloads.push(pkg);
    }
    fn start_installer(&mut self, installer: &Path) -> Result<(), String> {
        let mut d = self.0.borrow_mut();
        d.installers.push(installer.to_path_buf());
        if d.installer_fails {
            Err("could not start".into())
        } else {
            Ok(())
        }
    }
    fn can_replace_self(&self) -> bool {
        self.0.borrow().can_replace
    }
    fn open_page(&mut self, url: &str) -> bool {
        let mut d = self.0.borrow_mut();
        d.opened.push(url.to_string());
        !d.open_fails
    }
}

pub struct Rig {
    pub model: AppModel,
    pub clip: FakeClipboard,
    pub front: FakeFront,
    pub cap: FakeCapture,
    pub keys: FakeHotkeys,
    pub sys: FakeSystem,
    pub corners: FakeCorners,
    pub sched: FakeScheduler,
    pub store: FakeStore,
    pub clock: FakeClock,
    pub idle: FakeIdle,
    pub pointer: FakePointer,
    pub files: FakeFiles,
    pub net: FakeNet,
    pub root: PathBuf,
}

impl Rig {
    /// A fresh vault in a temporary folder and a started model.
    pub fn new() -> Rig {
        Rig::with(None, None)
    }
    /// A relaunch: the same folder and the same preferences, a new model.
    pub fn relaunch(&self) -> Rig {
        Rig::with(Some(self.root.clone()), Some(self.store.clone()))
    }
    fn with(root: Option<PathBuf>, store: Option<FakeStore>) -> Rig {
        let root = root.unwrap_or_else(|| {
            let n = annote_core::vault::random_hex(12);
            std::env::temp_dir().join(format!("annote-rig-{n}"))
        });
        let (clip, front, cap, keys, sys, corners) = (
            FakeClipboard::default(),
            FakeFront::default(),
            FakeCapture::default(),
            FakeHotkeys::default(),
            FakeSystem::default(),
            FakeCorners::default(),
        );
        let (sched, clock, idle, pointer) = (FakeScheduler::default(), FakeClock::default(), FakeIdle::default(), FakePointer::default());
        let store = store.unwrap_or_default();
        let files = FakeFiles::in_folder(root.join("Downloads"));
        let net = FakeNet::default();
        let sv = Services {
            vault: Vault::new(&root),
            clipboard: Box::new(clip.clone()),
            front: Box::new(front.clone()),
            capture: Box::new(cap.clone()),
            hotkeys: Box::new(keys.clone()),
            system_shortcuts: Box::new(sys.clone()),
            corners: Box::new(corners.clone()),
            scheduler: Box::new(sched.clone()),
            store: Box::new(store.clone()),
            clock: Box::new(clock.clone()),
            idle: Box::new(idle.clone()),
            pointer: Box::new(pointer.clone()),
            files: Box::new(files.clone()),
            net: Box::new(net.clone()),
            app_version: "0.1.0".into(),
        };
        let mut model = AppModel::new(sv);
        model.start();
        Rig { model, clip, front, cap, keys, sys, corners, sched, store, clock, idle, pointer, files, net, root }
    }

    /// Fires a timer the way the shell would, if it is pending.
    pub fn fire(&mut self, t: Timer) {
        if self.sched.0.borrow_mut().remove(&t).is_some() {
            self.model.handle_event(Event::Timer(t));
        }
    }
    pub fn send(&mut self, e: Event) {
        self.model.handle_event(e);
    }
    pub fn cmd(&mut self, c: Command) {
        self.model.handle_command(c);
    }
    /// A selection that ends with a PNG, as `CaptureDone(Saved(..))`.
    pub fn shot() -> CaptureOutcome {
        CaptureOutcome::Saved(Shot { png: vec![1], app: "Notes".into(), window: "Untitled".into(), size: "640 x 420".into(), left_front_app: false })
    }
    pub fn cleanup(&self) {
        let _ = std::fs::remove_dir_all(&self.root);
    }
}

impl Default for Rig {
    fn default() -> Self {
        Rig::new()
    }
}
