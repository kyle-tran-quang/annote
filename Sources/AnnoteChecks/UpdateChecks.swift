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
