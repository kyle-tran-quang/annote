import AppKit
import SwiftUI
import AnnoteCore
@testable import AnnoteApp

/// Pinch to zoom the item page's picture and two-finger swipe between items (owner, 2026-12-18). Pure geometry and counting, the model the
/// events call, and one drawn page to see that the zoom reaches the screen.
///
/// NOT covered, and not provable from a shell: a real trackpad pinch, two-finger scroll, momentum tail and two-finger double tap. This machine
/// cannot make a magnify or scroll NSEvent for a window, so `PictureEvents` (the monitor that turns them into the calls below) was not run.
/// What these checks run is the model it calls, with the numbers those events carry. Whether the swipe distance and the maximum zoom FEEL
/// right is a person's call.
@MainActor func pictureZoomChecks() {
    func near(_ a: CGFloat, _ b: CGFloat, _ e: CGFloat = 0.001) -> Bool { abs(a - b) <= e }
    let box = CGSize(width: 800, height: 600)
    let wide = PictureZoom.fitted(aspect: 2, in: box)       // 800 x 400
    let tall = PictureZoom.fitted(aspect: 0.5, in: box)     // 300 x 600

    // ---------- fitting ----------
    libCheck("zoom fit: a wide picture fills the width and a tall one the height", near(wide.width, 800) && near(wide.height, 400) && near(tall.width, 300) && near(tall.height, 600), "\(wide) \(tall)")
    libCheck("zoom fit: a picture or a box with no size gives none, not a crash", PictureZoom.fitted(aspect: 0, in: box) == .zero && PictureZoom.fitted(aspect: 2, in: .zero) == .zero && PictureZoom.fitted(aspect: .nan, in: box) == .zero)

    // ---------- zoom ----------
    let whole = PictureZoom()
    libCheck("zoom: the whole picture is scale 1 and is not zoomed", whole.scale == 1 && !whole.isZoomed && whole.offset == .zero)
    libCheck("zoom: pinching out makes it bigger", whole.zoomed(by: 2, about: .zero, content: wide, in: box).scale == 2)
    libCheck("zoom: it never goes below the whole picture", whole.zoomed(by: 0.5, about: .zero, content: wide, in: box) == whole && PictureZoom(scale: 2).zoomed(by: 0.01, about: .zero, content: wide, in: box) == whole)
    libCheck("zoom: it stops at the maximum", near(whole.zoomed(by: 100, about: .zero, content: wide, in: box).scale, PictureZoom.maxScale))
    libCheck("zoom: a zero, negative or not-a-number factor changes nothing", [CGFloat(0), -1, .nan, .infinity].allSatisfy { whole.zoomed(by: $0, about: .zero, content: wide, in: box) == whole })

    // The point under the fingers stays under them. A point `u` on the picture is drawn at offset + u * scale from the box's centre.
    let anchor = CGPoint(x: 200, y: 50)
    let z2 = whole.zoomed(by: 2, about: anchor, content: wide, in: box)
    let under = CGPoint(x: (anchor.x - 0) / 1, y: (anchor.y - 0) / 1)                        // the picture point under the fingers before
    let after = CGPoint(x: z2.offset.x + under.x * z2.scale, y: z2.offset.y + under.y * z2.scale)
    libCheck("zoom: the point under the fingers stays under them", near(after.x, anchor.x) && near(after.y, anchor.y), "\(after) vs \(anchor)")
    let z4 = z2.zoomed(by: 2, about: anchor, content: wide, in: box)
    let under2 = CGPoint(x: (anchor.x - z2.offset.x) / z2.scale, y: (anchor.y - z2.offset.y) / z2.scale)
    libCheck("zoom: and still does when zooming again from a zoomed view", near(z4.offset.x + under2.x * z4.scale, anchor.x) && near(z4.offset.y + under2.y * z4.scale, anchor.y))

    // The picture cannot be dragged off: its edge stops at the box's edge. A wide picture 800x400 in 800x600 at 2x is 1600x800.
    let lim = PictureZoom.limit(content: wide, scale: 2, in: box)
    libCheck("zoom limit: it may move until its edge meets the box's, and not past", near(lim.width, 400) && near(lim.height, 100), "\(lim)")
    libCheck("zoom limit: on an axis where it is still smaller than the box it stays centred", PictureZoom.limit(content: tall, scale: 1.5, in: box).width == 0 && PictureZoom.limit(content: wide, scale: 1.2, in: box).height == 0)
    let far = PictureZoom(scale: 2).panned(by: CGSize(width: 99_999, height: -99_999), content: wide, in: box)
    libCheck("zoom limit: a hard pan stops at the edge", near(far.offset.x, 400) && near(far.offset.y, -100), "\(far.offset)")
    libCheck("zoom limit: zooming at a corner does not leave a gap", { let c = whole.zoomed(by: 8, about: CGPoint(x: -390, y: -190), content: wide, in: box); let l = PictureZoom.limit(content: wide, scale: 8, in: box); return abs(c.offset.x) <= l.width + 0.001 && abs(c.offset.y) <= l.height + 0.001 }())
    libCheck("zoom limit: zooming back out pulls the picture back in", { var z = whole.zoomed(by: 4, about: CGPoint(x: -300, y: 0), content: wide, in: box); z = z.panned(by: CGSize(width: 5000, height: 0), content: wide, in: box); let out = z.zoomed(by: 0.4, about: .zero, content: wide, in: box); let l = PictureZoom.limit(content: wide, scale: out.scale, in: box); return abs(out.offset.x) <= l.width + 0.001 }())
    // At 4x the limit is 1200 across. An offset of 1000 is inside it and is left alone. In a box 400 wide the limit is 1400 for the same
    // picture fitted to that box (400 x 200 at 4x = 1600), i.e. 600, so the same 1000 is outside it and is pulled in.
    libCheck("zoom limit: an offset inside the limit is left alone", PictureZoom(scale: 4, offset: CGPoint(x: 1000, y: 0)).clamped(content: wide, in: box).offset.x == 1000)
    libCheck("zoom limit: an offset past the limit is pulled to it", near(PictureZoom(scale: 4, offset: CGPoint(x: 5000, y: 0)).clamped(content: wide, in: box).offset.x, 1200))
    libCheck("zoom limit: a smaller box pulls the same offset in", near(PictureZoom(scale: 4, offset: CGPoint(x: 1000, y: 0)).clamped(content: CGSize(width: 400, height: 200), in: CGSize(width: 400, height: 300)).offset.x, 600))
    libCheck("zoom: a pan does nothing while it is the whole picture", whole.panned(by: CGSize(width: 50, height: 50), content: wide, in: box) == whole)

    // The fingers lifting near the whole picture lands on it, so the swipe is back. Not on each event: a pinch out from 1 must not be pulled back.
    let barely = whole.zoomed(by: 1.02, about: .zero, content: wide, in: box)
    libCheck("zoom settle: a pinch out from the whole picture is not held at 1 while the fingers are down", barely.scale > 1.01 && barely.isZoomed)
    libCheck("zoom settle: lifting within a hair of the whole picture lands on it", barely.settled() == whole && PictureZoom(scale: 1.03, offset: .zero).settled() == whole)
    libCheck("zoom settle: lifting at a clear zoom keeps it", PictureZoom(scale: 1.3, offset: .zero).settled().scale == 1.3)

    // ---------- the swipe ----------
    // A real swipe is a stream of small deltas. 12 events of 8 points is 96, a little over the distance.
    func stream(_ t: inout SwipeTracker, dx: CGFloat, dy: CGFloat = 0, n: Int, from t0: TimeInterval = 0, began: Bool = true, momentum: Bool = false) -> [Int] {
        var steps: [Int] = []
        for i in 0..<n { if let s = t.feed(dx: dx, dy: dy, at: t0 + Double(i) * 0.016, began: began && i == 0, momentum: momentum) { steps.append(s) } }
        return steps
    }
    var t = SwipeTracker()
    libCheck("swipe: fingers going left is one step to the next item, the Right arrow's", stream(&t, dx: -8, n: 12) == [1])
    t = SwipeTracker()
    libCheck("swipe: fingers going right is one step back, the Left arrow's", stream(&t, dx: 8, n: 12) == [-1])
    t = SwipeTracker()
    libCheck("swipe: a long swipe is one step and not three", stream(&t, dx: -8, n: 60) == [1])
    t = SwipeTracker()
    libCheck("swipe: a short drag does nothing", stream(&t, dx: -4, n: 12).isEmpty)
    t = SwipeTracker()
    libCheck("swipe: a mostly up and down drag does nothing, and neither does a diagonal one", stream(&t, dx: -8, dy: 40, n: 12).isEmpty && { var d = SwipeTracker(); return stream(&d, dx: -8, dy: 6, n: 12).isEmpty }())
    t = SwipeTracker()
    libCheck("swipe: a sideways swipe with a little drift still counts", stream(&t, dx: -8, dy: 2, n: 12) == [1])
    t = SwipeTracker()
    let first = stream(&t, dx: -8, n: 12)
    let second = stream(&t, dx: -8, n: 12, from: 5, began: true)
    libCheck("swipe: the next swipe, after a new touch, counts again", first == [1] && second == [1])
    t = SwipeTracker()
    _ = stream(&t, dx: -8, n: 12)
    libCheck("swipe: the momentum tail of a swipe that already counted does not count again", stream(&t, dx: -8, n: 40, from: 0.2, began: false, momentum: true).isEmpty)
    var fresh = SwipeTracker()
    libCheck("swipe: a tail with no swipe before it, as when the page was remade after the step, does not count", stream(&fresh, dx: -8, n: 40, from: 0.3, began: false, momentum: true).isEmpty)
    t = SwipeTracker()
    _ = stream(&t, dx: -8, n: 12)
    libCheck("swipe: a swipe begun after a long pause counts even when the touch start was missed", stream(&t, dx: -8, n: 12, from: 3, began: false) == [1])
    t = SwipeTracker()
    // Distance is the net sideways travel. Left 48 then right 48 is nowhere, so a wobble does not turn the page. Going on right to 70 net is a swipe right.
    libCheck("swipe: going out and back by the same amount does not count", { var x = SwipeTracker(); var out: [Int] = []; for i in 0..<30 { if let s = x.feed(dx: i < 6 ? -8 : (i < 12 ? 8 : 0), dy: 0, at: Double(i) * 0.016, began: i == 0) { out.append(s) } }; return out.isEmpty }())
    libCheck("swipe: going back past the other side by the distance is a swipe that way", { var x = SwipeTracker(); var out: [Int] = []; for i in 0..<30 { if let s = x.feed(dx: i < 6 ? -8 : 8, dy: 0, at: Double(i) * 0.016, began: i == 0) { out.append(s) } }; return out == [-1] }())
    t = SwipeTracker()
    _ = t.feed(dx: -30, dy: 0, at: 0, began: true)
    libCheck("swipe: sideways is known while it goes, so the page can keep the gesture", t.isSideways)
    t.reset()
    libCheck("swipe: reset forgets it", t == SwipeTracker() && !t.isSideways)

    // ---------- the model the events call ----------
    func model(pixels: CGSize? = CGSize(width: 2000, height: 1000)) -> (PictureZoomModel, () -> [Int]) {
        let m = PictureZoomModel(); var got: [Int] = []
        m.step = { got.append($0) }
        m.load(pixels: pixels, viewport: box)
        return (m, { got })
    }
    var now: TimeInterval = 100
    func swipe(_ m: PictureZoomModel, dx: CGFloat, n: Int = 12, dy: CGFloat = 0, began: Bool = true, momentum: Bool = false) -> Bool {
        var took = false
        for i in 0..<n { now += 0.016; if m.scroll(dx: dx, dy: dy, fingerDX: dx, at: now, began: began && i == 0, momentum: momentum) { took = true } }
        return took
    }
    do {
        let (m, steps) = model()
        libCheck("model: the picture is fitted to the box", near(m.content.width, 800) && near(m.content.height, 400), "\(m.content)")
        libCheck("model: a swipe on the whole picture opens the next item, once", swipe(m, dx: -8) && steps() == [1])
        now += 1
        libCheck("model: and the other way opens the previous one", swipe(m, dx: 8) && steps() == [1, -1])
    }
    do {
        // The row of pictures follows the fingers, is half across at the distance where the swipe commits, and is let go when it does.
        let (m, steps) = model()
        now += 1
        _ = swipe(m, dx: -4, n: 5)
        libCheck("row: it follows the fingers, to the left for fingers going left", m.drag < 0 && steps().isEmpty && m.following, "\(m.drag)")
        let part = m.drag
        _ = m.scroll(dx: -4, dy: 0, fingerDX: -4, at: now + 0.1, began: false, momentum: false)
        libCheck("row: and goes further as they go further", m.drag < part, "\(part) -> \(m.drag)")
        _ = swipe(m, dx: -4, n: 30, began: false)
        libCheck("row: the swipe commits once, and the row is let go in the same turn, to be animated to its new place", steps() == [1] && m.drag == 0 && m.settling && !m.following, "\(steps()) \(m.drag)")
        now += 1
        let (end, endSteps) = model()
        end.canStep = { _ in false }
        _ = swipe(end, dx: -4, n: 5)
        let atEnd = end.drag
        let (mid, _) = model(); _ = swipe(mid, dx: -4, n: 5)
        libCheck("row: at the end of the strip it gives a third as far", atEnd < 0 && abs(atEnd) < abs(mid.drag) * 0.4, "\(atEnd) vs \(mid.drag)")
        _ = swipe(end, dx: -4, n: 30, began: false)
        libCheck("row: and no item opens, and the row springs back", endSteps().isEmpty && end.drag == 0 && end.settling, "\(endSteps()) \(end.drag)")
        now += 1
        let (lift, _) = model()
        _ = swipe(lift, dx: -3, n: 4)
        _ = lift.scroll(dx: 0, dy: 0, fingerDX: 0, at: now + 0.2, began: false, momentum: false, ended: true)
        libCheck("row: fingers lifted after a short pull let it go", lift.drag == 0 && lift.settling)
        now += 1
        let (still, _) = model(); still.followsFingers = false
        _ = swipe(still, dx: -4, n: 5)
        libCheck("row: with Reduce Motion it stays put", still.drag == 0)
        now += 1
        let (zoomedIn, _) = model()
        zoomedIn.pinch(1, about: .zero, at: now, began: true, ended: true); now += 1
        _ = swipe(zoomedIn, dx: -4, n: 10)
        libCheck("row: zoomed in, the picture is panned and the row does not move", zoomedIn.drag == 0)
    }
    do {
        let (m, steps) = model()
        now += 1
        m.pinch(1, about: .zero, at: now, began: true, ended: false); m.pinch(0, about: .zero, at: now + 0.01, began: false, ended: true)
        libCheck("model: a pinch zooms", m.zoom.scale == 2, "\(m.zoom.scale)")
        now += 1
        libCheck("model: two fingers move the picture instead of changing item once zoomed in", swipe(m, dx: -8, n: 20) && steps().isEmpty && m.zoom.offset.x < 0, "\(steps()) \(m.zoom.offset)")
        libCheck("model: it moves the way the content is pulled (the deltas the system gives)", { let before = m.zoom.offset.x; now += 1; _ = swipe(m, dx: 5, n: 4); return m.zoom.offset.x > before }())
        libCheck("model: panning stops at the picture's edge, a hard swipe at the edge changes nothing and still no item", { now += 1; _ = swipe(m, dx: -50, n: 60); let l = PictureZoom.limit(content: m.content, scale: m.zoom.scale, in: box); return abs(m.zoom.offset.x) <= l.width + 0.001 && steps().isEmpty }())
        now += 1
        m.pinch(-0.5, about: .zero, at: now, began: true, ended: false); m.pinch(0, about: .zero, at: now + 0.01, began: false, ended: true)
        libCheck("model: pinching back to the whole picture gives the swipe back", !m.zoom.isZoomed && { now += 1; _ = swipe(m, dx: -8); return steps() == [1] }(), "\(m.zoom) \(steps())")
    }
    do {
        let (m, steps) = model()
        now += 1
        let t0 = now
        m.pinch(0.3, about: .zero, at: t0, began: true, ended: false)
        libCheck("model: while the fingers are pinching a scroll is not a swipe and is not taken", !swipe(m, dx: -8, n: 20) && steps().isEmpty)
        libCheck("model: a pinch is on while it goes, and lapses if its last event never came, so it cannot hold scrolling off for good", m.pinching(at: t0 + 0.2) && !m.pinching(at: t0 + 0.6))
        libCheck("model: after it lapses a scroll is taken again (it moves the zoomed picture)", { let before = m.zoom.offset; _ = m.scroll(dx: -20, dy: 0, fingerDX: -20, at: t0 + 1, began: true, momentum: false); return m.zoom.offset != before }())
    }
    do {
        let (m, steps) = model()
        now += 1
        libCheck("model: a mostly up and down drag on the whole picture is left alone, so the page can scroll", !swipe(m, dx: -1, dy: 30) && steps().isEmpty)
        now += 1
        libCheck("model: a sideways drag is taken even before the distance, so nothing scrolls under it", swipe(m, dx: -3, n: 4))
    }
    do {
        let (m, _) = model()
        libCheck("model: smart zoom goes in at the fingers and out again", { m.smartZoom(about: CGPoint(x: 100, y: 0)); let inn = m.zoom.scale; m.smartZoom(about: .zero); return inn == PictureZoomModel.smartScale && m.zoom == PictureZoom() }())
        let (u, steps) = model(pixels: nil)
        u.pinch(1, about: .zero, at: 1, began: true, ended: true)
        libCheck("model: a picture whose size is not known does not zoom and does not crash", u.zoom == PictureZoom() && u.content == .zero)
        now += 1
        _ = swipe(u, dx: -8)
        libCheck("model: and it still swipes", steps() == [1])
    }
    do {
        let (m, _) = model(pixels: CGSize(width: 6000, height: 3000))
        libCheck("model: the usual decode while it is whole", m.decodePixels(base: 1800) == 1800)
        m.pinch(0.2, about: .zero, at: 1, began: true, ended: false)
        libCheck("model: a small zoom keeps the usual decode", m.decodePixels(base: 1800) == 1800)
        m.pinch(1, about: .zero, at: 1.1, began: false, ended: true)
        libCheck("model: zoomed in asks for a larger decode, capped", m.decodePixels(base: 1800) == PictureZoomModel.sharpPixels, "\(m.decodePixels(base: 1800))")
        m.pinch(-0.9, about: .zero, at: 2, began: true, ended: true)
        libCheck("model: and keeps it after zooming back out, so it is not decoded twice", m.zoom == PictureZoom() && m.decodePixels(base: 1800) == PictureZoomModel.sharpPixels)
        let (small, _) = model(pixels: CGSize(width: 1000, height: 500))
        small.pinch(3, about: .zero, at: 1, began: true, ended: true)
        libCheck("model: a small picture is never asked for more pixels than it has", small.decodePixels(base: 800) == 1000 && small.decodePixels(base: 1800) == 1800)
    }
    do {
        // The swipe that opened an item is still going: the fingers are down and the drag goes on. It must not count again for the new item.
        let (m, steps) = model()
        m.itemChanged(to: 1)
        now += 1
        _ = swipe(m, dx: -8, n: 12)
        m.itemChanged(to: 2)      // what the page does when the step opens the next item
        let tookRest = swipe(m, dx: -8, n: 40, began: false)
        libCheck("model: the rest of a drag that already changed the item does not change it again, and is still kept from scrolling the page", steps() == [1] && tookRest, "\(steps()) \(tookRest)")
        // The tail of it, as momentum, is not a swipe either.
        libCheck("model: and its momentum tail does not either", { _ = swipe(m, dx: -8, n: 40, began: false, momentum: true); return steps() == [1] }(), "\(steps())")
        now += 1
        libCheck("model: a new touch after that is a new swipe", { _ = swipe(m, dx: -8, n: 12); return steps() == [1, 1] }(), "\(steps())")
    }
    do {
        let (m, _) = model()
        m.itemChanged(to: 1)
        m.pinch(1, about: .zero, at: 1, began: true, ended: true)
        libCheck("model: an item opens whole, not at the last item's zoom", m.zoom(for: 1).scale == 2 && m.zoom(for: 2) == PictureZoom(), "\(m.zoom(for: 2))")
        m.itemChanged(to: 2)
        libCheck("model: and once the stage knows the new item its zoom and sharp decode are reset", m.zoom == PictureZoom() && m.zoom(for: 2) == PictureZoom() && m.decodePixels(base: 1800) == 1800)
    }
    do {
        let (m, _) = model()
        m.pinch(3, about: CGPoint(x: -390, y: -190), at: 1, began: true, ended: true)
        m.resized(to: CGSize(width: 400, height: 300))
        let l = PictureZoom.limit(content: m.content, scale: m.zoom.scale, in: CGSize(width: 400, height: 300))
        libCheck("model: a smaller window pulls the picture back inside the box", abs(m.zoom.offset.x) <= l.width + 0.001 && abs(m.zoom.offset.y) <= l.height + 0.001 && near(m.content.width, 400))
    }

    // ---------- the page ----------
    // The pixel size is read from the file's header, with the turn applied.
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        rig.model.libraryProject = h
        let st = LibraryState(model: rig.model); st.projectChanged()
        let pic = rig.model.items.first { $0.project == h && $0.kind == .frame }!
        let url = rig.model.vault.shownImageURL(pic)
        libCheck("page: a saved picture's size is read from its file", url.flatMap { LibraryThumbnailCache.pixelSize(of: $0) } == CGSize(width: 960, height: 600), "\(String(describing: url.flatMap { LibraryThumbnailCache.pixelSize(of: $0) }))")
        libCheck("page: a missing file has no size", LibraryThumbnailCache.pixelSize(of: URL(fileURLWithPath: "/nonexistent/x.png")) == nil)

        // Draw the page's stage and read what is on the screen. Zoomed in, the middle of the picture is bigger, so a mark at the picture's
        // edge moves out of the box.
        let zoomer = PictureZoomModel()
        let size = CGSize(width: 800, height: 600)
        let host = NSHostingView(rootView: LibraryPictureStage(state: st, item: pic, url: url, zoomer: zoomer) { _ in Color.clear }.frame(width: size.width, height: size.height).background(Color.white))
        let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: .aqua); win.contentView = host; win.isReleasedWhenClosed = false; host.frame = NSRect(origin: .zero, size: size)
        for _ in 0..<40 { libSpin(1); if zoomer.viewport == size, zoomer.pixelSize(of: url!) != nil { break } }
        libSpin(6)
        func render() -> NSBitmapImageRep? {
            guard let frame = win.contentView?.superview, let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { return nil }
            frame.cacheDisplay(in: frame.bounds, to: rep); return rep
        }
        // How much of the box is not white: the picture's own area (it is a gradient, nothing in it is pure white at its edge).
        func inked(_ rep: NSBitmapImageRep, _ rect: CGRect) -> Double {
            let s = CGFloat(rep.pixelsWide) / size.width
            var n = 0, total = 0
            for y in stride(from: Int(rect.minY * s), to: Int(rect.maxY * s), by: 6) { for x in stride(from: Int(rect.minX * s), to: Int(rect.maxX * s), by: 6) {
                total += 1
                if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.redComponent < 0.97 || c.greenComponent < 0.97 || c.blueComponent < 0.97 { n += 1 }
            } }
            return total == 0 ? 0 : Double(n) / Double(total)
        }
        guard let whole = render() else { libCheck("page: the stage can be drawn", false); return }
        // 960 x 600 is 1.6, the box is 800 x 600 (1.33), so the picture is 800 x 500 with 50 points of white above and below.
        let bar = CGRect(x: 100, y: 10, width: 600, height: 30)
        libCheck("page: the picture is fitted whole at first: white above it, picture in the middle", inked(whole, bar) < 0.05 && inked(whole, CGRect(x: 100, y: 200, width: 600, height: 200)) > 0.9, "\(inked(whole, bar)) \(inked(whole, CGRect(x: 100, y: 200, width: 600, height: 200)))")
        zoomer.pinch(1, about: .zero, at: 1, began: true, ended: true)
        libSpin(4)
        if let zoomed = render() {
            libCheck("page: zoomed in, the picture grows to fill that space", zoomer.zoom.scale == 2 && inked(zoomed, bar) > 0.9, "scale \(zoomer.zoom.scale) \(inked(zoomed, bar))")
        } else { libCheck("page: the zoomed stage can be drawn", false) }
        // Moved as far as it goes, the picture's edge meets the box's edge, so no white shows on that side. Fully left: the right edge is in view.
        zoomer.scroll(dx: -99_999, dy: 0, fingerDX: -99_999, at: 50, began: true, momentum: false)
        libSpin(4)
        if let moved = render() {
            libCheck("page: moved as far as it goes, the picture still covers the left and right of the box", inked(moved, CGRect(x: 0, y: 200, width: 30, height: 200)) > 0.9 && inked(moved, CGRect(x: 770, y: 200, width: 30, height: 200)) > 0.9)
        } else { libCheck("page: the moved stage can be drawn", false) }

        // A swipe, from the page, moves to the older neighbour and a swipe back returns. Both go through the same call as the arrow keys.
        st.open(item: rig.model.items.filter { $0.project == h }[3].id)
        let from = st.selectedID
        let live = PictureZoomModel(); live.load(pixels: CGSize(width: 960, height: 600), viewport: size)
        live.step = { _ = st.openNeighbour($0) }
        now += 1
        _ = swipe(live, dx: -8)
        libCheck("page: a swipe left opens the same item the Right arrow would", st.selectedID == st.neighbour(of: from!, 1) && st.selectedID != from, "\(String(describing: from)) -> \(String(describing: st.selectedID))")
    }

    // ---------- the source: what a drawn check cannot see ----------
    let stage = (try? String(contentsOfFile: "Sources/AnnoteApp/Library/LibraryPictureStage.swift", encoding: .utf8)) ?? ""
    let pageSrc = (try? String(contentsOfFile: "Sources/AnnoteApp/Library/LibraryItemPage.swift", encoding: .utf8)) ?? ""
    // The page must NOT key the stage by the item: a new stage would have a new tracker and count the rest of a drag as a second swipe.
    // Read the lines of `preview` only: the detail column below has its own `.id(item.id)`, which is fine.
    let previewSrc = pageSrc.components(separatedBy: "private var preview: some View {").dropFirst().first?.components(separatedBy: "\n    }\n").first ?? ""
    libCheck("source: the item page draws its picture through the stage and does not key the stage by the item", previewSrc.contains("LibraryPictureStage(") && !previewSrc.contains(".id("), previewSrc)
    libCheck("source: the monitor listens for pinch, smart zoom and scroll, and only a trackpad's precise scroll", stage.contains("[.scrollWheel, .magnify, .smartMagnify]") && stage.contains("hasPreciseScrollingDeltas"))
    libCheck("source: the monitor works from the pointer being inside the stage, so the strip and the note beside it still scroll", stage.contains("guard bounds.contains(p) else { return false }") && stage.contains("e.window === window"))
    libCheck("source: the monitor is removed with the view", stage.contains("dismantleNSView") && stage.contains("NSEvent.removeMonitor"))
}
