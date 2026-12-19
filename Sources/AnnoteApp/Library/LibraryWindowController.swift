import AppKit
import SwiftUI
import AnnoteCore

/// Quiet windows, for AnnoteChecks (and the shots tool). A run of the checks opens real Library windows because the scroll, zoom and
/// layout checks need real layout. With this on, a window is ordered in behind everything, fully transparent, deaf to the mouse, and the
/// app is never brought forward, so a run never covers or takes focus from what the owner is doing. The app itself never sets it.
/// A window that is only minimized is not used: whether a minimized window is laid out is not known here, and the checks measure layout.
@MainActor public enum QuietWindows {
    public static var on = false
    /// Makes a window invisible and non-interactive, and sends it behind everything. Does nothing unless `on`.
    public static func apply(_ w: NSWindow?) {
        guard on, let w else { return }
        w.alphaValue = 0; w.ignoresMouseEvents = true; w.hasShadow = false; w.level = .normal
        w.collectionBehavior.insert(.transient); w.collectionBehavior.insert(.ignoresCycle); w.collectionBehavior.insert(.stationary)
        w.orderBack(nil)
    }
    /// The shared colour panel, set up by `setup` and brought forward. Quiet mode never shows it. True when it was shown.
    @discardableResult
    public static func showColorPanel(_ setup: (NSColorPanel) -> Void) -> Bool {
        guard !on else { return false }
        let p = NSColorPanel.shared
        setup(p); p.makeKeyAndOrderFront(nil)
        return true
    }
    /// What `NSApp.activate` is for the app. Quiet mode never does it.
    public static func activateApp() { if !on { NSApp.activate(ignoringOtherApps: true) } }
    /// Hands the front back to the app the person was in. Quiet mode never touches the active app.
    public static func deactivateApp() { if !on { NSApp.deactivate() } }

    /// The Dock icon is the app's activation policy (DockIcon.swift). Quiet mode records the policy and never sets it, so a run of the
    /// checks never puts an icon in the owner's Dock. The app starts as `.accessory`.
    public private(set) static var policy: NSApplication.ActivationPolicy = .accessory
    /// Returns false, and does nothing, when the policy is already `p`.
    @discardableResult static func setPolicy(_ p: NSApplication.ActivationPolicy) -> Bool {
        guard p != policy else { return false }
        policy = p
        if !on {
            NSApp.setActivationPolicy(p)
            if p == .regular { NSApp.applicationIconImage = DockIcon.image() }
        }
        return true
    }

    /// Everything that hands something to another app goes through these, so a run of the checks never opens a Finder window, System
    /// Settings, a browser or another app on the owner's screen. Quiet mode records what would have been opened and opens nothing.
    public private(set) static var wouldHaveOpened: [URL] = []
    public static func open(_ url: URL) { if on { wouldHaveOpened.append(url) } else { NSWorkspace.shared.open(url) } }
    public static func reveal(_ url: URL) { if on { wouldHaveOpened.append(url) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    /// Opens `folder` in `app`. Returns the error, or nil when macOS accepted it. Quiet mode accepts without opening.
    public static func open(_ folder: URL, in app: URL) async -> Error? {
        if on { wouldHaveOpened.append(folder); return nil }
        return await withCheckedContinuation { (c: CheckedContinuation<Error?, Never>) in
            let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
            NSWorkspace.shared.open([folder], withApplicationAt: app, configuration: cfg) { _, error in c.resume(returning: error) }
        }
    }
    /// The file panels (app picker, image picker, folder picker) block on a person. In quiet mode they answer "cancelled" at once.
    public static func runModal(_ p: NSOpenPanel) -> Bool { on ? false : p.runModal() == .OK }
    public static func resetOpened() { wouldHaveOpened = [] }
}

/// The Library window: a normal "Annote" window, 900 x 600 at least, that remembers its frame.
/// The title bar is transparent and draws no title, so the header holds only the sidebar toggle, the window buttons and search.
/// Follows the macOS theme (no appearance is set).
@MainActor
public final class LibraryWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    public let state: LibraryState
    /// The active project when the Library was last brought forward.
    private var lastActive: String
    /// True from `show()` until the window closes. It stays true while the window is hidden for a screenshot or minimized.
    private var windowOpen = false
    /// Left and Right on an open item. A LOCAL monitor sees only keys sent to Annote's own windows, so it can never touch a key meant for another app.
    private var arrowMonitor: Any?

    init(model: AppModel, recorder: HotkeyRecording? = nil, login: LoginItem? = nil) {
        // Opens on the project the user is saving into (designs/01 section 2.7), not on the grid of all projects.
        // This does not change which project is active (PRD 5.6): `libraryProject` is the Library's own choice.
        if model.libraryProject == nil, model.projects.contains(where: { $0.id == model.activeProject }) { model.libraryProject = model.activeProject }
        state = LibraryState(model: model, recorder: recorder, login: login)
        lastActive = model.activeProject
        let host = NSHostingController(rootView: LibraryView(state: state))
        let w = NSWindow(contentViewController: host)
        w.title = Words.Library.libraryTitle              // not drawn (titleVisibility), but Mission Control and VoiceOver still use it
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.toolbarStyle = .unified
        w.contentMinSize = NSSize(width: 900, height: 600)
        w.setContentSize(NSSize(width: 1180, height: 760))
        w.setFrameAutosaveName("AnnoteLibrary")        // remembers the frame. UNVERIFIED across launches: it needs a person to move and relaunch.
        w.isReleasedWhenClosed = false
        super.init(window: w)
        w.delegate = self
        // A screenshot started in the Library hides this window and shows it again on every outcome (PRD 5.16).
        state.hideWindow = { [weak w] in w?.orderOut(nil) }
        state.showWindow = { [weak self] in
            if QuietWindows.on { QuietWindows.apply(self?.window) } else { self?.window?.makeKeyAndOrderFront(nil) }
            QuietWindows.activateApp()
        }
        if !w.setFrameUsingName("AnnoteLibrary") { w.center() }
        // A rename gives the project a new id. Without this the next show() sees "another project was chosen" and moves the Library to it.
        model.onProjectRenamed { [weak self] old, new in if self?.lastActive == old { self?.lastActive = new } }
        // The switch in Settings takes effect at once, while the window is open.
        Wiring.follow({ [weak self] in self?.state.model.dockIcon ?? false }) { [weak self] _ in self?.dockSettingChanged() }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The Dock icon follows the window (DockIcon.swift). Returns true when the policy changed.
    @discardableResult private func applyDock() -> Bool {
        QuietWindows.setPolicy(DockIcon.policy(windowOpen: windowOpen, enabled: state.model.dockIcon))
    }
    /// ASSUMED: changing the policy of the running app can send its window behind others or leave the app inactive. So after a change the
    /// window is brought forward again. Not run here.
    private func dockSettingChanged() {
        guard windowOpen, applyDock() else { return }
        if QuietWindows.on { QuietWindows.apply(window) } else { window?.makeKeyAndOrderFront(nil) }
        QuietWindows.activateApp()
    }

    /// The recorder swallows every key while it listens, so it must not outlive the window or the user's attention.
    public func windowDidResignKey(_ notification: Notification) {
        state.commitAbout(); state.flushNote()
        if state.page == .settings { state.settings.editor.cancel() }
    }
    public func windowDidBecomeKey(_ notification: Notification) { if state.page == .settings { state.settings.opened() } }
    public func windowWillClose(_ notification: Notification) {
        state.commitAbout(); state.leaveSettings(); state.commitProjectName(); state.windowClosed()
        removeArrowMonitor()
        windowOpen = false; applyDock()
    }

    /// Installed when the window is shown and removed when it closes, so it does not depend on the order of become key and resign key.
    /// Whether this window is key is asked when the key arrives (`handleArrow`), so a key meant for another window is never taken.
    private func installArrowMonitor() {
        guard arrowMonitor == nil else { return }
        arrowMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let code = event.keyCode, flags = event.modifierFlags, chars = event.charactersIgnoringModifiers
            let handled = MainActor.assumeIsolated { self?.handleArrow(keyCode: code, flags: flags) == true || self?.handlePickKey(keyCode: code, flags: flags, characters: chars) == true }
            return handled ? nil : event
        }
    }
    private func removeArrowMonitor() { if let m = arrowMonitor { NSEvent.removeMonitor(m) }; arrowMonitor = nil }
    var arrowMonitorInstalled: Bool { arrowMonitor != nil }

    /// True when the keyboard is in something the arrows move a caret through: the note box while it is open, or a text field that has
    /// text in it. A field with nothing typed (the search field after a click) has no caret to move, and a leftover field editor that is
    /// no longer on screen has none either, so neither one takes the arrows from the item page. Pure given the responder, so it is checked.
    static func isTyping(responder: NSResponder?, noteOpen: Bool) -> Bool {
        if noteOpen { return true }
        guard let text = responder as? NSTextView, text.isEditable, text.window != nil, text.superview != nil else { return false }
        return !text.string.isEmpty
    }

    /// `isKey` is for AnnoteChecks only, which never makes a window key (that would take the keyboard from the owner). The app passes nothing.
    func handleArrow(keyCode: UInt16, flags: NSEvent.ModifierFlags, isKey: Bool? = nil) -> Bool {
        // With the picture editor open the arrows belong to its sliders, not to the strip.
        guard isKey ?? (window?.isKeyWindow == true), state.showsItemPage, state.editor == nil else { return false }
        let typing = Self.isTyping(responder: window?.firstResponder, noteOpen: state.noteEditingID != nil)
        guard let step = LibraryState.arrowStep(keyCode: keyCode, modifiers: flags, editing: typing) else { return false }
        state.openNeighbour(step)
        return true         // at either end too, so the arrow does not reach the sidebar
    }

    /// Cmd-A picks every item the Timeline shows, and Esc lets the picks go (owner, 2026-12-18). Only while this window is key, a project's Timeline is
    /// on screen (no item page, no editor, no other page) and no text box has the keyboard: in one, Cmd-A selects its text and Esc is its own.
    /// Esc is taken only when something is picked, so it stays free otherwise. `isKey` is for AnnoteChecks only, as in `handleArrow`.
    /// Select all is the key that TYPES "a", read from the event's characters and not its position: on an AZERTY keyboard the key in the ANSI "A"
    /// place types "q", so matching position took Cmd-Q for Select all and swallowed the Quit shortcut (found by a review, 2026-12-18). Esc is the
    /// same key everywhere, so it is matched by code.
    func handlePickKey(keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String? = nil, isKey: Bool? = nil) -> Bool {
        guard isKey ?? (window?.isKeyWindow == true), state.canPick, state.editor == nil, state.noteEditingID == nil, !state.noteFieldOpen else { return false }
        if let text = window?.firstResponder as? NSTextView, text.isEditable { return false }
        let mods = flags.intersection([.command, .option, .control, .shift])
        switch (keyCode, mods) {
        case _ where mods == [.command] && characters?.lowercased() == "a": state.selectAllShown(); return true
        case (53, []) where state.hasPicks: state.clearPicks(); return true  // Esc
        default: return false
        }
    }

    /// Handles Command-V / Edit -> Paste when the Library window is focused.
    @objc public func paste(_ sender: Any?) {
        Task { @MainActor in
            await state.pasteImageFromClipboard()
        }
    }

    /// Enables the Edit -> Paste menu item when looking at a project's timeline and not paused.
    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(paste(_:)) {
            return state.canPasteImage
        }
        return true
    }

    /// Brings the window forward on the Settings page. Called from the menu bar, the island's fix button and first run.
    public func showSettings() {
        show()
        state.showSettings()
    }

    /// Brings the window forward on one item's page. Called when a row in the island panel is clicked. The window is shown first, because
    /// `show()` reloads the items and may move to the project saves go to, and either of those would undo the selection.
    public func show(item id: Int) {
        show()
        state.show(item: id)
    }

    /// Brings the window forward. Called from the menu bar's "Open Library", on launch and on reopening.
    public func show() {
        state.model.reload()
        // The user picked another project in the island since the Library was last opened: show that one. The Library's own choice is
        // otherwise left alone (PRD 5.6), so a project looked at here is not undone by simply reopening the window.
        if state.model.activeProject != lastActive {
            lastActive = state.model.activeProject
            if state.model.projects.contains(where: { $0.id == lastActive }), state.model.libraryProject != lastActive { state.select(project: lastActive) }
        }
        state.loadAbout()
        installArrowMonitor()
        windowOpen = true; applyDock()      // before the window comes forward, so the app is already a regular app when it does
        // A click on the Dock icon lands here (applicationShouldHandleReopen). ASSUMED: makeKeyAndOrderFront alone does not restore a minimized window.
        if !QuietWindows.on, window?.isMiniaturized == true { window?.deminiaturize(nil) }
        showWindow(nil)
        window?.contentMinSize = NSSize(width: 900, height: 600)     // SwiftUI resets the minimum when the window first appears, so it is set again here
        if QuietWindows.on { QuietWindows.apply(window) } else { window?.makeKeyAndOrderFront(nil) }
        QuietWindows.activateApp()
    }
}
