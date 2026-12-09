import AppKit
import AnnoteCore

/// Runs `body` on the main actor. Monitor callbacks arrive on the main thread, so this is normally a direct call.
/// If one ever arrives elsewhere, the work is moved to the main queue instead of crashing.
private func onMain(_ body: @escaping @MainActor () -> Void) {
    if Thread.isMainThread { MainActor.assumeIsolated(body) }
    else { DispatchQueue.main.async { MainActor.assumeIsolated(body) } }
}

/// Detects the one hot corner the user chose. macOS has no API for a third-party app to register a corner action, so this watches the pointer.
/// There is no window over the corner, so nothing here can cover the Apple menu or anything else.
///
/// Rules (AGENTS.md "Hot corner"):
/// - Only the corner in `corner` is watched. With `corner == nil` no monitor is installed at all.
/// - The pointer must stay in the corner for `NoteRules.cornerDwell` (0.4 s).
/// - Nothing fires while a mouse button is held, and a corner entered with a button held (dragging a file or window in)
///   stays spent until the pointer leaves, so letting go inside the corner does not fire.
/// - After a fire, entering the corner again within `NoteRules.cornerCooldown` (1.5 s) does nothing. The pointer has to leave
///   and come back once the cooldown is over. One entry fires at most once.
///
/// ASSUMED, not run here: a global `.mouseMoved` monitor receives events without Accessibility or Input Monitoring permission
/// (mouse events do not need it, key events do), also over full-screen apps and on every display.
@MainActor public final class HotCornerMonitor {
    public var corner: Corner? {
        didSet {
            guard corner != oldValue else { return }
            phase = .outside; scheduler.cancel(Self.key)
            corner == nil ? removeMonitors() : installMonitors()
        }
    }
    public var onFire: () -> Void = {}
    /// True when the system accepted the global monitor. Events arriving is a separate fact that this cannot tell.
    public var isWatching: Bool { globalMonitor != nil }

    private enum Phase { case outside, dwelling, spent }
    private static let key = "corner-dwell"
    private var phase = Phase.outside
    private var lastFire = -Double.infinity

    private let scheduler: Scheduler
    private let clock: () -> Double
    /// Where the pointer is (given the screen frames) and whether a button is down. Replaced in checks.
    private let sampler: ([CGRect]) -> (corner: Corner?, buttonHeld: Bool)

    private var frames: [CGRect] = NSScreen.screens.map(\.frame)
    private var globalMonitor: Any?, localMonitor: Any?, screenObserver: NSObjectProtocol?

    public convenience init() {
        self.init(scheduler: TimerScheduler(), clock: { ProcessInfo.processInfo.systemUptime }, sampler: { frames in
            (CornerGeometry.corner(at: NSEvent.mouseLocation, in: frames), NSEvent.pressedMouseButtons != 0)
        })
    }
    /// For checks: a scheduler, clock and pointer that tests drive. `sample()` is what a pointer event calls.
    public init(scheduler: Scheduler, clock: @escaping () -> Double, sampler: @escaping ([CGRect]) -> (corner: Corner?, buttonHeld: Bool)) {
        self.scheduler = scheduler; self.clock = clock; self.sampler = sampler
    }

    deinit {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    // MARK: Monitors

    private func installMonitors() {
        guard globalMonitor == nil else { return }
        // Moves, plus drags and presses so that a corner entered while dragging counts as spent.
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                           .leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in onMain { self?.sample() } }
        // Events inside Annote's own windows (the island) do not reach the global monitor.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] e in onMain { self?.sample() }; return e }
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            onMain { self?.frames = NSScreen.screens.map(\.frame) }
        }
        frames = NSScreen.screens.map(\.frame)
    }

    private func removeMonitors() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        globalMonitor = nil; localMonitor = nil; screenObserver = nil
    }

    // MARK: The rule

    /// Called on every pointer event while a corner is set.
    public func sample() {
        guard let target = corner else { return }
        let s = sampler(frames)
        guard s.corner == target else { phase = .outside; scheduler.cancel(Self.key); return }
        if s.buttonHeld { phase = .spent; scheduler.cancel(Self.key); return }
        guard phase == .outside else { return }
        if clock() - lastFire < NoteRules.cornerCooldown { phase = .spent; return }
        phase = .dwelling
        scheduler.after(NoteRules.cornerDwell, Self.key) { [weak self] in self?.dwellEnded() }
    }

    private func dwellEnded() {
        guard phase == .dwelling, let target = corner else { return }
        let s = sampler(frames)       // look again: the pointer may have left, or a button may have gone down, without an event reaching us
        guard s.corner == target else { phase = .outside; return }
        guard !s.buttonHeld else { phase = .spent; return }
        phase = .spent; lastFire = clock()
        onFire()
    }
}
