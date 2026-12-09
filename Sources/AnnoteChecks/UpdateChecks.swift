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
    check("about: the license is MIT and the repo is the owner's", Words.aboutLicenseValue == "MIT" && UpdateCheck.repoPage.absoluteString == "https://github.com/kyle-tran-quang/annote")
    check("about: the version the checks run under is a real number or 0", AppVersion(SettingsState(model: rig.model, recorder: FakeRecorder()).currentVersion) != nil)
}

/// A reference cell a `@Sendable` closure can append to.
final class Box<T>: @unchecked Sendable { var value: T; init(_ v: T) { value = v } }
