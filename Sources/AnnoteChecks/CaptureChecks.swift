import AppKit
import CoreGraphics
import AnnoteCore
@testable import AnnoteApp

// Ported from the capture implementer's probe (/tmp would have lost it). Pure logic only: no window, no permission, nothing about this Mac.
// The probe's live-window and focus runs are not here, because they report facts about one machine. `Annote --diagnose` does that job.
@MainActor func captureChecks(_ report: @escaping (String, Bool, String) -> Void) {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }

    // ---------- C. SelectionMachine on a fixture ----------
    func win(_ id: UInt32, _ pid: Int32, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, layer: Int = 0, alpha: Double = 1) -> WindowInfo {
        WindowInfo(id: id, pid: pid, app: "App\(pid)", title: "", frame: CGRect(x: x, y: y, width: w, height: h), layer: layer, alpha: alpha)
    }
    do {
        let own: Int32 = 99
        let screenA = CGRect(x: 0, y: 0, width: 1000, height: 800), screenB = CGRect(x: 1000, y: 0, width: 800, height: 600)
        // front to back
        let ws = [win(1, own, 600, 100, 300, 300), win(2, 10, 100, 100, 500, 400), win(3, 11, 0, 0, 1000, 800), win(4, 12, 0, 0, 1000, 24, layer: 24)]
        var m = SelectionMachine(windows: ws, ownPID: own, displays: [screenA, screenB])
        m.move(to: CGPoint(x: 200, y: 200)); check("hover outlines the window under the pointer", m.hover?.id == 2)
        m.move(to: CGPoint(x: 50, y: 700)); check("hover falls through to the window behind", m.hover?.id == 3)
        m.move(to: CGPoint(x: 700, y: 200)); check("hover over Annote's own window is nothing, not the one behind it", m.hover == nil)
        m.move(to: CGPoint(x: 1500, y: 300)); check("hover on a display with no window is nothing", m.hover == nil)
        m.move(to: CGPoint(x: 10, y: 10)); check("the menu bar (layer 24) is not chosen, the window behind is", m.hover?.id == 3)
    
        m.move(to: CGPoint(x: 200, y: 200)); m.press(at: CGPoint(x: 200, y: 200)); m.drag(to: CGPoint(x: 202, y: 201))
        check("a 2 point wobble is still a click", m.dragRect == nil)
        check("click without moving saves the outlined window", m.release(at: CGPoint(x: 202, y: 201)) == .window(ws[1]))
    
        m.press(at: CGPoint(x: 200, y: 200)); m.drag(to: CGPoint(x: 400, y: 350))
        check("drag draws a box and hides the hover", m.dragRect == CGRect(x: 200, y: 200, width: 200, height: 150) && m.hover == nil, "\(String(describing: m.dragRect))")
        check("release saves the box, ignoring window edges", m.release(at: CGPoint(x: 400, y: 350)) == .area(CGRect(x: 200, y: 200, width: 200, height: 150)))
    
        m.press(at: CGPoint(x: 200, y: 200)); m.drag(to: CGPoint(x: 150, y: 120))
        check("drag up and left normalises", m.release(at: CGPoint(x: 150, y: 120)) == .area(CGRect(x: 150, y: 120, width: 50, height: 80)))
    
        m.press(at: CGPoint(x: 900, y: 500)); m.drag(to: CGPoint(x: 1300, y: 900))
        check("drag is kept to the display where it began", m.release(at: CGPoint(x: 1300, y: 900)) == .area(CGRect(x: 900, y: 500, width: 100, height: 300)))
    
        m.press(at: CGPoint(x: 200, y: 200)); m.drag(to: CGPoint(x: 400, y: 202))
        check("a drag with no height is nothing", m.release(at: CGPoint(x: 400, y: 202)) == .nothing)
    
        m.move(to: CGPoint(x: 1500, y: 300)); m.press(at: CGPoint(x: 1500, y: 300))
        check("click with no window under it saves nothing", m.release(at: CGPoint(x: 1500, y: 300)) == .nothing)
        m.move(to: CGPoint(x: 700, y: 200)); m.press(at: CGPoint(x: 700, y: 200))
        check("click on Annote's own window saves nothing", m.release(at: CGPoint(x: 700, y: 200)) == .nothing)
        check("a drag may start over Annote's own window", { m.press(at: CGPoint(x: 700, y: 200)); m.drag(to: CGPoint(x: 800, y: 300)); return m.release(at: CGPoint(x: 800, y: 300)) == .area(CGRect(x: 700, y: 200, width: 100, height: 100)) }())
    
        // Annote's own windows of any layer block the point. The island is a floating panel (layer 3 or more) and the note card too.
        do {
            let island = win(20, own, 700, 0, 300, 40, layer: 25), card = win(21, own, 650, 40, 400, 200, layer: 3), overlay = win(22, own, 0, 0, 1000, 800, layer: 25)
            var k = SelectionMachine(windows: [overlay, island, card] + ws, ownPID: own, displays: [screenA])
            k.ignoredIDs = [22]
            k.move(to: CGPoint(x: 800, y: 20)); check("the island (layer 25, ours) blocks the window behind it", k.hover == nil)
            k.move(to: CGPoint(x: 800, y: 100)); check("the note card (layer 3, ours) blocks the window behind it", k.hover == nil)
            k.move(to: CGPoint(x: 200, y: 300)); check("the overlay's own ids are skipped, so the window behind is chosen", k.hover?.id == 2)
            var j = SelectionMachine(windows: [overlay] + ws, ownPID: own, displays: [screenA])
            j.move(to: CGPoint(x: 200, y: 300)); check("without ignoredIDs the overlay (ours) would block everything", j.hover == nil)
        }
    
        // The timer refresh cannot change the choice while the button is down.
        m.move(to: CGPoint(x: 200, y: 200)); m.press(at: CGPoint(x: 200, y: 200))
        m.refresh(windows: [win(5, 13, 0, 0, 1000, 800)], pointer: CGPoint(x: 200, y: 200))
        check("a refresh during a press keeps the window chosen at the press", m.release(at: CGPoint(x: 200, y: 200)) == .window(ws[1]))
        m.move(to: CGPoint(x: 200, y: 200)); m.refresh(windows: [win(5, 13, 0, 0, 1000, 800)], pointer: CGPoint(x: 200, y: 200))
        check("a refresh with no press follows the new list", m.hover?.id == 5)
        m.refresh(windows: [], pointer: nil)
        check("a window that closed stops being outlined", m.hover == nil)
        check("a release with no press is nothing", m.release(at: .zero) == .nothing)
    }
    
    // ---------- D. CapturePlan ----------
    do {
        let a = CaptureDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), scale: 2)
        let b = CaptureDisplay(id: 2, frame: CGRect(x: -1920, y: -200, width: 1920, height: 1080), scale: 1)
        let p = CapturePlan.area(CGRect(x: 100, y: 200, width: 640, height: 420), displays: [a, b])!
        check("area on a 2x display: pixels are points times 2", p.pixelWidth == 1280 && p.pixelHeight == 840 && p.displayID == 1)
        check("area size text is in points", p.sizeText == "640 x 420", p.sizeText)
        check("area sourceRect is in the display's own points", p.sourceRect == CGRect(x: 100, y: 200, width: 640, height: 420))
        let q = CapturePlan.area(CGRect(x: -1500, y: 100, width: 300, height: 200), displays: [a, b])!
        check("area on a display left of the primary is relative to that display", q.displayID == 2 && q.sourceRect == CGRect(x: 420, y: 300, width: 300, height: 200) && q.pixelWidth == 300, "\(q)")
        let r = CapturePlan.area(CGRect(x: 1700, y: 100, width: 100, height: 100), displays: [a, b])!
        check("area hanging off an edge is cut to the display", r.sourceRect == CGRect(x: 1700, y: 100, width: 28, height: 100) && r.sizeText == "28 x 100", "\(r)")
        check("area off every display is nothing", CapturePlan.area(CGRect(x: 5000, y: 5000, width: 10, height: 10), displays: [a, b]) == nil)
        let w = CapturePlan.window(CGRect(x: 100, y: 100, width: 801.5, height: 600.5), displays: [a, b])!
        check("window pixels round once", w.pixelWidth == 1603 && w.pixelHeight == 1201, "\(w.pixelWidth) x \(w.pixelHeight)")
        check("window size text rounds like WindowSnap.sizeText", w.sizeText == WindowSnap.sizeText(CGRect(x: 0, y: 0, width: 801.5, height: 600.5)))
        check("window with a zero side is nothing", CapturePlan.window(.zero, displays: [a]) == nil)
    }
    
    // ---------- persistence across switches: pure parts ----------
    do {
        let own: Int32 = 99
        let ws = [win(2, 10, 100, 100, 500, 400), win(3, 11, 0, 0, 1000, 800)]
        var m = SelectionMachine(windows: ws, ownPID: own, displays: [CGRect(x: 0, y: 0, width: 1000, height: 800)])
        m.move(to: CGPoint(x: 200, y: 200)); m.press(at: CGPoint(x: 200, y: 200)); m.drag(to: CGPoint(x: 300, y: 300))
        check("a press is in progress before cancelPress", m.isPressed && m.dragRect != nil)
        m.cancelPress()
        check("cancelPress drops the press and the box", !m.isPressed && m.dragRect == nil)
        m.refresh(windows: [win(5, 12, 0, 0, 1000, 800)], pointer: CGPoint(x: 200, y: 200))
        check("after cancelPress hover follows the new window list again", m.hover?.id == 5, "\(String(describing: m.hover?.id))")
        check("a release after cancelPress chooses nothing", m.release(at: CGPoint(x: 300, y: 300)) == .nothing)

        var d = SelectionMachine(windows: [], ownPID: own, displays: [CGRect(x: 0, y: 0, width: 1000, height: 800)])
        d.setDisplays([CGRect(x: 0, y: 0, width: 400, height: 300)])
        d.press(at: CGPoint(x: 100, y: 100)); d.drag(to: CGPoint(x: 900, y: 700))
        check("setDisplays confines a drag to the new displays", d.release(at: CGPoint(x: 900, y: 700)) == .area(CGRect(x: 100, y: 100, width: 300, height: 200)))

        let there = [win(1, own, 0, 0, 2000, 2000), win(2, 10, 100, 100, 500, 400), win(3, 11, 0, 0, 1000, 800)]
        let l = WindowSnap.label(at: CGPoint(x: 300, y: 300), in: there, excludingPID: own)
        check("an area after leaving takes the app of the window under it, not Annote's", l?.app == "App10", "\(String(describing: l))")
        check("no choosable window under the area gives no label, so the request's stays", WindowSnap.label(at: CGPoint(x: 5000, y: 5000), in: there, excludingPID: own) == nil)
    }
    do {
        let screen = NSScreen.screens[0]
        let p = OverlayPanel(screen: screen); defer { p.close() }
        let b = p.collectionBehavior
        check("selection overlay: joins every Space, sits over full-screen apps and stays put in Mission Control",
              b.contains(.canJoinAllSpaces) && b.contains(.fullScreenAuxiliary) && b.contains(.stationary) && !b.contains(.transient) && !b.contains(.moveToActiveSpace))
        check("selection overlay: above the menu bar, never activating, can take Esc, stays when Annote is inactive",
              p.level == .statusBar && p.styleMask.contains(.nonactivatingPanel) && p.canBecomeKey && !p.hidesOnDeactivate)
    }

    // ---------- WindowList.parse on a fixture ----------
    do {
        let raw: [[String: Any]] = [
            [kCGWindowNumber as String: 7, kCGWindowOwnerPID as String: 123, kCGWindowOwnerName as String: "Fixture", kCGWindowLayer as String: 0,
             kCGWindowAlpha as String: 1.0, kCGWindowBounds as String: ["X": 10, "Y": 20, "Width": 300, "Height": 200] as NSDictionary],
            [kCGWindowNumber as String: 8],                                                  // no pid or bounds: dropped
            [kCGWindowNumber as String: 9, kCGWindowOwnerPID as String: 5, kCGWindowBounds as String: ["X": 0, "Y": 0, "Width": 50.5, "Height": 40] as NSDictionary],
        ]
        let l = WindowList.parse(raw)
        check("parse keeps order and drops what is incomplete", l.map(\.id) == [7, 9], "\(l.map(\.id))")
        check("parse reads bounds, layer and alpha", l[0].frame == CGRect(x: 10, y: 20, width: 300, height: 200) && l[0].layer == 0 && l[0].alpha == 1 && l[0].app == "Fixture")
        check("parse defaults a missing layer and alpha", l[1].layer == 0 && l[1].alpha == 1 && l[1].frame.width == 50.5)
    }
    
}


// MARK: the lifecycle of one selection (owner, 2026-12-12: switching app or desktop must not cancel it, Esc does)

/// The real `SelectionSession` with its overlays ordered in quietly (`QuietWindows`): no window shows, nothing takes the keyboard. The
/// notifications are real ones, posted to this process only. What no check can say is whether macOS keeps a canJoinAllSpaces panel on
/// screen across a real Space switch, and whether plain Esc registers on a real Mac. `SelectionFacts` records both when the owner runs it.
@MainActor func selectionChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    let own = ProcessInfo.processInfo.processIdentifier
    let esc = Hotkey(keyCode: 53, modifiers: 0, key: "Esc")
    var now = Date(timeIntervalSince1970: 1_000_000)

    final class Run {
        let session: SelectionSession, keys: FakeHotkeys
        var choice: SelectionChoice?
        init(_ s: SelectionSession, _ k: FakeHotkeys) { session = s; keys = k }
    }
    /// Starts one selection and lets it show.
    func start(refuseEsc: HotkeyProblem? = nil, takesKeyboard: Bool = true) async -> Run? {
        let keys = FakeHotkeys(); keys.refuse = refuseEsc
        guard let session = SelectionSession(ownPID: own, takesKeyboard: takesKeyboard, escape: keys, clock: { now }) else { return nil }
        let run = Run(session, keys)
        Task { @MainActor in run.choice = await session.run() }
        for _ in 0..<20 { await Task.yield() }
        return run
    }
    func settle() async { for _ in 0..<20 { await Task.yield() } }
    func finishAndClose(_ r: Run) async { if r.choice == nil { r.session.keyDown(keyCode: 53) }; await settle(); r.session.dispose() }

    guard let a = await start() else { check("selection: a session starts on this display", false, "no screen"); return }
    check("selection: it is up, with an overlay per screen, and nothing ended it", a.choice == nil && a.session.facts.ended.isEmpty && a.session.panels.count == NSScreen.screens.count)
    check("selection: Esc is registered for the selection", a.keys.registered == [esc] && a.keys.current == esc && a.session.facts.escapeHotkey == true, "\(a.keys.registered)")

    // Esc
    for k: UInt16 in [36, 49, 0, 12, 48, 123] { a.session.keyDown(keyCode: k) }
    await settle()
    check("selection: other keys are swallowed and do not end it", a.choice == nil && a.session.facts.ended.isEmpty)
    // A button that went down before the person switched must not let a stray release end it.
    a.session.mouseUp(CGPoint(x: -5000, y: -5000)); await settle()
    check("selection: a release with no press in progress does not end it", a.choice == nil)

    // Switching app
    a.session.appActivated(pid: own)
    check("selection: Annote's own activation is not a switch", a.session.facts.appSwitches == 0 && !a.session.leftFrontApp)
    a.session.mouseDown(CGPoint(x: 100, y: 100)); a.session.mouseDragged(CGPoint(x: 200, y: 200))
    let other = NSWorkspace.shared.runningApplications.first { $0.processIdentifier != own && $0.activationPolicy == .regular }
    if let other {
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: NSWorkspace.shared,
                                                   userInfo: [NSWorkspace.applicationUserInfoKey: other])
    } else { a.session.appActivated(pid: own &+ 1) }
    await settle()
    check("selection: an app switch does not end it", a.choice == nil && a.session.facts.ended.isEmpty)
    check("selection: the app switch is counted and the front app is marked as left", a.session.facts.appSwitches == 1 && a.session.leftFrontApp, "\(a.session.facts.appSwitches)")
    a.session.mouseUp(CGPoint(x: 200, y: 200)); await settle()
    check("selection: a drag in progress at the switch is dropped, so its release ends nothing", a.choice == nil)

    // Switching desktop
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: NSWorkspace.shared)
    await settle()
    check("selection: a Space switch does not end it and is counted", a.choice == nil && a.session.facts.spaceChanges == 1 && a.session.panels.count == NSScreen.screens.count)
    check("selection: Esc stays registered after the switches", a.keys.current == esc)

    // Displays
    let ids = a.session.overlayIDs
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
    await settle()
    check("selection: a screens-changed post with the same screens does nothing", a.choice == nil && a.session.overlayIDs == ids && a.session.facts.ended.isEmpty)
    a.session.rebuildOverlays(NSScreen.screens)
    check("selection: a display change rebuilds the overlays and refreshes their ids", a.choice == nil && a.session.panels.count == NSScreen.screens.count
          && a.session.overlayIDs == Set(a.session.panels.compactMap { UInt32(exactly: $0.panel.windowNumber) }) && a.session.overlayIDs != ids)

    // Time
    now = now.addingTimeInterval(600); a.session.tick(); await settle()
    check("selection: ten minutes later it is still up when Esc has a route", a.choice == nil && a.session.facts.ended.isEmpty)

    // Esc ends it, and gives the key back first
    a.session.keyDown(keyCode: 53); await settle()
    check("selection: Esc ends it with nothing", a.choice == .nothing && a.session.facts.ended == "esc", "\(String(describing: a.choice))")
    check("selection: Esc is released the moment it ends", a.keys.current == nil)
    a.session.dispose()

    // The global Esc key is the one route after a switch
    if let b = await start() {
        b.session.appActivated(pid: own &+ 1)
        b.keys.handler?(); await settle()
        check("selection: the global Esc ends it after the person switched app", b.choice == .nothing && b.session.facts.ended == "esc" && b.keys.current == nil)
        b.session.dispose()
    }

    // A click and a drag end it and release Esc
    if let c = await start() {
        c.session.mouseDown(CGPoint(x: -5000, y: -5000)); c.session.mouseUp(CGPoint(x: -5000, y: -5000)); await settle()
        check("selection: a click on nothing ends it with nothing, and Esc is released", c.choice == .nothing && c.keys.current == nil && c.session.facts.ended == "click on nothing")
        c.session.dispose()
    }
    if let d = await start() {
        d.session.mouseDown(CGPoint(x: 100, y: 100)); d.session.mouseDragged(CGPoint(x: 300, y: 260)); d.session.mouseUp(CGPoint(x: 300, y: 260)); await settle()
        check("selection: a drag ends it with the area, and Esc is released", d.choice == .area(CGRect(x: 100, y: 100, width: 200, height: 160)) && d.keys.current == nil, "\(String(describing: d.choice))")
        d.session.dispose()
    }

    // The safety net: no Esc route at all
    now = Date(timeIntervalSince1970: 2_000_000)
    if let e = await start(refuseEsc: .taken) {
        check("selection: a refused Esc key is recorded", e.session.facts.escapeHotkey == false && e.keys.current == nil)
        now = now.addingTimeInterval(SelectionSession.idleLimit - 1); e.session.tick(); await settle()
        check("selection: with no route for Esc it still waits the whole limit", e.choice == nil)
        now = now.addingTimeInterval(5); e.session.tick(); await settle()
        check("selection: with no route for Esc it ends by idle, as a safety net", e.choice == .nothing && e.session.facts.ended == "idle", "\(String(describing: e.choice))")
        e.session.dispose()
    }
    // A press in progress holds the safety net off
    if let f = await start(refuseEsc: .taken) {
        f.session.mouseDown(CGPoint(x: 10, y: 10))
        now = now.addingTimeInterval(SelectionSession.idleLimit * 5); f.session.tick(); await settle()
        check("selection: a button held down is not idle", f.choice == nil)
        await finishAndClose(f)
    }
    // The hot corner after typing: no keyboard, but Esc still cancels
    if let g = await start(takesKeyboard: false) {
        check("selection: after typing the overlay does not take the keyboard but Esc is still registered", g.keys.current == esc)
        await finishAndClose(g)
    }
    if let h = await start() {
        h.session.appActivated(pid: own &+ 1); h.session.spaceChanged()
        let text = h.session.facts.report
        check("selection: the facts report carries the switch counts and the Esc answer", text.contains("app switches 1, desktop changes 1") && text.contains("Esc registered as a global key yes"), text)
        await finishAndClose(h)
    }
}
