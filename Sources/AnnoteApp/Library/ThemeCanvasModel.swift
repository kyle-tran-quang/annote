import SwiftUI
import AppKit
import AnnoteCore

/// What the Themes canvas is showing: where every theme and item sits (`ThemeCanvasLayout`), how the window looks at it (`CanvasView`),
/// and what the pointer is on (`ThemeFocus`). Owned by `LibraryState`, not by the view, so opening an item and coming back keeps the
/// person where they were. Nothing here is stored: the layout is worked out from the themes and the view starts again with the project.
///
/// The zoom pill drives it. Its four stops are four scales (`CanvasView.stopScale`), Big picture being the whole canvas. A pinch or a scroll
/// moves the scale freely, and the pill follows to the nearest stop. `lastStop` is what stops the two chasing each other: a stop the canvas
/// reported itself does not animate the canvas again.
@MainActor final class ThemeCanvasModel: ObservableObject {
    @Published private(set) var layout = ThemeCanvasLayout.empty
    @Published private(set) var view = CanvasView()
    @Published var focus = ThemeFocus.none
    private(set) var viewport = CGSize.zero
    /// Off in checks and with Reduce Motion: a stop then jumps.
    var animates = true
    /// The stop (0 Close-up to 3 Big picture) the canvas is nearest to, after the person pinched or scrolled.
    var onStop: (Int) -> Void = { _ in }

    static let padding: CGFloat = 90
    static let tweenSeconds = 0.32
    private var themes: [LibraryTheme] = []
    @Published private(set) var placed = false
    private(set) var lastStop = 0
    private var tween: Timer?
    private var dragStart: CanvasView?
    /// True while a drag is moving the canvas. Hover does not change then: cards slide under a still pointer.
    private(set) var isDragging = false
    private var dragEndedAt = Date.distantPast
    /// True during a drag and for a moment after it. A card's click is ignored then, so letting go of a drag over a card does not open it.
    /// ASSUMED: SwiftUI may deliver the card's tap as well as the drag's end. Not seen either way, because a shell cannot drag.
    var justDragged: Bool { isDragging || Date().timeIntervalSince(dragEndedAt) < 0.25 }

    var home: CanvasView { .home(layout.bounds, in: viewport, padding: Self.padding) }
    /// Zoomed out as far as half the whole-canvas view, so a person can pull back to see it with room round it.
    var minScale: CGFloat { max(CanvasView.floorScale, home.scale * 0.5) }
    var centre: CGPoint { CGPoint(x: viewport.width / 2, y: viewport.height / 2) }

    deinit { tween?.invalidate() }

    // MARK: following the themes and the window

    /// Called when the view appears and whenever the themes or the size change. The first call with something to show sets the first view.
    func sync(themes new: [LibraryTheme], viewport size: CGSize, stop: Int) {
        var relaid = false
        if new != themes { themes = new; layout = new.isEmpty ? .empty : .make(new); relaid = true }
        if size != viewport {
            // A resize keeps the middle of the view where it was.
            if placed { view = view.panned(by: CGSize(width: (size.width - viewport.width) / 2, height: (size.height - viewport.height) / 2)) }
            viewport = size
        }
        if !placed {
            guard !layout.clusters.isEmpty, viewport.width > 0, viewport.height > 0 else { return }
            lastStop = stop
            view = stopView(stop, centre: layout.clusters.first?.hub)
            placed = true
        } else if relaid {
            if layout.clusters.isEmpty { placed = false } else { view = view.keeping(layout.bounds, in: viewport) }
        }
    }

    /// The project changed: nothing of the last one carries over.
    func reset() {
        cancelTween(); dragStart = nil; isDragging = false
        themes = []; layout = .empty; view = CanvasView(); focus = .none; placed = false; relCache = nil
    }

    // MARK: the pill

    /// The view at stop `k`. Big picture is the whole canvas. A closer stop keeps `centre` (a world point) in the middle, by default
    /// whatever is in the middle now, so stepping the pill zooms into what the person is looking at.
    func stopView(_ k: Int, centre c: CGPoint? = nil) -> CanvasView {
        if k >= 3 { return home }
        let s = CanvasView.stopScale(k, big: home.scale)
        let w = c ?? view.toWorld(centre)
        return CanvasView(scale: s, offset: CGPoint(x: centre.x - w.x * s, y: centre.y - w.y * s)).keeping(layout.bounds, in: viewport)
    }

    /// The pill moved to stop `k`.
    func stopChanged(_ k: Int) {
        guard placed, k != lastStop else { return }
        lastStop = k
        animate(to: stopView(k))
    }

    // MARK: moving

    func pan(by d: CGSize) {
        guard placed else { return }
        cancelTween(); view = view.panned(by: d).keeping(layout.bounds, in: viewport)
    }
    func zoom(by factor: CGFloat, about p: CGPoint) {
        guard placed, factor > 0, factor.isFinite else { return }
        cancelTween(); view = view.zoomed(by: factor, about: p, minScale: minScale).keeping(layout.bounds, in: viewport)
        reportStop()
    }
    /// A scroll: it moves the canvas, and with Command or Control held it zooms into the pointer instead (the way Figma and Maps do for a mouse).
    /// A mouse wheel gives whole lines, so it is scaled up. A trackpad gives points.
    func scroll(dx: CGFloat, dy: CGFloat, precise: Bool, zooming: Bool, about p: CGPoint) {
        let k: CGFloat = precise ? 1 : 8
        if zooming { zoom(by: exp(dy * k * 0.01), about: p) } else { pan(by: CGSize(width: dx * k, height: dy * k)) }
    }
    /// A drag on the canvas. `t` is the whole drag so far, so the pan does not drift.
    func drag(_ t: CGSize) {
        guard placed else { return }
        if dragStart == nil { cancelTween(); dragStart = view; isDragging = true; focus = .none }
        if let s = dragStart { view = s.panned(by: t).keeping(layout.bounds, in: viewport) }
    }
    func endDrag() { if isDragging { dragEndedAt = Date() }; dragStart = nil; isDragging = false }

    private func reportStop() {
        let k = CanvasView.nearestStop(scale: view.scale, big: home.scale)
        if k != lastStop { lastStop = k; onStop(k) }
    }

    // MARK: animation

    func animate(to target: CanvasView) {
        cancelTween()
        guard animates, target != view, viewport.width > 0 else { view = target; return }
        let from = view, start = Date()
        tween = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { t.invalidate(); return }
                let x = min(1, Date().timeIntervalSince(start) / Self.tweenSeconds)
                if x >= 1 { self.view = target; self.cancelTween(); return }
                self.view = from.blended(to: target, t: CGFloat(1 - pow(1 - x, 3)), in: self.viewport)
            }
        }
    }
    private func cancelTween() { tween?.invalidate(); tween = nil }
    var isAnimating: Bool { tween != nil }

    // MARK: the lines

    private var relCache: (sig: Int, themes: [LibraryTheme], rel: ItemRelations)?
    /// Worked out again only when something the grouping reads has changed, so hovering one card after another does not read every item.
    func relations(for items: [Item]) -> ItemRelations {
        let sig = ThemeGrouper.signature(of: items)
        if let c = relCache, c.sig == sig, c.themes == themes { return c.rel }
        let r = ItemRelations(items: items, themes: themes)
        relCache = (sig, themes, r)
        return r
    }
    /// Lines are for looking closely. With the whole canvas in view (Big picture, or pulled back past it) they would be a tangle across every
    /// theme, so none are drawn there, hover or not (owner, 2026-12-12).
    var showsLinks: Bool { placed && CanvasView.nearestStop(scale: view.scale, big: home.scale) < 3 }
    /// The lines to draw now: those from the item under the pointer, none with the pointer on nothing or the whole canvas in view.
    func links(items: [Item]) -> [ThemeCanvasLayout.Link] {
        guard showsLinks, focus.focused(in: layout) != nil else { return [] }
        let rel = relations(for: items)
        return focus.links(in: layout, related: { rel.related(to: $0) })
    }

    // MARK: what is drawn

    struct Shown { var theme: String; var card: ThemeCanvasLayout.Card; var rect: CGRect }
    /// The cards that are in the window or near it, with where they are on screen. The view draws these and nothing else, so a big
    /// project does not draw hundreds of cards it cannot show.
    func shownCards(margin: CGFloat = 240) -> [Shown] {
        let screen = CGRect(origin: .zero, size: viewport).insetBy(dx: -margin, dy: -margin)
        var out: [Shown] = []
        for c in layout.clusters where view.toScreen(c.bounds).intersects(screen) {
            for card in c.cards {
                let r = view.toScreen(card.rect)
                if r.intersects(screen) { out.append(Shown(theme: c.themeID, card: card, rect: r)) }
            }
        }
        return out
    }
    func shownClusters(margin: CGFloat = 240) -> [ThemeCanvasLayout.Cluster] {
        let screen = CGRect(origin: .zero, size: viewport).insetBy(dx: -margin, dy: -margin)
        return layout.clusters.filter { view.toScreen($0.bounds).intersects(screen) }
    }

    /// The decoded size for a card drawn `width` points wide: twice that on a 2x screen, rounded up to a few sizes so a zoom does not decode
    /// every picture again at each step.
    static func pixelBucket(forWidth width: CGFloat) -> Int {
        let px = width * 2
        return px <= 128 ? 128 : px <= 256 ? 256 : px <= 512 ? 512 : 1024
    }

    /// A title as drawn at `scale`, measured with the real font: the box it takes (name over its lines, a gap and the count) and its style.
    /// `spokes` joins the lines to this box, so a line never ends inside the text.
    static func titleBox(name: String, count: Int, scale: CGFloat) -> (style: (font: CGFloat, countFont: CGFloat, wrap: CGFloat), gap: CGFloat, size: CGSize) {
        let st = ThemeCanvasLayout.titleStyle(name: name, scale: scale)
        let font = NSFont.systemFont(ofSize: st.font, weight: .semibold)
        let bound = (name as NSString).boundingRect(with: NSSize(width: st.wrap, height: 10_000), options: [.usesLineFragmentOrigin], attributes: [.font: font])
        let gap = st.font * 0.22
        let countW = (Words.Library.itemCount(count) as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: st.countFont, weight: .regular)]).width
        return (st, gap, CGSize(width: ceil(max(bound.width, countW)), height: ceil(bound.height) + gap + ceil(st.countFont * 1.25)))
    }
}
