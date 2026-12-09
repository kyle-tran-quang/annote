import AppKit
import ApplicationServices
import CoreGraphics
import AVFoundation
import Foundation
import Speech
import AnnoteCore

/// `Annote --diagnose` prints this and exits, with no window. It exists to settle the "Unverified" list in PRD 12 on a real Mac.
///
/// Contains only numbers, yes/no answers and macOS settings. No window titles, no clipboard, no file names, no notes, no screenshots.
/// Nothing here asks for a permission: the two preflight calls only read the current answer.
///
/// To connect: in Sources/Annote/main.swift, as the first statement (before the NSApplication is built),
///     if CommandLine.arguments.contains("--diagnose") { print(Diagnostics.run()); exit(0) }
/// The line `InputDiagnostics.report()` below needs Input/InputDiagnostics.swift (written by the input agent) to exist.
public enum Diagnostics {
    /// Call from the main thread (top-level code in main.swift is). NSScreen and the speech probe need it.
    public static func run() -> String { MainActor.assumeIsolated { report() } }

    @MainActor private static func report() -> String {
        // ASSUMED: NSScreen needs a connection to the window server. NSApplication.shared makes it and shows no Dock icon by itself.
        _ = NSApplication.shared
        var out: [String] = []
        out.append("Annote diagnostics")
        out.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        out.append("Process: \(ProcessInfo.processInfo.processName), bundle id \(Bundle.main.bundleIdentifier ?? "none")")
        out.append("")
        out += screens()
        out.append("")
        out += permissions()
        out.append("")
        out += speech()
        out.append("")
        out.append("Input")
        out.append(InputDiagnostics.report())     // Input/InputDiagnostics.swift: symbolic hotkeys and dock corner values
        return out.joined(separator: "\n")
    }

    // MARK: Screens (PRD 12: notch geometry)

    @MainActor private static func screens() -> [String] {
        let all = NSScreen.screens
        var out = ["Screens: \(all.count)"]
        for (i, s) in all.enumerated() {
            let id = (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID(truncating: $0) }
            let builtIn = id.map { CGDisplayIsBuiltin($0) != 0 }
            let left = s.auxiliaryTopLeftArea?.width, right = s.auxiliaryTopRightArea?.width
            out.append("Screen \(i + 1)\(s == NSScreen.main ? " (main)" : "")")
            out.append("  built in: \(builtIn.map { $0 ? "yes" : "no" } ?? "unknown")")
            out.append("  frame: \(rect(s.frame))")
            out.append("  visible frame: \(rect(s.visibleFrame))")
            out.append("  top gap to visible frame (menu bar, 0 when hidden): \(num(s.frame.maxY - s.visibleFrame.maxY))")
            out.append("  scale: \(num(s.backingScaleFactor))")
            out.append("  safeAreaInsets.top: \(num(s.safeAreaInsets.top))")
            out.append("  auxiliaryTopLeftArea.width: \(left.map(num) ?? "none")")
            out.append("  auxiliaryTopRightArea.width: \(right.map(num) ?? "none")")
            if let left, let right {
                out.append("  notch width (NotchGeometry): \(num(NotchGeometry.width(screenWidth: s.frame.width, left: left, right: right)))")
                out.append("  notch height (safeAreaInsets.top): \(num(s.safeAreaInsets.top))")
            } else {
                out.append("  notch width (NotchGeometry): none, the pill is used")
            }
        }
        return out
    }

    // MARK: Permissions

    private static func permissions() -> [String] {
        // Both calls read the answer and never show a prompt. The answer is for this process. Run from a terminal, macOS may
        // answer for the terminal app instead (ASSUMED, not checked), so run it from the bundled Annote.app for the real answer.
        ["Permissions (read only, nothing is requested)",
         "  Screen Recording: \(CGPreflightScreenCaptureAccess() ? "granted" : "not granted")",
         "  Accessibility: \(AXIsProcessTrusted() ? "granted" : "not granted")"]
    }

    // MARK: Speech (PRD 12: on-device recognition)

    @MainActor private static func speech() -> [String] {
        let p = Dictation.probe()
        let strings = Dictation.hasUsageStrings()
        let ready = p.recognizer != nil && p.supportsOnDevice && p.isAvailable && strings
        return ["Speech",
                "  locale: \(p.locale)",
                "  recognizer for this locale: \(yes(p.recognizer != nil)) (\(p.supportedLocaleCount) locales supported in total)",
                "  recognizer locale in use: \(p.recognizer?.locale.identifier ?? "none")",
                "  recognizer available: \(yes(p.isAvailable))",
                "  on-device recognition: \(yes(p.supportsOnDevice))",
                "  microphone present: \(yes(Dictation.hasInputDevice()))",
                "  Speech Recognition permission: \(speechStatus())",
                "  Microphone permission: \(micStatus())",
                "  usage strings in Info.plist: \(strings ? "present" : "missing")",
                "  dictation can start: \(yes(ready))"]
    }

    // Both only read the current answer. Neither shows a prompt.
    private static func speechStatus() -> String {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: "granted"
        case .denied: "denied"
        case .restricted: "restricted"
        case .notDetermined: "not asked yet"
        @unknown default: "unknown"
        }
    }
    private static func micStatus() -> String {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: "granted"
        case .denied: "denied"
        case .restricted: "restricted"
        case .notDetermined: "not asked yet"
        @unknown default: "unknown"
        }
    }

    // MARK: Formatting

    private static func yes(_ b: Bool) -> String { b ? "yes" : "no" }
    private static func num(_ v: CGFloat) -> String {
        let d = Double(v)
        return d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d)
    }
    private static func rect(_ r: CGRect) -> String { "x \(num(r.minX)), y \(num(r.minY)), \(num(r.width)) x \(num(r.height))" }
}
