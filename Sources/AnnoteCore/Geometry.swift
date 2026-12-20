import CAnnoteCore
import Foundation
import CoreGraphics

private func geoPoint(_ p: CGPoint) -> AnnoteGeoPoint { AnnoteGeoPoint(x: Double(p.x), y: Double(p.y)) }
private func geoRect(_ r: CGRect) -> AnnoteGeoRect { AnnoteGeoRect(x: Double(r.minX), y: Double(r.minY), w: Double(r.width), h: Double(r.height)) }
private func cgPoint(_ p: AnnoteGeoPoint) -> CGPoint { CGPoint(x: p.x, y: p.y) }
private func cgRect(_ r: AnnoteGeoRect) -> CGRect { CGRect(x: r.x, y: r.y, width: r.w, height: r.h) }

public enum NotchGeometry {
    /// The notch is the gap between the two usable areas at the top of the screen (`auxiliaryTopLeftArea` and `auxiliaryTopRightArea`).
    public static func width(screenWidth: CGFloat, left: CGFloat, right: CGFloat) -> CGFloat {
        CGFloat(annote_geometry_notch_width(Double(screenWidth), Double(left), Double(right)))
    }
}

/// Quartz (window list, ScreenCaptureKit) has its origin at the top left. Cocoa (NSEvent, NSScreen) has it at the bottom left of the primary display.
public enum Quartz {
    public static func fromCocoa(_ p: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        cgPoint(annote_geometry_from_cocoa(geoPoint(p), Double(primaryHeight)))
    }
    public static func toCocoa(_ r: CGRect, primaryHeight: CGFloat) -> CGRect {
        cgRect(annote_geometry_to_cocoa(geoRect(r), Double(primaryHeight)))
    }
}

public struct WindowInfo: Equatable, Sendable {
    public var id: UInt32, pid: Int32
    public var app: String, title: String
    public var frame: CGRect          // Quartz coordinates, points
    public var layer: Int
    public var alpha: Double
    public init(id: UInt32, pid: Int32, app: String, title: String, frame: CGRect, layer: Int = 0, alpha: Double = 1) {
        self.id = id; self.pid = pid; self.app = app; self.title = title; self.frame = frame; self.layer = layer; self.alpha = alpha
    }
}

/// PRD 5.3. `windows` must be front to back, which is the order `CGWindowListCopyWindowInfo` returns.
public enum WindowSnap {
    public static func topWindow(at p: CGPoint, in windows: [WindowInfo], excludingPID: Int32) -> WindowInfo? {
        let list = windows.map { AnnoteGeoWindow(id: $0.id, pid: $0.pid, layer: Int64($0.layer), alpha: $0.alpha, frame: geoRect($0.frame)) }
        let index = list.withUnsafeBufferPointer {
            annote_geometry_top_window(geoPoint(p), $0.baseAddress, $0.count, excludingPID)
        }
        return index >= 0 && Int(index) < windows.count ? windows[Int(index)] : nil
    }
    /// The app and window title under the middle of a chosen area, for a selection the person carried to another app or desktop.
    /// Nil when nothing choosable is there, and the caller keeps the label it had.
    public static func label(at p: CGPoint, in windows: [WindowInfo], excludingPID: Int32) -> (app: String, window: String)? {
        topWindow(at: p, in: windows, excludingPID: excludingPID).map { ($0.app, $0.title) }
    }
    /// A press that moves is a drag. A press that does not move saves the outlined window.
    public static func isDrag(from a: CGPoint, to b: CGPoint, threshold: CGFloat = 4) -> Bool {
        annote_geometry_is_drag(geoPoint(a), geoPoint(b), Double(threshold))
    }
    public static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        cgRect(annote_geometry_selection_rect(geoPoint(a), geoPoint(b)))
    }
    public static func sizeText(_ r: CGRect) -> String {
        RustBridge.takeStringOrEmpty(annote_geometry_size_text(geoRect(r)))
    }
}

/// Autohide on a screen with no notch (owner, 2026-12-12): where the pointer has to rest to show the hidden island, and where it may
/// wander before the island hides again. Cocoa coordinates (origin at the bottom left), like `CornerGeometry`.
/// The zone is a thin strip flush with the top edge and narrower than the narrowest pill, so it cannot reach the menu bar items either
/// side of the middle, and working in the menu bar never shows the island. A pointer pinned to the top edge is easy to hit, so 4 pt is enough.
public enum RevealGeometry {
    public static let zoneWidth = CGFloat(annote_geometry_reveal_constant("zone_width"))
    public static let zoneHeight = CGFloat(annote_geometry_reveal_constant("zone_height"))
    public static let margin = CGFloat(annote_geometry_reveal_constant("margin"))

    /// The pointer can sit exactly on the top edge, which `CGRect.contains` excludes, so the strip reaches 1 pt past it.
    public static func zone(screen: CGRect) -> CGRect {
        cgRect(annote_geometry_reveal_zone(geoRect(screen)))
    }

    /// The live island, a margin around it, and the gap up to the top edge. Inside it the island stays. The zone is always inside it.
    public static func keep(screen: CGRect, panel: CGRect) -> CGRect {
        cgRect(annote_geometry_reveal_keep(geoRect(screen), geoRect(panel)))
    }
}

public enum CornerGeometry {
    /// `p` and `frames` are Cocoa coordinates. The pointer can sit exactly on the top or right edge, which `CGRect.contains` excludes, so frames are grown by 1.
    public static func corner(at p: CGPoint, in frames: [CGRect], inset: CGFloat = 2) -> Corner? {
        let list = frames.map(geoRect)
        let index = list.withUnsafeBufferPointer {
            annote_geometry_corner_at(geoPoint(p), $0.baseAddress, $0.count, Double(inset))
        }
        switch index {
        case 0: return .tl
        case 1: return .tr
        case 2: return .bl
        case 3: return .br
        default: return nil
        }
    }
}
