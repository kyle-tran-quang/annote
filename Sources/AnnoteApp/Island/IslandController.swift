import AppKit
import SwiftUI
import Observation
import AnnoteCore

/// Owns the panel and the hosting view, and keeps both in step with `AppModel`.
///
/// What it does: picks notch or island per screen, sizes and places the panel, animates size changes, and decides when the panel may
/// take the keyboard. What it never does: activate Annote, poll anything, or listen to a key while another app has the keyboard.
///
/// UNVERIFIED here (no window server session to drive, no way to post key events or move the pointer): the real notch overlap,
/// the keyboard hand-off both ways, hover tracking, and how the animation feels. See the report.
@MainActor
public final class IslandController {
    private let model: AppModel
    let env = IslandEnvironment()
    let panel = IslandPanel()                         // internal, so a throwaway check can read it
    let host: IslandHostingView                       // internal, so a throwaway check can snapshot the real view
    private let clip: IslandClipView

    /// The user clicked in the panel (or on the notch to open it). Only then may the panel take the keyboard. Reset when it closes.
    private var userClicked = false
    private var shrinkWork: DispatchWorkItem?
    private var globalClick: Any?
    private var localKeys: Any?
    private var observers: [NSObjectProtocol] = []
    private var started = false

    // MARK: what the rest of the app plugs in

    /// Voice is built elsewhere. These two are plain inputs to the note card's microphone button.
    public var micState: MicState = .idle { didSet { env.micState = micState } }
    public var onMic: () -> Void = {} { didSet { env.onMic = onMic } }
    /// The error's fix button ("Open Settings"). "Open System Settings" is handled here.
    public var openSettings: () -> Void = {}
    /// The panel's "Open Annote" button. The panel closes first, so it is not left open behind the window that comes forward.
    public var openLibrary: () -> Void = {}
    /// A row in the panel. The panel closes first, as for "Open Annote", then the Library comes forward on that item.
    public var openItem: (Int) -> Void = { _ in }
    /// Dictation for the panel's note fields. Set by the wiring, like `onMic`.
    var panelMic: PanelMic? { didSet { env.panelMic = panelMic } }

    public init(model: AppModel) {
        self.model = model
        host = IslandHostingView(rootView: IslandRootView(model: model, env: env))
        host.sizingOptions = []                       // the controller sizes the panel. The content must not.
        host.onEnter = { [weak model] in model?.pointerEntered() }
        host.onExit = { [weak model] in model?.pointerLeft() }
        clip = IslandClipView(host: host)
        panel.contentView = clip
        panel.onClickWhileNotKey = { [weak self] in self?.panelClicked() }
        env.openFromClick = { [weak self] in self?.openFromClick() }
        env.fix = { [weak self] in self?.fix($0) }
        env.openLibrary = { [weak self] in self?.openLibraryFromPanel() }
        env.openItem = { [weak self] in self?.openItemFromPanel($0) }
    }

    public func start() {
        guard !started else { return }
        started = true
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply(animated: false) }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply(animated: false) }
        })
        // Key window changes decide when the local key monitor exists.
        observers.append(nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.installKeyMonitor() }
        })
        observers.append(nc.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.removeKeyMonitor() }
        })
        apply(animated: false)
        panel.orderFrontRegardless()                  // never makeKey, never activate
        observe()
    }

    public func stop() {
        removeKeyMonitor(); removeGlobalClick()
        observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []; started = false
        panel.orderOut(nil)
    }

    // MARK: observing the model

    /// `onChange` fires once, before the change lands. So the work runs in a task, after the change, and re-arms the tracking.
    private func observe() {
        withObservationTracking {
            _ = model.view; _ = model.cardHasKeyboard; _ = model.display
            _ = IslandLayout.input(model)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.apply(animated: true); self?.observe() }
        }
    }

    // MARK: apply

    private var screen: NSScreen? { NSScreen.screens.first ?? NSScreen.main }     // the first screen is the one with the menu bar

    private func currentStyle() -> IslandStyle {
        guard let s = screen else { return .fallback }
        return IslandStyle.make(display: model.display, safeTop: s.safeAreaInsets.top, screenWidth: s.frame.width,
                                auxLeft: s.auxiliaryTopLeftArea?.width ?? 0, auxRight: s.auxiliaryTopRightArea?.width ?? 0)
    }

    private func apply(animated: Bool) {
        guard started else { return }
        let style = currentStyle()
        env.style = style
        clip.hostSize = IslandLayout.hostSize(style)
        env.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        env.micState = micState; env.onMic = onMic

        if model.view != .panel { userClicked = false }
        place(style: style, animated: animated && !env.reduceMotion)
        updateKeyboard()
        updateClickAway()
    }

    /// The window is made large enough for the new state at once, and the SwiftUI shape animates inside it. When the state gets
    /// smaller the window shrinks after the animation, so the shape is never clipped while it moves.
    private func place(style: IslandStyle, animated: Bool) {
        guard let s = screen else { return }
        let target = IslandLayout.frame(size: IslandLayout.size(model, style), screen: s.frame, style: style)
        shrinkWork?.cancel()
        let current = panel.frame
        let union = IslandLayout.frame(size: CGSize(width: max(current.width, target.width), height: max(current.height, target.height)), screen: s.frame, style: style)
        if !animated || current.isEmpty { panel.setFrame(target, display: true); return }
        if union != current { panel.setFrame(union, display: true) }
        if union != target {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.panel.setFrame(target, display: true) }
            }
            shrinkWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + IslandMotion.shrinkDelay, execute: work)
        }
    }

    // MARK: keyboard

    /// The one place that decides who has the keyboard.
    /// To take it: `canBecomeKey` is switched on, then `makeKeyAndOrderFront`. On a `.nonactivatingPanel` that makes the panel the key
    /// window without making Annote the active app (UNVERIFIED on this Mac). `NSApp.activate` is never called.
    /// To give it back: `canBecomeKey` is switched off and the panel is cycled out and in without activating, so the window server
    /// has to pick the previous app's window as key again (UNVERIFIED that the caret returns).
    private func updateKeyboard() {
        let wants = KeyRule.allowsKey(view: model.view, cardHasKeyboard: model.cardHasKeyboard, userClicked: userClicked)
        panel.allowsKey = wants
        if wants {
            if !panel.isKeyWindow { panel.makeKeyAndOrderFront(nil) }
        } else if panel.isKeyWindow {
            handBackKeyboard()
        }
    }

    private func handBackKeyboard() {
        panel.makeFirstResponder(nil)
        panel.resignKey()                              // step 1, as the brief asks. UNVERIFIED that it alone moves the key window.
        if panel.isKeyWindow {
            // Step 2, only if step 1 was not enough. The key window leaves the screen, so the window server picks the previous app's.
            // It is ordered back at once and is never key again (canBecomeKey is false now). Annote is never activated.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    private func openLibraryFromPanel() {
        model.closePanel(keepText: true)                // a half-typed note is kept, as for any click away
        openLibrary()
    }

    private func openItemFromPanel(_ id: Int) {
        model.closePanel(keepText: true)                // what was typed or dictated is kept, as for any click away
        openItem(id)
    }

    private func panelClicked() {
        guard model.view == .panel, !userClicked else { return }
        userClicked = true
        updateKeyboard()
    }

    /// For a click that is not on the island (the menu bar item "Open Annote"). A click is what lets the panel take the keyboard.
    public func openPanelFromClick() { openFromClick() }

    private func openFromClick() {
        userClicked = true                             // set first: the click is what lets the panel take the keyboard
        model.openPanel()
        apply(animated: true)                          // the view may not have changed (panel already open), so the observer would not fire
    }

    // MARK: keys (only while the panel is the key window)

    /// A LOCAL monitor sees only keys sent to Annote's own windows, so it can never touch a key meant for the user's app.
    /// It exists only while the panel is key. It swallows Esc and Command-Return and nothing else.
    private func installKeyMonitor() {
        guard localKeys == nil else { return }
        localKeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Local monitors run on the main thread. Only plain values cross the isolation hop, not the NSEvent.
            let code = event.keyCode, flags = event.modifierFlags
            let swallow = MainActor.assumeIsolated { self?.handle(keyCode: code, flags: flags) ?? false }
            return swallow ? nil : event
        }
    }
    private func removeKeyMonitor() {
        if let m = localKeys { NSEvent.removeMonitor(m) }
        localKeys = nil
    }
    /// True when the key was ours and must not reach the field.
    private func handle(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        guard panel.isKeyWindow else { return false }
        let composing = (panel.firstResponder as? NSTextView)?.hasMarkedText() ?? false
        switch KeyRouter.action(keyCode: keyCode, flags: flags, view: model.view, editing: model.editingID != nil, composing: composing) {
        case .skipCard: model.closeCard(.skip); return true
        case .saveAndCopyCard: model.closeCard(.save, copy: true); return true
        case .closePanel: model.closePanel(keepText: false); return true
        case .cancelEdit: model.editingID = nil; model.editDraft = ""; return true
        case .passThrough: return false
        }
    }

    // MARK: click away

    /// Clicking back into the user's app saves what is typed and closes (AGENTS.md). A global monitor sees mouse clicks that go to
    /// other apps. UNVERIFIED: that it needs no extra permission for mouse clicks. It exists only while the card or panel is open.
    private func updateClickAway() {
        let open = model.view == .card || model.view == .panel
        if open, globalClick == nil {
            globalClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                Task { @MainActor [weak self] in self?.clickedAway() }
            }
        } else if !open { removeGlobalClick() }
    }
    private func removeGlobalClick() {
        if let m = globalClick { NSEvent.removeMonitor(m) }
        globalClick = nil
    }
    private func clickedAway() {
        switch model.view {
        case .card: model.closeCard(.save)
        case .panel: model.closePanel(keepText: true)
        default: break
        }
    }

    // MARK: error fix button

    private func fix(_ e: IslandError) {
        switch e {
        case .screenOff:
            // The Screen Recording pane. UNVERIFIED that this URL still opens that pane on the newest macOS.
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { QuietWindows.open(url) }
        case .hotkeyLost: openSettings()
        default: break
        }
    }
}
