import Foundation
import CoreGraphics

// The Themes canvas (PRD 5.9, owner 2026-12-12: "some sort of a free canvas"). Pure geometry, no AppKit and no SwiftUI, so AnnoteChecks can
// run it on synthetic themes. Three pieces: where things sit (`ThemeCanvasLayout`), how the window looks at them (`CanvasView`), and what the
// pointer is on (`ThemeFocus`). A line is drawn only while the pointer is on an item, to the few items it shares most with (`ItemRelations`), not to its theme.
//
// "World" points are where things live on the canvas. "Screen" points are where they are drawn: `screen = world * scale + offset`.

// MARK: the window onto the canvas

/// Zoom and pan. Screen = world * scale + offset.
public struct CanvasView: Equatable, Sendable {
    public static let maxScale: CGFloat = 3
    /// The smallest scale anything may use, whatever the content size.
    public static let floorScale: CGFloat = 0.04
    public var scale: CGFloat
    public var offset: CGPoint
    public init(scale: CGFloat = 1, offset: CGPoint = .zero) { self.scale = scale; self.offset = offset }

    public func toScreen(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * scale + offset.x, y: p.y * scale + offset.y) }
    public func toWorld(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - offset.x) / scale, y: (p.y - offset.y) / scale) }
    public func toScreen(_ r: CGRect) -> CGRect { CGRect(x: r.minX * scale + offset.x, y: r.minY * scale + offset.y, width: r.width * scale, height: r.height * scale) }
    public func panned(by d: CGSize) -> CanvasView { CanvasView(scale: scale, offset: CGPoint(x: offset.x + d.width, y: offset.y + d.height)) }

    /// A new scale that keeps the world point under `anchor` where it is, so a pinch zooms into the pointer and not into a corner.
    public func zoomed(to newScale: CGFloat, about anchor: CGPoint, minScale: CGFloat) -> CanvasView {
        let s = min(Self.maxScale, max(max(minScale, Self.floorScale), newScale))
        let w = toWorld(anchor)
        return CanvasView(scale: s, offset: CGPoint(x: anchor.x - w.x * s, y: anchor.y - w.y * s))
    }
    public func zoomed(by factor: CGFloat, about anchor: CGPoint, minScale: CGFloat) -> CanvasView {
        zoomed(to: scale * factor, about: anchor, minScale: minScale)
    }

    /// The scale at which `world` fits in `viewport` with `padding` all round. Never above 1: a small canvas is not blown up.
    public static func fitScale(of world: CGRect, in viewport: CGSize, padding: CGFloat = 60) -> CGFloat {
        guard world.width > 0, world.height > 0, viewport.width > 0, viewport.height > 0 else { return 1 }
        let s = min((viewport.width - 2 * padding) / world.width, (viewport.height - 2 * padding) / world.height)
        return min(1, max(floorScale, s))
    }
    // The zoom control's four stops, Close-up (0) to Big picture (3), spaced evenly in scale so each step feels the same.
    // ASSUMED numbers, set by looking at renders: Close-up shows a card about 300 points wide. Big picture is `home`: the whole canvas in view,
    // but never closer than 0.7, so a small canvas does not make Big picture and Close-up look alike.
    public static let closeUpScale: CGFloat = 1.5
    public static let bigPictureCap: CGFloat = 0.7

    /// The view that shows the whole canvas, centred. It is what the canvas opens on and what Big picture is.
    public static func home(_ world: CGRect, in viewport: CGSize, padding: CGFloat = 60) -> CanvasView {
        let s = min(bigPictureCap, fitScale(of: world, in: viewport, padding: padding))
        return CanvasView(scale: s, offset: CGPoint(x: viewport.width / 2 - world.midX * s, y: viewport.height / 2 - world.midY * s))
    }
    /// The scale of stop `k` (0 to 3), where `big` is the scale of `home`.
    public static func stopScale(_ k: Int, big: CGFloat) -> CGFloat {
        let c = closeUpScale, b = min(big, c)
        return c * pow(b / c, CGFloat(min(3, max(0, k))) / 3)
    }
    /// The stop a scale is nearest to, so the control follows a pinch.
    public static func nearestStop(scale: CGFloat, big: CGFloat) -> Int {
        let c = closeUpScale, b = min(big, c)
        guard scale > 0, b < c else { return 0 }
        return Int((min(1, max(0, log(scale / c) / log(b / c))) * 3).rounded())
    }

    /// A view between this one and `target`, for an animated zoom. The scale moves evenly in its log, and the point at the middle of the
    /// viewport moves in a straight line, so a zoom does not swing sideways. `t` 0 is this view and 1 is `target`.
    public func blended(to target: CanvasView, t: CGFloat, in viewport: CGSize) -> CanvasView {
        let c = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        let a = toWorld(c), b = target.toWorld(c)
        let s = exp(log(scale) * (1 - t) + log(target.scale) * t)
        let w = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        return CanvasView(scale: s, offset: CGPoint(x: c.x - w.x * s, y: c.y - w.y * s))
    }

    /// Moves the view just enough that at least `margin` points of `world` stay on screen, so a hard fling cannot lose the canvas.
    public func keeping(_ world: CGRect, in viewport: CGSize, margin: CGFloat = 140) -> CanvasView {
        guard world.width > 0, world.height > 0 else { return self }
        let r = toScreen(world)
        let m = min(margin, viewport.width / 3, viewport.height / 3, r.width, r.height)
        var dx: CGFloat = 0, dy: CGFloat = 0
        if r.maxX < m { dx = m - r.maxX } else if r.minX > viewport.width - m { dx = (viewport.width - m) - r.minX }
        if r.maxY < m { dy = m - r.maxY } else if r.minY > viewport.height - m { dy = (viewport.height - m) - r.minY }
        return dx == 0 && dy == 0 ? self : panned(by: CGSize(width: dx, height: dy))
    }
}

// MARK: the layout

/// Where every theme and item sits on the canvas. Each theme is a hub (its title) with its items scattered around it, and the clusters are
/// packed next to each other with no overlap. Worked out from the theme list alone, so the same themes always give the same canvas
/// (owner, 2026-12-12: fixed rules, no model, no stored positions). An item is placed after the older ones of its theme, so saving one more
/// puts it at the edge of its cluster and leaves the others where they were round the title. A theme that re-sorts among the others
/// does move, because the whole canvas is worked out again.
public struct ThemeCanvasLayout: Equatable, Sendable {
    public struct Card: Equatable, Sendable {
        public var id: Int
        public var rect: CGRect
        public init(id: Int, rect: CGRect) { self.id = id; self.rect = rect }
        public var center: CGPoint { CGPoint(x: rect.midX, y: rect.midY) }
    }
    public struct Cluster: Equatable, Sendable {
        public var themeID: String
        /// What the title says: the theme's name, or "Other".
        public var title: String
        public var isOther: Bool
        public var hub: CGPoint
        /// Room kept clear for the title, so no card sits under it.
        public var titleRect: CGRect
        public var cards: [Card]
        public var bounds: CGRect
    }
    /// A line from one item to a related one, from the edge of one card to the edge of the other.
    public struct Link: Equatable, Sendable {
        public var id: Int          // the item at the far end
        public var from: CGPoint
        public var to: CGPoint
    }

    public var clusters: [Cluster]
    public var bounds: CGRect
    /// The theme each item is in.
    public var owner: [Int: String]
    public init(clusters: [Cluster], bounds: CGRect, owner: [Int: String]) { self.clusters = clusters; self.bounds = bounds; self.owner = owner }
    public static let empty = ThemeCanvasLayout(clusters: [], bounds: .zero, owner: [:])

    // These numbers are ASSUMED and were set by looking at renders, not at real notes.
    public static let cardWidth: CGFloat = 200
    public static let aspect: CGFloat = 1.6
    static let sizeClasses: [CGFloat] = [0.85, 1.0, 1.15]
    static let cardGap: CGFloat = 26
    static let clusterGap: CGFloat = 110
    static let spiralStep: CGFloat = 34
    static let clusterStep: CGFloat = 60
    static let golden: CGFloat = 2.399963229728653

    // MARK: sizes

    static func mix(_ a: Int, _ b: Int) -> UInt64 {
        var z = UInt64(truncatingIfNeeded: a) &* 0x9E3779B97F4A7C15 &+ UInt64(truncatingIfNeeded: b) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    static func unit(_ a: Int, _ b: Int) -> CGFloat { CGFloat(mix(a, b) >> 11) / CGFloat(UInt64(1) << 53) }

    /// Items differ a little in size, so the canvas reads as scattered and not as a grid. Fixed by the item's number.
    public static func cardSize(_ id: Int) -> CGSize {
        let w = cardWidth * sizeClasses[Int(mix(id, 7) % UInt64(sizeClasses.count))]
        return CGSize(width: w, height: w / aspect)
    }
    // MARK: titles

    /// A title is set at `titleFont` canvas points, so it scales with the cards and the room kept for it is exact. On screen it stops
    /// growing at `maxTitleFont` (zoomed in) and stops shrinking at `minTitleFont` (zoomed out, where it can run a little over its room).
    /// Half of what it was (owner, 2026-12-12). The floor is 9 and not 7 (half of 14) because 7 points cannot be read.
    static let titleFont: CGFloat = 40
    static let minTitleFont: CGFloat = 9, maxTitleFont: CGFloat = 22
    /// Breaks a name over lines at about this many characters, and never inside a word.
    static let wrapChars = 14

    /// How a name is broken over lines: the width it wraps to and the number of lines, in canvas points at `titleFont`.
    /// An estimate from the length of the words (an average letter is about 0.58 of the type size), because the real width needs the real
    /// font. The view measures the real text to set it.
    static func titleWrap(_ name: String) -> (width: CGFloat, lines: Int) {
        let letter = titleFont * 0.58
        let longest = CGFloat(name.split(whereSeparator: \.isWhitespace).map(\.count).max() ?? 1)
        let wrap = max(longest, CGFloat(wrapChars)) * letter
        let total = CGFloat(max(1, name.count)) * letter
        // 25 percent slack: real text is a little wider than the estimate, most of all at small sizes, and a name that does not fit its width
        // breaks in the middle of a word ("Searc" and "h"). The breaks that are wanted come from the spaces, at `wrapChars`.
        return (min(wrap, max(total * 1.25, letter * 3)), max(1, min(3, Int((total / wrap).rounded(.up)))))
    }
    /// The room kept clear for a title and its count, in canvas points.
    static func titleRoom(_ name: String) -> CGSize {
        let w = titleWrap(name)
        return CGSize(width: w.width * 1.1 + 2 * cardGap, height: CGFloat(w.lines) * titleFont * 1.2 + titleFont * 0.6 + 2 * cardGap)
    }

    /// How a title is set at `scale`: the type size, the count's size, and the width its name wraps to, all in screen points. The line
    /// breaks are the same at every zoom, because the wrap width grows and shrinks with the type.
    public static func titleStyle(name: String, scale: CGFloat) -> (font: CGFloat, countFont: CGFloat, wrap: CGFloat) {
        let font = min(maxTitleFont, max(minTitleFont, titleFont * scale))
        return (font, min(10, max(8, font * 0.42)), titleWrap(name).width * font / titleFont)
    }

    // MARK: placing

    private static func arrange(_ theme: LibraryTheme, name: String) -> (title: CGRect, cards: [Card]) {
        let room = titleRoom(name)
        let title = CGRect(x: -room.width / 2, y: -room.height / 2, width: room.width, height: room.height)
        let avoid = title
        var cards: [Card] = []
        var t = 0
        // Oldest first, so a new item lands after the others. Each goes to the next free spot along a spiral round the title.
        for id in theme.items.sorted() {
            let size = cardSize(id)
            while true {
                let a = CGFloat(t) * golden + (unit(id, t) - 0.5) * 0.5
                let r = spiralStep * CGFloat(t).squareRoot() * (0.94 + 0.12 * unit(id, t + 1000))
                t += 1
                let rect = CGRect(x: cos(a) * r * 1.25 - size.width / 2, y: sin(a) * r - size.height / 2, width: size.width, height: size.height)
                if rect.intersects(avoid) { continue }
                if cards.contains(where: { $0.rect.insetBy(dx: -cardGap, dy: -cardGap).intersects(rect) }) { continue }
                cards.append(Card(id: id, rect: rect)); break
            }
        }
        return (title, cards)
    }

    public static func make(_ themes: [LibraryTheme]) -> ThemeCanvasLayout {
        var placed: [Cluster] = []
        var owner: [Int: String] = [:]
        for theme in themes where !theme.items.isEmpty {
            let name = theme.isOther ? Words.Library.otherTheme : theme.name
            let local = arrange(theme, name: name)
            let obstacles = [local.title] + local.cards.map(\.rect)
            let localBounds = obstacles.dropFirst().reduce(local.title) { $0.union($1) }
            var p = CGPoint.zero
            if !placed.isEmpty {
                var t = 1
                while true {
                    let a = CGFloat(t) * golden, r = clusterStep * CGFloat(t).squareRoot()
                    let q = CGPoint(x: cos(a) * r * 1.4, y: sin(a) * r)
                    t += 1
                    if clear(obstacles, localBounds, at: q, of: placed) { p = q; break }
                }
            }
            let move = CGAffineTransform(translationX: p.x, y: p.y)
            placed.append(Cluster(themeID: theme.id, title: name, isOther: theme.isOther, hub: p,
                                  titleRect: local.title.applying(move), cards: local.cards.map { Card(id: $0.id, rect: $0.rect.applying(move)) },
                                  bounds: localBounds.applying(move)))
            for id in theme.items { owner[id] = theme.id }
        }
        let all = placed.dropFirst().reduce(placed.first?.bounds ?? .zero) { $0.union($1.bounds) }
        return ThemeCanvasLayout(clusters: placed, bounds: all, owner: owner)
    }

    /// True when a cluster's obstacles, moved to `q`, keep `clusterGap` from every cluster already placed. Bounding boxes first, so most
    /// candidates cost one comparison per cluster, and a cluster may tuck into the gaps of another.
    private static func clear(_ obstacles: [CGRect], _ bounds: CGRect, at q: CGPoint, of placed: [Cluster]) -> Bool {
        let moved = bounds.offsetBy(dx: q.x, dy: q.y).insetBy(dx: -clusterGap, dy: -clusterGap)
        for c in placed where moved.intersects(c.bounds) {
            let theirs = [c.titleRect] + c.cards.map(\.rect)
            for o in obstacles {
                let r = o.offsetBy(dx: q.x, dy: q.y).insetBy(dx: -clusterGap, dy: -clusterGap)
                if theirs.contains(where: { $0.intersects(r) }) { return false }
            }
        }
        return true
    }

    // MARK: connections

    /// Where a line from the middle of `r` toward `p` leaves `r`.
    public static func edgePoint(of r: CGRect, toward p: CGPoint) -> CGPoint {
        let dx = p.x - r.midX, dy = p.y - r.midY
        guard dx != 0 || dy != 0 else { return CGPoint(x: r.midX, y: r.midY) }
        let tx = dx == 0 ? CGFloat.infinity : (r.width / 2) / abs(dx)
        let ty = dy == 0 ? CGFloat.infinity : (r.height / 2) / abs(dy)
        let t = min(tx, ty)
        return CGPoint(x: r.midX + dx * t, y: r.midY + dy * t)
    }

    /// The lines from item `id` to each of `others` (its related items, see `ItemRelations`), in the order given. An item that is not on the
    /// canvas, or `id` itself, is skipped. Each line runs along the straight line between the two middles and stops at the edge of each card,
    /// so a line never crosses the card it joins.
    public func links(from id: Int, to others: [Int]) -> [Link] {
        guard let home = card(id) else { return [] }
        return others.compactMap { o -> Link? in
            guard o != id, let other = card(o) else { return nil }
            return Link(id: o, from: Self.edgePoint(of: home.rect, toward: other.center), to: Self.edgePoint(of: other.rect, toward: home.center))
        }
    }
    public func card(_ id: Int) -> Card? {
        guard let t = owner[id], let c = cluster(of: t) else { return nil }
        return c.cards.first { $0.id == id }
    }

    public func cluster(of theme: String) -> Cluster? { clusters.first { $0.themeID == theme } }
}

// MARK: what the pointer is on

/// What the pointer is on. Nothing is faded or hidden for it (owner, 2026-12-12: everything stays visible). The item under the pointer is
/// lifted, and a line is drawn from it to the items related to it (`ItemRelations`). With the pointer on nothing, no line is drawn.
public enum ThemeFocus: Equatable, Sendable {
    case none, item(Int)

    /// The item under the pointer, or nil when it is on nothing, or on an item that is no longer on the canvas.
    public func focused(in layout: ThemeCanvasLayout) -> Int? {
        if case .item(let id) = self, layout.owner[id] != nil { return id }
        return nil
    }
    public func isFocused(item id: Int, in layout: ThemeCanvasLayout) -> Bool { focused(in: layout) == id }
    /// The lines to draw now: none unless the pointer is on an item.
    public func links(in layout: ThemeCanvasLayout, related: (Int) -> [Int]) -> [ThemeCanvasLayout.Link] {
        focused(in: layout).map { layout.links(from: $0, to: related($0)) } ?? []
    }
}
