import AppKit

/// The frontmost app and its front window. The island is non-activating, so this is still the user's app when the hotkey fires.
/// The window title is empty when macOS does not give it out: without Screen Recording, other apps' window names are left out of the list.
@MainActor public final class WorkspaceFrontApp: FrontApp {
    public init() {}
    private var app: NSRunningApplication? { NSWorkspace.shared.frontmostApplication }

    public var bundleID: String? { app?.bundleIdentifier }
    public var name: String { app?.localizedName ?? "" }

    public var windowTitle: String {
        guard let pid = app?.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return "" }
        // The list is front to back. Take the app's front normal window, skipping slivers and invisible ones.
        for w in list {
            guard (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  ((w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0.05,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
                  r.width >= 40, r.height >= 40 else { continue }
            return w[kCGWindowName as String] as? String ?? ""
        }
        return ""
    }
}
