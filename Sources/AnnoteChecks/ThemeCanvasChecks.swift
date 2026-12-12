import AppKit
import Foundation
import AnnoteCore
@testable import AnnoteApp

/// The Themes canvas (PRD 5.9, owner 2026-12-12): where things sit, how the window looks at them, what dims on hover, and the model that
/// the zoom pill, a pinch and a drag all move. Synthetic themes only.
///
/// NOT covered, and not provable from a shell: a real trackpad pinch, two-finger scroll and drag, and the pointer entering a card
/// (`onHover`). The scroll and pinch monitor (`CanvasEvents`) was not driven by an event: this machine cannot make a scroll or magnify
/// NSEvent for a window. What these checks run is the model those events call.
@MainActor func themeCanvasChecks() {
    func theme(_ name: String, _ ids: ClosedRange<Int>, other: Bool = false) -> LibraryTheme { LibraryTheme(name: name, items: Array(ids), isOther: other) }
    let themes = [theme("Onboarding", 100...113), theme("Pricing", 120...124), theme("Search", 130...132), theme("", 140...143, other: true)]
    let layout = ThemeCanvasLayout.make(themes)
    func near(_ a: CGFloat, _ b: CGFloat, _ e: CGFloat = 0.001) -> Bool { abs(a - b) <= e }
    func nearP(_ a: CGPoint, _ b: CGPoint, _ e: CGFloat = 0.001) -> Bool { near(a.x, b.x, e) && near(a.y, b.y, e) }

    // ---------- the layout ----------
    let allIDs = layout.clusters.flatMap { $0.cards.map(\.id) }
    libCheck("canvas layout: every item is on the canvas once", allIDs.sorted() == themes.flatMap(\.items).sorted(), "\(allIDs.count)")
    libCheck("canvas layout: one cluster per theme, in order, and Other says Other", layout.clusters.map(\.themeID) == themes.map(\.id) && layout.clusters.last?.title == Words.Library.otherTheme && layout.clusters.first?.title == "Onboarding")
    libCheck("canvas layout: the same themes give the same canvas", ThemeCanvasLayout.make(themes) == layout)
    libCheck("canvas layout: no themes give an empty canvas", ThemeCanvasLayout.make([]).clusters.isEmpty && ThemeCanvasLayout.make([LibraryTheme(name: "x", items: [])]).clusters.isEmpty)
    libCheck("canvas layout: the owner of an item is its theme", layout.owner[100] == themes[0].id && layout.owner[131] == themes[2].id && layout.owner[142] == "other" && layout.owner[999] == nil)

    // No two things overlap: cards, and the room kept for each title.
    var overlaps: [String] = []
    let things = layout.clusters.flatMap { c in [("title:\(c.themeID)", c.titleRect)] + c.cards.map { ("#\($0.id)", $0.rect) } }
    for i in things.indices { for j in things.indices where j > i && things[i].1.intersects(things[j].1) { overlaps.append("\(things[i].0) \(things[j].0)") } }
    libCheck("canvas layout: no card or title overlaps another", overlaps.isEmpty, "\(overlaps.prefix(4))")
    var tight: [String] = []
    for c in layout.clusters { for (i, a) in c.cards.enumerated() { for b in c.cards[(i + 1)...] where a.rect.insetBy(dx: -24, dy: -24).intersects(b.rect) { tight.append("#\(a.id) #\(b.id)") } } }
    libCheck("canvas layout: cards of one theme keep a gap", tight.isEmpty, "\(tight.prefix(4))")
    var close: [String] = []
    for (i, a) in layout.clusters.enumerated() { for b in layout.clusters[(i + 1)...] {
        let ra = [a.titleRect] + a.cards.map(\.rect), rb = [b.titleRect] + b.cards.map(\.rect)
        if ra.contains(where: { x in rb.contains { x.insetBy(dx: -100, dy: -100).intersects($0) } }) { close.append("\(a.themeID) \(b.themeID)") }
    } }
    libCheck("canvas layout: themes keep their distance from each other", close.isEmpty, "\(close)")
    // How far anything sticks out of the bounds. Edges are recomputed when a rectangle is moved, so a few billionths is rounding and a point is a bug.
    var overshoot: CGFloat = 0
    for c in layout.clusters { for r in [c.titleRect] + c.cards.map(\.rect) {
        overshoot = max(overshoot, layout.bounds.minX - r.minX, layout.bounds.minY - r.minY, r.maxX - layout.bounds.maxX, r.maxY - layout.bounds.maxY)
    } }
    libCheck("canvas layout: the bounds hold every card and title", overshoot < 0.001, "sticks out by \(overshoot)")
    libCheck("canvas layout: cards are scattered, not in one size or one row", Set(layout.clusters[0].cards.map { $0.rect.width }).count > 1 && Set(layout.clusters[0].cards.map { Int($0.rect.minY / 40) }).count > 3)

    // A newer item lands after the others and leaves them where they were round the title.
    let more = [LibraryTheme(name: "Onboarding", items: themes[0].items + [150])] + themes.dropFirst()
    let grown = ThemeCanvasLayout.make(more)
    libCheck("canvas layout: saving one more item leaves the others of its theme in place", Array(grown.clusters[0].cards.dropLast()) == layout.clusters[0].cards && grown.clusters[0].cards.last?.id == 150)

    // ---------- the lines: from one item to the ones it is related to ----------
    // The lines go where they are told (`ItemRelations` decides, and is checked below). Here: that they join the right cards, edge to edge.
    let from101 = layout.links(from: 101, to: [105, 121, 142, 9999, 101])
    libCheck("canvas lines: one per related item, in the order given, skipping itself and an item that is not on the canvas", from101.map(\.id) == [105, 121, 142], "\(from101.map(\.id))")
    libCheck("canvas lines: they reach across themes", Set(from101.compactMap { layout.owner[$0.id] }).count == 3)
    libCheck("canvas lines: an item that is not on the canvas, or no related item, has none", layout.links(from: 9999, to: [100]).isEmpty && layout.links(from: 101, to: []).isEmpty)
    let a101 = layout.card(101)!, a105 = layout.card(105)!
    let l105 = from101.first { $0.id == 105 }!
    libCheck("canvas lines: each starts on the edge of its own card and ends on the edge of the other", {
        @MainActor func onEdge(_ p: CGPoint, _ r: CGRect) -> Bool {
            r.insetBy(dx: -0.01, dy: -0.01).contains(p) && (near(p.x, r.minX, 0.01) || near(p.x, r.maxX, 0.01) || near(p.y, r.minY, 0.01) || near(p.y, r.maxY, 0.01))
        }
        return onEdge(l105.from, a101.rect) && onEdge(l105.to, a105.rect)
    }())
    let dx = a105.center.x - a101.center.x, dy = a105.center.y - a101.center.y
    let cross = dx * (l105.from.y - a101.center.y) - dy * (l105.from.x - a101.center.x)
    libCheck("canvas lines: and run along the line between the two middles", abs(cross) < 1, "\(cross)")
    libCheck("canvas lines: the same canvas gives the same lines", layout.links(from: 101, to: [105, 121, 142]) == from101)
    let r = CGRect(x: 0, y: 0, width: 100, height: 50)
    libCheck("canvas lines: the edge point of a rectangle, from its middle", nearP(ThemeCanvasLayout.edgePoint(of: r, toward: CGPoint(x: 500, y: 25)), CGPoint(x: 100, y: 25)) && nearP(ThemeCanvasLayout.edgePoint(of: r, toward: CGPoint(x: 50, y: -300)), CGPoint(x: 50, y: 0)) && nearP(ThemeCanvasLayout.edgePoint(of: r, toward: CGPoint(x: 50, y: 25)), CGPoint(x: 50, y: 25)))

    // ---------- what is related (ItemRelations) ----------
    // Forty invented items. #1 to #3 are about "checkout" and share the word "carousel" with #20. #4 and #5 share only the app. #6 and #7 share
    // a word that most items have. Nothing here is real data.
    var rn = 0
    func note(_ text: String, app: String? = nil, site: String? = nil, title: String = "") -> Item {
        rn += 1
        return Item(id: rn, kind: .note, title: title.isEmpty ? text : title, created: Date(timeIntervalSince1970: 1_700_000_000 + Double(rn)), note: text, props: Props(site: site, app: app), project: "p")
    }
    var pool: [Item] = [
        note("Checkout copy too long, carousel dropped"),         // 1
        note("Checkout steps cut to three"),                      // 2
        note("Checkout button moved up"),                         // 3
        note("", app: "Preview", title: "Screenshot of Preview"), // 4
        note("", app: "Preview", title: "Screenshot of Preview"), // 5
        note("Spacing pass, shared tokens"),                      // 6
        note("Spacing pass, shared tokens again"),                // 7
    ]
    for i in 8..<20 { pool.append(note("Filler idea number\(i) shared tokens")) }
    pool.append(note("Rejected the carousel, copy too long"))     // 20
    for i in 21...40 { pool.append(note("Unrelated thought\(i) about shared tokens")) }
    let poolThemes = ThemeGrouper.group(pool)
    let rel = ItemRelations(items: pool, themes: poolThemes)
    libCheck("related: items that share two rare words are related", rel.related(to: 20).first == 1, "\(rel.related(to: 20))")
    libCheck("related: it works both ways", rel.related(to: 1).contains(20))
    func tiny(_ texts: [(String, String?)]) -> (items: [Item], rel: ItemRelations) {
        // Ten unrelated fillers, so a word shared by two items is rare and weighs well over the cut. Ids are the ones `note` hands out.
        var made = texts.map { note($0.0, app: $0.1) }
        made += (0..<10).map { note("Filler\($0) gamma\($0) delta\($0)") }
        return (made, ItemRelations(items: made, themes: []))
    }
    let one = tiny([("Zebra idea", nil), ("Zebra plan", nil)])
    libCheck("related: one shared word alone is not a line, however rare it is", one.rel.related(to: one.items[0].id).isEmpty && one.rel.related(to: one.items[1].id).isEmpty, "\(one.rel.related(to: one.items[0].id))")
    let two = tiny([("Zebra idea alpha", nil), ("Zebra plan alpha", nil)])
    libCheck("related: two shared words are a line, from both ends", two.rel.related(to: two.items[0].id) == [two.items[1].id] && two.rel.related(to: two.items[1].id) == [two.items[0].id], "\(two.rel.related(to: two.items[0].id))")
    let word = tiny([("Zebra idea", "Preview"), ("Zebra plan", "Preview")])
    libCheck("related: one shared word and one shared source are a line", word.rel.related(to: word.items[0].id) == [word.items[1].id], "\(word.rel.related(to: word.items[0].id))")
    let appOnly = tiny([("", "Preview"), ("", "Preview")])
    libCheck("related: a shared source with no word is not a line", appOnly.rel.related(to: appOnly.items[0].id).isEmpty)
    let uneven = tiny([("Zebra idea alpha beta", nil), ("Zebra plan alpha beta", nil), ("Zebra other", nil)])
    libCheck("related: a weak line is dropped when the item has a much stronger one", uneven.rel.related(to: uneven.items[0].id) == [uneven.items[1].id], "\(uneven.rel.related(to: uneven.items[0].id))")
    libCheck("related: and an item with one clear match draws one line", uneven.rel.related(to: uneven.items[2].id).count <= 1, "\(uneven.rel.related(to: uneven.items[2].id))")
    libCheck("related: a word most items have relates nothing", !rel.related(to: 6).contains { $0 >= 8 && $0 != 20 } && rel.related(to: 6).allSatisfy { $0 == 7 || $0 < 8 }, "\(rel.related(to: 6))")
    libCheck("related: a shared source alone makes no line", rel.related(to: 4).isEmpty && rel.related(to: 5).isEmpty, "\(rel.related(to: 4))")
    libCheck("related: an item is never related to itself", pool.allSatisfy { !rel.related(to: $0.id).contains($0.id) })
    libCheck("related: each item has at most 4 lines", pool.allSatisfy { rel.related(to: $0.id).count <= ItemRelations.limit })
    libCheck("related: an item that is not here, or has nothing to share, has none", rel.related(to: 9999).isEmpty && ItemRelations(items: [], themes: []).related(to: 1).isEmpty)
    var same = true
    for k in 0..<5 {
        var rng = LibSplitMix(s: UInt64(k + 11)); var arr = pool
        for i in stride(from: arr.count - 1, to: 0, by: -1) { arr.swapAt(i, Int(rng.next() * Double(i + 1)) % (i + 1)) }
        let again = ItemRelations(items: arr, themes: ThemeGrouper.group(arr))
        if pool.contains(where: { again.related(to: $0.id) != rel.related(to: $0.id) }) { same = false }
    }
    libCheck("related: shuffled input gives the same lines", same)
    libCheck("related: the same items give the same lines every time", pool.allSatisfy { ItemRelations(items: pool, themes: poolThemes).related(to: $0.id) == rel.related(to: $0.id) })
    // The word that names an item's theme is left out for that item, so a line says something the cluster does not. Three Onboarding notes
    // share "onboarding" and one more word, "tour". With the theme's name counted that is two things and a line. Left out it is one, so no line.
    // The Pricing notes below carry "carousel" and "review" with an Onboarding note, which is two things that are NOT a theme's name: a line.
    let own: [Item] = [note("Onboarding tour start"), note("Onboarding tour middle"), note("Onboarding tour end"), note("Onboarding carousel review"),
                       note("Pricing table carousel review"), note("Pricing page"), note("Pricing tiers"), note("Pricing plans")] + (0..<16).map { note("Noise\($0) word\($0)") }
    let ownThemes = ThemeGrouper.group(own)
    let named = Dictionary(uniqueKeysWithValues: ownThemes.map { ($0.name, Set($0.items)) })
    libCheck("related: the themes the checks below rely on are the ones they name", named["Onboarding"] == Set(own[0...3].map(\.id)) && named["Pricing"] == Set(own[4...7].map(\.id)), "\(named.mapValues(\.count))")
    let ownRel = ItemRelations(items: own, themes: ownThemes)
    let counted = ItemRelations(items: own, themes: [])
    libCheck("related: counting the theme's own name, two Onboarding notes would be tied by it and 'tour'", counted.related(to: own[0].id).contains(own[1].id), "\(counted.related(to: own[0].id))")
    libCheck("related: leaving it out, they share one thing and are not tied", !ownRel.related(to: own[0].id).contains(own[1].id) && !ownRel.related(to: own[1].id).contains(own[0].id), "\(ownRel.related(to: own[0].id))")
    libCheck("related: two words they share beyond a theme's name still tie items across themes", ownRel.related(to: own[3].id).contains(own[4].id) && ownRel.related(to: own[4].id).contains(own[3].id), "\(ownRel.related(to: own[3].id)) \(ownRel.related(to: own[4].id))")
    libCheck("related: ThemeGrouper's own signature ignores a star and a date and sees a note", {
        var x = pool; x[0].starred = true; x[1].created = Date(timeIntervalSince1970: 5)
        var y = pool; y[2].note = "changed"
        return ThemeGrouper.signature(of: x) == ThemeGrouper.signature(of: pool) && ThemeGrouper.signature(of: y) != ThemeGrouper.signature(of: pool)
    }())

    // ---------- titles ----------
    let ratios = [0.2, 0.5, 5].map { s -> CGFloat in let st = ThemeCanvasLayout.titleStyle(name: "A fairly long theme name", scale: CGFloat(s)); return st.wrap / st.font }
    libCheck("canvas titles: the wrap grows and shrinks with the type, so the line breaks are the same at every zoom", near(ratios[0], ratios[1], 0.001) && near(ratios[1], ratios[2], 0.001), "\(ratios)")
    let small = ThemeCanvasLayout.titleStyle(name: "Pricing", scale: 0.01), big = ThemeCanvasLayout.titleStyle(name: "Pricing", scale: 10)
    libCheck("canvas titles: type is never smaller than 9 or larger than 22 points, half of what it was", near(small.font, 9) && near(big.font, 22))
    var broken: [String] = []
    for name in ["Search", "Harbor", "Onboarding", "Settings", "Pricing", "Other", "Label", "Kept", "Tested", "Accessibility", "Notifications"] {
        for sc in [0.05, 0.15, 0.25, 0.4, 0.7, 1.0, 1.5, 3.0] as [CGFloat] {
            let st = ThemeCanvasLayout.titleStyle(name: name, scale: sc)
            let real = (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: st.font, weight: .semibold)]).width
            if real > st.wrap { broken.append("\(name)@\(sc) \(Int(real)) > \(Int(st.wrap))") }
        }
    }
    libCheck("canvas titles: a one word name is never wider than the width it wraps to, so it does not break in the middle", broken.isEmpty, "\(broken.prefix(5))")
    libCheck("canvas titles: type grows between", ThemeCanvasLayout.titleStyle(name: "Pricing", scale: 0.3).font < ThemeCanvasLayout.titleStyle(name: "Pricing", scale: 0.45).font)

    // ---------- the view: zoom and pan ----------
    let v = CanvasView(scale: 1, offset: CGPoint(x: 10, y: 20))
    let p = CGPoint(x: 300, y: 200)
    libCheck("canvas view: screen and world convert both ways", nearP(v.toWorld(v.toScreen(CGPoint(x: 77, y: -31))), CGPoint(x: 77, y: -31)) && nearP(v.toScreen(CGPoint(x: 0, y: 0)), CGPoint(x: 10, y: 20)))
    let z = v.zoomed(to: 2, about: p, minScale: 0.1)
    libCheck("canvas view: zooming keeps the point under the pointer where it is", nearP(z.toWorld(p), v.toWorld(p)) && near(z.scale, 2))
    libCheck("canvas view: zoom stops at 3 and at the minimum", near(v.zoomed(to: 99, about: p, minScale: 0.1).scale, 3) && near(v.zoomed(to: 0.0001, about: p, minScale: 0.2).scale, 0.2) && near(v.zoomed(to: 0.0001, about: p, minScale: 0).scale, CanvasView.floorScale))
    libCheck("canvas view: panning moves the offset and not the scale", { let q = v.panned(by: CGSize(width: 5, height: -7)); return nearP(q.offset, CGPoint(x: 15, y: 13)) && q.scale == v.scale }())
    let vp = CGSize(width: 1000, height: 700), world = CGRect(x: -1500, y: -1000, width: 2800, height: 2000)
    let fit = CanvasView.home(world, in: vp, padding: 60)
    libCheck("canvas view: the whole canvas view shows all of it, centred, with room round it", { let s = fit.toScreen(world); return s.minX >= 59.9 && s.maxX <= 940.1 && s.minY >= 59.9 && s.maxY <= 640.1 && near(s.midX, 500, 0.01) && near(s.midY, 350, 0.01) }())
    libCheck("canvas view: a small canvas is not blown up", near(CanvasView.fitScale(of: CGRect(x: 0, y: 0, width: 100, height: 100), in: vp), 1))
    libCheck("canvas view: the whole canvas view is never closer than 0.7", near(CanvasView.home(CGRect(x: 0, y: 0, width: 100, height: 100), in: vp).scale, 0.7) && CanvasView.home(world, in: vp).scale < 0.7)
    let lost = CanvasView(scale: 1, offset: CGPoint(x: 5000, y: -4000)).keeping(CGRect(x: 0, y: 0, width: 1000, height: 1000), in: CGSize(width: 800, height: 600))
    libCheck("canvas view: a hard fling cannot lose the canvas", { let s = lost.toScreen(CGRect(x: 0, y: 0, width: 1000, height: 1000)); return s.minX <= 800 - 139 && s.maxY >= 139 }())
    let fine = CanvasView(scale: 1, offset: CGPoint(x: -100, y: -50))
    libCheck("canvas view: a view that already shows the canvas is left alone", fine.keeping(CGRect(x: 0, y: 0, width: 1000, height: 1000), in: CGSize(width: 800, height: 600)) == fine)

    // ---------- the four stops ----------
    for big in [0.2, 0.45, 0.7] as [CGFloat] {
        let s = (0...3).map { CanvasView.stopScale($0, big: big) }
        libCheck("canvas stops: \(big) goes from Close-up to the whole canvas in even steps", near(s[0], 1.5) && near(s[3], big) && s[0] > s[1] && s[1] > s[2] && s[2] > s[3] && near(s[0] / s[1], s[1] / s[2], 0.001) && near(s[1] / s[2], s[2] / s[3], 0.001), "\(s)")
        libCheck("canvas stops: \(big) every stop is nearest to itself", (0...3).allSatisfy { CanvasView.nearestStop(scale: s[$0], big: big) == $0 })
    }
    libCheck("canvas stops: a scale off the stops, or far outside them, lands on the nearest", CanvasView.nearestStop(scale: 99, big: 0.3) == 0 && CanvasView.nearestStop(scale: 0.001, big: 0.3) == 3 && CanvasView.nearestStop(scale: 0.5, big: 2) == 0)
    let mid = fit.blended(to: CanvasView(scale: 1.5, offset: .zero), t: 0.5, in: vp)
    libCheck("canvas stops: a blend starts at the view, ends at the target and moves evenly in scale between",
             fit.blended(to: CanvasView(scale: 1.5, offset: .zero), t: 0, in: vp).scale == fit.scale && near(fit.blended(to: CanvasView(scale: 1.5, offset: CGPoint(x: -300, y: -200)), t: 1, in: vp).scale, 1.5) && near(mid.scale, (fit.scale * 1.5).squareRoot(), 0.0001))

    // ---------- what the pointer is on ----------
    // Nothing is faded (owner, 2026-12-12). The item under the pointer is lifted, and only then are lines drawn.
    let none = ThemeFocus.none, onItem = ThemeFocus.item(101)
    let told: (Int) -> [Int] = { $0 == 101 ? [105, 121, 142] : $0 == 104 ? [100] : [] }
    libCheck("canvas hover: with the pointer on nothing no line is drawn and nothing is lifted", none.links(in: layout, related: told).isEmpty && (100...143).allSatisfy { !none.isFocused(item: $0, in: layout) } && none.focused(in: layout) == nil)
    libCheck("canvas hover: on an item, the lines are the ones from that item", onItem.links(in: layout, related: told) == from101 && !from101.isEmpty)
    libCheck("canvas hover: only the item under the pointer is lifted", onItem.isFocused(item: 101, in: layout) && (100...143).filter { $0 != 101 && onItem.isFocused(item: $0, in: layout) }.isEmpty)
    libCheck("canvas hover: an item that is gone lifts nothing and draws no line", !ThemeFocus.item(5555).isFocused(item: 5555, in: layout) && ThemeFocus.item(5555).links(in: layout, related: { _ in [100] }).isEmpty)
    libCheck("canvas hover: moving to another item moves the lines with it", ThemeFocus.item(104).links(in: layout, related: told).map(\.id) == [100] && ThemeFocus.item(104).links(in: layout, related: told) != from101)

    // ---------- the model ----------
    let m = ThemeCanvasModel(); m.animates = false
    var reported: [Int] = []
    m.onStop = { reported.append($0) }
    m.sync(themes: [], viewport: vp, stop: 3)
    libCheck("canvas model: no themes show nothing and every move is ignored", !m.placed && m.layout.clusters.isEmpty && { m.pan(by: CGSize(width: 9, height: 9)); m.zoom(by: 2, about: .zero); m.stopChanged(0); return m.view == CanvasView() }())
    m.sync(themes: themes, viewport: vp, stop: 3)
    libCheck("canvas model: the first view is the whole canvas", m.placed && m.view == m.home && m.view.scale <= 0.7 && m.layout.clusters.count == 4, "\(m.view)")
    let wide = m.view.toScreen(m.layout.bounds)
    libCheck("canvas model: the whole canvas is in the window with room round it", wide.minX >= 0 && wide.minY >= 0 && wide.maxX <= vp.width && wide.maxY <= vp.height, "\(wide)")
    let before = m.view.toWorld(m.centre)
    m.stopChanged(0)
    libCheck("canvas model: Close-up is 1.5 and keeps what was in the middle in the middle", near(m.view.scale, 1.5) && nearP(m.view.toWorld(m.centre), before, 1), "\(m.view.scale)")
    m.stopChanged(1); m.stopChanged(2)
    libCheck("canvas model: the stops between are at their own scales", near(m.view.scale, CanvasView.stopScale(2, big: m.home.scale), 0.0005))
    m.stopChanged(3)
    libCheck("canvas model: Big picture goes back to the whole canvas", m.view == m.home)
    libCheck("canvas model: the pill's own moves do not report back to the pill", reported.isEmpty, "\(reported)")

    m.zoom(by: 1.0001, about: p)
    libCheck("canvas model: a small zoom inside a stop reports nothing", reported.isEmpty)
    m.stopChanged(2)
    let w0 = m.view.toWorld(p), s0 = m.view.scale
    m.zoom(by: 1.2, about: p)
    libCheck("canvas model: a pinch zooms into the pointer", near(m.view.scale, s0 * 1.2, 0.0005) && nearP(m.view.toWorld(p), w0, 0.5), "\(m.view.scale) \(s0)")
    m.zoom(by: 20, about: p)
    libCheck("canvas model: a pinch that passes a stop reports it, once", reported == [0], "\(reported)")
    m.zoom(by: 1.01, about: p)
    libCheck("canvas model: and nothing more while it stays in that stop", reported == [0])
    m.zoom(by: 0.00001, about: p)
    libCheck("canvas model: zoomed out as far as it goes, the scale stops at half the whole canvas view", near(m.view.scale, m.minScale, 0.0001) && m.minScale < m.home.scale && reported.last == 3, "\(m.view.scale) \(m.minScale) \(reported)")
    m.zoom(by: .nan, about: p); m.zoom(by: -2, about: p); m.zoom(by: 0, about: p)
    libCheck("canvas model: a zoom that is not a number, or not positive, does nothing", near(m.view.scale, m.minScale, 0.0001))
    m.stopChanged(1)
    let o0 = m.view.offset
    m.pan(by: CGSize(width: 10, height: -5))
    libCheck("canvas model: a pan moves the view", nearP(m.view.offset, CGPoint(x: o0.x + 10, y: o0.y - 5)))
    m.pan(by: CGSize(width: 90_000, height: 90_000))
    libCheck("canvas model: a very long pan still leaves the canvas in view", { let s = m.view.toScreen(m.layout.bounds); return s.minX < vp.width && s.minY < vp.height }())
    m.stopChanged(3); m.stopChanged(1)          // a centred view: the pan above left it at the edge, where a pan is held back
    let sc = m.view
    m.scroll(dx: 4, dy: -3, precise: true, zooming: false, about: p)
    libCheck("canvas model: a two finger scroll moves the canvas by the distance", nearP(m.view.offset, CGPoint(x: sc.offset.x + 4, y: sc.offset.y - 3)) && m.view.scale == sc.scale)
    let sc2 = m.view
    m.scroll(dx: 0, dy: -1, precise: false, zooming: false, about: p)
    libCheck("canvas model: a mouse wheel moves it 8 times as far", nearP(m.view.offset, CGPoint(x: sc2.offset.x, y: sc2.offset.y - 8)))
    let sc3 = m.view.scale
    m.scroll(dx: 0, dy: 10, precise: true, zooming: true, about: p)
    libCheck("canvas model: Command or Control with a scroll zooms and does not move", near(m.view.scale, sc3 * exp(0.1), 0.001))

    m.focus = .item(101)
    let d0 = m.view
    m.drag(CGSize(width: 40, height: 10))
    libCheck("canvas model: a drag moves the canvas, and clears the hover, which would be a card sliding under a still pointer", nearP(m.view.offset, CGPoint(x: d0.offset.x + 40, y: d0.offset.y + 10)) && m.isDragging && m.focus == .none)
    m.drag(CGSize(width: 60, height: 10))
    libCheck("canvas model: a drag is measured from where it began, so it does not drift", nearP(m.view.offset, CGPoint(x: d0.offset.x + 60, y: d0.offset.y + 10)))
    m.endDrag()
    libCheck("canvas model: the end of a drag lets hover work again", !m.isDragging)
    libCheck("canvas model: a click right after a drag is ignored, so a drag over a card does not open it", m.justDragged)
    m.endDrag(); m.drag(.zero); m.endDrag()
    let quiet = ThemeCanvasModel(); quiet.sync(themes: themes, viewport: vp, stop: 3)
    libCheck("canvas model: a click with no drag is not ignored", !quiet.justDragged)

    m.stopChanged(3)
    // The lines are for looking closely: none with the whole canvas in view, hover or not (owner, 2026-12-12).
    let lineItems = (100...143).map { i in Item(id: i, kind: .note, title: "t\(i)", created: Date(timeIntervalSince1970: Double(i)), note: i < 114 ? "Alpha idea" : "", props: Props(), project: "p") }
    m.focus = .item(101)
    libCheck("canvas model: with the whole canvas in view no line is drawn, even with the pointer on an item", !m.showsLinks && m.links(items: lineItems).isEmpty)
    m.stopChanged(2)
    libCheck("canvas model: one stop closer the lines are allowed", m.showsLinks)
    libCheck("canvas model: and they are drawn for the item under the pointer", !m.links(items: lineItems).isEmpty && m.links(items: lineItems).count <= ItemRelations.limit, "\(m.links(items: lineItems).count)")
    m.focus = .none
    libCheck("canvas model: and none with the pointer on nothing", m.links(items: lineItems).isEmpty)
    m.stopChanged(0); m.focus = .item(101)
    libCheck("canvas model: close up they are drawn too", !m.links(items: lineItems).isEmpty)
    m.zoom(by: 0.0001, about: m.centre)
    libCheck("canvas model: pulled back past the whole canvas they go again", !m.showsLinks && m.links(items: lineItems).isEmpty)
    m.focus = .none; m.stopChanged(3)
    let total = m.layout.clusters.reduce(0) { $0 + $1.cards.count }
    libCheck("canvas model: the whole canvas draws every item", m.shownCards().count == total && m.shownClusters().count == 4)
    m.stopChanged(0)
    libCheck("canvas model: close up draws only the items near the window", m.shownCards().count < total && !m.shownCards().isEmpty && m.shownClusters().count <= 4, "\(m.shownCards().count) of \(total)")
    libCheck("canvas model: what is drawn is on, or just outside, the window", m.shownCards().allSatisfy { $0.rect.intersects(CGRect(origin: .zero, size: vp).insetBy(dx: -240, dy: -240)) })
    libCheck("canvas model: pictures are decoded at a few sizes", ThemeCanvasModel.pixelBucket(forWidth: 40) == 128 && ThemeCanvasModel.pixelBucket(forWidth: 100) == 256 && ThemeCanvasModel.pixelBucket(forWidth: 200) == 512 && ThemeCanvasModel.pixelBucket(forWidth: 300) == 1024)
    let tb = ThemeCanvasModel.titleBox(name: "Onboarding", count: 14, scale: 0.5), tb2 = ThemeCanvasModel.titleBox(name: "Onboarding", count: 14, scale: 1.2)
    libCheck("canvas model: a title's measured box is real and grows with the type", tb.size.width > 20 && tb.size.height > tb.style.font && tb2.size.width > tb.size.width)

    let keep = m.view.scale
    m.sync(themes: themes, viewport: CGSize(width: 1200, height: 800), stop: 3)
    libCheck("canvas model: a bigger window keeps the scale and the middle of the view", near(m.view.scale, keep) && m.viewport == CGSize(width: 1200, height: 800))
    m.sync(themes: [LibraryTheme(name: "Onboarding", items: themes[0].items + [150])] + themes.dropFirst(), viewport: CGSize(width: 1200, height: 800), stop: 3)
    libCheck("canvas model: a new item makes the canvas again and does not move the view's scale", near(m.view.scale, keep) && m.layout.clusters[0].cards.count == 15)
    m.reset()
    libCheck("canvas model: a new project starts clean", !m.placed && m.layout.clusters.isEmpty && m.view == CanvasView() && m.focus == .none && !m.isDragging)

    // ---------- the real window: the state, the pill and the page ----------
    let rig = LibRig(); defer { rig.cleanup() }
    let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
    rig.model.libraryProject = harbor
    UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary"); defer { UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary") }
    let c = LibraryWindowController(model: rig.model)
    c.show(); c.window!.setContentSize(NSSize(width: 1180, height: 760)); libSpin(10)
    defer { c.window?.close() }
    let st = c.state
    st.mode = .themes; libSpin(12)
    libCheck("canvas window: Themes opens on the whole project, every theme and item on it", st.canvas.placed && st.canvas.layout.clusters.count == st.themes.count && Set(st.canvas.layout.owner.keys) == Set(st.themes.flatMap(\.items)) && st.themeStop == .bigPicture, "\(st.canvas.placed) \(st.canvas.layout.clusters.count) \(st.themes.count)")
    libCheck("canvas window: the zoom pill is live in Themes, and in the Timeline, and not in Arrange", st.zoomPillEnabled && { st.mode = .arrange; let a = st.zoomPillEnabled; st.mode = .timeline; let t = st.zoomPillEnabled; st.mode = .themes; return !a && t }())
    libSpin(8)
    let tlStop = st.stop, saved = rig.defaults.integer(forKey: LibraryState.zoomKey)
    st.setThemeStop(.closeUp); libSpin(6)
    libCheck("canvas window: Close-up on the pill zooms the canvas", near(st.canvas.view.scale, 1.5, 0.01) && st.themeStop == .closeUp, "\(st.canvas.view.scale)")
    libCheck("canvas window: and leaves the Timeline's zoom, and what is remembered for it, alone", st.stop == tlStop && rig.defaults.integer(forKey: LibraryState.zoomKey) == saved)
    st.canvas.zoom(by: 0.05, about: st.canvas.centre)
    libCheck("canvas window: a pinch out moves the pill to the nearest stop", st.themeStop == .bigPicture, "\(st.themeStop)")
    st.setThemeStop(.small); libSpin(6)
    let kept = st.canvas.view
    st.mode = .timeline; libSpin(8); st.mode = .themes; libSpin(10)
    libCheck("canvas window: away to the Timeline and back keeps the view", near(st.canvas.view.scale, kept.scale, 0.001) && nearP(st.canvas.view.offset, kept.offset, 1) && st.themeStop == .small)
    if let first = st.canvas.layout.clusters.first?.cards.first?.id {
        st.open(item: first); libSpin(8); st.closeItem(); libSpin(8)
        libCheck("canvas window: opening an item and coming back keeps the view", near(st.canvas.view.scale, kept.scale, 0.001) && st.mode == .themes)
    }
    st.select(project: nil); libSpin(8)
    libCheck("canvas window: leaving the project clears the canvas and the pill", !st.canvas.placed && st.themeStop == .bigPicture && st.mode == .timeline)
}
