import AppKit
import AnnoteCore

/// Builds the app, connects the pieces and decides what opens at launch. The services come from `Services.live()` (Wiring.swift).
@MainActor public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var services: Services?
    private var menuBar: MenuBar?
    // These closures are what keep the island and the Library alive: each one holds its controller.
    private var showIsland: () -> Void = {}
    private var showLibrary: () -> Void = {}
    private var showSettings: () -> Void = {}
    private var showItem: (Int) -> Void = { _ in }
    private var firstRun: FirstRunWindowController?
    private var shortcutNotice: ShortcutNoticeController?

    /// UserDefaults key. Unset means the Library opens on launch (PRD 5.8). There is no control for it: the lead can set it with `defaults write`.
    static let libraryOnLaunchKey = "libraryOnLaunch"

    private let vaultRoot: URL
    private let defaults: UserDefaults

    /// The folder and the preferences are parameters so a launch can be tried against a temporary folder.
    public init(vaultRoot: URL, defaults: UserDefaults) {
        self.vaultRoot = vaultRoot; self.defaults = defaults
        super.init()
        // No Dock icon until the Library window opens (DockIcon.swift, "Show in Dock" in Settings). Set before the app starts so the Dock
        // never flashes an icon for a launch that opens no window.
        NSApplication.shared.setActivationPolicy(.accessory)
    }
    public convenience override init() { self.init(vaultRoot: Vault.defaultRoot, defaults: .standard) }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Tooltips (`.help`) show after 1.5 s by default. 300 ms makes the icon-only buttons readable at a glance. UNVERIFIED by eye: set
        // through AppKit's own default, which only affects this app, so it needs a person hovering a real build to judge.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 300])
        let s = Services.live()
        let model = AppModel(vault: Vault(root: vaultRoot), clipboard: s.clipboard, front: s.front, capture: s.capture, hotkeys: s.hotkeys,
                             systemShortcuts: s.systemShortcuts, corners: s.corners, scheduler: s.scheduler, defaults: defaults)
        model.secondsSinceKey = s.secondsSinceKey
        model.secondsSinceInput = TypingClock.secondsSinceInput
        // UX 2.3.4: pause never survives a quit. The model remembers it, so it is cleared here.
        if model.paused { model.setPaused(false) }
        model.start()
        self.model = model; services = s

        // The windows are made after this, but their buttons can only be pressed later, so the closures look the real ones up when pressed.
        let open = OpenActions(library: { [weak self] in self?.showLibrary() }, settings: { [weak self] in self?.showSettings() },
                               item: { [weak self] in self?.showItem($0) })
        // Not drawn until the Library window opens and the app gets a Dock icon. Text fields need Edit's key equivalents to paste either way.
        MainMenu.install(openSettings: open.settings)
        showIsland = s.makeIsland(model, open)
        let library = s.makeLibrary(model, s.recorder)
        showLibrary = library.show; showSettings = library.showSettings; showItem = library.showItem

        let bar = MenuBar(model: model, openLibrary: open.library, openSettings: open.settings)
        bar.install()
        menuBar = bar

        Wiring.wireCorner(model, s.cornerMonitor)
        Wiring.refreshWhenNeeded(model)

        shortcutNotice = ShortcutNoticeController(model: model, openSettings: open.settings)
        // Settings, About, View tutorial (owner, 2026-12-17). It plays first run again as a replay (FirstRunFlow.replay), and a window that
        // is already up, the real first run or an earlier replay, is brought forward and not made twice.
        model.viewTutorial = { [weak self] in
            guard let self, let model = self.model else { return }
            self.firstRun = FirstRunWindowController.tutorial(model: model, current: self.firstRun, openSettings: open.settings,
                                                              onClosed: { [weak self] in self?.syncShortcutNotice() })
        }

        showIsland()
        if let step = FirstRun.stepAtLaunch(model) {
            // UX 2.2: on the very first launch only this window opens. The Library waits for the next launch.
            // A person who quit at step two comes back to step two.
            let f = FirstRunWindowController(model: model, step: step, openSettings: open.settings)
            f.onClosed = { [weak self] in self?.syncShortcutNotice() }
            firstRun = f
            f.show()
        } else if defaults.object(forKey: Self.libraryOnLaunchKey) as? Bool ?? true {
            showLibrary()
        }

        // The shortcut notice (owner, 2026-12-12). Wired last, so first run exists: it waits while that window is up, because the try step says
        // the same thing, and shows from `onClosed`.
        Wiring.follow({ model.hotkeyNotice }) { [weak self] _ in self?.syncShortcutNotice() }
    }

    /// Shows the shortcut notice when the model has one and first run is not up. Hides it when the problem has gone.
    func syncShortcutNotice() {
        guard let model, let notice = shortcutNotice else { return }
        if let p = model.hotkeyNotice, firstRun?.isVisible != true { notice.show(p) } else if model.hotkeyNotice == nil { notice.hide() }
    }

    /// Reopening the running app (Spotlight, the Applications folder, a second launch) opens the Library or brings it forward.
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showLibrary()
        return false
    }

    /// Writes the decision files that are waiting (PRD 5.26), so a change made just before quitting is not lost.
    public func applicationWillTerminate(_ notification: Notification) { model?.flushContext() }

    /// A menu bar app stays alive with no window open.
    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
