import Foundation
import CoreGraphics
import AnnoteCore

/// The on-screen windows, front to back, in Quartz coordinates (PRD 5.3 "Snap to a window").
/// Owners, pids, layers and bounds need no permission. Window names need Screen Recording (PRD 5.3 point 6).
public enum WindowList {
    public static func current() -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let raw = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return parse(raw)
    }

    /// Split from `current()` so a fixture can stand in for the system list. Order is kept: the system gives front to back.
    public static func parse(_ raw: [[String: Any]]) -> [WindowInfo] {
        raw.compactMap { d in
            guard let number = d[kCGWindowNumber as String] as? Int, let id = UInt32(exactly: number),
                  let owner = d[kCGWindowOwnerPID as String] as? Int, let pid = Int32(exactly: owner),
                  let frame = bounds(d[kCGWindowBounds as String]) else { return nil }
            return WindowInfo(id: id, pid: pid,
                              app: d[kCGWindowOwnerName as String] as? String ?? "",
                              title: d[kCGWindowName as String] as? String ?? "",
                              frame: frame,
                              layer: d[kCGWindowLayer as String] as? Int ?? 0,
                              alpha: d[kCGWindowAlpha as String] as? Double ?? 1)
        }
    }

    private static func bounds(_ any: Any?) -> CGRect? {
        guard let dict = any as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: dict as CFDictionary)
    }
}
