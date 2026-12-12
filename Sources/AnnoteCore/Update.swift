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

/// A dotted version such as "0.1", "1.2.3" or "v0.2". Anything after a "-" (a pre-release label) is ignored.
public struct AppVersion: Comparable, Equatable, Sendable {
    public let parts: [Int]
    public init?(_ text: String) {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        s = String(s.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
        let nums = s.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !nums.isEmpty, nums.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        parts = nums.map { $0! }
    }
    /// "0.1" equals "0.1.0".
    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) {
            let x = i < a.parts.count ? a.parts[i] : 0, y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }
    public static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }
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
    public static let owner = "kyle-tran-quang", repo = "annote"
    public static let releasesPage = URL(string: "https://github.com/\(owner)/\(repo)/releases")!
    public static let latestURL = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!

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
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String, let latest = AppVersion(tag) else { return .failed }
        let have = AppVersion(current) ?? AppVersion("0")!
        guard have < latest else { return .upToDate }
        let page = (obj["html_url"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" && $0.host == "github.com" ? $0 : nil } ?? releasesPage
        return .available(version: latest.text, page: page, package: UpdateInstall.installable(release: obj, tag: tag, version: latest))
    }
}
