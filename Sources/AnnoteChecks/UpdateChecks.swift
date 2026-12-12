import Foundation
import AnnoteCore
@testable import AnnoteApp

// The About card and the update check. No network: every answer comes from a fake transport.

private func release(_ tag: String, url: String? = "https://github.com/kyle-tran-quang/annote/releases/tag/v0.2") -> Data {
    var o: [String: Any] = ["tag_name": tag]
    if let url { o["html_url"] = url }
    return try! JSONSerialization.data(withJSONObject: o)
}

@MainActor func updateChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }

    // ---------- versions ----------
    check("version: 0.1 is older than 0.2", AppVersion("0.1")! < AppVersion("0.2")!)
    check("version: 0.10 is newer than 0.9, not older (numbers, not text)", AppVersion("0.9")! < AppVersion("0.10")!)
    check("version: 0.1 equals 0.1.0", AppVersion("0.1") == AppVersion("0.1.0"))
    check("version: a leading v is ignored", AppVersion("v1.2.3") == AppVersion("1.2.3"))
    check("version: a pre-release label is ignored", AppVersion("1.0-beta") == AppVersion("1.0"))
    check("version: 1.0.1 is newer than 1.0", AppVersion("1.0")! < AppVersion("1.0.1")!)
    check("version: text that is not a version is refused", AppVersion("") == nil && AppVersion("latest") == nil && AppVersion("1..2") == nil && AppVersion("1.x") == nil)
    check("version: prints without the v", AppVersion("v0.2")?.text == "0.2")

    // ---------- reading a release ----------
    let page = URL(string: "https://github.com/kyle-tran-quang/annote/releases/tag/v0.2")!
    check("update: a newer release is available, with its page", UpdateCheck.result(current: "0.1", data: release("v0.2")) == .available(version: "0.2", page: page))
    check("update: the same version is up to date", UpdateCheck.result(current: "0.2", data: release("v0.2")) == .upToDate)
    check("update: an older release is up to date", UpdateCheck.result(current: "0.3", data: release("v0.2")) == .upToDate)
    check("update: a release page off github.com is not trusted, the releases page is used", UpdateCheck.result(current: "0.1", data: release("v0.2", url: "https://evil.example/x")) == .available(version: "0.2", page: UpdateCheck.releasesPage))
    check("update: a javascript or http page is not trusted", UpdateCheck.result(current: "0.1", data: release("v0.2", url: "http://github.com/x")) == .available(version: "0.2", page: UpdateCheck.releasesPage))
    check("update: no page falls back to the releases page", UpdateCheck.result(current: "0.1", data: release("v0.2", url: nil)) == .available(version: "0.2", page: UpdateCheck.releasesPage))
    check("update: a build with no version counts as 0", UpdateCheck.result(current: "0", data: release("v0.1")) == .available(version: "0.1", page: page))
    check("update: a tag that is not a version fails", UpdateCheck.result(current: "0.1", data: release("nightly")) == .failed)
    check("update: junk fails", UpdateCheck.result(current: "0.1", data: Data("not json".utf8)) == .failed && UpdateCheck.result(current: "0.1", data: Data("[]".utf8)) == .failed)

    // ---------- the transport ----------
    let asked = Box<[URL]>([])
    let ok: UpdateTransport = { url in asked.value.append(url); return release("v0.2") }
    let r1 = await UpdateCheck.check(current: "0.1", transport: ok)
    check("update: asks one address, the latest release of this repo, over https", asked.value == [UpdateCheck.latestURL] && UpdateCheck.latestURL.absoluteString == "https://api.github.com/repos/kyle-tran-quang/annote/releases/latest", "\(asked.value)")
    check("update: the check answers through the transport", r1 == .available(version: "0.2", page: page))
    let down: UpdateTransport = { _ in throw URLError(.notConnectedToInternet) }
    let r2 = await UpdateCheck.check(current: "0.1", transport: down)
    check("update: no network is a failure, not a crash", r2 == .failed)
    let real = UpdateCheck.githubTransport()
    var refused = 0
    for bad in ["http://api.github.com/x", "https://example.com/x", "https://api.github.com.evil.example/x", "file:///etc/passwd"] {
        do { _ = try await real(URL(string: bad)!) } catch { refused += 1 }
    }
    check("update: the real transport refuses anything but https api.github.com", refused == 4, "\(refused) of 4")

    // ---------- Settings state ----------
    let rig = Rig(); defer { rig.cleanup() }
    let st = SettingsState(model: rig.model, recorder: FakeRecorder())
    check("about: nothing is asked until the button is pressed", st.update == nil && !st.checkingUpdate)
    st.currentVersion = "0.1"; st.updateTransport = ok
    await st.checkForUpdates()
    check("about: pressing the button shows the new version", st.update == .available(version: "0.2", page: page) && !st.checkingUpdate, "\(String(describing: st.update))")
    st.currentVersion = "0.2"
    await st.checkForUpdates()
    check("about: the same version says up to date", st.update == .upToDate)
    st.updateTransport = down
    await st.checkForUpdates()
    check("about: no network shows the error and the button works again", st.update == .failed && !st.checkingUpdate)

    // ---------- the words ----------
    check("about: the developer line is the owner's", Words.aboutDeveloper == "Developer" && Words.aboutDeveloperValue == "Kyle Tran, 2026")
    check("about: the version the checks run under is a real number or 0", AppVersion(SettingsState(model: rig.model, recorder: FakeRecorder()).currentVersion) != nil)
}

// MARK: - Installing an update (owner, 2026-12-12). No network, no app opened, nothing quit: every step is a fake or a temp folder.

/// A release as GitHub's API shapes it, with the asset the app would install.
private func releaseJSON(tag: String = "v0.2", size: Int = 1234, digest: String? = String(repeating: "ab", count: 32).prefix(64).description.withPrefixSHA, name: String? = nil, state: String = "uploaded") -> [String: Any] {
    let n = name ?? "Annote-\(tag.hasPrefix("v") ? String(tag.dropFirst()) : tag).zip"
    var asset: [String: Any] = ["name": n, "size": size, "state": state, "browser_download_url": "https://evil.example/x.zip"]
    if let digest { asset["digest"] = digest }
    return ["tag_name": tag, "html_url": "https://github.com/kyle-tran-quang/annote/releases/tag/\(tag)", "assets": [asset]]
}
private extension String { var withPrefixSHA: String { "sha256:" + self } }

/// Makes a small fake app folder: an Info.plist and an executable. Not signed, so `verify` stops at the signature unless the check wants that.
private func fakeApp(in dir: URL, id: String = "com.annote.app", version: String = "0.2") -> URL {
    let fm = FileManager.default
    let app = dir.appendingPathComponent("Annote.app"), exe = app.appendingPathComponent("Contents/MacOS")
    try? fm.createDirectory(at: exe, withIntermediateDirectories: true)
    let info: [String: Any] = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "Annote"]
    (info as NSDictionary).write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true)
    fm.createFile(atPath: exe.appendingPathComponent("Annote").path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
    return app
}

@MainActor func updateInstallChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    func acheck(_ name: String, _ ok: @autoclosure () async -> Bool, _ detail: @autoclosure () -> String = "") async { let r = await ok(); report(name, r, r ? "" : detail()) }
    let fm = FileManager.default
    let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-updchk-\(UUID().uuidString)")
    try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }
    let hex = String(repeating: "ab", count: 32)
    let ver = AppVersion("0.2")!

    // ---------- which release the app may install ----------
    // A tag that is not a version cannot reach `installable` through the real check (`AppVersion` refuses it first). It is tried here with a
    // good version beside it, to hold the second guard on its own.
    func pkg(_ r: [String: Any], tag: String = "v0.2") -> UpdatePackage? { UpdateInstall.installable(release: r, tag: tag, version: AppVersion("0.2")!) }
    let good = pkg(releaseJSON(digest: "sha256:" + hex))
    check("install: a release with a zip and a digest can be installed", good != nil)
    check("install: the address is built here, never taken from the release", good?.url.absoluteString == "https://github.com/kyle-tran-quang/annote/releases/download/v0.2/Annote-0.2.zip", "\(String(describing: good?.url))")
    check("install: the size and digest are the release's", good?.bytes == 1234 && good?.sha256 == hex)
    check("install: an upper case digest is read", pkg(releaseJSON(digest: "sha256:" + hex.uppercased()))?.sha256 == hex)
    check("install: a release with no digest is not installed by the app", pkg(releaseJSON(digest: nil)) == nil)
    check("install: a digest of another kind, a short one or a non-hex one is refused", ["md5:" + hex, "sha256:" + String(hex.prefix(40)), "sha256:" + String(repeating: "z", count: 64), "sha256:"].allSatisfy { pkg(releaseJSON(digest: $0)) == nil })
    check("install: a zip with another name is not the one", pkg(releaseJSON(digest: "sha256:" + hex, name: "Annote-0.3.zip")) == nil && pkg(releaseJSON(digest: "sha256:" + hex, name: "Annote-0.2.dmg")) == nil)
    check("install: an empty or oversize file is refused", pkg(releaseJSON(size: 0, digest: "sha256:" + hex)) == nil && pkg(releaseJSON(size: UpdateInstall.maxBytes + 1, digest: "sha256:" + hex)) == nil)
    check("install: an upload that has not finished is refused", pkg(releaseJSON(digest: "sha256:" + hex, state: "starter")) == nil)
    check("install: a release with no assets is not installed", pkg(["tag_name": "v0.2"]) == nil)
    check("install: a tag that is not a plain version is refused", pkg(releaseJSON(tag: "v0.2/../../x", digest: "sha256:" + hex), tag: "v0.2/../../x") == nil && AppVersion("v0.2/../../x") == nil)
    let read = UpdateCheck.result(current: "0.1", data: try! JSONSerialization.data(withJSONObject: releaseJSON(digest: "sha256:" + hex)))
    check("install: the update check carries the package", { if case .available("0.2", _, let p?) = read { return p == good }; return false }())
    let bare = UpdateCheck.result(current: "0.1", data: try! JSONSerialization.data(withJSONObject: releaseJSON(digest: nil)))
    check("install: with no package the check still says an update is available", { if case .available("0.2", _, nil) = bare { return true }; return false }())

    // ---------- where a download may come from ----------
    check("install: github.com and its asset hosts are allowed over https", ["https://github.com/a/b.zip", "https://release-assets.githubusercontent.com/x", "https://objects.githubusercontent.com/x"].allSatisfy { UpdateInstall.allowedDownload(URL(string: $0)!) })
    check("install: anything else is refused", ["http://github.com/a", "https://evil.example/a", "https://github.com.evil.example/a", "https://api.github.com/a", "https://github.com:8443/a", "https://user@github.com/a", "file:///etc/passwd", "https://githubusercontent.com/x"].allSatisfy { !UpdateInstall.allowedDownload(URL(string: $0)!) })
    let real = UpdateInstall.githubFetch()
    var refused = 0
    for bad in ["http://github.com/x", "https://example.com/x", "https://github.com.evil.example/x", "file:///etc/passwd"] {
        do { try await real(URL(string: bad)!, tmp.appendingPathComponent("never")) } catch { refused += 1 }
    }
    check("install: the real fetch refuses any address that is not GitHub over https", refused == 4 && !fm.fileExists(atPath: tmp.appendingPathComponent("never").path), "\(refused) of 4")

    // ---------- where this copy may replace itself ----------
    let home = tmp.appendingPathComponent("Applications"); try? fm.createDirectory(at: home, withIntermediateDirectories: true)
    let mine = fakeApp(in: home)
    check("replace: a normal install in a writable folder may", UpdateInstall.canReplace(app: mine, bundleID: "com.annote.app"))
    check("replace: another app, or the trial copy, may not", !UpdateInstall.canReplace(app: mine, bundleID: "com.annote.trial") && !UpdateInstall.canReplace(app: mine, bundleID: nil))
    // The path rule on its own, because a disk image or a translocated copy can sit on a folder that looks writable (a share, an external drive).
    check("replace: the places an app may live are accepted", ["/Applications/Annote.app", "/Users/x/Applications/Annote.app", "/Users/x/Desktop/Annote.app"].allSatisfy(UpdateInstall.replaceablePlace))
    check("replace: a copy run from a disk image may not, whatever the folder allows", !UpdateInstall.replaceablePlace("/Volumes/Annote 1.2.0/Annote.app") && !UpdateInstall.replaceablePlace("/Volumes/Backup/Apps/Annote.app"))
    check("replace: a translocated copy may not, whatever the folder allows", !UpdateInstall.replaceablePlace("/private/var/folders/x/AppTranslocation/ABC/d/Annote.app"))
    check("replace: a path that is not an app bundle may not", !UpdateInstall.replaceablePlace("/Applications/Annote") && !UpdateInstall.replaceablePlace("/Users/x/Annote/.build/debug/Annote"))
    let translocated = tmp.appendingPathComponent("AppTranslocation/ABC/d"), tApp = fakeApp(in: translocated)
    check("replace: a translocated copy may not, even when its folder can be written", !UpdateInstall.canReplace(app: tApp, bundleID: "com.annote.app"))
    check("replace: a copy run from a disk image may not (here the folder refuses it too)", !UpdateInstall.canReplace(app: URL(fileURLWithPath: "/Volumes/Annote 1.2.0/Annote.app"), bundleID: "com.annote.app"))
    check("replace: a bare build that is not an app bundle may not", !UpdateInstall.canReplace(app: tmp.appendingPathComponent(".build/debug/Annote"), bundleID: "com.annote.app"))
    let locked = tmp.appendingPathComponent("Locked"); let lockedApp = fakeApp(in: locked)
    try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
    check("replace: a folder the person cannot write to may not", !UpdateInstall.canReplace(app: lockedApp, bundleID: "com.annote.app"))
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)

    // ---------- what is checked before anything is replaced ----------
    await acheck("verify: the right app, newer, with a signature that does not verify, is refused as unsigned", await throwsError(.signature) { try await UpdateInstall.verify(app: fakeApp(in: tmp.appendingPathComponent("v1")), version: "0.2", current: "0.1") })
    await acheck("verify: another bundle id is refused", await throwsError(.wrongApp) { try await UpdateInstall.verify(app: fakeApp(in: tmp.appendingPathComponent("v2"), id: "com.evil.app"), version: "0.2", current: "0.1") })
    await acheck("verify: a version that is not the one the release names is refused", await throwsError(.wrongApp) { try await UpdateInstall.verify(app: fakeApp(in: tmp.appendingPathComponent("v3"), version: "0.9"), version: "0.2", current: "0.1") })
    let sameVersion = await throwsError(.notNewer) { try await UpdateInstall.verify(app: fakeApp(in: tmp.appendingPathComponent("v4")), version: "0.2", current: "0.2") }
    let olderVersion = await throwsError(.notNewer) { try await UpdateInstall.verify(app: fakeApp(in: tmp.appendingPathComponent("v5")), version: "0.2", current: "0.3") }
    check("verify: the same version, or an older one, is refused", sameVersion && olderVersion)
    let quarantined = fakeApp(in: tmp.appendingPathComponent("v6"))
    _ = setxattr(quarantined.path, "com.apple.quarantine", "0081;00000000;x;", 16, 0, 0)
    await acheck("verify: a quarantined app is refused, because macOS would stop it on first open", await throwsError(.quarantined) { try await UpdateInstall.verify(app: quarantined, version: "0.2", current: "0.1") })
    await acheck("verify: a folder with no Info.plist is refused", await throwsError(.wrongApp) { try await UpdateInstall.verify(app: tmp.appendingPathComponent("nothing.app"), version: "0.2", current: "0.1") })

    // ---------- download, hash, unpack ----------
    let zipDir = tmp.appendingPathComponent("zip"); _ = fakeApp(in: zipDir)
    let zipFile = tmp.appendingPathComponent("fake.zip")
    _ = await UpdateInstall.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", zipDir.appendingPathComponent("Annote.app").path, zipFile.path])
    let zipBytes = (try? fm.attributesOfItem(atPath: zipFile.path)[.size] as? Int) ?? 0
    let zipHash = (try? UpdateInstall.sha256Hex(of: zipFile)) ?? ""
    let toolHash = (try? await shasum(zipFile)) ?? "x"
    check("hash: a file's SHA-256 matches the system tool", zipHash.count == 64 && zipHash == toolHash, zipHash)
    let url = URL(string: "https://github.com/kyle-tran-quang/annote/releases/download/v0.2/Annote-0.2.zip")!
    let served: UpdateFetch = { _, dest in try fm.copyItem(at: zipFile, to: dest) }
    func work() -> URL { tmp.appendingPathComponent("work-\(UUID().uuidString)") }

    var w = work()
    await acheck("prepare: a file the release did not describe by size is refused and leaves nothing", await throwsError(.size) { _ = try await UpdateInstall.prepare(UpdatePackage(url: url, bytes: zipBytes + 1, sha256: zipHash), version: "0.2", current: "0.1", workDir: w, fetch: served) } && !fm.fileExists(atPath: w.path))
    w = work()
    await acheck("prepare: a file with the wrong hash is refused and leaves nothing", await throwsError(.hash) { _ = try await UpdateInstall.prepare(UpdatePackage(url: url, bytes: zipBytes, sha256: String(repeating: "0", count: 64)), version: "0.2", current: "0.1", workDir: w, fetch: served) } && !fm.fileExists(atPath: w.path))
    w = work()
    let failing: UpdateFetch = { _, _ in throw URLError(.notConnectedToInternet) }
    await acheck("prepare: no network is a download failure and leaves nothing", await throwsError(.download) { _ = try await UpdateInstall.prepare(UpdatePackage(url: url, bytes: zipBytes, sha256: zipHash), version: "0.2", current: "0.1", workDir: w, fetch: failing) } && !fm.fileExists(atPath: w.path))
    let fetched = Box(0)
    w = work()
    await acheck("prepare: an address off GitHub is refused before any fetch", await throwsError(.download) { _ = try await UpdateInstall.prepare(UpdatePackage(url: URL(string: "https://evil.example/Annote-0.2.zip")!, bytes: zipBytes, sha256: zipHash), version: "0.2", current: "0.1", workDir: w, fetch: { _, _ in fetched.value += 1 }) })
    check("prepare: nothing was fetched from it", fetched.value == 0)
    w = work()
    await acheck("prepare: an unsigned app inside a matching zip is refused and leaves nothing", await throwsError(.signature) { _ = try await UpdateInstall.prepare(UpdatePackage(url: url, bytes: zipBytes, sha256: zipHash), version: "0.2", current: "0.1", workDir: w, fetch: served) } && !fm.fileExists(atPath: w.path))

    // a zip with two things at the top is not what the release script makes
    let twoDir = tmp.appendingPathComponent("two"); _ = fakeApp(in: twoDir); fm.createFile(atPath: twoDir.appendingPathComponent("extra.txt").path, contents: Data("x".utf8))
    let twoZip = tmp.appendingPathComponent("two.zip")
    _ = await UpdateInstall.run("/usr/bin/ditto", ["-c", "-k", twoDir.path, twoZip.path])
    let twoBytes = (try? fm.attributesOfItem(atPath: twoZip.path)[.size] as? Int) ?? 0, twoHash = (try? UpdateInstall.sha256Hex(of: twoZip)) ?? ""
    w = work()
    await acheck("prepare: a zip with more than the app at its top is refused", await throwsError(.layout) { _ = try await UpdateInstall.prepare(UpdatePackage(url: url, bytes: twoBytes, sha256: twoHash), version: "0.2", current: "0.1", workDir: w, fetch: { _, d in try fm.copyItem(at: twoZip, to: d) }) } && !fm.fileExists(atPath: w.path))

    // ---------- the swap script, with a real process standing in for the app ----------
    let opener = tmp.appendingPathComponent("opener.sh"), log = tmp.appendingPathComponent("opened.log")
    try? "#!/bin/sh\necho \"$1\" >> \"\(log.path)\"\n".write(to: opener, atomically: true, encoding: .utf8)
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: opener.path)
    func opened() -> [String] { ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    func runScript(target: URL, new: URL, old: URL, work: URL, waitSeconds: Int, quitFirst: Bool, breakNew: Bool = false) async -> (status: Int32, stillWaited: Bool) {
        let script = tmp.appendingPathComponent("swap-\(UUID().uuidString).sh"); try? Data(UpdateInstall.swapScript.utf8).write(to: script)
        let app = Process(); app.executableURL = URL(fileURLWithPath: "/bin/sleep"); app.arguments = ["600"]; try? app.run()
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.standardError = FileHandle.nullDevice
        p.arguments = [script.path, String(app.processIdentifier), new.path, target.path, old.path, opener.path, String(waitSeconds), work.path]
        try? p.run()
        try? await Task.sleep(nanoseconds: 300_000_000)
        let waited = p.isRunning
        if breakNew { try? fm.removeItem(at: new) }
        if quitFirst { app.terminate() }
        // A script that never gives up must fail the check, not hang the run: stop it after 15 seconds and say so.
        var polls = 0
        while p.isRunning && polls < 300 { try? await Task.sleep(nanoseconds: 50_000_000); polls += 1 }
        let hung = p.isRunning
        if hung { p.terminate() }
        app.terminate()
        return (hung ? -9 : p.terminationStatus, waited)
    }
    func installedStub(_ name: String, marker: String) -> URL {
        let d = tmp.appendingPathComponent(name); try? fm.createDirectory(at: d.appendingPathComponent("Annote.app/Contents"), withIntermediateDirectories: true)
        try? marker.write(to: d.appendingPathComponent("Annote.app/Contents/marker.txt"), atomically: true, encoding: .utf8)
        return d.appendingPathComponent("Annote.app")
    }
    func marker(_ app: URL) -> String { (try? String(contentsOf: app.appendingPathComponent("Contents/marker.txt"), encoding: .utf8)) ?? "missing" }
    func siblings(_ app: URL) -> [String] { ((try? fm.contentsOfDirectory(atPath: app.deletingLastPathComponent().path)) ?? []).sorted() }

    let a = installedStub("swapA", marker: "old"), aNew = installedStub("swapA-new", marker: "new"), aWork = tmp.appendingPathComponent("workA"); try? fm.createDirectory(at: aWork, withIntermediateDirectories: true)
    let aNewInPlace = a.deletingLastPathComponent().appendingPathComponent(".Annote-update.app"); try? fm.moveItem(at: aNew, to: aNewInPlace)
    let ra = await runScript(target: a, new: aNewInPlace, old: a.deletingLastPathComponent().appendingPathComponent(".Annote-previous.app"), work: aWork, waitSeconds: 20, quitFirst: true)
    check("swap: the script waits for the app to quit, then puts the new app in place", ra.stillWaited && marker(a) == "new", "\(ra) \(marker(a))")
    check("swap: it opens the app at the same path, removes the old copy and its working folder", opened().last == a.path && siblings(a) == ["Annote.app"] && !fm.fileExists(atPath: aWork.path), "\(opened()) \(siblings(a))")

    let b = installedStub("swapB", marker: "old"), bNew = b.deletingLastPathComponent().appendingPathComponent(".Annote-update.app"); try? fm.copyItem(at: installedStub("swapB-new", marker: "new"), to: bNew)
    let openedBefore = opened().count
    let rb = await runScript(target: b, new: bNew, old: b.deletingLastPathComponent().appendingPathComponent(".Annote-previous.app"), work: tmp.appendingPathComponent("workB"), waitSeconds: 1, quitFirst: false)
    check("swap: an app that never quits is left alone and not opened again", rb.status == 1 && marker(b) == "old" && opened().count == openedBefore && siblings(b) == ["Annote.app"], "\(rb) \(marker(b)) \(siblings(b))")

    let c = installedStub("swapC", marker: "old"), cNew = c.deletingLastPathComponent().appendingPathComponent(".Annote-update.app"); try? fm.copyItem(at: installedStub("swapC-new", marker: "new"), to: cNew)
    _ = await runScript(target: c, new: cNew, old: c.deletingLastPathComponent().appendingPathComponent(".Annote-previous.app"), work: tmp.appendingPathComponent("workC"), waitSeconds: 20, quitFirst: true, breakNew: true)
    check("swap: if the new copy cannot be moved in, the old app is put back and opened", marker(c) == "old" && opened().last == c.path && siblings(c) == ["Annote.app"], "\(marker(c)) \(siblings(c))")

    let odd = tmp.appendingPathComponent("My Apps 'x' $HOME `id` ;ls"); let d = installedStub("My Apps 'x' $HOME `id` ;ls", marker: "old")
    _ = odd
    let dNew = d.deletingLastPathComponent().appendingPathComponent(".Annote-update.app"); try? fm.copyItem(at: installedStub("swapD-new", marker: "new"), to: dNew)
    _ = await runScript(target: d, new: dNew, old: d.deletingLastPathComponent().appendingPathComponent(".Annote-previous.app"), work: tmp.appendingPathComponent("workD"), waitSeconds: 20, quitFirst: true)
    check("swap: a path with spaces, quotes, a dollar sign and a semicolon is handled as one path", marker(d) == "new" && siblings(d) == ["Annote.app"], "\(marker(d)) \(siblings(d))")

    // ---------- Settings: what the buttons do ----------
    let rig = Rig(); defer { rig.cleanup() }
    let st = SettingsState(model: rig.model, recorder: FakeRecorder())
    let package = UpdatePackage(url: url, bytes: zipBytes, sha256: zipHash)
    let page = URL(string: "https://github.com/kyle-tran-quang/annote/releases/tag/v0.2")!
    let quits = Box(0), swaps = Box<[String]>([])
    st.currentVersion = "0.1"
    st.updateEnv = UpdateEnvironment(fetch: served, appURL: mine, bundleID: "com.annote.app", pid: 99, workRoot: tmp, quit: { quits.value += 1 }, startSwap: { _, _, target, v, _, _ in swaps.value.append("\(v)@\(target.lastPathComponent)") })
    check("update: nothing is offered before a check", !st.canInstallUpdate && st.updateStage == .idle)
    st.update = .available(version: "0.2", page: page, package: package)
    check("update: a checkable release in a replaceable copy offers Update", st.canInstallUpdate)
    st.update = .available(version: "0.2", page: page, package: nil)
    check("update: a release with no digest offers only Download", !st.canInstallUpdate)
    st.update = .available(version: "0.2", page: page, package: package)
    st.updateEnv.appURL = URL(fileURLWithPath: "/Volumes/Annote/Annote.app")
    check("update: a copy run from a disk image offers only Download", !st.canInstallUpdate)
    st.updateEnv.appURL = mine; st.updateEnv.bundleID = "com.annote.trial"
    check("update: the trial copy never replaces itself", !st.canInstallUpdate)
    st.updateEnv.bundleID = "com.annote.app"
    await st.restartToUpdate()
    check("update: Restart does nothing before an update is ready", swaps.value.isEmpty && quits.value == 0 && st.updateStage == .idle)
    await st.installUpdate()
    check("update: an unsigned download fails and offers Download again", st.updateStage == .failed && swaps.value.isEmpty && quits.value == 0)
    let before = (try? fm.contentsOfDirectory(atPath: tmp.path).filter { $0.hasPrefix("annote-update-") }) ?? []
    check("update: a failed install leaves no working folder", before.isEmpty, "\(before)")
    st.updateEnv.fetch = failing
    await st.installUpdate()
    check("update: no network fails the same way, and the person can try again", st.updateStage == .failed && !st.updateBusy)
    await st.checkForUpdates()
    check("update: checking again clears the failure", st.updateStage == .idle)
}

private func throwsError(_ e: UpdateInstallError, _ body: () async throws -> Void) async -> Bool {
    do { try await body(); return false } catch { return (error as? UpdateInstallError) == e }
}
private func shasum(_ f: URL) async throws -> String {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/shasum"); p.arguments = ["-a", "256", f.path]; p.standardOutput = pipe
    try p.run(); p.waitUntilExit()
    return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.split(separator: " ").first.map(String.init) ?? ""
}

/// A reference cell a `@Sendable` closure can append to.
final class Box<T>: @unchecked Sendable { var value: T; init(_ v: T) { value = v } }

// MARK: - Feedback (owner, 2026-12-10). No network: every answer comes from a fake transport.

@MainActor func feedbackChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    func json(_ d: Data?) -> [String: String] { (d.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: String]) ?? [:] }

    // ---------- email ----------
    check("feedback: plain addresses pass", ["a@b.co", "first.last+tag@mail.example.com"].allSatisfy(Feedback.validEmail))
    check("feedback: text that is not an address is refused", ["", "a", "a@b", "@b.co", "a@.co ", "a b@c.de", "a@b@c.de"].allSatisfy { !Feedback.validEmail($0) })

    // ---------- the body ----------
    let p = json(Feedback.payload(message: "  Make Copy bigger.\n", email: " me@x.co "))
    check("feedback: the body has the text, the email, and where it came from, and nothing else", Set(p.keys) == ["message", "email", "source", "_subject"] && p["message"] == "Make Copy bigger." && p["email"] == "me@x.co" && p["source"] == "Annote app", "\(p)")
    check("feedback: no email means no email key", json(Feedback.payload(message: "x", email: "  ")).keys.contains("email") == false)
    check("feedback: the same input gives the same bytes", Feedback.payload(message: "x", email: "a@b.co") == Feedback.payload(message: "x", email: "a@b.co"))
    check("feedback: a long text is cut at the limit", json(Feedback.payload(message: String(repeating: "a", count: 9000), email: ""))["message"]?.count == Feedback.maxLength)
    check("feedback: it goes to the owner's form over https", Feedback.endpoint.absoluteString == "https://formspree.io/f/xeakevwo" && Feedback.endpoint.scheme == "https")

    // ---------- sending ----------
    let seen = Box<[(URL, Data)]>([])
    func transport(_ code: Int) -> FeedbackTransport { { u, b in seen.value.append((u, b)); return code } }
    let r1 = await Feedback.send(message: "Hi", email: "", transport: transport(200))
    check("feedback: a 200 is sent, as one post to the form", r1 == .sent && seen.value.count == 1 && seen.value[0].0 == Feedback.endpoint)
    var codes: [FeedbackResult] = []
    for code in [422, 429, 500] { codes.append(await Feedback.send(message: "Hi", email: "", transport: transport(code))) }
    check("feedback: a refused status is a failure", codes == [.failed, .failed, .failed], "\(codes)")
    let down: FeedbackTransport = { _, _ in throw URLError(.notConnectedToInternet) }
    let r2 = await Feedback.send(message: "Hi", email: "", transport: down)
    check("feedback: no network is a failure, not a crash", r2 == .failed)
    seen.value = []
    let r3 = await Feedback.send(message: " \n ", email: "", transport: transport(200))
    check("feedback: nothing typed sends nothing", r3 == .empty && seen.value.isEmpty)
    let r4 = await Feedback.send(message: "Hi", email: "nope", transport: transport(200))
    check("feedback: a bad email sends nothing", r4 == .badEmail && seen.value.isEmpty)
    var refused = 0
    let real = Feedback.formspreeTransport()
    for bad in ["http://formspree.io/f/xeakevwo", "https://formspree.io/f/other", "https://example.com/f/xeakevwo", "file:///etc/passwd"] {
        do { _ = try await real(URL(string: bad)!, Data()) } catch { refused += 1 }
    }
    check("feedback: the real transport refuses any address but the form", refused == 4, "\(refused) of 4")

    // ---------- Settings state ----------
    let rig = Rig(); defer { rig.cleanup() }
    let st = SettingsState(model: rig.model, recorder: FakeRecorder())
    seen.value = []
    check("feedback: nothing is sent until Send is pressed, and Send starts off", seen.value.isEmpty && !st.canSendFeedback && st.feedbackStatus == .idle)
    st.feedbackTransport = transport(200)
    st.feedbackText = "  "
    check("feedback: spaces alone do not turn Send on", !st.canSendFeedback)
    st.feedbackText = "The Settings page is long."; st.feedbackEmail = "me@x.co"
    check("feedback: text turns Send on", st.canSendFeedback)
    await st.sendFeedback()
    check("feedback: a send posts once, clears the card and says so", seen.value.count == 1 && st.feedbackText.isEmpty && st.feedbackEmail.isEmpty && st.feedbackStatus == .sent, "\(st.feedbackStatus) \(seen.value.count)")
    st.feedbackText = "a"
    check("feedback: typing again clears the Sent line", st.feedbackStatus == .idle)
    st.feedbackTransport = down
    await st.sendFeedback()
    check("feedback: a failed send keeps the text and says what to do", st.feedbackStatus == .failed && st.feedbackText == "a")
    st.feedbackEmail = "nope"; st.feedbackTransport = transport(200); seen.value = []
    await st.sendFeedback()
    check("feedback: a bad email keeps the text and posts nothing", st.feedbackStatus == .badEmail && st.feedbackText == "a" && seen.value.isEmpty)
    st.feedbackText = String(repeating: "z", count: Feedback.maxLength + 50)
    check("feedback: the field stops at the limit", st.feedbackText.count == Feedback.maxLength)

    // ---------- the words ----------
    let w = [Words.secFeedback, Words.feedbackPlaceholder, Words.feedbackEmailPlaceholder, Words.feedbackSend, Words.feedbackSending, Words.feedbackSent, Words.feedbackSendHint, Words.feedbackFailed, Words.feedbackBadEmail]
    check("feedback: every word is checked for banned words", w.allSatisfy { Words.everyString.contains($0) })
    check("feedback: the card is a counted state", Words.budgets.contains { $0.state.contains("Feedback") })
    check("feedback: the two errors are 12 to 20 words", [Words.feedbackFailed, Words.feedbackBadEmail].allSatisfy { (12...20).contains(Words.count($0)) } && Words.errors.contains { $0.0 == "feedbackFailed" } && Words.errors.contains { $0.0 == "feedbackBadEmail" })
}
