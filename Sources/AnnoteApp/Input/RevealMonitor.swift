import AppKit
import AnnoteCore

/// Shows the hidden island (autohide, owner 2026-12-12). On a screen with no notch the resting island is not drawn. The pointer resting
/// in a thin zone at the top middle for `NoteRules.revealDwell` shows it, and the pointer staying out of the island's area for
/// `NoteRules.revealHideDelay` hides it again. Like the hot corner there is NO window over the zone: it watches the pointer, so it can
/// never cover or catch a click meant for a menu bar item.
///
/// Rules:
/// - `zone == nil` installs nothing. That is the case when autohide is off, the screen has a notch, or gestures are off (`AppModel.watchesReveal`).
/// - Nothing reveals while a mouse button is held. A zone entered with a button held (dragging a window or file up to the menu bar)
///   stays spent until the pointer leaves, so letting go inside it does not reveal.
/// - One entry reveals at most once. After a hide, the pointer has to leave the zone and come back.
/// - A card closing under a resting pointer hides the island and does not reveal it again until the pointer has left the zone.
/// - Hiding looks again when its timer ends: a pointer that came back, or sits on the island without an event reaching us, keeps it.
///
/// ASSUMED, not run here: like the hot corner, a global `.mouseMoved` monitor receives events without extra permission, also over
/// full-screen apps. The numbers (zone 80 x 4, dwell 0.3 s, hide 0.6 s) are guesses to be felt on a real screen.
@MainActor public final class RevealMonitor {
    /// Cocoa coordinates, from `RevealGeometry.zone`.
    public var zone: CGRect? {
        didSet {
            guard zone != oldValue else { return }
            if zone == nil { reset(); removeMonitors() } else { installMonitors() }
        }
    }
    /// The live island and the margin around it, read when the hide timer ends and on every move while shown.
    public var keepRect: () -> CGRect = { .null }
    /// The model's `islandRevealed`, so the model stays the one source of truth.
    public var revealed: () -> Bool = { false }
    public var onReveal: () -> Void = {}
    public var onHide: () -> Void = {}
    /// True when the system accepted the global monitor. Events arriving is a separate fact that this cannot tell.
    public var isWatching: Bool { globalMonitor != nil }

    private enum Phase { case away, dwelling, spent }
    private static let dwellKey = "reveal-dwell", hideKey = "reveal-hide"
    private var phase = Phase.away
    private var hidePending = false

    private let scheduler: Scheduler
    /// Where the pointer is (Cocoa) and whether a button is down. Replaced in checks.
    private let sampler: () -> (point: CGPoint, buttonHeld: Bool)
    private var globalMonitor: Any?, localMonitor: Any?

    public convenience init() {
        self.init(scheduler: TimerScheduler(), sampler: { (NSEvent.mouseLocation, NSEvent.pressedMouseButtons != 0) })
    }
    public init(scheduler: Scheduler, sampler: @escaping () -> (point: CGPoint, buttonHeld: Bool)) {
        self.scheduler = scheduler; self.sampler = sampler
    }

    deinit {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
    }

    // MARK: Monitors

    private func installMonitors() {
        guard globalMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                           .leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in onMain { self?.sample() } }
        // Events inside Annote's own windows (the shown island) do not reach the global monitor.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] e in onMain { self?.sample() }; return e }
    }

    private func removeMonitors() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil; localMonitor = nil
    }

    private func reset() {
        phase = .away; hidePending = false
        scheduler.cancel(Self.dwellKey); scheduler.cancel(Self.hideKey)
    }

    // MARK: The rule

    /// Called on every pointer event while a zone is set.
    public func sample() {
        guard let zone else { return }
        let s = sampler()
        if revealed() {
            scheduler.cancel(Self.dwellKey)
            // While shown nothing starts a new reveal. If the pointer is outside the zone it counts as away, so coming back reveals again.
            phase = zone.contains(s.point) ? .spent : .away
            if keepRect().contains(s.point) { scheduler.cancel(Self.hideKey); hidePending = false }
            else if !hidePending { hidePending = true; scheduler.after(NoteRules.revealHideDelay, Self.hideKey) { [weak self] in self?.hideTimerEnded() } }
            return
        }
        scheduler.cancel(Self.hideKey); hidePending = false
        guard zone.contains(s.point) else { phase = .away; scheduler.cancel(Self.dwellKey); return }
        if s.buttonHeld { phase = .spent; scheduler.cancel(Self.dwellKey); return }
        guard phase == .away else { return }
        phase = .dwelling
        scheduler.after(NoteRules.revealDwell, Self.dwellKey) { [weak self] in self?.dwellEnded() }
    }

    private func dwellEnded() {
        guard phase == .dwelling, let zone, !revealed() else { return }
        let s = sampler()       // look again: the pointer may have left, or a button gone down, with no event reaching us
        guard zone.contains(s.point) else { phase = .away; return }
        guard !s.buttonHeld else { phase = .spent; return }
        phase = .spent
        onReveal()
    }

    private func hideTimerEnded() {
        hidePending = false
        guard let zone, revealed() else { return }
        let s = sampler()
        guard !keepRect().contains(s.point) else { return }      // came back, or rests on it: keep it
        phase = zone.contains(s.point) ? .spent : .away
        onHide()
    }
}
