import Foundation
import CryptoKit

// Installing an update from inside the app (owner, 2026-12-12: "update itself in the app instead of having to go to GitHub").
// It runs only after the person presses Update, then again after they press Restart. Never in the background, and the app never quits by itself.
//
// What it will and will not do, because builds are NOT notarized (AGENTS.md "Signing and license"):
//  - It downloads one file: the release zip of this repo, from github.com or GitHub's asset hosts, over https. It follows a redirect only to those hosts.
//  - It checks the file's size and SHA-256 against what GitHub's API says that asset is. A release with no digest is not installed by the app.
//  - It unpacks the zip into a temporary folder and checks the app inside: same bundle id, the version the release names, newer than this one,
//    a code signature that verifies, and no quarantine flag. Anything else stops it before anything on disk is replaced.
//  - Replacing the running app is done by a small shell script after the app has quit (see `swapScript`). If the swap fails the old app is put back.
//  - LIMIT: the digest and the version come from the same GitHub release as the zip, so this protects against a damaged or swapped file, not
//    against the release itself being replaced. The app is signed ad hoc, so there is no certificate to pin. A manual download has the same trust.
//  - LIMIT: the new app has a new ad hoc code identity, so macOS may ask for Screen Recording and Accessibility again (same as a manual update).
//
// Everything here is pure or takes the steps it needs as parameters, so AnnoteChecks runs it with no network and opens no app.

/// One release file the app may install: the zip, its size and the SHA-256 GitHub reports for it.
public struct UpdatePackage: Equatable, Sendable {
    public let url: URL
    public let bytes: Int
    public let sha256: String
    public init(url: URL, bytes: Int, sha256: String) { self.url = url; self.bytes = bytes; self.sha256 = sha256 }
}

/// Why an update was not installed. The person sees one line for all of them, with the Download button.
public enum UpdateInstallError: Error, Equatable, Sendable {
    case download, size, hash, unpack, layout, wrongApp, notNewer, quarantined, signature, copy, launch
}

/// Writes the downloaded bytes of `from` to the file `to`. Injected, so checks never touch a network.
public typealias UpdateFetch = @Sendable (_ from: URL, _ to: URL) async throws -> Void

public enum UpdateInstall {
    /// Must match `bundle_id` in scripts/bundle.sh. Only the app with this id replaces itself: Annote Trial never does.
    public static let appBundleID = "com.annote.app"
    public static let appName = "Annote"
    /// A release zip is about 6 MB. Anything past this is refused before it is downloaded.
    public static let maxBytes = 150_000_000
    /// The only hosts a download may touch. github.com answers with a redirect to the asset host.
    static let hosts: Set<String> = ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com", "github-releases.githubusercontent.com"]

    public static func allowedDownload(_ url: URL) -> Bool {
        url.scheme == "https" && url.port == nil && url.user == nil && (url.host?.lowercased()).map(hosts.contains) == true
    }

    // MARK: Reading the release

    /// The zip to install, or nil when the release does not carry one the app can check. Nil means the Download button is offered instead.
    /// The address is built here from the tag and the file name. The one in the release is never used.
    public static func installable(release: [String: Any], tag: String, version: AppVersion) -> UpdatePackage? {
        guard tag.range(of: #"^[vV]?[0-9]+(\.[0-9]+)*$"#, options: .regularExpression) != nil else { return nil }
        let name = "\(appName)-\(version.text).zip"
        guard let assets = release["assets"] as? [[String: Any]],
              let asset = assets.first(where: { $0["name"] as? String == name }),
              (asset["state"] as? String ?? "uploaded") == "uploaded",
              let size = asset["size"] as? Int, (1...maxBytes).contains(size),
              let digest = asset["digest"] as? String, digest.lowercased().hasPrefix("sha256:") else { return nil }
        let hex = String(digest.dropFirst(7)).lowercased()
        guard hex.count == 64, hex.allSatisfy(\.isHexDigit),
              let url = URL(string: "https://github.com/\(UpdateCheck.owner)/\(UpdateCheck.repo)/releases/download/\(tag)/\(name)"),
              allowedDownload(url) else { return nil }
        return UpdatePackage(url: url, bytes: size, sha256: hex)
    }

    // MARK: Where this app may replace itself

    /// True for a normal install the person can write to. False for a copy run from a disk image or from App Translocation (macOS runs a
    /// freshly downloaded app from a read-only copy), a build that is not an app bundle, another app than Annote, or a folder it cannot write.
    public static func canReplace(app: URL, bundleID: String?, fileManager fm: FileManager = .default) -> Bool {
        guard bundleID == appBundleID, replaceablePlace(app.standardizedFileURL.path),
              fm.isWritableFile(atPath: app.deletingLastPathComponent().path), fm.isDeletableFile(atPath: app.standardizedFileURL.path) else { return false }
        return true
    }

    /// The part of `canReplace` that is only about where the app is, so it is held on its own: a disk image or a translocated copy can sit on a
    /// folder that looks writable (a network share, an external drive), and then the path is the only thing that says no.
    public static func replaceablePlace(_ path: String) -> Bool {
        path.hasSuffix(".app") && !path.hasPrefix("/Volumes/") && !path.contains("/AppTranslocation/")
    }

    // MARK: Checking a download and the app inside it

    public static func sha256Hex(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func hasQuarantine(_ url: URL) -> Bool { getxattr(url.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) >= 0 }

    /// Runs one tool and answers its exit status (-1 when it could not start). Nothing it prints is kept.
    public static func run(_ tool: String, _ arguments: [String]) async -> Int32 {
        await withCheckedContinuation { (cont: CheckedContinuation<Int32, Never>) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments
            p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            p.terminationHandler = { cont.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { cont.resume(returning: -1) }
        }
    }

    /// The app is the one this release says it is, is newer than the running one, and macOS accepts its signature.
    /// `codesign --verify` needs no network and does not open the app.
    public static func verify(app: URL, version: String, current: String, bundleID: String = appBundleID) async throws {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: plist) as? [String: Any],
              info["CFBundleIdentifier"] as? String == bundleID,
              let said = (info["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init), said == AppVersion(version),
              let exe = info["CFBundleExecutable"] as? String,
              FileManager.default.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/\(exe)").path) else { throw UpdateInstallError.wrongApp }
        guard (AppVersion(current) ?? AppVersion("0")!) < said else { throw UpdateInstallError.notNewer }
        // A quarantined app is stopped by macOS on its first open, and by then the old one would be gone.
        guard !hasQuarantine(app) else { throw UpdateInstallError.quarantined }
        guard await run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) == 0 else { throw UpdateInstallError.signature }
    }

    /// Downloads, checks and unpacks. Answers the new app inside `workDir`, which the caller removes after the swap.
    /// On any failure `workDir` is removed here, so a refused update leaves nothing behind.
    public static func prepare(_ package: UpdatePackage, version: String, current: String, workDir: URL, fetch: UpdateFetch) async throws -> URL {
        let fm = FileManager.default
        do {
            guard allowedDownload(package.url), (1...maxBytes).contains(package.bytes) else { throw UpdateInstallError.download }
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
            let zip = workDir.appendingPathComponent("update.zip")
            do { try await fetch(package.url, zip) } catch { throw UpdateInstallError.download }
            guard (try? fm.attributesOfItem(atPath: zip.path)[.size] as? Int) == package.bytes else { throw UpdateInstallError.size }
            guard (try? sha256Hex(of: zip)) == package.sha256 else { throw UpdateInstallError.hash }
            let out = workDir.appendingPathComponent("unpacked", isDirectory: true)
            try fm.createDirectory(at: out, withIntermediateDirectories: true)
            guard await run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]) == 0 else { throw UpdateInstallError.unpack }
            // The zip holds one app and nothing else. A stray top-level file means this is not the file the release script makes.
            let top = ((try? fm.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent != "__MACOSX" }
            guard top.count == 1, top[0].lastPathComponent == "\(appName).app" else { throw UpdateInstallError.layout }
            try await verify(app: top[0], version: version, current: current)
            try? fm.removeItem(at: zip)
            return top[0]
        } catch {
            try? fm.removeItem(at: workDir)
            throw (error as? UpdateInstallError) ?? UpdateInstallError.download
        }
    }

    // MARK: Replacing the running app

    /// Kept in step with the check that runs it. Arguments: the app's pid, the new app, the current app, a name for the old one, the command that
    /// opens an app, how many seconds to wait for the quit, and the working folder to remove at the end. If the app does not quit in time nothing
    /// is touched and the app is not opened again (it is still running). If the swap fails the old app is put back. Paths come in as arguments and
    /// are always quoted, never built into the text.
    public static let swapScript = """
    #!/bin/sh
    pid="$1"; new="$2"; target="$3"; old="$4"; opener="$5"; wait="$6"; work="$7"
    tries=$((wait * 10)); i=0
    while kill -0 "$pid" 2>/dev/null; do
      i=$((i + 1))
      if [ "$i" -gt "$tries" ]; then rm -rf "$new" "$work"; exit 1; fi
      sleep 0.1
    done
    rm -rf "$old"
    if mv "$target" "$old"; then
      if mv "$new" "$target"; then
        rm -rf "$old"
      else
        mv "$old" "$target"
      fi
    fi
    rm -rf "$new" "$work"
    "$opener" "$target"
    """

    /// Copies the checked app next to the one that is running (same folder, so the swap is a rename), checks the copy again, then starts the
    /// script that swaps after this app quits. Answers the script's process. The caller quits the app. A failure here leaves the running app as it was.
    /// `workDir` is the folder `prepare` made. The script removes it when it is done.
    @discardableResult
    public static func startSwap(staged: URL, workDir: URL, target: URL, version: String, current: String, pid: Int32,
                                 opener: String = "/usr/bin/open", waitSeconds: Int = 60) async throws -> Process {
        let fm = FileManager.default
        let parent = target.deletingLastPathComponent()
        let new = parent.appendingPathComponent(".\(appName)-update.app", isDirectory: true)
        let old = parent.appendingPathComponent(".\(appName)-previous.app", isDirectory: true)
        try? fm.removeItem(at: new)
        guard await run("/usr/bin/ditto", [staged.path, new.path]) == 0 else { try? fm.removeItem(at: new); throw UpdateInstallError.copy }
        do { try await verify(app: new, version: version, current: current) } catch { try? fm.removeItem(at: new); throw error }
        let script = workDir.appendingPathComponent("swap.sh")
        do {
            try Data(swapScript.utf8).write(to: script)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [script.path, String(pid), new.path, target.path, old.path, opener, String(waitSeconds), workDir.path]
            p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try p.run()
            return p
        } catch {
            try? fm.removeItem(at: new)
            throw UpdateInstallError.launch
        }
    }

    // MARK: The real download

    /// Refuses a redirect to anywhere but GitHub's hosts over https. A refused redirect comes back as the 302 itself, which is not a 200.
    final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(request.url.map(allowedDownload) == true ? request : nil)
        }
    }

    /// The real transport. No cookies and no cache. It sends no header that names this Mac or the person.
    public static func githubFetch(timeout: TimeInterval = 300) -> UpdateFetch {
        return { url, dest in
            guard allowedDownload(url) else { throw URLError(.badURL) }
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30; config.timeoutIntervalForResource = timeout
            let session = URLSession(configuration: config)
            defer { session.finishTasksAndInvalidate() }
            var req = URLRequest(url: url)
            req.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
            let (file, resp) = try await session.download(for: req, delegate: RedirectGuard())
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200, resp.url.map(allowedDownload) == true else { throw URLError(.badServerResponse) }
            try FileManager.default.moveItem(at: file, to: dest)
        }
    }
}
