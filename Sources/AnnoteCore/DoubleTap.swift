import CAnnoteCore
import Foundation

/// Finds a modifier key tapped twice (owner, 2026-12-12: "remapping to, for example, double-command press"). Pure: it is fed samples,
/// so the checks drive it with no keyboard and no clock. The rules live in `annote_core::double_tap`.
///
/// A sample is the time, the modifiers held now (Carbon bits, `Hotkey.cmd` and the others), and `activity`: a count that goes up on every
/// key press, mouse press or scroll anywhere. The count is how it knows a modifier was used for something else.
///
/// A tap is one modifier going down alone and coming up again within `maxHold`, with no other key, click or scroll in between.
/// Two taps, the second starting within `gap` of the first one's release, with nothing typed or clicked between them, is a double tap.
/// It fires when the second tap is released, not when it goes down, so `Command, Command-C` never fires: the C ends the second tap.
public struct DoubleTapDetector {
    public static let maxHold = annote_double_tap_max_hold()
    public static let gap = annote_double_tap_gap()

    /// Owns one Rust detector. A struct copy shares it until one of the copies changes, then that copy takes its own (copy on write),
    /// so the detector keeps the value semantics it had.
    private final class Handle {
        let raw: UnsafeMutableRawPointer
        init(raw: UnsafeMutableRawPointer) { self.raw = raw }
        convenience init(target: UInt32?) { self.init(raw: annote_double_tap_new(target != nil, target ?? 0)) }
        func copy() -> Handle { Handle(raw: annote_double_tap_clone(raw)) }
        deinit { annote_double_tap_free(raw) }
    }
    private var handle: Handle

    /// The modifier to watch, or nil to watch all four (the recorder in Settings, which does not know yet which one is meant).
    public var target: UInt32? {
        get {
            let t = annote_double_tap_target(handle.raw)
            return t < 0 ? nil : UInt32(truncatingIfNeeded: t)
        }
        set {
            own()
            annote_double_tap_set_target(handle.raw, newValue != nil, newValue ?? 0)
        }
    }

    public init(target: UInt32?) { handle = Handle(target: target) }

    private mutating func own() {
        if !isKnownUniquelyReferenced(&handle) { handle = handle.copy() }
    }

    /// Returns the modifier that was tapped twice, once, at the release of the second tap.
    public mutating func feed(time: Double, held: UInt32, activity: Int) -> UInt32? {
        own()
        let m = annote_double_tap_feed(handle.raw, time, held, Int64(activity))
        return m < 0 ? nil : UInt32(truncatingIfNeeded: m)
    }

    public mutating func reset() {
        own()
        annote_double_tap_reset(handle.raw)
    }

    public static let all = annote_double_tap_all()
}
