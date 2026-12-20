import CAnnoteCore
import Foundation

// Update check. The only network call besides Figma (AGENTS.md "Non-negotiables"). It runs only when the person presses
// "Check for updates" in Settings, never in the background, and sends nothing but a plain GET for the latest release.
// It installs nothing by itself. Installing is a second step the person starts with the Update button (UpdateInstall.swift). A copy that cannot
// replace itself (run from a disk image, say) keeps the old way: the person downloads the new build from the release page and drags it over the old one.
//
// Everything here is pure or takes a `transport`, so AnnoteChecks runs it with no network.
// VERIFIED 2026-12-09: GET https://api.github.com/repos/<owner>/<repo>/releases/latest answers 404 while no release exists.
// VERIFIED 2026-12-12: the same GET answers 200 for the published release v1.1.1, with `tag_name` "v1.1.1" and an `html_url`
// on github.com. This file's own code, run over the real network, said "available" for 0, 1.0.1 and 1.1.0 and "up to date"
// for 1.1.1, 1.1.2 and 1.2. Not verified: the Settings button in a running app, and unauthenticated rate limits (60 an hour per IP).
// Parsed defensively.

/// A dotted version such as "0.1", "1.2.3" or "v0.2". Anything after a "-" (a pre-release label) is ignored. The rules live in `annote_core::update`.
public struct AppVersion: Comparable, Equatable, Sendable {
    public let parts: [Int]
    public init?(_ text: String) {
        guard let json = RustBridge.takeString(annote_app_version_parse(text)),
              let o = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let nums = o["parts"] as? [NSNumber] else { return nil }
        parts = nums.map(\.intValue)
    }
    /// "0.1" equals "0.1.0".
    public static func < (a: AppVersion, b: AppVersion) -> Bool { annote_app_version_compare(a.text, b.text) < 0 }
    public static func == (a: AppVersion, b: AppVersion) -> Bool { annote_app_version_compare(a.text, b.text) == 0 }
    public var text: String { parts.map(String.init).joined(separator: ".") }
}

public enum UpdateResult: Equatable, Sendable {
    case upToDate
    /// `package` is the zip the app can install by itself. Nil when the release has none it can check, so only the release page is offered.
    case available(version: String, page: URL, package: UpdatePackage? = nil)
    case failed
}

/// One GET, answered with the body bytes. Injected, so checks never touch a network.
public typealias UpdateTransport = @Sendable (URL) async throws -> Data

public enum UpdateCheck {
    private static func const(_ name: String) -> String { RustBridge.takeStringOrEmpty(annote_update_const(name)) }
    public static let owner = const("owner")
    public static let repo = const("repo")
    public static let releasesPage = URL(string: const("releases_page"))!
    public static let latestURL = URL(string: const("latest_url"))!

    /// The real transport. Refuses any address that is not api.github.com over https.
    public static func githubTransport(session: URLSession = .shared, timeout: TimeInterval = 10) -> UpdateTransport {
        return { url in
            guard url.scheme == "https", url.host == "api.github.com" else { throw URLError(.badURL) }
            var req = URLRequest(url: url, timeoutInterval: timeout)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, resp) = try await session.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return data
        }
    }

    /// Compares the running version with the newest release. A page that is not on github.com falls back to the releases page.
    /// A running version that cannot be read (a `swift run` build) counts as 0, so the newest release shows as available.
    public static func check(current: String, transport: UpdateTransport) async -> UpdateResult {
        guard let data = try? await transport(latestURL) else { return .failed }
        return result(current: current, data: data)
    }

    public static func result(current: String, data: Data) -> UpdateResult {
        guard let body = String(data: data, encoding: .utf8),
              let json = RustBridge.takeString(annote_update_result(current, body)),
              let o = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let kind = o["kind"] as? String else { return .failed }
        switch kind {
        case "upToDate": return .upToDate
        case "available":
            guard let version = o["version"] as? String, let page = (o["page"] as? String).flatMap(URL.init(string:)) else { return .failed }
            var package: UpdatePackage?
            if let p = o["package"] as? [String: Any], let url = (p["url"] as? String).flatMap(URL.init(string:)),
               let bytes = (p["bytes"] as? NSNumber)?.intValue, let sha256 = p["sha256"] as? String {
                package = UpdatePackage(url: url, bytes: bytes, sha256: sha256)
            }
            return .available(version: version, page: page, package: package)
        default: return .failed
        }
    }
}
