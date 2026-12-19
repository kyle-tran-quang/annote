import Foundation

/// The nudge (PRD 5.20), which replaces the reminder (owner, 2026-12-17: the reminder "is hard to control"). One line in the island, at a
/// pause, after a stretch of real work with nothing saved. OFF until the person turns it on in Settings (owner, 2026-12-17), because an
/// unasked nudge would break the rule that the island never interrupts (AGENTS.md "Non-negotiables").
///
/// The reminder counted the clock. This counts active time: a minute counts when a key, a click, a scroll or the pointer moved in the last
/// two minutes. Only that something happened is read, never what, and nothing is read from another app. So lunch, a meeting and a closed
/// lid cost nothing, and no hours or weekdays are set.
///
/// The rules, all ASSUMED (the owner asked for a recommendation and left the numbers to me, 2026-12-17), none used by a person yet:
/// - after 45 active minutes with no save, and only once something was saved before (a new install is not nagged);
/// - at a pause: no key in the last 3 seconds, so it never lands on a sentence;
/// - at most 2 a day, and each needs another 45 active minutes. Its closing by itself is not a dismissal;
/// - Dismiss means quiet for the rest of the day. Dismissed on two days in a row, it stays quiet for 7 days. A save clears that;
/// - the count starts again each day, so it never greets you on a Monday morning with Friday's minutes;
/// - it never shows over a card, panel, selection, error or the hover state, and not while saving is paused (the model checks those, here
///   they are `ready`).
/// This type holds only the rules, so they can be checked without a clock, a window or a timer.
public enum Nudge {
    public static let afterMinutes = 45, perDay = 2, quietDays = 7
    /// Seconds. Input this recently makes the minute count.
    public static let activeWithin: TimeInterval = 120
    /// Seconds. No key for this long before it may show.
    public static let pauseFor: TimeInterval = 3

    /// What the rules remember. Codable, so a dismissal survives a relaunch.
    public struct State: Equatable, Codable, Sendable {
        /// Start of the day the counts below belong to.
        public var day: Date?
        /// Active minutes since the last save, today. This is the number the line says.
        public var activeSinceSave = 0
        /// Active minutes since the nudge last showed, or since the last save. It reaches `afterMinutes` for the next one.
        public var activeSinceNudge = 0
        public var shownToday = 0
        public var lastDismissedDay: Date?
        /// Days in a row the nudge was dismissed with no save between.
        public var streak = 0
        public var quietUntil: Date?
        /// The newest save this state has seen, so a new one is noticed.
        public var seenSave: Date?
        public init() {}
    }

    /// One minute passed. Returns the minutes to say when the nudge should show now, otherwise nil. Changes `s`.
    /// - `idle`: seconds since any input. `sinceKey`: seconds since the last key.
    /// - `lastSave`: the newest item in any project, nil when nothing was ever saved.
    /// - `ready`: the island is quiet and saving is not paused.
    public static func tick(_ s: inout State, now: Date, idle: Double, sinceKey: Double, lastSave: Date?, ready: Bool, calendar: Calendar = .current) -> Int? {
        let today = calendar.startOfDay(for: now)
        if s.day != today { s.day = today; s.activeSinceSave = 0; s.activeSinceNudge = 0; s.shownToday = 0 }
        if let ls = lastSave, ls != s.seenSave {
            // A save made since the last look starts the wait again and clears a long quiet. The first look only records it.
            if s.seenSave != nil { s.activeSinceSave = 0; s.activeSinceNudge = 0; s.streak = 0; s.quietUntil = nil }
            s.seenSave = ls
        }
        if idle < activeWithin { s.activeSinceSave += 1; s.activeSinceNudge += 1 }

        guard lastSave != nil, ready, s.activeSinceNudge >= afterMinutes, sinceKey >= pauseFor, s.shownToday < perDay else { return nil }
        if let d = s.lastDismissedDay, calendar.isDate(d, inSameDayAs: now) { return nil }
        if let q = s.quietUntil, now < q { return nil }
        s.shownToday += 1; s.activeSinceNudge = 0
        return s.activeSinceSave
    }

    /// The person pressed Dismiss: quiet for the rest of today, and after a second day in a row, for a week.
    public static func dismiss(_ s: inout State, now: Date, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        if let last = s.lastDismissedDay, last != today {
            s.streak = calendar.dateComponents([.day], from: last, to: today).day == 1 ? s.streak + 1 : 1
        } else if s.lastDismissedDay == nil { s.streak = 1 }
        s.lastDismissedDay = today
        if s.streak >= 2 { s.quietUntil = calendar.date(byAdding: .day, value: quietDays, to: now) }
    }

    /// How long, in the island's words: minutes up to 89, then whole hours. A gap here is at most one day, so days are not needed.
    public static func ago(minutes m: Int) -> String {
        if m < 90 { return "\(m) \(m == 1 ? "minute" : "minutes")" }
        return "\(Int((Double(m) / 60).rounded())) hours"
    }
}
