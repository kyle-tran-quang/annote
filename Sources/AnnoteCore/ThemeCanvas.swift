import CAnnoteCore
import CoreGraphics
import Foundation

// The Themes canvas (PRD 5.9, owner 2026-12-12: "some sort of a free canvas"). Pure geometry, no AppKit and no SwiftUI, so AnnoteChecks can
// run it on synthetic themes. Three pieces: where things sit (`ThemeCanvasLayout`), how the window looks at them (`CanvasView`), and what the
// pointer is on (`ThemeFocus`). A line is drawn only while the pointer is on an item, to the few items it shares most with (`ItemRelations`), not to its theme.
//
// "World" points are where things live on the canvas. "Screen" points are where they are drawn: `screen = world * scale + offset`.

private extension CGPoint {
    var annote: AnnotePoint { AnnotePoint(x: Double(x), y: Double(y)) }
    init(_ p: AnnotePoint) { self.init(x: CGFloat(p.x), y: CGFloat(p.y)) }
}

private extension CGSize {
    var annote: AnnoteSize { AnnoteSize(width: Double(width), height: Double(height)) }
    init(_ s: AnnoteSize) { self.init(width: CGFloat(s.width), height: CGFloat(s.height)) }
}

private extension CGRect {
    var annote: AnnoteRect { AnnoteRect(x: Double(origin.x), y: Double(origin.y), width: Double(size.width), height: Double(size.height)) }
    init(_ r: AnnoteRect) { self.init(x: CGFloat(r.x), y: CGFloat(r.y), width: CGFloat(r.width), height: CGFloat(r.height)) }
}

private extension CanvasView {
    var annote: AnnoteCanvasView { AnnoteCanvasView(scale: Double(scale), offset_x: Double(offset.x), offset_y: Double(offset.y)) }
    init(_ v: AnnoteCanvasView) { self.init(scale: CGFloat(v.scale), offset: CGPoint(x: CGFloat(v.offset_x), y: CGFloat(v.offset_y))) }
}

// MARK: the window onto the canvas

/// Zoom and pan. Screen = world * scale + offset.
public struct CanvasView: Equatable, Sendable {
    public static let maxScale: CGFloat = 3
    /// The smallest scale anything may use, whatever the content size.
    public static let floorScale: CGFloat = 0.04
    public var scale: CGFloat
    public var offset: CGPoint
    public init(scale: CGFloat = 1, offset: CGPoint = .zero) { self.scale = scale; self.offset = offset }

    public func toScreen(_ p: CGPoint) -> CGPoint { CGPoint(annote_canvas_view_to_screen(annote, p.annote)) }
    public func toWorld(_ p: CGPoint) -> CGPoint { CGPoint(annote_canvas_view_to_world(annote, p.annote)) }
    public func toScreen(_ r: CGRect) -> CGRect { CGRect(annote_canvas_view_to_screen_rect(annote, r.annote)) }
    public func panned(by d: CGSize) -> CanvasView { CanvasView(annote_canvas_view_panned(annote, d.annote)) }

    /// A new scale that keeps the world point under `anchor` where it is, so a pinch zooms into the pointer and not into a corner.
    public func zoomed(to newScale: CGFloat, about anchor: CGPoint, minScale: CGFloat) -> CanvasView {
        CanvasView(annote_canvas_view_zoomed_to(annote, Double(newScale), anchor.annote, Double(minScale)))
    }
    public func zoomed(by factor: CGFloat, about anchor: CGPoint, minScale: CGFloat) -> CanvasView {
        CanvasView(annote_canvas_view_zoomed_by(annote, Double(factor), anchor.annote, Double(minScale)))
    }

    /// The scale at which `world` fits in `viewport` with `padding` all round. Never above 1: a small canvas is not blown up.
    public static func fitScale(of world: CGRect, in viewport: CGSize, padding: CGFloat = 60) -> CGFloat {
        CGFloat(annote_canvas_view_fit_scale(world.annote, viewport.annote, Double(padding)))
    }
    public static let closeUpScale: CGFloat = 1.5
    public static let bigPictureCap: CGFloat = 0.7

    /// The view that shows the whole canvas, centred. It is what the canvas opens on and what Big picture is.
    public static func home(_ world: CGRect, in viewport: CGSize, padding: CGFloat = 60) -> CanvasView {
        CanvasView(annote_canvas_view_home(world.annote, viewport.annote, Double(padding)))
    }
    /// The scale of stop `k` (0 to 3), where `big` is the scale of `home`.
    public static func stopScale(_ k: Int, big: CGFloat) -> CGFloat {
        CGFloat(annote_canvas_view_stop_scale(Int64(k), Double(big)))
    }
    /// The stop a scale is nearest to, so the control follows a pinch.
    public static func nearestStop(scale: CGFloat, big: CGFloat) -> Int {
        Int(annote_canvas_view_nearest_stop(Double(scale), Double(big)))
    }

    /// A view between this one and `target`, for an animated zoom. The scale moves evenly in its log, and the point at the middle of the
    /// viewport moves in a straight line, so a zoom does not swing sideways. `t` 0 is this view and 1 is `target`.
    public func blended(to target: CanvasView, t: CGFloat, in viewport: CGSize) -> CanvasView {
        CanvasView(annote_canvas_view_blended(annote, target.annote, Double(t), viewport.annote))
    }

    /// Moves the view just enough that at least `margin` points of `world` stay on screen, so a hard fling cannot lose the canvas.
    public func keeping(_ world: CGRect, in viewport: CGSize, margin: CGFloat = 140) -> CanvasView {
        CanvasView(annote_canvas_view_keeping(annote, world.annote, viewport.annote, Double(margin)))
    }
}

// MARK: the layout

private struct PointDTO: Codable {
    var x: Double
    var y: Double
    init(_ p: CGPoint) { x = Double(p.x); y = Double(p.y) }
    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}

private struct RectDTO: Codable {
    var x: Double
    var y: Double
    var w: Double
    var h: Double
    init(_ r: CGRect) { x = Double(r.origin.x); y = Double(r.origin.y); w = Double(r.size.width); h = Double(r.size.height) }
    var cgRect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

private struct CardDTO: Codable {
    var id: Int
    var rect: RectDTO
}

private struct ClusterDTO: Codable {
    var themeID: String
    var title: String
    var isOther: Bool
    var hub: PointDTO
    var titleRect: RectDTO
    var cards: [CardDTO]
    var bounds: RectDTO
}

private struct OwnerDTO: Codable {
    var id: Int
    var theme: String
}

private struct LayoutDTO: Codable {
    var clusters: [ClusterDTO]
    var bounds: RectDTO
    var owner: [OwnerDTO]
}

private struct LinkDTO: Codable {
    var id: Int
    var from: PointDTO
    var to: PointDTO
}

/// Where every theme and item sits on the canvas. Each theme is a hub (its title) with its items scattered around it, and the clusters are
/// packed next to each other with no overlap.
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

    public static let cardWidth: CGFloat = 200
    public static let aspect: CGFloat = 1.6

    /// Items differ a little in size, so the canvas reads as scattered and not as a grid. Fixed by the item's number.
    public static func cardSize(_ id: Int) -> CGSize {
        CGSize(annote_canvas_card_size(Int64(id)))
    }

    static func titleWrap(_ name: String) -> (width: CGFloat, lines: Int) {
        var w: Double = 0, l: Int64 = 0
        name.withCString { annote_canvas_title_wrap($0, &w, &l) }
        return (CGFloat(w), Int(l))
    }

    static func titleRoom(_ name: String) -> CGSize {
        CGSize(name.withCString { annote_canvas_title_room($0) })
    }

    /// How a title is set at `scale`: the type size, the count's size, and the width its name wraps to, all in screen points.
    public static func titleStyle(name: String, scale: CGFloat) -> (font: CGFloat, countFont: CGFloat, wrap: CGFloat) {
        var font: Double = 0, countFont: Double = 0, wrap: Double = 0
        name.withCString { annote_canvas_title_style($0, Double(scale), &font, &countFont, &wrap) }
        return (CGFloat(font), CGFloat(countFont), CGFloat(wrap))
    }

    public static func make(_ themes: [LibraryTheme]) -> ThemeCanvasLayout {
        let themesJson = FFIJSON.encode(themes.map(LibraryThemeDTO.init))
        let out = themesJson.withCString { RustBridge.takeStringOrEmpty(annote_canvas_layout_make_json($0)) }
        guard let dto = FFIJSON.decode(LayoutDTO.self, from: out) else { return .empty }
        let clusters = dto.clusters.map { c in
            Cluster(
                themeID: c.themeID,
                title: c.title,
                isOther: c.isOther,
                hub: c.hub.cgPoint,
                titleRect: c.titleRect.cgRect,
                cards: c.cards.map { Card(id: $0.id, rect: $0.rect.cgRect) },
                bounds: c.bounds.cgRect
            )
        }
        var owner: [Int: String] = [:]
        for o in dto.owner { owner[o.id] = o.theme }
        return ThemeCanvasLayout(clusters: clusters, bounds: dto.bounds.cgRect, owner: owner)
    }

    /// Where a line from the middle of `r` toward `p` leaves `r`.
    public static func edgePoint(of r: CGRect, toward p: CGPoint) -> CGPoint {
        CGPoint(annote_canvas_edge_point(r.annote, p.annote))
    }

    private func toDTO() -> LayoutDTO {
        LayoutDTO(
            clusters: clusters.map { c in
                ClusterDTO(
                    themeID: c.themeID,
                    title: c.title,
                    isOther: c.isOther,
                    hub: PointDTO(c.hub),
                    titleRect: RectDTO(c.titleRect),
                    cards: c.cards.map { CardDTO(id: $0.id, rect: RectDTO($0.rect)) },
                    bounds: RectDTO(c.bounds)
                )
            },
            bounds: RectDTO(bounds),
            owner: owner.map { OwnerDTO(id: $0.key, theme: $0.value) }
        )
    }

    /// The lines from item `id` to each of `others` (its related items, see `ItemRelations`), in the order given.
    public func links(from id: Int, to others: [Int]) -> [Link] {
        let lJson = FFIJSON.encode(toDTO())
        let arr = others.map { Int64($0) }
        let out = lJson.withCString { lC in
            arr.withUnsafeBufferPointer { buf in
                RustBridge.takeStringOrEmpty(annote_canvas_layout_links_json(lC, Int64(id), buf.baseAddress, buf.count))
            }
        }
        return (FFIJSON.decode([LinkDTO].self, from: out) ?? []).map {
            Link(id: $0.id, from: $0.from.cgPoint, to: $0.to.cgPoint)
        }
    }

    public func card(_ id: Int) -> Card? {
        guard let t = owner[id], let c = cluster(of: t) else { return nil }
        return c.cards.first { $0.id == id }
    }

    public func cluster(of theme: String) -> Cluster? { clusters.first { $0.themeID == theme } }

    public static func mix(_ a: Int, _ b: Int) -> UInt64 {
        annote_canvas_mix(Int64(a), Int64(b))
    }

    public static func unit(_ a: Int, _ b: Int) -> CGFloat {
        CGFloat(annote_canvas_unit(Int64(a), Int64(b)))
    }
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
