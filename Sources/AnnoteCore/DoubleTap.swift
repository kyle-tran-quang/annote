import Foundation

/// Finds a modifier key tapped twice (owner, 2026-12-12: "remapping to, for example, double-command press"). Pure: it is fed samples,
/// so the checks drive it with no keyboard and no clock.
///
/// A sample is the time, the modifiers held now (Carbon bits, `Hotkey.cmd` and the others), and `activity`: a count that goes up on every
/// key press, mouse press or scroll anywhere. The count is how it knows a modifier was used for something else.
///
/// A tap is one modifier going down alone and coming up again within `maxHold`, with no other key, click or scroll in between.
/// Two taps, the second starting within `gap` of the first one's release, with nothing typed or clicked between them, is a double tap.
/// It fires when the second tap is released, not when it goes down, so `Command, Command-C` never fires: the C ends the second tap.
public struct DoubleTapDetector {
    public static let maxHold = 0.35, gap = 0.4

    /// The modifier to watch, or nil to watch all four (the recorder in Settings, which does not know yet which one is meant).
    public var target: UInt32?

    private enum Phase {
        case idle
        case down(modifier: UInt32, since: Double, activity: Int, first: Bool)     // one modifier is held, alone
        case between(modifier: UInt32, released: Double, activity: Int)            // the first tap is done, waiting for the second
        case spoiled                                                                // something else was pressed. Wait for all keys up.
    }
    private var phase = Phase.idle

    public init(target: UInt32?) { self.target = target }

    /// Returns the modifier that was tapped twice, once, at the release of the second tap.
    public mutating func feed(time: Double, held: UInt32, activity: Int) -> UInt32? {
        let held = held & Self.all
        switch phase {
        case .spoiled:
            if held == 0 { phase = .idle }
            return nil

        case .idle:
            if held == 0 { return nil }
            if let m = single(held) { phase = .down(modifier: m, since: time, activity: activity, first: true) } else { phase = .spoiled }
            return nil

        case .down(let m, let since, let startActivity, let first):
            if held == m {
                // Still held. A key, click or scroll meanwhile means the modifier is being used, or it is held too long to be a tap.
                if activity != startActivity || time - since > Self.maxHold { phase = .spoiled }
                return nil
            }
            if held != 0 { phase = .spoiled; return nil }               // another modifier joined, or this one was swapped for it
            // Released.
            if activity != startActivity || time - since > Self.maxHold { phase = .idle; return nil }
            if first { phase = .between(modifier: m, released: time, activity: activity); return nil }
            phase = .idle
            return m

        case .between(let m, let released, let restedActivity):
            if activity != restedActivity || time - released > Self.gap { phase = .idle; return feed(time: time, held: held, activity: activity) }
            if held == 0 { return nil }
            if held == m { phase = .down(modifier: m, since: time, activity: activity, first: false) } else { phase = .spoiled }
            return nil
        }
    }

    public mutating func reset() { phase = .idle }

    public static let all = Hotkey.control | Hotkey.option | Hotkey.shift | Hotkey.cmd

    /// The one modifier in `held`, if `held` is exactly one that this detector watches.
    private func single(_ held: UInt32) -> UInt32? {
        guard Hotkey.tappable.contains(where: { $0.bit == held }) else { return nil }
        if let t = target, t != held { return nil }
        return held
    }
}
