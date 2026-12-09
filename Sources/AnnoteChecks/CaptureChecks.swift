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
