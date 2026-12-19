import Foundation
import CoreGraphics

// Pinch to zoom and two-finger swipe on the item page's picture (owner, 2026-12-18). Pure geometry and counting, no AppKit and no SwiftUI,
// so AnnoteChecks can run it without a trackpad. The picture is centred in its box, so every point here is measured from that centre:
// a point `u` on the picture (from the picture's own centre) is drawn at `offset + u * scale` from the box's centre.

/// How far into the picture the page is looking. Scale 1 is the whole picture, fitted. It never goes below that.
public struct PictureZoom: Equatable, Sendable {
    /// ASSUMED, by feel: a retina screenshot of a menu bar is readable at 8 times.
    public static let maxScale: CGFloat = 8
    /// A pinch that lets go this close to the whole picture lands on it exactly, so a swipe between items is back on without a perfect pinch.
    /// Applied when the fingers lift, not on each event: a pinch out from 1 would otherwise be pulled back by its first jitter.
    public static let snap: CGFloat = 1.04

    public var scale: CGFloat
    public var offset: CGPoint
    public init(scale: CGFloat = 1, offset: CGPoint = .zero) { self.scale = scale; self.offset = offset }

    /// True once the picture is bigger than the fit. Then two fingers move it, and a swipe no longer changes item.
    public var isZoomed: Bool { scale > 1 }

    /// How far the picture may move each way from the middle: until its edge meets the box's edge, and not at all on an axis where the
    /// zoomed picture is still smaller than the box.
    public static func limit(content: CGSize, scale: CGFloat, in viewport: CGSize) -> CGSize {
        CGSize(width: max(0, (content.width * scale - viewport.width) / 2), height: max(0, (content.height * scale - viewport.height) / 2))
    }

    public func clamped(content: CGSize, in viewport: CGSize) -> PictureZoom {
        guard scale > 1 else { return PictureZoom() }
        let l = Self.limit(content: content, scale: scale, in: viewport)
        return PictureZoom(scale: scale, offset: CGPoint(x: min(l.width, max(-l.width, offset.x)), y: min(l.height, max(-l.height, offset.y))))
    }

    public func panned(by d: CGSize, content: CGSize, in viewport: CGSize) -> PictureZoom {
        guard isZoomed else { return self }
        return PictureZoom(scale: scale, offset: CGPoint(x: offset.x + d.width, y: offset.y + d.height)).clamped(content: content, in: viewport)
    }

    /// Zooms by `factor` and keeps the point under `anchor` (measured from the box's centre) where it is, so a pinch goes into the fingers.
    public func zoomed(by factor: CGFloat, about anchor: CGPoint, content: CGSize, in viewport: CGSize) -> PictureZoom {
        guard factor > 0, factor.isFinite else { return self }
        let s = min(Self.maxScale, max(1, scale * factor))
        guard s > 1 else { return PictureZoom() }
        let k = s / scale
        return PictureZoom(scale: s, offset: CGPoint(x: anchor.x - (anchor.x - offset.x) * k, y: anchor.y - (anchor.y - offset.y) * k))
            .clamped(content: content, in: viewport)
    }

    /// What the view comes to when the fingers lift: a zoom within `snap` of the whole picture is the whole picture.
    public func settled() -> PictureZoom { scale < Self.snap ? PictureZoom() : self }

    /// The size the picture takes in a box when fitted whole (scale 1), for a picture `aspect` wide to high. Zero when either is not known.
    public static func fitted(aspect: CGFloat, in box: CGSize) -> CGSize {
        guard aspect > 0, aspect.isFinite, box.width > 0, box.height > 0 else { return .zero }
        return box.width / box.height > aspect ? CGSize(width: box.height * aspect, height: box.height) : CGSize(width: box.width, height: box.width / aspect)
    }
}

/// Counts one two-finger swipe, so it moves one item and not three. Feed it every scroll event of a gesture, momentum included: a quick flick
/// lifts the fingers early and the rest of its travel arrives as momentum. It answers with a step once, when the gesture has gone far enough
/// and mostly sideways, and nothing more until the next gesture begins.
public struct SwipeTracker: Equatable, Sendable {
    /// ASSUMED, by feel: less than a slow drag covers and less than a flick gives.
    public static let distance: CGFloat = 70
    /// A gap this long between events is a new gesture, for a start that was not seen (for example one that began outside the picture).
    public static let pause: TimeInterval = 0.4
    /// Sideways must beat up and down by this much, so a diagonal drag while reading does not turn the page.
    public static let sideways: CGFloat = 2

    private var x: CGFloat = 0, y: CGFloat = 0
    private var last: TimeInterval?
    private var spent = false
    public init() {}

    /// True while the gesture so far is mostly sideways. The page keeps such a gesture to itself, so the strip or the note under it does not
    /// scroll with it, and the tail of a swipe that already changed the item has nowhere else to go.
    public var isSideways: Bool { abs(x) > abs(y) }

    /// `dx` is the fingers' own sideways move (negative is left), not the system's scroll delta, which flips with the natural scrolling
    /// setting: a swipe should mean the same either way. `dy` only has to be the same unit. `began` is a new touch (the event's began phase).
    /// The step is +1 for fingers going left, the same as the Right arrow: the next item in the strip, which is older. Fingers going right
    /// is -1, the Left arrow, the newer one. Nothing wraps: the page decides what an end does.
    ///
    /// `momentum` is an event from the tail of a flick, after the fingers lifted. It continues a gesture and never starts one: with no gesture
    /// in hand it is ignored, so the tail of a swipe that already changed the item cannot count as a second swipe, even if this tracker
    /// was made again in between.
    public mutating func feed(dx: CGFloat, dy: CGFloat, at time: TimeInterval, began: Bool, momentum: Bool = false) -> Int? {
        if began || last.map({ time - $0 > Self.pause }) ?? true {
            if momentum && !began { return nil }
            x = 0; y = 0; spent = false
        }
        last = time
        x += dx; y += dy
        guard !spent, abs(x) >= Self.distance, abs(x) > Self.sideways * abs(y) else { return nil }
        spent = true
        return x < 0 ? 1 : -1
    }

    /// Forget the gesture in hand, so what is left of it counts for nothing and the next touch starts clean.
    public mutating func reset() { self = SwipeTracker() }
}
