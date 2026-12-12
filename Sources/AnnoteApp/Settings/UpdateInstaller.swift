import AppKit
import AnnoteCore

/// What the Updates row shows while an update is installed from inside the app (owner, 2026-12-12). The steps are the ones in
/// `UpdateInstall` (AnnoteCore). This type only decides what is on screen and what the buttons do, so a check can drive it with fakes.
enum UpdateStage: Equatable {
    case idle
    /// The zip is being fetched, checked and unpacked. No button but the row's own is live.
    case preparing
    /// The new app is checked and waiting. Restart swaps it in. Nothing has been replaced yet.
    case ready(version: String)
    /// The swap script is running and the app is quitting.
    case restarting
    /// Something failed. The person still has the Download button.
    case failed
}

/// The steps the installer needs from the outside, so checks run it with no network, no process and no quit.
struct UpdateEnvironment {
    var fetch: UpdateFetch
    /// Where this copy lives, and whether it is the real Annote. Nil when not an app bundle.
    var appURL: URL?
    var bundleID: String?
    var pid: Int32
    var workRoot: URL
    /// Leaves quietly: closes the island and the panel keeping what was typed, then quits. Checks replace it.
    var quit: @MainActor () -> Void
    /// The swap itself. Checks replace it so no script runs.
    var startSwap: (_ staged: URL, _ workDir: URL, _ target: URL, _ version: String, _ current: String, _ pid: Int32) async throws -> Void

    @MainActor static func live() -> UpdateEnvironment {
        UpdateEnvironment(
            fetch: UpdateInstall.githubFetch(), appURL: Bundle.main.bundleURL, bundleID: Bundle.main.bundleIdentifier,
            pid: ProcessInfo.processInfo.processIdentifier,
            workRoot: URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
            quit: { NSApp.terminate(nil) },
            startSwap: { staged, work, target, version, current, pid in
                _ = try await UpdateInstall.startSwap(staged: staged, workDir: work, target: target, version: version, current: current, pid: pid)
            })
    }
}
