import AppKit
import CoreGraphics
import AnnoteCore

/// Watches for a modifier key tapped twice (`DoubleTapDetector`, AnnoteCore), with no permission.
///
/// Why not an event tap or a global monitor: both need Input Monitoring for key events. Probed 2026-12-12 on this Mac, a listen-only tap for
/// modifier changes was created and then reported itself disabled, so it receives nothing until the person allows it. Another grant is the
/// thing that has been breaking on every update, so this reads state instead of listening: the modifiers held right now and the key, click
/// and scroll counters, which `CGEventSource` hands out with no grant (also probed: the counters are readable from a plain process).
///
/// Cost: a 50 ms timer, but only while a double tap shortcut is the saved one or Settings is recording. The default shortcut starts none.
/// 50 ms is fine because a tap is at most 0.35 s. The timer has 20 ms of tolerance so the system can batch its wake-ups.
///
/// UNVERIFIED, not run with a real keyboard: that `flagsState(.combinedSessionState)` reports modifiers held while another app is in front
/// and Annote has no window key. The probe could read it, but nothing was pressed. Check by tapping the shortcut over another app.
@MainActor public final class ModifierTapWatcher {
    public struct Sample { public var time: Double; public var held: UInt32; public var activity: Int
        public init(time: Double, held: UInt32, activity: Int) { self.time = time; self.held = held; self.activity = activity } }

    public static let interval = 0.05

    /// The live reading. Replaced in checks.
    nonisolated public static func systemSample() -> Sample {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        let activity = types.reduce(0) { $0 + Int(CGEventSource.counterForEventType(.combinedSessionState, eventType: $1)) }
        return Sample(time: ProcessInfo.processInfo.systemUptime, held: Hotkey.carbon(fromFlags: UInt(flags.rawValue)), activity: activity)
    }

    private var detector: DoubleTapDetector
    private let sampler: () -> Sample
    private var timer: Timer?
    /// While true nothing is read and a half-finished tap is forgotten. The save shortcut's watcher pauses while Settings records.
    public var isPaused: () -> Bool = { false }
    public var onTap: (UInt32) -> Void

    public var isRunning: Bool { timer != nil }
    public var target: UInt32? { detector.target }

    public init(target: UInt32?, sampler: @escaping () -> Sample = ModifierTapWatcher.systemSample, onTap: @escaping (UInt32) -> Void) {
        detector = DoubleTapDetector(target: target); self.sampler = sampler; self.onTap = onTap
    }
    deinit { timer?.invalidate() }

    public func start() {
        guard timer == nil else { return }
        detector.reset()
        let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    public func stop() { timer?.invalidate(); timer = nil; detector.reset() }

    /// One reading. Public so the checks drive it without a timer.
    public func tick() {
        guard isRunning else { return }          // a stopped watcher must never save: a timer already queued, or a caller holding it, reads nothing
        if isPaused() { detector.reset(); return }
        let s = sampler()
        if let m = detector.feed(time: s.time, held: s.held, activity: s.activity) { onTap(m) }
    }
}

/// The save shortcut's registrar. A combination goes to Carbon (`CarbonHotkeyRegistrar`, no permission). A double tap goes to a
/// `ModifierTapWatcher`, which Carbon cannot do. Both end in the same handler. One is live at a time.
///
/// The same rule as everywhere: the new shortcut is made live first, and the old one is released only after that worked. A double tap
/// cannot be refused, so moving to one never fails, and a refused combination leaves a double tap in place.
@MainActor public final class SaveShortcutRegistrar: HotkeyRegistrar {
    private let carbon: HotkeyRegistrar
    private let makeWatcher: (UInt32, @escaping (UInt32) -> Void) -> ModifierTapWatcher
    private var watcher: ModifierTapWatcher?
    /// What is live now, for the checks.
    public private(set) var current: Hotkey?

    public init(carbon: HotkeyRegistrar? = nil,
                makeWatcher: ((UInt32, @escaping (UInt32) -> Void) -> ModifierTapWatcher)? = nil) {
        self.carbon = carbon ?? CarbonHotkeyRegistrar()
        self.makeWatcher = makeWatcher ?? { target, onTap in ModifierTapWatcher(target: target, onTap: onTap) }
    }

    public func register(_ h: Hotkey, handler: @escaping () -> Void) -> HotkeyProblem? {
        if h.doubleTap {
            let w = makeWatcher(h.modifiers) { _ in handler() }
            // Settings is recording: the press belongs to the recorder, which sees the same taps itself. This one forgets what it saw.
            w.isPaused = { HotkeyRecorder.isRecording }
            w.start()
            let old = watcher
            watcher = w; current = h
            old?.stop()
            carbon.unregister()                       // only now that the new one is live
            return nil
        }
        if let p = carbon.register(h, handler: handler) { return p }
        watcher?.stop(); watcher = nil; current = h
        return nil
    }

    public func unregister() {
        watcher?.stop(); watcher = nil; current = nil
        carbon.unregister()
    }
}
