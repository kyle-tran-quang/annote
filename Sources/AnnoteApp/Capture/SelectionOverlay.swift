import AppKit
import AnnoteCore

/// One per screen. Borderless, transparent, above the menu bar, and able to become key without making Annote the active app.
///
/// Level `.statusBar` (25) sits above normal windows (0), floating panels (3) and the menu bar (24), so a drag can start in the
/// menu bar. It sits below pop-up menus (101) and the screen saver (1000), which are not ours to cover. `nonactivatingPanel`
/// has to be in the style mask at init: the window server reads it then. ASSUMED: it lets the panel take Esc while the
/// user's app stays active. If it does not, the session activates Annote as a fallback and says so in `SelectionFacts`.
///
/// The selection has to survive the person switching app or desktop (owner, 2026-12-12), so the overlay is on every Space
/// (`canJoinAllSpaces`), over full-screen apps (`fullScreenAuxiliary`) and left alone by Mission Control (`stationary`, as the
/// island does). It is not `transient` (that ignores Mission Control) and not `moveToActiveSpace` (exclusive with `canJoinAllSpaces`).
/// ASSUMED, not observed: these keep it on screen across a Space switch. `SelectionFacts.overlaysOnActiveSpace` records it.
final class OverlayPanel: NSPanel {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Fully clear pixels let mouse events fall through to the window below. A fill that is nearly clear but not clear
        // makes the overlay catch them. ASSUMED: alpha 0.01 is above the window server's threshold on this macOS.
        isOpaque = false; backgroundColor = NSColor(white: 0, alpha: SelectionArtwork.catchAlpha); hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false          // NSPanel hides when its app is not active by default. This one must stay.
        becomesKeyOnlyIfNeeded = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// Borderless windows can be pushed down below the menu bar. This one is meant to cover it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class OverlayView: NSView {
    weak var session: SelectionSession?
    let screenFrame: CGRect, primaryHeight: CGFloat
    private(set) var layout = SelectionArtwork.Layout()

    init(screenFrame: CGRect, primaryHeight: CGFloat) {
        self.screenFrame = screenFrame; self.primaryHeight = primaryHeight
        super.init(frame: CGRect(origin: .zero, size: screenFrame.size))
    }
    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var isOpaque: Bool { false }

    /// Quartz rects (points, top left origin, whole desktop) into this view.
    func local(_ quartz: CGRect) -> CGRect {
        Quartz.toCocoa(quartz, primaryHeight: primaryHeight).offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY)
    }

    func update(hover: CGRect?, drag: CGRect?, text: String?) {
        let next = SelectionArtwork.layout(hover: hover.map(local), drag: drag.map(local), text: text, in: bounds)
        guard next != layout else { return }
        let dirty = layout.extent.union(next.extent)
        layout = next
        if dirty.isNull { return }
        setNeedsDisplay(dirty.intersection(bounds))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clip(to: dirtyRect)
        SelectionArtwork.draw(in: ctx, layout: layout, reset: dirtyRect)
    }

    // The pointer. Global points come from the window, so a drag that leaves this screen still reports where it is.
    private func quartz(_ e: NSEvent) -> CGPoint? {
        guard let w = e.window else { return nil }
        return Quartz.fromCocoa(w.convertPoint(toScreen: e.locationInWindow), primaryHeight: primaryHeight)
    }
    // ASSUMED: an app that is not active can still set the cursor. If it cannot, the arrow stays and nothing else breaks.
    override func mouseMoved(with e: NSEvent) { NSCursor.crosshair.set(); if let p = quartz(e) { session?.mouseMoved(p) } }
    override func mouseDown(with e: NSEvent) { NSCursor.crosshair.set(); if let p = quartz(e) { session?.mouseDown(p) } }
    override func mouseDragged(with e: NSEvent) { NSCursor.crosshair.set(); if let p = quartz(e) { session?.mouseDragged(p) } }
    override func mouseUp(with e: NSEvent) { if let p = quartz(e) { session?.mouseUp(p) } }
    // Other buttons do nothing. They are swallowed so a right click cannot reach the window under the overlay.
    override func rightMouseDown(with e: NSEvent) {}
    override func rightMouseUp(with e: NSEvent) {}
    override func otherMouseDown(with e: NSEvent) {}
    override func otherMouseUp(with e: NSEvent) {}
    /// Esc ends the selection. Any other key reaches this method too (unhandled Command combinations do), and is ignored.
    override func keyDown(with e: NSEvent) { session?.keyDown(keyCode: e.keyCode) }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
        super.updateTrackingAreas()
    }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
}
