import Foundation
import CoreGraphics

public enum NotchGeometry {
    /// The notch is the gap between the two usable areas at the top of the screen (`auxiliaryTopLeftArea` and `auxiliaryTopRightArea`).
    public static func width(screenWidth: CGFloat, left: CGFloat, right: CGFloat) -> CGFloat { max(0, screenWidth - left - right) }
}

/// Quartz (window list, ScreenCaptureKit) has its origin at the top left. Cocoa (NSEvent, NSScreen) has it at the bottom left of the primary display.
public enum Quartz {
    public static func fromCocoa(_ p: CGPoint, primaryHeight: CGFloat) -> CGPoint { CGPoint(x: p.x, y: primaryHeight - p.y) }
    public static func toCocoa(_ r: CGRect, primaryHeight: CGFloat) -> CGRect { CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height) }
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
        windows.first { $0.pid != excludingPID && $0.layer == 0 && $0.alpha > 0.05 && $0.frame.width >= 40 && $0.frame.height >= 40 && $0.frame.contains(p) }
    }
    /// A press that moves is a drag. A press that does not move saves the outlined window.
    public static func isDrag(from a: CGPoint, to b: CGPoint, threshold: CGFloat = 4) -> Bool { hypot(a.x - b.x, a.y - b.y) >= threshold }
    public static func rect(from a: CGPoint, to b: CGPoint) -> CGRect { CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)) }
    public static func sizeText(_ r: CGRect) -> String { "\(Int(r.width.rounded())) x \(Int(r.height.rounded()))" }
}

public enum CornerGeometry {
    /// `p` and `frames` are Cocoa coordinates. The pointer can sit exactly on the top or right edge, which `CGRect.contains` excludes, so frames are grown by 1.
    public static func corner(at p: CGPoint, in frames: [CGRect], inset: CGFloat = 2) -> Corner? {
        guard let f = frames.first(where: { $0.insetBy(dx: -1, dy: -1).contains(p) }) else { return nil }
        let left = p.x <= f.minX + inset, right = p.x >= f.maxX - inset, bottom = p.y <= f.minY + inset, top = p.y >= f.maxY - inset
        switch (left, right, bottom, top) {
        case (true, _, _, true): return .tl
        case (_, true, _, true): return .tr
        case (true, _, true, _): return .bl
        case (_, true, true, _): return .br
        default: return nil
        }
    }
}
