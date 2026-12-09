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
    private var lastInput = Date()
    /// A way out that needs no click and no key. The overlay catching clicks and Esc are both ASSUMED, and a full-screen overlay
    /// that cannot be dismissed would be worse than any missed screenshot.
    private static let idleLimit: TimeInterval = 60
    private let ownPID: Int32, primaryHeight: CGFloat, screens: [NSScreen], started = Date()
    /// False for a hot corner right after typing: the overlay must not take the keyboard, so keys keep going to the user's app.
    private let takesKeyboard: Bool
    /// True when the user left on purpose (Command Tab, the Dock, a notification). Focus is then theirs and is never given back.
    private var userLeft = false

    /// Nil when there is no screen to cover.
    init?(ownPID: Int32, takesKeyboard: Bool = true, screens: [NSScreen] = NSScreen.screens) {
        guard let primary = screens.first else { return nil }
        self.ownPID = ownPID; self.takesKeyboard = takesKeyboard; self.screens = screens; primaryHeight = primary.frame.height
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

        for s in screens {
            let panel = OverlayPanel(screen: s)
            let view = OverlayView(screenFrame: s.frame, primaryHeight: primaryHeight)
            view.session = self
            panel.contentView = view
            panel.orderFrontRegardless()        // does not activate Annote
            panels.append((panel, view))
        }
        overlayIDs = Set(panels.compactMap { UInt32(exactly: $0.panel.windowNumber) })
        machine.ignoredIDs = overlayIDs

        let list = WindowList.current()
        facts.windowsListed = list.count
        facts.windowsChoosable = list.filter { WindowSnap.topWindow(at: $0.frame.center, in: [$0], excludingPID: ownPID) != nil }.count
        machine.refresh(windows: list, pointer: currentPointer())

        let keyPanel = panels.first { $0.panel.frame.contains(NSEvent.mouseLocation) } ?? panels[0]
        if takesKeyboard {
            keyPanel.panel.makeKey()
            keyPanel.panel.makeFirstResponder(keyPanel.view)
        }
        render()

        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)   // .common so it still fires while a drag is tracked
        timer = t

        // If the user switches app (Command Tab, the Dock), the overlay is no longer key and Esc would not reach it. Leave instead.
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let self, let app, app.processIdentifier != self.ownPID { self.userLeft = true; self.finish(.nothing, "app switched") }
        }
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { [weak self] _ in self?.finish(.nothing, "screens changed") }

        if takesKeyboard { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.ensureKeyboard(keyPanel.panel) } }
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

    private func tick() {
        guard !finished else { return }
        if !machine.isPressed, Date().timeIntervalSince(lastInput) > Self.idleLimit { finish(.nothing, "idle"); return }
        let list = WindowList.current()
        if facts.overlaysInList == nil { facts.overlaysInList = list.filter { overlayIDs.contains($0.id) }.count }
        machine.refresh(windows: list, pointer: currentPointer())
        render()
    }

    private func currentPointer() -> CGPoint { Quartz.fromCocoa(NSEvent.mouseLocation, primaryHeight: primaryHeight) }

    private func render() {
        let drag = machine.dragRect
        for p in panels { p.view.update(hover: machine.hover?.frame, drag: drag, text: drag.map(WindowSnap.sizeText)) }
    }

    // MARK: input, from OverlayView

    func mouseMoved(_ p: CGPoint) { lastInput = Date(); machine.move(to: p); render() }
    func mouseDown(_ p: CGPoint) { lastInput = Date(); machine.press(at: p); render() }
    func mouseDragged(_ p: CGPoint) { lastInput = Date(); machine.drag(to: p); render() }
    func mouseUp(_ p: CGPoint) {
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
        timer?.invalidate(); timer = nil
        observers.forEach { $0.center.removeObserver($0.token) }; observers = []
        facts.ended = why; facts.seconds = Date().timeIntervalSince(started)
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
        guard !userLeft, takesKeyboard, !wasActive, let prev = previous, !prev.isTerminated else { return }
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
            "  your app was front again after \(yn(gaveFocusBack))",
            "  ended by \(ended.isEmpty ? "not yet" : ended) after \(String(format: "%.1f", seconds)) s",
        ].joined(separator: "\n")
    }
}

extension CGRect { var center: CGPoint { CGPoint(x: midX, y: midY) } }
