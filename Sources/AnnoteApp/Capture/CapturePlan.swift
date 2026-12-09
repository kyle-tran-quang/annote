import CoreGraphics
import AnnoteCore

/// Points to pixels, and which display an area belongs to. Pure, so it runs against a fixture.
/// Every frame is Quartz: points, origin at the top left of the primary display.
struct CaptureDisplay: Equatable {
    var id: UInt32
    var frame: CGRect
    var scale: CGFloat          // NSScreen.backingScaleFactor
}

struct CapturePlan: Equatable {
    var displayID: UInt32?
    /// For an area: the box in the chosen display's own points, origin at that display's top left. Nil for a window.
    var sourceRect: CGRect?
    var pixelWidth: Int, pixelHeight: Int
    var scale: CGFloat
    var sizeText: String        // the point size, "W x H"

    /// A dragged box. It is confined to the display where the press began, so it belongs to the display it overlaps most.
    static func area(_ rect: CGRect, displays: [CaptureDisplay]) -> CapturePlan? {
        guard let d = best(for: rect, in: displays), rect.width > 0, rect.height > 0 else { return nil }
        let inside = rect.intersection(d.frame)
        guard !inside.isNull, inside.width > 0, inside.height > 0 else { return nil }
        return CapturePlan(displayID: d.id, sourceRect: inside.offsetBy(dx: -d.frame.minX, dy: -d.frame.minY),
                           pixelWidth: pixels(inside.width, d.scale), pixelHeight: pixels(inside.height, d.scale),
                           scale: d.scale, sizeText: WindowSnap.sizeText(inside))
    }

    /// A clicked window. The scale is the one of the display that shows most of it.
    static func window(_ frame: CGRect, displays: [CaptureDisplay]) -> CapturePlan? {
        guard frame.width > 0, frame.height > 0 else { return nil }
        let scale = best(for: frame, in: displays)?.scale ?? 1
        return CapturePlan(displayID: nil, sourceRect: nil, pixelWidth: pixels(frame.width, scale), pixelHeight: pixels(frame.height, scale),
                           scale: scale, sizeText: WindowSnap.sizeText(frame))
    }

    static func best(for rect: CGRect, in displays: [CaptureDisplay]) -> CaptureDisplay? {
        func area(_ d: CaptureDisplay) -> CGFloat { let i = rect.intersection(d.frame); return i.isNull ? 0 : i.width * i.height }
        guard let d = displays.max(by: { area($0) < area($1) }), area(d) > 0 else { return nil }
        return d
    }

    static func pixels(_ points: CGFloat, _ scale: CGFloat) -> Int { max(1, Int((points * scale).rounded())) }
}
