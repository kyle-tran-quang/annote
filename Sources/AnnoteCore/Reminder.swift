import Foundation

/// The reminder (PRD open #5, the owner's request of 2026-12-08): "they can set it up for some habit forming in Settings."
///
/// A nudge in the island when the user has not saved anything for a while, so saving becomes a habit. It is OFF until the user turns it
/// on in Settings, because an unasked nudge would break the rule that the island never interrupts (AGENTS.md "Non-negotiables").
/// This type holds only the rules, so they can be checked without a clock, a window or a timer.
///
/// ASSUMED, all cheap to change, because the owner said only "set it up in Settings" (2026-12-09, then "give me a reminder settings flow"):
/// - what is configurable: the interval in minutes, the hours it may show in, and whether weekends count. Nothing else;
/// - the defaults are weekdays between 09:00 and 18:00, so it never nags at night or at the weekend unless the user says so;
/// - it only counts a gap inside the same day: if the last save was on an earlier day, nothing is overdue, so it never greets you on Monday
///   morning or after a weekend (UX review, 2026-12-09);
/// - it shows at most once per interval, and not at all while saving is paused;
/// - there is no Snooze (owner, 2026-12-09). Dismiss means "not again today".
public struct Reminder: Equatable, Sendable {
    /// The intervals offered. Minutes. A short list on purpose: a free number field would need a sentence to explain it.
    public static let choices: [Int] = [30, 60, 120]
    /// The hours the pop-ups offer: any hour of the day (owner, 2026-12-09: "hour range can be any hour"). From runs 00:00 to 23:00 and Until
    /// runs 01:00 to 24:00, so the last hour of the day can be included. Whole hours, 24-hour clock. A window never runs past midnight:
    /// the wait is counted inside one day, so an overnight window would have nothing to count.
    public static let firstHour = 0, lastHour = 24
    public static let defaultStart = 9, defaultEnd = 18

    /// 0 means off. Anything not in `choices` is treated as off, so a hand-edited preference cannot make it fire every second.
    public var minutes: Int
    /// The hours it may show in: from `startHour` up to, not including, `endHour`. A pair that is out of range, or ends before it starts,
    /// falls back to 09:00 to 18:00 as a pair, so a hand-edited preference can never give an empty window.
    public var startHour: Int
    public var endHour: Int
    /// Saturday and Sunday count only when this is on.
    public var weekends: Bool

    public init(minutes: Int = 0, startHour: Int = Reminder.defaultStart, endHour: Int = Reminder.defaultEnd, weekends: Bool = false) {
        self.minutes = Reminder.choices.contains(minutes) ? minutes : 0
        let ok = (Reminder.firstHour...Reminder.lastHour).contains(startHour) && (Reminder.firstHour...Reminder.lastHour).contains(endHour) && endHour > startHour
        self.startHour = ok ? startHour : Reminder.defaultStart
        self.endHour = ok ? endHour : Reminder.defaultEnd
        self.weekends = weekends
    }

    public var isOn: Bool { minutes > 0 }

    /// What the From pop-up offers given where Until is: every hour up to one before it. So the window can never be empty.
    public static func startChoices(end: Int) -> [Int] { let to = min(end, lastHour); return to <= firstHour ? [] : Array(firstHour..<to) }
    /// What the Until pop-up offers given where From is: every hour after it, up to 24:00.
    public static func endChoices(start: Int) -> [Int] { let from = max(start, firstHour) + 1; return from > lastHour ? [] : Array(from...lastHour) }

    /// Whether the nudge should show now.
    /// - `lastSave`: when the newest item was saved, in any project. nil when nothing was ever saved: then nothing is overdue.
    /// - `dismissedOn`: set when the user pressed Dismiss. It stays quiet for the rest of that day.
    /// - `shownAt`: when the nudge last showed, so one interval gives one nudge.
    public func due(now: Date, lastSave: Date?, dismissedOn: Date?, shownAt: Date?, paused: Bool, calendar: Calendar = .current) -> Bool {
        guard isOn, !paused, let lastSave else { return false }
        guard inHours(now, calendar: calendar) else { return false }
        // A save on an earlier day starts nothing: the wait counts from the first save of today, not from last night.
        guard calendar.isDate(lastSave, inSameDayAs: now) else { return false }
        if let d = dismissedOn, calendar.isDate(d, inSameDayAs: now) { return false }
        let wait = TimeInterval(minutes * 60)
        guard now.timeIntervalSince(lastSave) >= wait else { return false }
        // One nudge per interval: if it showed since the last save and not a full interval ago, it stays quiet.
        if let shown = shownAt, shown >= lastSave, now.timeIntervalSince(shown) < wait { return false }
        return true
    }

    /// Whether `d` falls on a day and in an hour this reminder may show in.
    public func inHours(_ d: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.weekday, .hour], from: d)
        guard let day = c.weekday, let hour = c.hour else { return false }
        let weekday = (2...6).contains(day)                      // Sunday is 1, Saturday is 7
        return (weekday || weekends) && hour >= startHour && hour < endHour
    }

    /// The minutes since the last save, in whole minutes. Never negative.
    public static func minutesSince(_ last: Date, now: Date) -> Int { max(0, Int(now.timeIntervalSince(last) / 60)) }

    /// How long ago, in the island's words: "45 minutes", then hours from 90 minutes ("2 hours"). Never a number like 3840. The same-day
    /// rule means a gap here is at most one working day, so days are not needed.
    public static func ago(minutes m: Int) -> String {
        if m < 90 { return "\(m) \(m == 1 ? "minute" : "minutes")" }
        let h = Int((Double(m) / 60).rounded())
        return "\(h) hours"
    }
}
