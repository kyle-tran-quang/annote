import AppKit
import SwiftUI
import AnnoteCore

/// When the island may take the keyboard. One pure rule so it can be checked without a window server.
/// The card takes it only when AppModel says so (a hotkey save, or a click on the note after a corner save).
/// The panel takes it only after the user clicked.
enum KeyRule {
    static func allowsKey(view: IslandView, cardHasKeyboard: Bool, userClicked: Bool) -> Bool {
        switch view {
        case .card: return cardHasKeyboard
        case .panel: return userClicked
        default: return false
        }
    }
}

/// A borderless, non-activating panel. It never makes Annote the active app.
///
/// UNVERIFIED (could not run a window server here): that a non-activating panel which becomes key through
/// `makeKeyAndOrderFront` receives typing while the user's app stays active, and that the user's app gets its caret back on close.
final class IslandPanel: NSPanel {
    /// Set by the controller from `KeyRule`. `canBecomeKey` reads it, so the panel is never key at any other time.
    var allowsKey = false
    /// A click landed in the panel while it is not key. The controller decides whether that click may take the keyboard.
    var onClickWhileNotKey: (() -> Void)?

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 185, height: 32),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        // One above .statusBar (25). Menu bar extras are windows at .statusBar, and at an equal level the order between them is not
        // fixed. +1 makes the open states draw over them. Real menus (pop-up level) still draw over the island, which is right.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false          // NSPanel hides when the app is inactive by default. Annote is never active.
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        appearance = NSAppearance(named: .darkAqua)
    }

    /// A borderless window is pushed below the menu bar by default. The notch states must sit in the menu bar band.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow { onClickWhileNotKey?() }
        super.sendEvent(event)
    }
}

/// The panel's content view. It clips, and it holds the hosting view at ONE fixed size pinned to its top centre.
///
/// Why: the model changes first and the controller resizes the window a turn later. If the hosting view followed the window, SwiftUI
/// laid out a large box inside a still-small host for the first frames and centred it, so the island grew from the middle of the
/// window and its top edge rose (measured on the real panel). With a fixed host the layout never depends on the window size. The
/// window only decides how much of the host shows, and the black shape alone moves, always from the top edge down.
final class IslandClipView: NSView {
    var hostSize = CGSize(width: 560, height: 520) { didSet { if hostSize != oldValue { needsLayout = true } } }
    let host: NSView

    init(host: NSView) {
        self.host = host
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        autoresizesSubviews = false
        addSubview(host)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        host.frame = NSRect(x: (bounds.width - hostSize.width) / 2, y: bounds.height - hostSize.height, width: hostSize.width, height: hostSize.height)
    }
    override func resizeSubviews(withOldSize oldSize: NSSize) { needsLayout = true }
}

/// Reports the pointer entering and leaving even though the app is inactive (`.activeAlways`), and takes the first click.
final class IslandHostingView: NSHostingView<IslandRootView> {
    var onEnter: () -> Void = {}
    var onExit: () -> Void = {}
    private var area: NSTrackingArea?

    override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets() }    // the notch band is handled by IslandStyle.topInset
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a); area = a
    }
    // Both call super. SwiftUI puts its own hover tracking area on this same view and names the view as its owner (read from a probe: one
    // `mouseEntered|mouseMoved|activeAlways|inVisibleRect` area, owner NSHostingView). AppKit sends the area's enter and exit here, so an
    // override that stops at `onEnter()` keeps them from `onHover`, and no island button gets a hover state.
    // UNVERIFIED: that this is what stopped the hover. A probe could not make `onHover` fire offscreen, even on a plain hosting view,
    // so only a pointer over build/Annote.app can show it.
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); onEnter() }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); onExit() }
}

/// When a window of Annote's own taking the keyboard, or a click in one, counts as clicking away from the island (owner, 2026-12-12: with the
/// island open, clicking the Library left it on screen and Esc did nothing). The click-away monitor is global, and a global monitor sees only
/// events sent to other apps, never to Annote's own windows, so a click on the Library never reached it. Pure, so it can be checked.
/// `isTitled` leaves out the island itself, the borderless capture overlays and pop-up menus, none of which are windows a person moved to.
enum ClickAwayRule {
    static func closes(view: IslandView, isIsland: Bool, isTitled: Bool) -> Bool { !isIsland && isTitled && (view == .card || view == .panel) }
}

/// What a key means to the island. Used only by a LOCAL key monitor that exists while the island has the keyboard
/// (local monitors only see events sent to Annote's own windows, never keys meant for the user's app).
/// Every key not listed here passes through untouched (AGENTS.md: never intercept anything else).
enum KeyAction: Equatable { case skipCard, saveAndCopyCard, closePanel, cancelEdit, cancelNaming, passThrough }

enum KeyRouter {
    static let escape: UInt16 = 53, returnKey: UInt16 = 36, keypadEnter: UInt16 = 76

    /// `naming` is the project name field in the header (owner, 2026-12-17). Esc then closes that field and nothing else, so it never
    /// skips the card or closes the panel with a half-typed name in it.
    static func action(keyCode: UInt16, flags: NSEvent.ModifierFlags, view: IslandView, editing: Bool, composing: Bool, naming: Bool = false) -> KeyAction {
        let mods = flags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        if naming, keyCode == escape, mods.isEmpty, !composing, view == .card || view == .panel { return .cancelNaming }
        switch (keyCode, view) {
        case (escape, .card) where mods.isEmpty && !composing: return .skipCard
        case (escape, .panel) where mods.isEmpty && !composing: return editing ? .cancelEdit : .closePanel
        case (returnKey, .card), (keypadEnter, .card): return mods == .command ? .saveAndCopyCard : .passThrough
        default: return .passThrough
        }
    }
}
