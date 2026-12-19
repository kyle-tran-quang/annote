import Foundation
import AnnoteCore
@testable import AnnoteApp

// ---------- The nudge (PRD 5.20, replaces the reminder, owner 2026-12-17) ----------
// The rules are `Nudge` (pure, so fixed dates decide them). Then the model, on fake time, fake input and a fake scheduler.
@MainActor func nudgeChecks(_ report: @escaping (String, Bool, String) -> Void) {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    let cal = Calendar.current
    func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))! }
    let monday = 7, tuesday = 8, wednesday = 9

    /// Runs `n` active minutes, one per call, from `start`. Returns the minutes said when it showed, and when.
    func work(_ s: inout Nudge.State, from start: Date, minutes n: Int, last: Date?, idle: Double = 5, sinceKey: Double = 10, ready: Bool = true) -> (said: Int, at: Int)? {
        for i in 0..<n {
            if let m = Nudge.tick(&s, now: start.addingTimeInterval(Double(i) * 60), idle: idle, sinceKey: sinceKey, lastSave: last, ready: ready, calendar: cal) { return (m, i) }
        }
        return nil
    }
    let saved = at(monday, 9)

    do {   // the rules
        var s = Nudge.State()
        _ = Nudge.tick(&s, now: at(monday, 9), idle: 5, sinceKey: 10, lastSave: saved, ready: true, calendar: cal)      // first look: records the save
        let r = work(&s, from: at(monday, 9, 1), minutes: 60, last: saved)
        check("nudge: fires after 45 active minutes with no save", r != nil && r!.said == 45 && r!.at == 43, "\(String(describing: r))")
        var q = Nudge.State(); _ = Nudge.tick(&q, now: at(monday, 9), idle: 5, sinceKey: 10, lastSave: saved, ready: true, calendar: cal)
        check("nudge: not before that", work(&q, from: at(monday, 9, 1), minutes: 40, last: saved) == nil)
        var n = Nudge.State()
        check("nudge: nothing saved yet means nothing is overdue", work(&n, from: at(monday, 9), minutes: 120, last: nil) == nil)
        var idle = Nudge.State(); _ = Nudge.tick(&idle, now: at(monday, 9), idle: 5, sinceKey: 10, lastSave: saved, ready: true, calendar: cal)
        let base0 = idle.activeSinceSave      // the first look above was itself one active minute
        check("nudge: minutes with no input do not count (lunch, a meeting, a closed lid)", work(&idle, from: at(monday, 9, 1), minutes: 300, last: saved, idle: 600) == nil && idle.activeSinceSave == base0, "\(idle.activeSinceSave) from \(base0)")
        var edge = Nudge.State(); _ = Nudge.tick(&edge, now: at(monday, 9), idle: 5, sinceKey: 10, lastSave: saved, ready: true, calendar: cal)
        _ = work(&edge, from: at(monday, 9, 1), minutes: 5, last: saved, idle: Nudge.activeWithin - 1)
        let c1 = edge.activeSinceSave
        _ = work(&edge, from: at(monday, 9, 10), minutes: 5, last: saved, idle: Nudge.activeWithin)
        check("nudge: under two minutes of quiet counts, two minutes does not", c1 == 1 + 5 && edge.activeSinceSave == c1, "\(c1) \(edge.activeSinceSave)")
        var typing = Nudge.State(); _ = Nudge.tick(&typing, now: at(monday, 9), idle: 0, sinceKey: 10, lastSave: saved, ready: true, calendar: cal)
        check("nudge: it waits for a pause, never over typing", work(&typing, from: at(monday, 9, 1), minutes: 60, last: saved, idle: 0, sinceKey: 1) == nil)
        check("nudge: ...and then comes at the first pause", Nudge.tick(&typing, now: at(monday, 11), idle: 0, sinceKey: Nudge.pauseFor, lastSave: saved, ready: true, calendar: cal) != nil)
        var busy = Nudge.State(); _ = Nudge.tick(&busy, now: at(monday, 9), idle: 5, sinceKey: 10, lastSave: saved, ready: true, calendar: cal)
        check("nudge: not while the island is busy or saving is paused", work(&busy, from: at(monday, 9, 1), minutes: 120, last: saved, ready: false) == nil)
        check("nudge: ...but the minutes still count, so it comes when the island is quiet", Nudge.tick(&busy, now: at(monday, 11), idle: 5, sinceKey: 10, lastSave: saved, ready: true, calendar: cal) != nil)
    }
    do {   // how many, and the quiet
        var s = Nudge.State(); _ = Nudge.tick(&s, now: at(monday, 9), idle: 5, sinceKey: 10, lastSave: saved, ready: true, calendar: cal)
        let first = work(&s, from: at(monday, 9, 1), minutes: 60, last: saved)
        check("nudge: after it shows, the next needs another 45 active minutes", work(&s, from: at(monday, 10, 5), minutes: 40, last: saved) == nil && s.activeSinceNudge == 40, "\(s.activeSinceNudge)")
        let second = work(&s, from: at(monday, 10, 50), minutes: 20, last: saved)
        check("nudge: the second one says the work since the save", first?.said == 45 && second?.said == 90, "\(String(describing: first)) \(String(describing: second))")
        let third = work(&s, from: at(monday, 12), minutes: 200, last: saved)
        check("nudge: at most two a day", third == nil && s.shownToday == 2, "\(String(describing: third)) \(s.shownToday)")
        check("nudge: the next day it counts afresh and can show again", work(&s, from: at(tuesday, 9), minutes: 60, last: saved) != nil && s.shownToday == 1)
    }
    do {   // a save
        var s = Nudge.State(); _ = Nudge.tick(&s, now: at(monday, 9), idle: 5, sinceKey: 10, lastSave: saved, ready: true, calendar: cal)
        _ = work(&s, from: at(monday, 9, 1), minutes: 40, last: saved)
        let newer = at(monday, 9, 41)
        _ = Nudge.tick(&s, now: at(monday, 9, 41), idle: 5, sinceKey: 10, lastSave: newer, ready: true, calendar: cal)
        check("nudge: a save starts the wait again", s.activeSinceSave == 1 && s.activeSinceNudge == 1, "\(s.activeSinceSave) \(s.activeSinceNudge)")
        check("nudge: the first look at a save does not reset a count", { var f = Nudge.State(); f.day = cal.startOfDay(for: at(monday, 9)); f.activeSinceNudge = 30; f.activeSinceSave = 30
            _ = Nudge.tick(&f, now: at(monday, 9), idle: 5, sinceKey: 10, lastSave: saved, ready: true, calendar: cal); return f.activeSinceSave == 31 }())
    }
    do {   // Dismiss
        var s = Nudge.State(); _ = Nudge.tick(&s, now: at(monday, 9), idle: 5, sinceKey: 10, lastSave: saved, ready: true, calendar: cal)
        _ = work(&s, from: at(monday, 9, 1), minutes: 60, last: saved)
        Nudge.dismiss(&s, now: at(monday, 10), calendar: cal)
        check("nudge: Dismiss keeps it quiet for the rest of the day", work(&s, from: at(monday, 10, 1), minutes: 300, last: saved) == nil)
        check("nudge: ...but only that day", work(&s, from: at(tuesday, 9), minutes: 60, last: saved) != nil)
        Nudge.dismiss(&s, now: at(tuesday, 10), calendar: cal)
        check("nudge: dismissed two days in a row, it is quiet for a week", s.quietUntil != nil && s.streak == 2)
        check("nudge: ...a week later it can show again", work(&s, from: at(tuesday + 8, 9), minutes: 60, last: saved) != nil)
        check("nudge: ...and not before", { var t = s; return work(&t, from: at(wednesday, 9), minutes: 60, last: saved) == nil && work(&t, from: at(tuesday + 5, 9), minutes: 60, last: saved) == nil }())
        var gap = Nudge.State(); Nudge.dismiss(&gap, now: at(monday, 10), calendar: cal); Nudge.dismiss(&gap, now: at(wednesday, 10), calendar: cal)
        check("nudge: a day between two dismissals is not in a row", gap.streak == 1 && gap.quietUntil == nil, "\(gap.streak)")
        var again = Nudge.State(); Nudge.dismiss(&again, now: at(monday, 10), calendar: cal); Nudge.dismiss(&again, now: at(monday, 15), calendar: cal)
        check("nudge: two dismissals on one day are one day", again.streak == 1 && again.quietUntil == nil, "\(again.streak)")
        var quiet = Nudge.State(); Nudge.dismiss(&quiet, now: at(monday, 10), calendar: cal); Nudge.dismiss(&quiet, now: at(tuesday, 10), calendar: cal)
        _ = Nudge.tick(&quiet, now: at(tuesday + 2, 9), idle: 5, sinceKey: 10, lastSave: saved, ready: true, calendar: cal)
        _ = Nudge.tick(&quiet, now: at(tuesday + 2, 9, 5), idle: 5, sinceKey: 10, lastSave: at(tuesday + 2, 9, 4), ready: true, calendar: cal)
        check("nudge: a save clears a long quiet", quiet.quietUntil == nil && quiet.streak == 0)
    }
    do {   // the words
        check("nudge: the line reads as a sentence", Words.nudgeLine(45) == "45 minutes of work since your last save." && Words.nudgeLine(150) == "3 hours of work since your last save.", Words.nudgeLine(45))
        check("nudge: one minute is singular", Nudge.ago(minutes: 1) == "1 minute" && Nudge.ago(minutes: 89) == "89 minutes" && Nudge.ago(minutes: 90) == "2 hours")
        check("nudge: the words pass the banned words and the budget", [Words.nudgeLine(240), Words.nudgeDo, Words.setNudge, Words.dismiss].allSatisfy { w in !Words.banned.contains { w.lowercased().contains($0) } } && Words.count(Words.nudgeLine(240) + " " + Words.nudgeDo + " " + Words.dismiss) <= 20)
        check("nudge: there is no Snooze, no hours and no sample in the words", !Words.everyString.contains { let l = $0.lowercased(); return l.contains("snooze") || l.contains("weekends") || l == "sample" })
    }

    // The model, on fake time, fake input and a fake scheduler.
    func saveOne(_ r: Rig, _ when: Date) { try? r.model.vault.add(kind: .note, title: "A", props: Props(), image: nil, note: "n", project: r.model.activeProject, created: when); r.model.reload() }
    func minutes(_ r: Rig, _ n: Int, from start: Date, idle: Double = 5) {
        for i in 0..<n { r.model.now = { start.addingTimeInterval(Double(i) * 60) }; r.model.secondsSinceInput = { idle }; r.model.secondsSinceKey = { 10 }; r.model.checkNudge() }
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        check("nudge: a new install has it off, and sets no timer", !r.model.nudgeOn && r.defaults.object(forKey: "nudge") == nil && r.sched.pending["nudge"] == nil)
        r.model.setNudge(true)
        check("nudge: Settings turns it on, keeps it and starts a one minute timer", r.model.nudgeOn && r.defaults.bool(forKey: "nudge") && r.sched.pending["nudge"]?.0 == 60)
        saveOne(r, at(monday, 9)); r.model.now = { at(monday, 9) }
        minutes(r, 1, from: at(monday, 9))                                                              // the first look
        minutes(r, 50, from: at(monday, 9, 1))
        check("nudge: after 45 active minutes the island shows it, with the minutes", r.model.view == .nudge(45), "\(r.model.view)")
        check("nudge: it goes away by itself, timed like an error", r.sched.pending["error"]?.0 == NoteRules.errorSeconds)
        r.sched.fire("error")
        check("nudge: ...and the island is collapsed again", r.model.view == .collapsed)
        r.model.dismissNudge()
        check("nudge: Dismiss keeps it quiet for the day", r.model.nudgeState.lastDismissedDay != nil)
        r.model.setNudge(false)
        check("nudge: Off stops the timer and forgets the count", !r.model.nudgeOn && r.sched.pending["nudge"] == nil && r.model.nudgeState == Nudge.State())
        r.model.setNudge(true); r.model.setNudge(true)
        check("nudge: turning it on twice changes nothing", r.model.nudgeOn)
        let again = Rig(root: r.root, suite: r.suite)
        check("nudge: the choice survives a relaunch, and the timer starts", again.model.nudgeOn && again.sched.pending["nudge"]?.0 == 60)
    }
    do {   // never over anything
        for busy in [IslandView.card, .panel, .selecting, .peek, .error(.screenOff)] {
            let r = Rig(); defer { r.cleanup() }
            saveOne(r, at(monday, 9)); r.model.setNudge(true)
            minutes(r, 1, from: at(monday, 9))
            r.model.show(busy)
            minutes(r, 60, from: at(monday, 9, 1))
            check("nudge: it never replaces \(busy)", r.model.view == busy, "\(r.model.view)")
        }
        let r = Rig(); defer { r.cleanup() }
        saveOne(r, at(monday, 9)); r.model.setNudge(true); minutes(r, 1, from: at(monday, 9)); r.model.setPaused(true); minutes(r, 60, from: at(monday, 9, 1))
        check("nudge: Pause stops it", r.model.view == .collapsed)
    }
    do {   // typing
        let r = Rig(); defer { r.cleanup() }
        saveOne(r, at(monday, 9)); r.model.setNudge(true); minutes(r, 1, from: at(monday, 9))
        for i in 1..<60 { r.model.now = { at(monday, 9, i) }; r.model.secondsSinceInput = { 0 }; r.model.secondsSinceKey = { 0.5 }; r.model.checkNudge() }
        check("nudge: it never lands on a sentence", r.model.view == .collapsed, "\(r.model.view)")
        r.model.secondsSinceKey = { 5 }; r.model.checkNudge()
        check("nudge: ...it comes at the first pause", r.model.view == .nudge(59) || { if case .nudge = r.model.view { return true }; return false }(), "\(r.model.view)")
    }
    do {   // the old reminder
        let suite = "annote-check-\(UUID().uuidString)"; let d = UserDefaults(suiteName: suite)!
        d.set(60, forKey: "reminderMinutes"); d.set(8, forKey: "reminderStart")
        let v = Vault(root: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-rig-\(UUID().uuidString)"))
        let m = AppModel(vault: v, clipboard: FakeClipboard(), front: FakeFront(), capture: FakeCapture(), hotkeys: FakeHotkeys(), systemShortcuts: FakeSystem(), corners: FakeCorners(), scheduler: FakeScheduler(), defaults: d)
        check("nudge: someone who had the reminder on keeps a nudge on", m.nudgeOn && d.bool(forKey: "nudge"))
        check("nudge: ...and the old keys are removed", ["reminderMinutes", "reminderStart", "reminderEnd", "reminderWeekends"].allSatisfy { d.object(forKey: $0) == nil })
        let off = UserDefaults(suiteName: suite + "x")!
        let m2 = AppModel(vault: v, clipboard: FakeClipboard(), front: FakeFront(), capture: FakeCapture(), hotkeys: FakeHotkeys(), systemShortcuts: FakeSystem(), corners: FakeCorners(), scheduler: FakeScheduler(), defaults: off)
        check("nudge: someone who had it off, or never set, has it off", !m2.nudgeOn)
        d.removePersistentDomain(forName: suite); off.removePersistentDomain(forName: suite + "x")
        try? FileManager.default.removeItem(at: v.root)
    }
}
