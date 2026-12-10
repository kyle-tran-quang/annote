import Foundation

/// The trial build (`scripts/bundle.sh trial`): the same app under another bundle id, so it can be tried without touching the real log.
///
/// A launch flag cannot do this. macOS starts an app again with no arguments after a Screen Recording grant, and that would open the
/// normal app. A separate bundle id also gives the trial its own preferences and its own Screen Recording grant, so a reset there never
/// touches the real app's grant. The folder is fixed to `/tmp/annote-trial`, which is empty after a restart or after `scripts/try.sh`.
public enum Trial {
    public static let bundleID = "com.annote.trial"
    public static let folder = URL(fileURLWithPath: "/tmp/annote-trial", isDirectory: true)

    /// True when running as the trial build. The id is the only signal, so nothing a person sets can turn it on in the real app.
    public static func isTrial(bundleID id: String?) -> Bool { id == bundleID }
    public static var isTrial: Bool { isTrial(bundleID: Bundle.main.bundleIdentifier) }

    /// The folder and preferences a launch uses. `--vault` wins when given, as before. Otherwise the trial build uses its fixed folder, and
    /// the real app uses the folder chosen in Settings, else `~/Annote`. The trial build never reads the real preferences domain.
    public static func launch(arguments: [String], bundleID id: String?, standard: UserDefaults, trialDefaults: UserDefaults?,
                              configuredRoot: (UserDefaults) -> URL) -> (vault: URL, defaults: UserDefaults) {
        if let i = arguments.firstIndex(of: "--vault"), arguments.indices.contains(i + 1) {
            let url = URL(fileURLWithPath: (arguments[i + 1] as NSString).expandingTildeInPath, isDirectory: true)
            // A stable name, so a quit and relaunch finds the same settings. `hashValue` is different on every launch.
            return (url, UserDefaults(suiteName: "annote.scratch.\(stableName(url.path))") ?? standard)
        }
        if isTrial(bundleID: id) { return (folder, trialDefaults ?? standard) }
        return (configuredRoot(standard), standard)
    }

    /// A short name that is the same on every launch (FNV-1a, 64 bits). Not for security.
    public static func stableName(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return String(h, radix: 16)
    }
}
