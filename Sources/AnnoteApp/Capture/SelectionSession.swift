import AppKit
import AnnoteCore

/// What one selection did on this Mac. It carries no window titles and no pixels (AGENTS.md: never log screenshot content).
/// The owner reads it to settle the "Not verified" list in PRD section 12.
public struct SelectionFacts: Equatable, Sendable {
    public var screens = 0
    public var windowsListed = 0            // everything CGWindowListCopyWindowInfo returned at the start
    public var windowsChoosable = 0         // layer 0, big enough, not Annote's
    public var overlaysInList: Int?         // how many of our own overlay windows the window list showed, after about 0.25 s
    public var keyAfterShow: Bool?          // whether an overlay was the key window shortly after it was shown
    public var appActiveAfterShow: Bool?    // whether Annote was the active app by then, with no call to activate. PRD 12 asks for "no".
    public var activatedAsFallback = false  // true when no overlay was key, and Annote had to activate itself to get Esc
    public var gaveFocusBack: Bool?         // true when the user's app was the front app 0.25 s after the selection ended
    public var wasActiveAtStart = false
    public var appSwitches = 0              // times another app became active while the selection was up (it does not end it)
    public var spaceChanges = 0             // times the desktop changed while the selection was up (it does not end it)
    public var overlaysOnActiveSpace: Bool? // after the last Space change: whether every overlay was on the Space then showing
    public var escapeHotkey: Bool?          // whether Esc was registered as a global key for the length of the selection
    public var ended = ""
    public var seconds = 0.0
    public init() {}
}

/// One selection: overlays up, pointer events in, one choice out. Main actor only.
@MainActor final class SelectionSession {
    private(set) var facts = SelectionFacts()
    private(set) var overlayIDs: Set<UInt32> = []

    private var machine: SelectionMachine
    private(set) var panels: [(panel: OverlayPanel, view: OverlayView)] = []
    private var timer: Timer?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var continuation: CheckedContinuation<SelectionChoice, Never>?
    private var previous: NSRunningApplication?
    private var wasActive = false
    private var finished = false
    private var lastInput: Date
    /// The selection stays up until the person chooses (a window, a drag, a click on nothing) or presses Esc (owner, 2026-12-12).
    /// Switching app or desktop does not end it, and neither does time. The one exception is a safety net: if Esc has no route
    /// (the global key was refused and the overlay is not key) the selection ends after this long with no pointer input, because
    /// a full-screen overlay that cannot be dismissed would be worse than any missed screenshot. Clicks catching on the overlay is ASSUMED.
    static let idleLimit: TimeInterval = 60
    private let ownPID: Int32, started: Date
    private var primaryHeight: CGFloat
    private var screens: [NSScreen]
    private let clock: () -> Date
    /// Esc as a global key for the length of the selection, so it still works after the person switched app or desktop and the
    /// overlay is no longer key. Released in `finish`, so it never reaches the note card. Nil: the overlay's own key handling only.
    private let escape: HotkeyRegistrar?
    /// False for a hot corner right after typing: the overlay must not take the keyboard, so keys keep going to the user's app.
    private let takesKeyboard: Bool
    /// True once the user left on purpose (Command Tab, the Dock, a notification, another desktop). Focus is then theirs and is
    /// never given back. It stays true if they come back: the label of what they saw is then no longer the one from the start.
    private var userLeft = false
    /// The selection went on after the user left the app that was in front when it began. The app name and Figma link from then are stale.
    var leftFrontApp: Bool { userLeft }

    /// Nil when there is no screen to cover.
    init?(ownPID: Int32, takesKeyboard: Bool = true, screens: [NSScreen] = NSScreen.screens,
          escape: HotkeyRegistrar? = nil, clock: @escaping () -> Date = Date.init) {
        guard let primary = screens.first else { return nil }
        self.ownPID = ownPID; self.takesKeyboard = takesKeyboard; self.screens = screens; primaryHeight = primary.frame.height
        self.escape = escape; self.clock = clock; started = clock(); lastInput = started
        machine = SelectionMachine(windows: [], ownPID: ownPID, displays: CaptureDisplay.all(screens).map(\.frame))
    }

    /// Returns when the user has chosen, or left. The overlays are gone and focus is back by then.
    func run() async -> SelectionChoice {
        await withCheckedContinuation { c in
            continuation = c
            show()
        }
    }

    // MARK: show

    private func show() {
        let me = NSRunningApplication.current.processIdentifier
        previous = NSWorkspace.shared.frontmostApplication.flatMap { $0.processIdentifier == me ? nil : $0 }
        wasActive = NSApp.isActive
        facts.wasActiveAtStart = wasActive
        facts.screens = screens.count

        buildPanels()

        let list = WindowList.current()
        facts.windowsListed = list.count
        facts.windowsChoosable = list.filter { WindowSnap.topWindow(at: $0.frame.center, in: [$0], excludingPID: ownPID) != nil }.count
        machine.refresh(windows: list, pointer: currentPointer())

        let keyPanel = panels.first { $0.panel.frame.contains(NSEvent.mouseLocation) } ?? panels[0]
        if takesKeyboard && !QuietWindows.on {
            keyPanel.panel.makeKey()
            keyPanel.panel.makeFirstResponder(keyPanel.view)
        }
        render()

        // Esc as a global key, so it still cancels after the person switched app or desktop. Carbon needs no permission.
        // ASSUMED: plain Esc is accepted. If it is refused, the key window is the only route and the idle safety net applies.
        if let escape {
            facts.escapeHotkey = escape.register(Hotkey(keyCode: 53, modifiers: 0, key: "Esc"), handler: { [weak self] in self?.finish(.nothing, "esc") }) == nil
        } else { facts.escapeHotkey = false }

        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)   // .common so it still fires while a drag is tracked
        timer = t

        // Switching app (Command Tab, the Dock, Mission Control) or desktop does not end the selection. The overlays stay, the
        // window list is re-read so hover follows what is now on screen, and nothing takes the keyboard back.
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let app { self?.appActivated(pid: app.processIdentifier) }
        }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in self?.spaceChanged() }
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { [weak self] _ in self?.screensChanged() }

        if takesKeyboard && !QuietWindows.on { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.ensureKeyboard(keyPanel.panel) } }
    }

    /// One overlay per screen, ordered in without activating Annote. Sets the ids the capture and the machine leave out.
    private func buildPanels() {
        for s in screens {
            let panel = OverlayPanel(screen: s)
            let view = OverlayView(screenFrame: s.frame, primaryHeight: primaryHeight)
            view.session = self
            panel.contentView = view
            order(panel)
            panels.append((panel, view))
        }
        overlayIDs = Set(panels.compactMap { UInt32(exactly: $0.panel.windowNumber) })
        machine.ignoredIDs = overlayIDs
    }

    /// `orderFrontRegardless` does not activate Annote. Quiet mode (the checks) shows nothing and takes nothing.
    private func order(_ panel: OverlayPanel) {
        if QuietWindows.on { QuietWindows.apply(panel) } else { panel.orderFrontRegardless() }
    }

    // MARK: switching app, desktop or display. None of these ends the selection.

    /// Another app became active. The person left on purpose, so focus is theirs and is never given back. A button that was
    /// down is dropped (its mouse-up may never arrive), so hover follows the window list again.
    func appActivated(pid: Int32) {
        guard !finished, pid != ownPID else { return }
        userLeft = true
        facts.appSwitches += 1
        machine.cancelPress()
        tick()
    }

    /// The desktop changed. The overlays join every Space (`OverlayPanel`), so they should already be here. An overlay that is
    /// not on the active Space is brought forward. This never makes an overlay key and never activates Annote: that would take
    /// what the person types in the app they went to.
    func spaceChanged() {
        guard !finished else { return }
        userLeft = true
        facts.spaceChanges += 1
        machine.cancelPress()
        for p in panels where !p.panel.isOnActiveSpace { order(p.panel) }
        facts.overlaysOnActiveSpace = QuietWindows.on ? nil : panels.allSatisfy { $0.panel.isOnActiveSpace }
        tick()
    }

    /// A display came, went or moved. Same frames (a post that comes with a Space change): nothing to do. No screens (the displays
    /// are asleep): wait for the next post. Otherwise the overlays are rebuilt for the screens now present.
    func screensChanged() {
        guard !finished else { return }
        let now = NSScreen.screens
        guard !now.isEmpty, now.map(\.frame) != screens.map(\.frame) else { return }
        rebuildOverlays(now)
    }

    /// New overlay windows have new numbers, so `overlayIDs` is refreshed here: the capture leaves them out by number.
    func rebuildOverlays(_ now: [NSScreen]) {
        guard !finished, let primary = now.first else { return }
        for p in panels { p.panel.orderOut(nil); p.panel.contentView = nil; p.panel.close() }
        panels = []
        screens = now; primaryHeight = primary.frame.height
        machine.setDisplays(CaptureDisplay.all(now).map(\.frame))
        machine.cancelPress()
        facts.screens = now.count
        buildPanels()
        tick()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping (Notification) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { n in MainActor.assumeIsolated { body(n) } }
        observers.append((center, token))
    }

    /// ASSUMED: a non-activating panel can become key while another app stays active, so Esc reaches it and the user's window keeps
    /// its active look. If it cannot, Annote becomes the active app for the length of the selection so that Esc works.
    private func ensureKeyboard(_ panel: OverlayPanel) {
        guard !finished else { return }
        facts.keyAfterShow = panel.isKeyWindow
        facts.appActiveAfterShow = wasActive ? nil : NSApp.isActive
        if !panel.isKeyWindow {
            facts.activatedAsFallback = true
            NSApp.activate()
            panel.makeKey()
        }
    }

    func tick() {
        guard !finished else { return }
        if !machine.isPressed, !escapeHasRoute, clock().timeIntervalSince(lastInput) > Self.idleLimit { finish(.nothing, "idle"); return }
        let list = WindowList.current()
        if facts.overlaysInList == nil { facts.overlaysInList = list.filter { overlayIDs.contains($0.id) }.count }
        machine.refresh(windows: list, pointer: currentPointer())
        render()
    }

    /// Esc reaches the selection while the global key is registered or an overlay is the key window.
    private var escapeHasRoute: Bool { facts.escapeHotkey == true || panels.contains { $0.panel.isKeyWindow } }

    private func currentPointer() -> CGPoint { Quartz.fromCocoa(NSEvent.mouseLocation, primaryHeight: primaryHeight) }

    private func render() {
        let drag = machine.dragRect
        for p in panels { p.view.update(hover: machine.hover?.frame, drag: drag, text: drag.map(WindowSnap.sizeText)) }
    }

    // MARK: input, from OverlayView

    func mouseMoved(_ p: CGPoint) { lastInput = clock(); machine.move(to: p); render() }
    func mouseDown(_ p: CGPoint) { lastInput = clock(); machine.press(at: p); render() }
    func mouseDragged(_ p: CGPoint) { lastInput = clock(); machine.drag(to: p); render() }
    func mouseUp(_ p: CGPoint) {
        // A release with no press in progress (the press was dropped when the person switched app or desktop) is not a click on nothing.
        guard machine.isPressed else { return }
        let choice = machine.release(at: p)
        switch choice {
        case .window: finish(choice, "click on a window")
        case .area: finish(choice, "drag")
        case .nothing: finish(choice, "click on nothing")
        }
    }
    /// Esc only. While the selection is up it owns the keyboard, so every other key is swallowed without a beep and none is acted on.
    /// A global shortcut (the save hotkey) is not a key event of this window, so it is not affected.
    func keyDown(keyCode: UInt16) { if keyCode == 53 { finish(.nothing, "esc") } }

    // MARK: end

    private func finish(_ choice: SelectionChoice, _ why: String) {
        guard !finished else { return }
        finished = true
        escape?.unregister()            // first: Esc must not reach the note card or the capture step
        timer?.invalidate(); timer = nil
        observers.forEach { $0.center.removeObserver($0.token) }; observers = []
        facts.ended = why; facts.seconds = clock().timeIntervalSince(started)
        if ProcessInfo.processInfo.environment["ANNOTE_SELECTION_FACTS"] == "1" {
            FileHandle.standardError.write(Data((facts.report + "\n").utf8))
        }
        // The overlays stay ordered in, empty and deaf to the mouse, until `dispose()`. The capture excludes them by window
        // number, which needs them to still exist when the shareable content is listed.
        // Alpha 0 as well, so that if the exclusion ever failed the overlay still draws nothing into the shot.
        for p in panels { p.view.update(hover: nil, drag: nil, text: nil); p.panel.ignoresMouseEvents = true; p.panel.alphaValue = 0 }
        continuation?.resume(returning: choice); continuation = nil
    }

    /// Closes the overlays. The caller does this after the capture, or at once when nothing is captured.
    /// Then focus goes back, which has to wait until the key window is gone.
    func dispose() {
        for p in panels { p.panel.orderOut(nil); p.panel.contentView = nil; p.panel.close() }
        panels = []
        restoreFocus()
    }

    /// Gives the front place back to the app the user was in, if it was lost. Measured with a bare executable: making a
    /// non-activating panel key set `NSApp.isActive` but left the user's app frontmost in `NSWorkspace`, and closing the panel made
    /// Annote inactive again. So this normally does nothing. When Annote was already active at the start (the user was in the
    /// Library), nothing was taken and nothing is given back.
    /// ASSUMED: `yieldActivation` then `activate(from:)` is accepted by macOS 14 and later. `gaveFocusBack` records what happened.
    private func restoreFocus() {
        // Never when the user left on purpose, and never when the keyboard was not taken (nothing was lost, so nothing to give back).
        guard !QuietWindows.on, !userLeft, takesKeyboard, !wasActive, let prev = previous, !prev.isTerminated else { return }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != prev.processIdentifier {
            NSApp.yieldActivation(to: prev)
            if !prev.activate(from: NSRunningApplication.current, options: []) { _ = prev.activate(options: []) }
        }
        let want = prev.processIdentifier
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.facts.gaveFocusBack = NSWorkspace.shared.frontmostApplication?.processIdentifier == want
        }
    }
}

extension SelectionFacts {
    /// What the owner reads to settle PRD section 12 for the screenshot. Counts and yes or no only: no titles, no pixels.
    public var report: String {
        func yn(_ b: Bool?) -> String { b.map { $0 ? "yes" : "no" } ?? "not measured" }
        return [
            "Screenshot selection (last run)",
            "  screens covered \(screens)",
            "  windows listed \(windowsListed), choosable \(windowsChoosable)",
            "  overlay windows seen in the system window list \(overlaysInList.map(String.init) ?? "not measured")",
            "  overlay was the key window \(yn(keyAfterShow))",
            "  Annote counted as the active app while selecting \(wasActiveAtStart ? "already was" : yn(appActiveAfterShow))",
            "  had to activate Annote to get Esc \(yn(activatedAsFallback))",
            "  Esc registered as a global key \(yn(escapeHotkey))",
            "  app switches \(appSwitches), desktop changes \(spaceChanges)",
            "  overlays on the active desktop after the last change \(yn(overlaysOnActiveSpace))",
            "  your app was front again after \(yn(gaveFocusBack))",
            "  ended by \(ended.isEmpty ? "not yet" : ended) after \(String(format: "%.1f", seconds)) s",
        ].joined(separator: "\n")
    }
}

extension CGRect { var center: CGPoint { CGPoint(x: midX, y: midY) } }
