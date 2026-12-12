import AppKit
import SwiftUI
import AnnoteCore
@testable import AnnoteApp

// Checks for the Liquid Glass helper and the native zoom Slider. Run synchronously with the other window checks (see main.swift).
// A picture cannot prove glass: an offscreen render does not draw it. These checks prove which branch RAN and that the Slider maps
// to the four stops. Whether the glass LOOKS right is for a person on macOS 26 or later.

@MainActor private func libEvery<T: NSView>(_ type: T.Type, in v: NSView) -> [T] {
    var out: [T] = []; if let t = v as? T { out.append(t) }; for c in v.subviews { out += libEvery(type, in: c) }; return out
}

@MainActor func libraryGlassChecks() {
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    let saved = LibraryGlass.forceFallback
    defer { LibraryGlass.forceFallback = saved }

    // ---- the Slider maps to the four stops, Big picture at the left like the minus button ----
    let values = ZoomStop.allCases.map { LibraryZoomControl.value(of: $0) }
    libCheck("zoom slider: Close-up, Medium, Small, Big picture are 4, 3, 2, 1", values == [4, 3, 2, 1], "\(values)")
    libCheck("zoom slider: every stop comes back from its own value", ZoomStop.allCases.allSatisfy { LibraryZoomControl.stop(at: LibraryZoomControl.value(of: $0)) == $0 })
    libCheck("zoom slider: the left end is Big picture and the right end is Close-up", LibraryZoomControl.stop(at: 1) == .bigPicture && LibraryZoomControl.stop(at: 4) == .closeUp)
    libCheck("zoom slider: a value off the grid or outside 1 to 4 lands on the nearest stop", LibraryZoomControl.stop(at: 2.4) == .small && LibraryZoomControl.stop(at: 2.6) == .medium && LibraryZoomControl.stop(at: -3) == .bigPicture && LibraryZoomControl.stop(at: 99) == .closeUp)

    // ---- which branch the three floating controls draw ----
    // The window is the real LibraryWindowController, on a project with items, so the zoom pill, the Timeline and Themes switch and the Add button are all drawn.
    var hoveringRoles: Set<String> = []
    func draw(forceFallback: Bool) -> [LibraryGlass.Branch: Int] {
        LibraryGlass.forceFallback = forceFallback; LibraryGlass.resetRecord()
        let rig = LibRig(); defer { rig.cleanup() }
        let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
        rig.model.libraryProject = harbor
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary")
        let c = LibraryWindowController(model: rig.model)
        c.show(); c.window!.setContentSize(NSSize(width: 1180, height: 760)); libSpin(10)
        defer { c.window?.close(); UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary") }
        hoveringRoles = LibraryGlass.hovering
        // How many of the floating controls drew each branch, from the record of role (zoom, mode, add) to branch.
        return LibraryGlass.drawn.values.reduce(into: [:]) { counts, b in counts[b, default: 0] += 1 }
    }
    let forced = draw(forceFallback: true)
    libCheck("glass: forced fallback draws the older look on all three controls and no glass", (forced[.fallback] ?? 0) >= 3 && (forced[.glass] ?? 0) == 0, "\(forced)")
    if #available(macOS 26.0, *) {
        let native = draw(forceFallback: false)
        libCheck("glass: on macOS 26 and later the three controls draw glass and nothing falls back", (native[.glass] ?? 0) >= 3 && (native[.fallback] ?? 0) == 0, "\(native)")
        // The system's glass button style replaces the hover fill, so the Add button's glass branch carries its own hover (owner, 2026-12-12).
        // A pointer cannot be moved over an offscreen window, so this proves the hover is attached, not how it looks.
        libCheck("glass: the Add button's glass branch has a hover of its own", hoveringRoles.contains("add"), "\(hoveringRoles)")
    } else {
        print("      glass: this Mac is older than macOS 26, so the glass branch was NOT run")
    }
    // On All projects the plus is gone (owner, 2026-12-12): a new project is the grid's first tile. Same real window controller.
    do {
        LibraryGlass.forceFallback = true; LibraryGlass.resetRecord()
        let rig = LibRig(); defer { rig.cleanup() }
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary")
        let c = LibraryWindowController(model: rig.model)
        c.show(); c.window!.setContentSize(NSSize(width: 1180, height: 760)); libSpin(10)
        defer { c.window?.close(); UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary") }
        // show() opens on the active project, so the controls drew once there. Then the window moves to All projects and the record starts again.
        libCheck("glass: inside a project the Add plus is drawn (so the All projects check below is not vacuous)", LibraryGlass.drawn["add"] != nil, "\(LibraryGlass.drawn)")
        LibraryGlass.resetRecord()
        c.state.select(project: nil); libSpin(10)
        let leftover = LibraryGlass.drawn["add"] != nil
        // A control that was on screen can draw once more while it is removed. Clear the record again: only a control that is still in the window draws again.
        LibraryGlass.resetRecord(); libSpin(10)
        print("      glass: Add drawn while leaving the project: \(leftover). Drawn again after settling: \(LibraryGlass.drawn["add"] != nil)")
        libCheck("glass: on All projects the Add plus is not drawn, and neither are the zoom and the mode switch", LibraryGlass.drawn["add"] == nil && LibraryGlass.drawn["zoom"] == nil && LibraryGlass.drawn["mode"] == nil, "\(LibraryGlass.drawn)")
    }
    libCheck("glass: forcing the fallback is off unless ANNOTE_NO_GLASS=1", saved == (ProcessInfo.processInfo.environment["ANNOTE_NO_GLASS"] == "1"))

    // ---- click, snap and drag on the real Slider, with real mouse events (a key window is not needed for the mouse) ----
    LibraryGlass.forceFallback = true       // the same slider either way, and the fallback pill is the one macOS 14 to 25 draws
    let rig = LibRig(); defer { rig.cleanup() }
    let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
    rig.model.libraryProject = harbor
    UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary"); defer { UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary") }
    let c = LibraryWindowController(model: rig.model)
    let w = c.window!
    c.show(); w.setContentSize(NSSize(width: 1180, height: 760)); libSpin(10)
    defer { w.close() }
    let st = c.state
    // The track is the 98 x 16 pt view between the two 22 pt zoom buttons, low in the window. Read from AppKit, not guessed: the first
    // run took the first 98 x 16 view it met, which sits 32 pt left of the real track (on the minus button), and every click missed.
    // Picking the one that lies between the buttons is what makes a miss of the Slider fail these checks, and not a miss of the check.
    let low = libEvery(NSView.self, in: w.contentView!.superview!).map { $0.convert($0.bounds, to: nil) }.filter { $0.minY < 100 && $0.minX > 200 && $0.minX < 600 }
    let buttons = low.filter { abs($0.width - 22) < 1 && abs($0.height - 22) < 1 }
    let lefts = buttons.map(\.minX), rights = buttons.map(\.maxX)
    let between: [CGRect] = low.filter { r in
        let narrow: Bool = r.width > 80 && r.width < 120 && r.height < 20
        guard narrow, let l = rights.min(), let rt = lefts.max() else { return false }
        return r.minX >= l && r.maxX <= rt
    }
    guard let t = between.first else { libCheck("zoom slider: its track is found between the two zoom buttons", false, "buttons \(buttons)"); return }
    libCheck("zoom slider: its track is found between the two zoom buttons", t.width > 80)
    func send(_ type: NSEvent.EventType, _ x: CGFloat) {
        if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: t.midY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) }
    }
    func click(_ f: Double, dragTo: [Double] = []) {
        send(.leftMouseDown, t.minX + t.width * f)
        for d in dragTo { send(.leftMouseDragged, t.minX + t.width * d) }
        send(.leftMouseUp, t.minX + t.width * (dragTo.last ?? f)); libSpin(3)
    }
    st.setStop(.small); libSpin(3)
    click(0.02); libCheck("zoom slider: a click at the left end is Big picture", st.stop == .bigPicture, "\(st.stop)")
    click(0.98); libCheck("zoom slider: a click at the right end is Close-up", st.stop == .closeUp, "\(st.stop)")
    click(0.34); libCheck("zoom slider: a click a third of the way from the left snaps to Small", st.stop == .small, "\(st.stop)")
    click(0.66); libCheck("zoom slider: a click two thirds of the way snaps to Medium", st.stop == .medium, "\(st.stop)")
    click(0.02, dragTo: [0.3, 0.6, 0.98]); libCheck("zoom slider: a drag from the left end to the right end ends on Close-up", st.stop == .closeUp, "\(st.stop)")
    click(0.98, dragTo: [0.6, 0.3, 0.02]); libCheck("zoom slider: a drag from the right end to the left end ends on Big picture", st.stop == .bigPicture, "\(st.stop)")
    libCheck("zoom slider: a click is remembered like any other zoom", rig.defaults.integer(forKey: LibraryState.zoomKey) == ZoomStop.bigPicture.rawValue)
}
