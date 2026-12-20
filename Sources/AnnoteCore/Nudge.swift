import CAnnoteCore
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
/// This type holds only the rules (`annote_core::nudge`), so they can be checked without a clock, a window or a timer.
/// Swift keeps `Date` and `Calendar`: it hands Rust whole seconds since 1970 and the local UTC offset.
public enum Nudge {
    public static let afterMinutes = Int(annote_nudge_constant("after_minutes"))
    public static let perDay = Int(annote_nudge_constant("per_day"))
    public static let quietDays = Int(annote_nudge_constant("quiet_days"))
    /// Seconds. Input this recently makes the minute count.
    public static let activeWithin: TimeInterval = annote_nudge_constant_seconds("active_within")
    /// Seconds. No key for this long before it may show.
    public static let pauseFor: TimeInterval = annote_nudge_constant_seconds("pause_for")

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

    private static func seconds(_ d: Date) -> Int64 { Int64(d.timeIntervalSince1970.rounded(.down)) }
    private static func offset(_ calendar: Calendar, at d: Date) -> Int64 { Int64(calendar.timeZone.secondsFromGMT(for: d)) }

    private static func raw(_ s: State) -> AnnoteNudgeState {
        AnnoteNudgeState(
            has_day: s.day != nil, day: s.day.map(seconds) ?? 0,
            active_since_save: Int64(s.activeSinceSave), active_since_nudge: Int64(s.activeSinceNudge), shown_today: Int64(s.shownToday),
            has_last_dismissed_day: s.lastDismissedDay != nil, last_dismissed_day: s.lastDismissedDay.map(seconds) ?? 0,
            streak: Int64(s.streak),
            has_quiet_until: s.quietUntil != nil, quiet_until: s.quietUntil.map(seconds) ?? 0,
            has_seen_save: s.seenSave != nil, seen_save: s.seenSave.map(seconds) ?? 0)
    }

    /// A date Rust answered. The date Swift already had is kept when it is the same second, so a round trip loses nothing.
    private static func date(_ has: Bool, _ value: Int64, keeping old: Date?) -> Date? {
        guard has else { return nil }
        if let old, seconds(old) == value { return old }
        return Date(timeIntervalSince1970: TimeInterval(value))
    }

    private static func apply(_ r: AnnoteNudgeState, to s: inout State) {
        s.day = date(r.has_day, r.day, keeping: s.day)
        s.activeSinceSave = Int(r.active_since_save)
        s.activeSinceNudge = Int(r.active_since_nudge)
        s.shownToday = Int(r.shown_today)
        s.lastDismissedDay = date(r.has_last_dismissed_day, r.last_dismissed_day, keeping: s.lastDismissedDay)
        s.streak = Int(r.streak)
        s.quietUntil = date(r.has_quiet_until, r.quiet_until, keeping: s.quietUntil)
        s.seenSave = date(r.has_seen_save, r.seen_save, keeping: s.seenSave)
    }

    /// One minute passed. Returns the minutes to say when the nudge should show now, otherwise nil. Changes `s`.
    /// - `idle`: seconds since any input. `sinceKey`: seconds since the last key.
    /// - `lastSave`: the newest item in any project, nil when nothing was ever saved.
    /// - `ready`: the island is quiet and saving is not paused.
    public static func tick(_ s: inout State, now: Date, idle: Double, sinceKey: Double, lastSave: Date?, ready: Bool, calendar: Calendar = .current) -> Int? {
        var r = raw(s)
        let minutes = annote_nudge_tick(&r, seconds(now), idle, sinceKey, lastSave != nil, lastSave.map(seconds) ?? 0, ready, offset(calendar, at: now))
        apply(r, to: &s)
        return minutes < 0 ? nil : Int(minutes)
    }

    /// The person pressed Dismiss: quiet for the rest of today, and after a second day in a row, for a week.
    public static func dismiss(_ s: inout State, now: Date, calendar: Calendar = .current) {
        var r = raw(s)
        annote_nudge_dismiss(&r, seconds(now), offset(calendar, at: now))
        apply(r, to: &s)
    }

    /// How long, in the island's words: minutes up to 89, then whole hours. A gap here is at most one day, so days are not needed.
    public static func ago(minutes m: Int) -> String {
        RustBridge.takeStringOrEmpty(annote_nudge_ago(Int64(m)))
    }
}
