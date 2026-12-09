import Foundation

/// Cancelable one-shot timers keyed by string. Asking again for a key replaces the earlier timer, which is what `AppModel` expects of its idle, toast and error timers.
/// Timers run in the common run loop modes, so they still fire while a menu is open or a window is being resized.
@MainActor public final class TimerScheduler: Scheduler {
    private var timers: [String: Timer] = [:]
    nonisolated public init() {}

    public func after(_ seconds: Double, _ key: String, _ fire: @escaping @MainActor () -> Void) {
        cancel(key)
        let t = Timer(timeInterval: max(0, seconds), repeats: false) { [weak self] timer in
            MainActor.assumeIsolated {
                // Forget the timer first, so the closure can ask for the same key again.
                if self?.timers[key] === timer { self?.timers[key] = nil }
                fire()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timers[key] = t
    }

    public func cancel(_ key: String) {
        timers.removeValue(forKey: key)?.invalidate()
    }
}
