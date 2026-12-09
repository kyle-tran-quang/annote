import AppKit
import AnnoteCore

/// What the owner runs to settle the "Not verified" list in PRD section 12 for the input side.
/// It prints facts about this Mac and this moment. It never prints the clipboard, a window title, a note or anything typed.
@MainActor public enum InputDiagnostics {
    public static func report() -> String {
        var out: [String] = []

        out.append("Hot corners (com.apple.dock)")
        let values = DockCornerReader().read()
        for c in Corner.allCases {
            let raw = DockCornerReader.raw(c)
            let status = HotCornerRule.status(c, value: values[c])
            out.append("  \(c.rawValue): action \(raw.action.map(String.init) ?? "unset"), modifier \(raw.modifier.map(String.init) ?? "unset")"
                       + ", read as \(values[c].map(String.init) ?? "none"), \(status.macAction.map { "taken by \($0)" } ?? "free")")
        }

        out.append("macOS shortcuts (CopySymbolicHotKeys, the effective list)")
        let all = SymbolicHotkeysReader().read()
        let named = all.filter { $0.name != "another macOS action" }.count
        out.append("  switched on \(all.count), of which named from the plist \(named). The plist alone lists \(SystemShortcuts.parse(SymbolicHotkeysReader.rawPlist()).count)")
        let conflict = HotkeyRule.validate(.default, system: all)
        out.append("  default \(Hotkey.default.display): \(conflict.map { "refused, \($0.message)" } ?? "not used by macOS here")")
        out.append("  This does not see other apps. Carbon reports a clash only with an app that registers the same keys as exclusive.")

        let front = WorkspaceFrontApp()
        out.append("Front app")
        out.append("  bundle id \(front.bundleID ?? "none")")
        let title = front.windowTitle
        out.append("  window title \(title.isEmpty ? "empty" : "present, \(title.count) characters")")

        out.append("Pointer and keys")
        out.append("  seconds since last key down \(String(format: "%.1f", TypingClock.secondsSinceKey()))")
        out.append("  mouse buttons held \(NSEvent.pressedMouseButtons != 0)")
        out.append("  screens \(NSScreen.screens.count)")
        // Installing is not the same as receiving: `listen` settles that.
        let probe = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in }
        out.append("  global mouse monitor accepted \(probe != nil)")
        if let probe { NSEvent.removeMonitor(probe) }
        return out.joined(separator: "\n")
    }

    /// Counts the pointer events a global monitor receives for `seconds`. The owner moves the pointer into a corner, over a
    /// full-screen app and onto each display while this runs. Zero means the monitor does not see that case.
    public static func listen(seconds: Double) async -> String {
        var total = 0, perCorner: [Corner: Int] = [:]
        let frames = NSScreen.screens.map(\.frame)
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in
            total += 1
            if let c = CornerGeometry.corner(at: NSEvent.mouseLocation, in: frames) { perCorner[c, default: 0] += 1 }
        }
        guard monitor != nil else { return "global mouse monitor refused" }
        try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
        if let monitor { NSEvent.removeMonitor(monitor) }
        let corners = Corner.allCases.map { "\($0.rawValue) \(perCorner[$0] ?? 0)" }.joined(separator: ", ")
        return "pointer events in \(seconds) s: \(total). In a corner: \(corners)"
    }
}
