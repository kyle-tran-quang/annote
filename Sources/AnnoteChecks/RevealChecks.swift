import AppKit
import CoreGraphics
import AnnoteCore
@testable import AnnoteApp

/// Autohide on a screen with no notch (owner, 2026-12-12). Pure rules, the pointer monitor driven by a fake clock and pointer, and the
/// model's truth table. Nothing here moves a real pointer or shows a window. What no check can say is how the dwell and the hide delay
/// feel on a real screen, whether a global move monitor sees events over a full-screen app, and whether a menu bar item near the middle
/// is ever caught by the zone: the first run on a notchless display answers those.
@MainActor func revealChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }

    // ---------- geometry ----------
    do {
        let a = CGRect(x: 0, y: 0, width: 1440, height: 900), b = CGRect(x: 1440, y: -120, width: 1920, height: 1080)
        for (name, s) in [("first screen", a), ("second screen with an offset origin", b)] {
            let z = RevealGeometry.zone(screen: s)
            check("zone: centred on the \(name)", z.midX == s.midX && z.width == RevealGeometry.zoneWidth)
            check("zone: flush with the top edge of the \(name), reaching the edge itself", z.contains(CGPoint(x: s.midX, y: s.maxY)) && z.contains(CGPoint(x: s.midX, y: s.maxY - 3.9)))
            check("zone: not the body of the menu bar, \(name)", !z.contains(CGPoint(x: s.midX, y: s.maxY - 5)) && !z.contains(CGPoint(x: s.midX, y: s.maxY - 12)))
            check("zone: not beyond 40 pt either side, \(name)", !z.contains(CGPoint(x: s.midX + 41, y: s.maxY - 1)) && !z.contains(CGPoint(x: s.midX - 41, y: s.maxY - 1)))
        }
        let style = IslandStyle.fallback
        let narrow = IslandLayout.size(LayoutInput(view: .collapsed, title: ""), style), wide = IslandLayout.size(LayoutInput(view: .collapsed, title: String(repeating: "W", count: 60)), style)
        check("zone: narrower than the narrowest and the widest pill", RevealGeometry.zoneWidth < narrow.width && RevealGeometry.zoneWidth < wide.width, "\(narrow.width) \(wide.width)")
        for w in [CGFloat(1440), 1728] {
            let screen = CGRect(x: 0, y: 0, width: w, height: 900), z = RevealGeometry.zone(screen: screen)
            let corner = CornerGeometry.corner(at: CGPoint(x: z.minX, y: screen.maxY), in: [screen])
            check("zone: never touches a hot corner, screen \(Int(w)) wide", corner == nil && z.minX > 2 && z.maxX < screen.maxX - 2)
        }
        let screen = a, pill = CGRect(x: 600, y: 900 - 12 - 28, width: 240, height: 28), z = RevealGeometry.zone(screen: screen), keep = RevealGeometry.keep(screen: screen, panel: pill)
        check("keep: holds the zone, the pill and the bridge up to the top edge", keep.contains(CGPoint(x: z.midX, y: z.midY)) && keep.contains(CGPoint(x: pill.midX, y: pill.midY)) && keep.contains(CGPoint(x: pill.midX, y: 900 - 5)))
        check("keep: holds the 8 pt margin and not 20 pt beyond it", keep.contains(CGPoint(x: pill.minX - 7, y: pill.midY)) && keep.contains(CGPoint(x: pill.midX, y: pill.minY - 7))
              && !keep.contains(CGPoint(x: pill.minX - 20, y: pill.midY)) && !keep.contains(CGPoint(x: pill.maxX + 20, y: pill.midY)) && !keep.contains(CGPoint(x: pill.midX, y: pill.minY - 20)))
        let big = CGRect(x: 470, y: 900 - 12 - 430, width: 500, height: 430)
        check("keep: follows a bigger panel", RevealGeometry.keep(screen: screen, panel: big).contains(CGPoint(x: big.midX, y: big.minY + 3)))
    }

    // ---------- the pointer monitor, driven by a fake pointer and clock ----------
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let zone = RevealGeometry.zone(screen: screen)
    let inZone = CGPoint(x: screen.midX, y: screen.maxY - 1), away = CGPoint(x: 300, y: 300)
    let pill = CGRect(x: 600, y: 860, width: 240, height: 28)
    let onPill = CGPoint(x: pill.midX, y: pill.midY)

    final class Pointer { var point = CGPoint.zero; var held = false }
    final class Hooks { var reveals = 0, hides = 0, shown = false }
    func rig(zone z: CGRect? = zone) -> (RevealMonitor, FakeScheduler, Pointer, Hooks) {
        let sched = FakeScheduler(), ptr = Pointer(), hooks = Hooks()
        let m = RevealMonitor(scheduler: sched, sampler: { (ptr.point, ptr.held) })
        m.keepRect = { RevealGeometry.keep(screen: screen, panel: pill) }
        m.revealed = { hooks.shown }
        m.onReveal = { hooks.reveals += 1; hooks.shown = true }
        m.onHide = { hooks.hides += 1; hooks.shown = false }
        m.zone = z
        return (m, sched, ptr, hooks)
    }
    do {
        let (m, _, _, _) = rig(zone: nil)
        check("monitor: with no zone nothing is watching", !m.isWatching)
        m.zone = zone
        check("monitor: with a zone the pointer is watched", m.isWatching)
        m.zone = nil
        check("monitor: clearing the zone stops watching", !m.isWatching)
    }
    do {
        let (m, s, p, h) = rig()
        p.point = inZone; m.sample()
        check("monitor: entering the zone starts one dwell and shows nothing yet", s.pending["reveal-dwell"]?.0 == NoteRules.revealDwell && h.reveals == 0, "\(s.pending.keys)")
        p.point = away; m.sample()
        check("monitor: leaving before the dwell ends cancels it", s.pending["reveal-dwell"] == nil && h.reveals == 0)
        p.point = inZone; m.sample(); s.fire("reveal-dwell")
        check("monitor: a dwell that ends in the zone reveals once", h.reveals == 1 && h.shown)
        p.point = CGPoint(x: screen.midX + 3, y: screen.maxY - 2); m.sample(); m.sample()
        check("monitor: more moves in the same entry do not reveal again", h.reveals == 1 && s.pending["reveal-dwell"] == nil)
    }
    do {
        let (m, s, p, h) = rig()
        p.point = inZone; m.sample(); p.point = away; s.fire("reveal-dwell")
        check("monitor: the pointer gone when the dwell ends does not reveal", h.reveals == 0)
    }
    do {
        let (m, s, p, h) = rig()
        p.held = true; p.point = inZone; m.sample()
        check("monitor: a button held on entry starts no dwell", s.pending["reveal-dwell"] == nil && h.reveals == 0)
        p.held = false; m.sample()
        check("monitor: letting go inside the zone does not reveal", s.pending["reveal-dwell"] == nil && h.reveals == 0)
        p.point = away; m.sample(); p.point = inZone; m.sample()
        check("monitor: leaving and coming back is a new entry", s.pending["reveal-dwell"] != nil)
        p.held = true; s.fire("reveal-dwell")
        check("monitor: a button down when the dwell ends does not reveal", h.reveals == 0)
    }
    do {
        let (m, s, p, h) = rig()
        p.point = inZone; m.sample(); s.fire("reveal-dwell")
        p.point = onPill; m.sample()
        check("monitor: shown, the pointer on the island keeps it", s.pending["reveal-hide"] == nil && h.shown)
        p.point = away; m.sample()
        check("monitor: leaving the island's area starts one hide timer", s.pending["reveal-hide"]?.0 == NoteRules.revealHideDelay)
        p.point = onPill; m.sample()
        check("monitor: coming back cancels the hide timer", s.pending["reveal-hide"] == nil)
        p.point = away; m.sample(); p.point = onPill; s.fire("reveal-hide")
        check("monitor: a timer that ends with the pointer back on the island does not hide", h.hides == 0 && h.shown)
        p.point = away; m.sample(); s.fire("reveal-hide")
        check("monitor: a timer that ends with the pointer away hides", h.hides == 1 && !h.shown)
        p.point = inZone; m.sample()
        check("monitor: after a hide, entering the zone again reveals again", s.pending["reveal-dwell"] != nil)
    }
    do {
        let (m, s, p, h) = rig()
        p.point = inZone; m.sample(); s.fire("reveal-dwell")
        h.shown = false       // the model hid it (a card opened and closed) while the pointer rests in the zone
        m.sample()
        check("monitor: hidden under a resting pointer does not reveal again until it leaves the zone", s.pending["reveal-dwell"] == nil && h.reveals == 1)
        p.point = away; m.sample(); p.point = inZone; m.sample()
        check("monitor: leaving the zone and coming back does", s.pending["reveal-dwell"] != nil)
    }
    do {
        let (m, s, p, h) = rig()
        p.point = inZone; m.sample(); m.zone = nil
        check("monitor: clearing the zone drops the dwell", s.pending["reveal-dwell"] == nil)
        m.zone = zone; p.point = inZone; m.sample(); s.fire("reveal-dwell")
        check("monitor: a new zone starts clean", h.reveals == 1)
    }

    // ---------- the model ----------
    let notchless: (Rig) -> Void = { r in r.model.islandOnNotchlessScreen = true }
    do {
        let r = Rig(); defer { r.cleanup() }
        check("hidden: an unwired model never hides", !r.model.islandHidden && !r.model.hidesIdleIsland && r.model.hideWhenIdle)
        notchless(r)
        check("hidden: notchless, on, gestures on, collapsed, not revealed", r.model.islandHidden)
        r.model.revealIsland()
        check("hidden: revealed shows it", r.model.islandRevealed && !r.model.islandHidden)
        r.model.unrevealIsland()
        check("hidden: unrevealed hides it again", r.model.islandHidden)
        r.model.setHideWhenIdle(false)
        check("hidden: the setting off shows it", !r.model.islandHidden && !r.model.hidesIdleIsland)
        r.model.setHideWhenIdle(true)
        r.model.setNotchGestures(false)
        // Owner, 2026-12-12: "disabling notch/island gestures gets the island pill persist on display. I don't want that". This used to be the
        // opposite (gestures off kept it drawn, because a hidden island nobody can hover is out of reach). The way back is now the save
        // shortcut, the hot corner and the menu bar icon, and the pill still shows for a save, an error or a reminder.
        check("hidden: gestures off keeps it hidden, it does not stay on screen", r.model.islandHidden && r.model.hidesIdleIsland)
        check("hidden: and the reveal strip is not watched, because resting the pointer there is a gesture", !r.model.watchesReveal)
        r.model.revealIsland()
        check("hidden: reveal is ignored when gestures are off", !r.model.islandRevealed && r.model.islandHidden)
        r.model.setNotchGestures(true)
        check("hidden: gestures back on watches the strip again", r.model.watchesReveal && r.model.islandHidden)
        r.model.islandOnNotchlessScreen = false
        check("hidden: a screen with a notch never hides", !r.model.islandHidden)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        notchless(r)
        let states: [(String, IslandView)] = [("peek", .peek), ("selecting", .selecting), ("card", .card), ("panel", .panel), ("error", .error(.screenOff)),
                                              ("confirm", .confirm(Words.saved)), ("reminder", .reminder(30))]
        for (name, v) in states {
            r.model.show(v)
            check("hidden: \(name) is drawn", !r.model.islandHidden, "\(r.model.view)")
        }
        r.model.show(.collapsed)
        r.model.revealIsland()
        r.model.show(.card)
        check("hidden: another state clears the reveal", !r.model.islandRevealed)
        r.model.show(.collapsed)
        check("hidden: and the island hides again after it", r.model.islandHidden)
        r.model.show(.card); r.model.revealIsland()
        check("hidden: reveal is ignored while a card is up", !r.model.islandRevealed)
        r.model.show(.collapsed)
        r.model.pointerEntered()
        r.model.revealIsland()
        check("hidden: the peek counts as shown, and a reveal there is kept", r.model.view == .peek && r.model.islandRevealed && !r.model.islandHidden)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        check("setting: autohide is on by default", r.model.hideWhenIdle && r.defaults.object(forKey: "hideIdleIsland") == nil)
        r.model.setHideWhenIdle(false)
        check("setting: off is stored and comes back after a restart", r.defaults.bool(forKey: "hideIdleIsland") == false && Rig(root: r.root, suite: r.suite).model.hideWhenIdle == false)
        r.model.setHideWhenIdle(true)
        check("setting: on is stored", Rig(root: r.root, suite: r.suite).model.hideWhenIdle)
    }
    do {  // saves, the reminder and errors do not wait for a reveal
        let r = Rig(); defer { r.cleanup() }
        notchless(r)
        r.model.hotkeyPressed(); await r.settle()
        check("while hidden: the hotkey saves and the card is drawn", r.model.view == .card && !r.model.islandHidden && r.model.items.count == 1)
        r.model.closeCard(.save)
        check("while hidden: after Save the Saved status shows, then it hides again", r.model.view == .confirm(Words.saved) && !r.model.islandHidden)
        r.sched.fire("toast")
        check("while hidden: and then it is hidden again", r.model.islandHidden)
        r.model.cornerFired(); await r.settle()
        check("while hidden: the hot corner opens the card too", r.model.view == .card && !r.model.islandHidden)
        r.model.closeCard(.skip); r.sched.fire("toast")
        check("while hidden: the card closes to hidden", r.model.islandHidden, "\(r.model.view)")
        r.model.tell(.screenOff)
        check("while hidden: an error is drawn and stays", r.model.view == .error(.screenOff) && !r.model.islandHidden)
        r.model.dismissError()
        check("while hidden: dismissing the error hides again", r.model.islandHidden)
        _ = r.model.showReminderSample()
        check("while hidden: the reminder is drawn", !r.model.islandHidden)
        r.model.dismissReminder()
        check("while hidden: dismissing the reminder hides again", r.model.islandHidden)
    }

    // ---------- layout, settings, words ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let style = IslandStyle.fallback
        notchless(r)
        let hiddenSize = IslandLayout.size(r.model, style), hiddenInput = IslandLayout.input(r.model)
        r.model.revealIsland()
        check("layout: the input says hidden exactly when the model does", hiddenInput.hidden && !IslandLayout.input(r.model).hidden)
        check("layout: hidden or shown the window has the same size, so it is never zero-sized", hiddenSize == IslandLayout.size(r.model, style) && hiddenSize.width > 0 && hiddenSize.height > 0)
    }
    do {
        check("settings: the Autohide row is shown on a screen with no notch and not on one with", SettingsLogic.showsAutoHide(screenHasNotch: false) && !SettingsLogic.showsAutoHide(screenHasNotch: true))
        check("settings: the demo's resting frame is the island when off and nothing when on", AutoHideDemoState.restingShowsIsland(isOn: false) && !AutoHideDemoState.restingShowsIsland(isOn: true))
        check("settings: the demo is under 2.6 seconds", AutoHideDemoState.total <= 2.6, "\(AutoHideDemoState.total)")
        check("settings: the demo's pointer starts and ends away from the island and rests on it in the middle",
              AutoHideDemoState.onPillPoint.x > 0 && AutoHideDemoState.onPillPoint.x < DemoMetrics.width && AutoHideDemoState.awayPoint.x > AutoHideDemoState.onPillPoint.x + 20)
        check("words: Autohide is one word and has a spoken hint", Words.count(Words.setAutoHide) == 1 && !Words.autoHideHint.isEmpty && Words.everyString.contains(Words.autoHideHint))
        check("words: the reveal timings are positive and the hide is slower than the reveal", NoteRules.revealDwell > 0 && NoteRules.revealHideDelay > NoteRules.revealDwell)
    }
}
