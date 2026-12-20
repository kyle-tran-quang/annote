import CAnnoteCore
import Foundation
import CoreGraphics

// Pinch to zoom and two-finger swipe on the item page's picture (owner, 2026-12-18). Pure geometry and counting, no AppKit and no SwiftUI,
// so AnnoteChecks can run it without a trackpad. The picture is centred in its box, so every point here is measured from that centre:
// a point `u` on the picture (from the picture's own centre) is drawn at `offset + u * scale` from the box's centre.
// The numbers and the swipe counting are in the Rust core (`annote_core::picture`). This file keeps the Swift types.

private func zoomSize(_ s: CGSize) -> AnnoteSize { AnnoteSize(width: Double(s.width), height: Double(s.height)) }
private func zoomCG(_ s: AnnoteSize) -> CGSize { CGSize(width: CGFloat(s.width), height: CGFloat(s.height)) }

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

    private var core: AnnotePictureZoom { AnnotePictureZoom(scale: Double(scale), offset: AnnotePoint(x: Double(offset.x), y: Double(offset.y))) }
    private init(_ z: AnnotePictureZoom) { self.init(scale: CGFloat(z.scale), offset: CGPoint(x: CGFloat(z.offset.x), y: CGFloat(z.offset.y))) }

    /// True once the picture is bigger than the fit. Then two fingers move it, and a swipe no longer changes item.
    public var isZoomed: Bool { scale > 1 }

    /// How far the picture may move each way from the middle: until its edge meets the box's edge, and not at all on an axis where the
    /// zoomed picture is still smaller than the box.
    public static func limit(content: CGSize, scale: CGFloat, in viewport: CGSize) -> CGSize {
        zoomCG(annote_picture_zoom_limit(zoomSize(content), Double(scale), zoomSize(viewport)))
    }

    public func clamped(content: CGSize, in viewport: CGSize) -> PictureZoom {
        PictureZoom(annote_picture_zoom_clamped(core, zoomSize(content), zoomSize(viewport)))
    }

    public func panned(by d: CGSize, content: CGSize, in viewport: CGSize) -> PictureZoom {
        PictureZoom(annote_picture_zoom_panned(core, zoomSize(d), zoomSize(content), zoomSize(viewport)))
    }

    /// Zooms by `factor` and keeps the point under `anchor` (measured from the box's centre) where it is, so a pinch goes into the fingers.
    public func zoomed(by factor: CGFloat, about anchor: CGPoint, content: CGSize, in viewport: CGSize) -> PictureZoom {
        PictureZoom(annote_picture_zoom_zoomed(core, Double(factor), AnnotePoint(x: Double(anchor.x), y: Double(anchor.y)), zoomSize(content), zoomSize(viewport)))
    }

    /// What the view comes to when the fingers lift: a zoom within `snap` of the whole picture is the whole picture.
    public func settled() -> PictureZoom { PictureZoom(annote_picture_zoom_settled(core)) }

    /// The size the picture takes in a box when fitted whole (scale 1), for a picture `aspect` wide to high. Zero when either is not known.
    public static func fitted(aspect: CGFloat, in box: CGSize) -> CGSize {
        zoomCG(annote_picture_zoom_fitted(Double(aspect), zoomSize(box)))
    }
}

/// Counts one two-finger swipe, so it moves one item and not three. Feed it every scroll event of a gesture, momentum included: a quick flick
/// lifts the fingers early and the rest of its travel arrives as momentum. It answers with a step once, when the gesture has gone far enough
/// and mostly sideways, and nothing more until the next gesture begins.
///
/// The state lives in the Rust core. It is held in a shared box that is copied before a change, so this stays a value type: a copy keeps
/// its own gesture, as it did when the fields were plain Swift ones.
public struct SwipeTracker: Equatable, Sendable {
    /// ASSUMED, by feel: less than a slow drag covers and less than a flick gives.
    public static let distance: CGFloat = 70
    /// A gap this long between events is a new gesture, for a start that was not seen (for example one that began outside the picture).
    public static let pause: TimeInterval = 0.4
    /// Sideways must beat up and down by this much, so a diagonal drag while reading does not turn the page.
    public static let sideways: CGFloat = 2

    private final class Box: @unchecked Sendable {
        let raw: OpaquePointer
        init(raw: OpaquePointer) { self.raw = raw }
        convenience init() { self.init(raw: annote_swipe_new()) }
        func copy() -> Box { Box(raw: annote_swipe_clone(raw)) }
        deinit { annote_swipe_free(raw) }
    }
    private var box = Box()
    public init() {}

    /// True while the gesture so far is mostly sideways. The page keeps such a gesture to itself, so the strip or the note under it does not
    /// scroll with it, and the tail of a swipe that already changed the item has nowhere else to go.
    public var isSideways: Bool { annote_swipe_is_sideways(box.raw) }

    /// `dx` is the fingers' own sideways move (negative is left), not the system's scroll delta, which flips with the natural scrolling
    /// setting: a swipe should mean the same either way. `dy` only has to be the same unit. `began` is a new touch (the event's began phase).
    /// The step is +1 for fingers going left, the same as the Right arrow: the next item in the strip, which is older. Fingers going right
    /// is -1, the Left arrow, the newer one. Nothing wraps: the page decides what an end does.
    ///
    /// `momentum` is an event from the tail of a flick, after the fingers lifted. It continues a gesture and never starts one: with no gesture
    /// in hand it is ignored, so the tail of a swipe that already changed the item cannot count as a second swipe, even if this tracker
    /// was made again in between.
    public mutating func feed(dx: CGFloat, dy: CGFloat, at time: TimeInterval, began: Bool, momentum: Bool = false) -> Int? {
        if !isKnownUniquelyReferenced(&box) { box = box.copy() }
        var step: Int32 = 0
        return annote_swipe_feed(box.raw, Double(dx), Double(dy), time, began, momentum, &step) ? Int(step) : nil
    }

    /// Forget the gesture in hand, so what is left of it counts for nothing and the next touch starts clean.
    public mutating func reset() { self = SwipeTracker() }

    public static func == (a: SwipeTracker, b: SwipeTracker) -> Bool { annote_swipe_equals(a.box.raw, b.box.raw) }
}
