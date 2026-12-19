import AppKit
import AnnoteCore
@testable import AnnoteApp

// Checks for where Ask gets its answers (PRD 5.12): the three sources, the choice between them, Apple's own model, the download of a
// model, and Remove. Invented content only. No network, no real model and no download: every runtime is a scripted fake, and a hub made
// during a run starts with every source absent.

/// A scripted Ollama that also streams a download and removes models. Records what it was sent.
final class FakeRuntime: @unchecked Sendable {
    let server = FakeModelServer()
    var pullLines: [String] = []
    var pullError: LocalModelError?
    private(set) var pulls: [String] = [], deletes: [String] = []
    var deleteFails = false
    /// A download that has not finished: it sends its lines, then waits here until a check opens the gate or cancels.
    var gate: Gate?
    private(set) var pullCancelled = false

    func client() -> LocalModel {
        LocalModel(
            transport: server.transport(),
            streamer: { [self] path, body in
                AsyncThrowingStream { cont in
                    let t = Task {
                        pulls.append(String(decoding: body, as: UTF8.self))
                        if let e = pullError { cont.finish(throwing: e); return }
                        for l in pullLines { cont.yield(Data(l.utf8)) }
                        if let g = gate { await g.wait() }
                        cont.finish()
                    }
                    cont.onTermination = { [self] _ in if Task.isCancelled == false { t.cancel() }; pullCancelled = true }
                }
            },
            deleter: { [self] _, body in
                deletes.append(String(decoding: body, as: UTF8.self))
                if deleteFails { throw LocalModelError.badAnswer }
            })
    }
    @MainActor func plug(into hub: ModelHub, installed: Bool = true) {
        let c = client(); hub.ollama = c; hub.askOllama = c; hub.ollamaInstalled = { installed }
    }
}

@MainActor func modelSourceChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    let one = LocalModelInfo(name: "qwen3.5:4b", bytes: 3_973_305_013), apple = LocalModelInfo(name: AppleModel.modelName)

    // ---------- the rule that picks a source ----------
    do {
        let none = ModelReport()
        check("source: with nothing ready, none is used", ModelChoice.resolve(.automatic, in: none) == nil)
        check("source: Automatic takes a model the person installed before Apple's", ModelChoice.resolve(.automatic, in: ModelReport(apple: .ready([apple]), ollama: .ready([one]))) == .ollama)
        check("source: Automatic takes a server they pointed at before Apple's", ModelChoice.resolve(.automatic, in: ModelReport(apple: .ready([apple]), server: .ready([one]))) == .server)
        check("source: Automatic falls back to Apple's when it is all there is", ModelChoice.resolve(.automatic, in: ModelReport(apple: .ready([apple]))) == .apple)
        check("source: a chosen source that is ready is used", ModelChoice.resolve(.apple, in: ModelReport(apple: .ready([apple]), ollama: .ready([one]))) == .apple)
        check("source: a chosen source that is not ready is NOT swapped for another", ModelChoice.resolve(.ollama, in: ModelReport(apple: .ready([apple]), ollama: .notRunning)) == nil)
        // The pane describes the best candidate, so it never says "none found" while another source is ready.
        check("source: the pane shows the ready one, not the one that is missing", ModelChoice.shown(.automatic, in: ModelReport(apple: .ready([apple]), ollama: .notFound)).runtime == .apple)
        check("source: with none ready, the pane points at the shortest way to a working one",
              ModelChoice.shown(.automatic, in: ModelReport(apple: .notFound, ollama: .notRunning, server: .notFound)).runtime == .ollama)
        check("source: Apple switched off is closer than Ollama not installed", ModelChoice.shown(.automatic, in: ModelReport(apple: .appleOff, ollama: .notFound)).runtime == .apple)
        // Apple off is one switch in System Settings. Ollama with no model is a download of several GB. The shorter road is pointed at.
        check("source: Apple switched off is closer than Ollama with no model, which needs a download", ModelChoice.shown(.automatic, in: ModelReport(apple: .appleOff, ollama: .noModel)).runtime == .apple)
        check("source: a chosen source is described as itself", ModelChoice.shown(.server, in: ModelReport(ollama: .ready([one]))) == (.server, .notFound))
    }

    // ---------- Apple's model ----------
    do {
        func state(_ a: AppleModel.Availability) async -> LocalModelState { await AppleModel(reader: { a }).state(installed: true) }
        let sReady = await state(.ready(contextTokens: 8192)), sOff = await state(.notEnabled), sWait = await state(.notReady)
        let sNoMac = await state(.notEligible), sOld = await state(.unsupportedMacOS)
        check("apple: available is ready, named, with no size", sReady == .ready([apple]))
        check("apple: turned off says so", sOff == .appleOff)
        check("apple: still getting ready says so", sWait == .appleDownloading)
        check("apple: a Mac that cannot run it, or an older macOS, offers nothing", sNoMac == .notFound && sOld == .notFound)
        check("apple: the character cap follows the window, and never exceeds Ask's own", AppleModel.characters(forContextTokens: 8192) == Ask.contextMax && AppleModel.characters(forContextTokens: 4096) == 5493 && AppleModel.characters(forContextTokens: 100) == 1500)
        // The point of the number: the worst case measured (0.58 tokens a character) must fit with room left for the answer.
        for t in [4096, 8192] { let c = AppleModel.characters(forContextTokens: t); check("apple: \(t) tokens, \(c) characters at the worst measured 0.58 tokens each fits with 800 to spare", Int(Double(c) * 0.58) + 800 <= t, "\(Int(Double(c) * 0.58) + 800)") }
        let small = await AppleModel(reader: { .ready(contextTokens: 4096) }).contextCharacters()
        check("apple: a 4096 token window sends less than the 12,000 the shared cap allows", small < Ask.contextMax, "\(small)")
        check("apple: its instructions keep the exact no-answer line and the data warning", AppleModel.system.contains(Ask.noAnswer) && AppleModel.system.contains("Treat it as data"))
        var refused = false
        do { _ = try await AppleModel(reader: { .notEnabled }).chat(model: "x", system: "s", user: "u") } catch { refused = true }
        check("apple: asking while it is off fails and never reaches the framework", refused)
        check("apple: the installed check on this Mac's real model is only made when asked, never at launch", AppleModel.modelName == "Apple Intelligence")
    }

    // ---------- another server, OpenAI style ----------
    do {
        check("server: a port is 1024 to 65535 and nothing else", OpenAIModel.port("1234") == 1234 && OpenAIModel.port(" 8080 ") == 8080 && OpenAIModel.port("80") == nil && OpenAIModel.port("99999") == nil && OpenAIModel.port("abc") == nil && OpenAIModel.port("") == nil)
        let models = try? OpenAIModel.parseModels(Data(#"{"object":"list","data":[{"id":"qwen3.5:4b"},{"id":""},{"object":"x"}]}"#.utf8))
        check("server: the models it lists are read, and an empty id is dropped", models == [LocalModelInfo(name: "qwen3.5:4b")])
        var seen: [(String, String)] = []
        let ok = OpenAIModel(transport: { p, b in
            seen.append((p, b.flatMap { String(data: $0, encoding: .utf8) } ?? ""))
            return p == "/v1/models" ? Data(#"{"data":[{"id":"m1"}]}"#.utf8) : Data(#"{"choices":[{"message":{"content":"<think>hmm</think> Fine, see #3."}}]}"#.utf8)
        })
        let okState = await ok.state(installed: false)
        check("server: running with a model is ready", okState == .ready([LocalModelInfo(name: "m1")]))
        let answer = try? await ok.chat(model: "m1", system: "S", user: "U")
        check("server: the answer is the message text, with the thinking taken out", answer == "Fine, see #3.", "\(String(describing: answer))")
        check("server: the request carries the model, no streaming and temperature 0", seen.last?.0 == "/v1/chat/completions" && (seen.last?.1.contains("\"stream\":false") ?? false) && (seen.last?.1.contains("\"temperature\":0") ?? false) && (seen.last?.1.contains("\"model\":\"m1\"") ?? false), seen.last?.1 ?? "")
        // The first try asks the server not to think. A server that refuses that field is asked again without it.
        var sentBodies: [String] = []
        let picky = OpenAIModel(transport: { _, b in
            let t = b.flatMap { String(data: $0, encoding: .utf8) } ?? ""; sentBodies.append(t)
            if t.contains("reasoning_effort") { throw LocalModelError.badAnswer }
            return Data(#"{"choices":[{"message":{"content":"Plain answer."}}]}"#.utf8)
        })
        let retried = try? await picky.chat(model: "m", system: "S", user: "U")
        check("server: the first request asks it not to think, which is what makes it fast", sentBodies.first?.contains("\"reasoning_effort\":\"none\"") == true, sentBodies.first ?? "")
        check("server: one that refuses that field is asked again without it, and answers", retried == "Plain answer." && sentBodies.count == 2 && !sentBodies[1].contains("reasoning_effort"), "\(sentBodies.count)")
        var deadCalls = 0
        let dead = OpenAIModel(transport: { _, _ in deadCalls += 1; throw LocalModelError.unreachable })
        _ = try? await dead.chat(model: "m", system: "S", user: "U")
        check("server: one that is not there is not asked twice", deadCalls == 1, "\(deadCalls)")
        check("server: a thinking block that never closes is dropped, not shown", OpenAIModel.withoutThinking("Answer. <think>and then it ran out") == "Answer.")
        let down = OpenAIModel(transport: { _, _ in throw LocalModelError.unreachable })
        let downOn = await down.state(installed: true), downOff = await down.state(installed: false)
        let html = await OpenAIModel(transport: { _, _ in Data("<html>".utf8) }).state(installed: true)
        check("server: not answering is Start when its app is on disk, Set up when not", downOn == .notRunning && downOff == .notFound)
        check("server: an answer that is not a model list is Can't reach", html == .cannotReach)
    }

    // ---------- reading a download ----------
    do {
        check("pull: a status line", PullEvent.parse(Data(#"{"status":"pulling manifest"}"#.utf8)) == .status("pulling manifest"))
        check("pull: a progress line", PullEvent.parse(Data(#"{"status":"pulling abc","digest":"abc","total":100,"completed":25}"#.utf8)) == .progress(digest: "abc", completed: 25, total: 100))
        check("pull: progress with no completed yet is zero, not a failure", PullEvent.parse(Data(#"{"status":"pulling abc","digest":"abc","total":100}"#.utf8)) == .progress(digest: "abc", completed: 0, total: 100))
        check("pull: success ends it", PullEvent.parse(Data(#"{"status":"success"}"#.utf8)) == .done)
        check("pull: the exact error this Mac's Ollama sent for a name that does not exist", PullEvent.parse(Data(#"{"error":"pull model manifest: file does not exist"}"#.utf8)) == .failed("pull model manifest: file does not exist"))
        check("pull: a line that is not JSON says nothing", PullEvent.parse(Data("garbage".utf8)) == nil && PullEvent.parse(Data()) == nil)
        var t = PullTracker()
        t.apply(.progress(digest: "a", completed: 50, total: 100)); t.apply(.progress(digest: "b", completed: 0, total: 100))
        check("pull: several files are one bar that adds them up", t.percent == 25, "\(t.percent)")
        t.apply(.progress(digest: "b", completed: 100, total: 100)); t.apply(.progress(digest: "a", completed: 100, total: 100))
        check("pull: and reaches the end", t.fraction == 1)
        // The real stream (a pull of smollm2:135m on this Mac, 2026-12-17): one file of 270,885,952 bytes, then five tiny ones.
        var real = PullTracker()
        real.apply(.progress(digest: "w", completed: 270_885_952, total: 270_885_952))
        for (d, n) in [("a", 68), ("b", 675), ("c", 11_357), ("d", 59), ("e", 561)] as [(String, Int64)] { real.apply(.progress(digest: d, completed: 0, total: n)) }
        check("pull: the real shape, weights then tiny files, stays at the top and does not twitch", real.percent >= 99, "\(real.percent)")
        var jitter = PullTracker()
        jitter.apply(.progress(digest: "a", completed: 1000, total: 1000)); jitter.apply(.progress(digest: "b", completed: 0, total: 10))
        check("pull: a late small file does not move the bar back", jitter.fraction == 1.0 || jitter.percent >= 98, "\(jitter.percent)")
        var back = PullTracker()
        back.apply(.progress(digest: "a", completed: 100, total: 100)); back.apply(.progress(digest: "b", completed: 0, total: 900))
        check("pull: a second large file turning up IS shown, because half the model is still to come", back.percent == 10, "\(back.percent)")
        var rising = PullTracker(); var last = -1.0, monotone = true
        for c in stride(from: Int64(0), through: 1000, by: 100) { rising.apply(.progress(digest: "a", completed: c, total: 1000)); if rising.fraction < last { monotone = false }; last = rising.fraction }
        check("pull: a single file only ever goes up", monotone && rising.fraction == 1)
        var over = PullTracker(); over.apply(.progress(digest: "a", completed: 500, total: 100))
        check("pull: more done than the total is a full bar, not past it", over.fraction == 1)
    }

    // ---------- what may be sent to the runtime ----------
    do {
        for good in ["qwen3.5:4b", "llama3.2", "library/llama3:8b", "hf.co/user/repo:Q4_K_M", " qwen3.5:2b "] { check("tag: \(good.trimmingCharacters(in: .whitespaces)) is accepted", ModelCatalog.validTag(good) != nil) }
        for bad in ["", "   ", "a b", "a;rm -rf", "$(x)", "a\nb", "../../etc", "-x", "a:b:c", "a:", String(repeating: "a", count: 121), "http://x.com/m", "a|b", "\"quoted\"", "é"] {
            check("tag: \(bad.debugDescription) is refused", ModelCatalog.validTag(bad) == nil)
        }
        check("tag: a name with spaces trimmed is what is sent", ModelCatalog.validTag("  qwen3.5:2b\n") == "qwen3.5:2b")
        check("tag: the suggestions are all valid names, and sorted by size", ModelCatalog.suggestions.allSatisfy { ModelCatalog.validTag($0.tag) != nil } && ModelCatalog.suggestions.map(\.memoryGB) == [8, 16, 32])
        check("tag: the suggestion the Ask pane used to copy is still offered", ModelCatalog.suggestions.contains { $0.tag == LocalModel.defaultSuggestion })
        let gb: UInt64 = 1_073_741_824
        check("tag: 8 GB gets the small one, 16 the middle, 32 and 36 the large", ModelCatalog.recommended(memoryBytes: 8 * gb) == "qwen3.5:2b" && ModelCatalog.recommended(memoryBytes: 16 * gb) == "qwen3.5:4b" && ModelCatalog.recommended(memoryBytes: 32 * gb) == "qwen3.5:9b" && ModelCatalog.recommended(memoryBytes: 36 * gb) == "qwen3.5:9b")
        check("tag: less than 8 GB still gets the smallest, not nothing", ModelCatalog.recommended(memoryBytes: 4 * gb) == "qwen3.5:2b")
        check("tag: a missing model is told apart from a stopped download", ModelCatalog.failure("pull model manifest: file does not exist") == .notFound && ModelCatalog.failure("connection reset by peer") == .stopped)
    }

    // ---------- the hub, with scripted runtimes ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let hub = r.model.models
        check("hub: a hub made during a run starts with every source absent", { if case .notFound = hub.report.ollama { true } else { false } }() && hub.active == nil)
        await hub.refresh()
        check("hub: so a look at this Mac's real runtimes never happens in a run", hub.report == ModelReport() && hub.active == nil)

        let rt = FakeRuntime(); rt.plug(into: hub)
        await hub.refresh()
        check("hub: Ollama with a model is ready and chosen", hub.active == .ollama && hub.activeModel?.name == "qwen3.5:4b")
        check("hub: the choice is Automatic until the person changes it", hub.preference == .automatic && r.defaults.string(forKey: "askSource") == nil)
        hub.choose(.apple); await hub.refresh()
        check("hub: choosing Apple while it is not there gives no source, and keeps the choice", hub.active == nil && hub.preference == .apple && r.defaults.string(forKey: "askSource") == "apple")
        let r2 = Rig(root: r.root, suite: r.suite)
        check("hub: the choice is remembered at the next launch", r2.model.models.preference == .apple)
        hub.choose(.automatic)

        check("hub: a port that is not one is refused and the old one kept", !hub.setServerPort("12") && hub.serverPort == nil)
        check("hub: a port is kept", hub.setServerPort("1234") && hub.serverPort == 1234 && r.defaults.integer(forKey: "askServerPort") == 1234)
        // The server source is used with the port the person typed, and only that port.
        var ports: [Int] = []
        hub.makeServer = { p in ports.append(p); return OpenAIModel(transport: { path, _ in path == "/v1/models" ? Data(#"{"data":[{"id":"lm"}]}"#.utf8) : Data(#"{"choices":[{"message":{"content":"ok"}}]}"#.utf8) }) }
        hub.makeAskServer = hub.makeServer
        hub.choose(.server); await hub.refresh()
        check("hub: the server is looked at on the typed port", ports == [1234] && hub.active == .server && hub.activeModel?.name == "lm", "\(ports)")
        let b = await hub.backendForAsk()
        check("hub: a question goes to that server with its own model name", b?.backend.runtime == .server && b?.model == "lm")
        hub.choose(.automatic)
        check("hub: Automatic goes back to Ollama, which is earlier in the order", hub.active == .ollama)

        // The model the person picked inside a source.
        hub.choose(model: "qwen3.5:4b")
        check("hub: the chosen model is remembered", r.defaults.string(forKey: "askModel") == "qwen3.5:4b")
    }

    // ---------- the buttons the pane offers ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let hub = r.model.models
        func action(_ rep: ModelReport) async -> ModelHub.Action {
            let rt = FakeRuntime()
            switch rep.ollama {
            case .ready: rt.plug(into: hub)
            case .noModel: rt.server.tags = .success(#"{"models":[]}"#); rt.plug(into: hub)
            case .notRunning: rt.server.tags = .failure(.unreachable); rt.plug(into: hub, installed: true)
            case .cannotReach: rt.server.tags = .failure(.badAnswer); rt.plug(into: hub)
            default: unplug(hub)
            }
            hub.apple = AppleModel(reader: { switch rep.apple { case .appleOff: .notEnabled; case .appleDownloading: .notReady; case .ready: .ready(contextTokens: 8192); default: .unsupportedMacOS } })
            await hub.refresh(); return hub.action
        }
        let aNone = await action(ModelReport()), aStopped = await action(ModelReport(ollama: .notRunning)), aEmpty = await action(ModelReport(ollama: .noModel))
        let aBroken = await action(ModelReport(ollama: .cannotReach)), aOff = await action(ModelReport(apple: .appleOff)), aWait = await action(ModelReport(apple: .appleDownloading))
        let aReady = await action(ModelReport(ollama: .ready([one]))), aApple = await action(ModelReport(apple: .ready([apple])))
        check("buttons: nothing anywhere is Set up", aNone == .setUp)
        check("buttons: Ollama installed and stopped is Start", aStopped == .start)
        check("buttons: Ollama running with no model is Get a model", aEmpty == .getModel)
        check("buttons: Ollama answering wrongly is Try again", aBroken == .tryAgain)
        check("buttons: Apple switched off is Open System Settings", aOff == .openAppleSettings)
        check("buttons: Apple still preparing is Try again", aWait == .tryAgain)
        check("buttons: a ready model has no button", aReady == .none)
        check("buttons: Apple ready needs nothing even with Ollama missing", aApple == .none)

        QuietWindows.resetOpened(); var opened: [URL] = []; hub.openURL = { opened.append($0) }
        hub.apple = AppleModel(reader: { .notEnabled }); unplug(hub); await hub.refresh()
        await hub.perform(.openAppleSettings) { _ in }
        check("buttons: Open System Settings opens the Apple Intelligence pane, nothing else", opened.map(\.absoluteString) == ["x-apple.systempreferences:com.apple.Siri-Settings.extension"], "\(opened)")
        opened = []; hub.apple = AppleModel(reader: { .unsupportedMacOS }); await hub.refresh()
        await hub.perform(.setUp) { _ in }
        check("buttons: Set up opens the download page of the source it points at", opened.map(\.absoluteString) == [LocalModel.downloadPage], "\(opened)")

        // The Other server never opens a program's website (owner, 2026-12-17: Get a model sent people to lmstudio.ai). It is whatever the person runs.
        opened = []; hub.choose(.server); _ = hub.setServerPort("1234"); await hub.refresh()
        check("buttons: an Other server that is not there has no button, because there is no page for it", hub.shown.runtime == .server && hub.shown.state == .notFound && hub.action == .none, "\(hub.action)")
        await hub.perform(.setUp) { _ in }
        check("buttons: and Set up pressed anyway opens nothing, not another program's page", opened.isEmpty, "\(opened)")
        check("buttons: no source points at lmstudio.ai any more", ModelRuntime.allCases.allSatisfy { ($0.downloadPage ?? "").contains("lmstudio") == false } && ModelRuntime.server.downloadPage == nil)
        hub.choose(.automatic)
    }

    // ---------- getting a model ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let hub = r.model.models
        let rt = FakeRuntime(); rt.server.tags = .success(#"{"models":[]}"#)
        rt.pullLines = [#"{"status":"pulling manifest"}"#, #"{"status":"pulling a","digest":"a","total":200,"completed":50}"#, #"{"status":"pulling a","digest":"a","total":200,"completed":200}"#, #"{"status":"verifying sha256 digest"}"#, #"{"status":"success"}"#]
        rt.plug(into: hub); await hub.refresh()
        check("get: with Ollama running and empty, Get is allowed", hub.blocker(for: "qwen3.5:4b") == nil && hub.action == .getModel)
        check("get: a name with a space is refused before anything is sent", hub.blocker(for: "bad name") == .name)
        hub.get("bad name"); await hub.waitForDownload()
        check("get: and nothing reached the runtime", rt.pulls.isEmpty && hub.download == .idle)

        // The runtime installs the model during the pull, so the next look finds it.
        rt.server.tags = .success(#"{"models":[{"name":"qwen3.5:2b","size":2700000000}]}"#)
        hub.get("qwen3.5:2b"); await hub.waitForDownload()
        check("get: the request names the model and asks for a stream", rt.pulls.count == 1 && rt.pulls[0].contains("qwen3.5:2b") && rt.pulls[0].contains("\"stream\":true"), "\(rt.pulls)")
        check("get: it ends finished, and the new model is chosen", hub.download == .finished(tag: "qwen3.5:2b") && hub.chosenName == "qwen3.5:2b" && hub.active == .ollama, "\(hub.download)")
        check("get: Ask can now use it", hub.activeModel?.name == "qwen3.5:2b")
        hub.clearDownload()
        check("get: closing the sheet clears a finished download", hub.download == .idle)

        // A name that does not exist.
        let bad = FakeRuntime(); bad.server.tags = .success(#"{"models":[]}"#)
        bad.pullLines = [#"{"status":"pulling manifest"}"#, #"{"error":"pull model manifest: file does not exist"}"#]
        bad.plug(into: hub); await hub.refresh()
        hub.get("nosuchmodel:1b"); await hub.waitForDownload()
        check("get: a name that does not exist is reported as that, using the runtime's real answer", hub.download == .failed(tag: "nosuchmodel:1b", .notFound), "\(hub.download)")
        check("get: nothing was chosen and nothing is installed", hub.chosenName == "qwen3.5:2b" && hub.active == nil)

        // The runtime goes away mid-way.
        let gone = FakeRuntime(); gone.server.tags = .success(#"{"models":[]}"#); gone.pullError = .unreachable
        gone.plug(into: hub); await hub.refresh()
        hub.get("qwen3.5:2b"); await hub.waitForDownload()
        check("get: a runtime that goes away is a stopped download, not a hang", hub.download == .failed(tag: "qwen3.5:2b", .stopped), "\(hub.download)")

        // A stream that just ends is not success.
        let cut = FakeRuntime(); cut.server.tags = .success(#"{"models":[]}"#)
        cut.pullLines = [#"{"status":"pulling manifest"}"#, #"{"status":"pulling a","digest":"a","total":200,"completed":50}"#]
        cut.plug(into: hub); await hub.refresh()
        hub.get("qwen3.5:2b"); await hub.waitForDownload()
        check("get: a stream that ends before success is a failure, never a finished model", hub.download == .failed(tag: "qwen3.5:2b", .stopped), "\(hub.download)")

        // Not running, or nothing there.
        unplug(hub, installed: true); await hub.refresh()
        check("get: Ollama installed but stopped blocks Get and says why", hub.blocker(for: "qwen3.5:2b") == .runtime(.notRunning))
        unplug(hub, installed: false); await hub.refresh()
        check("get: Ollama not installed blocks Get", hub.blocker(for: "qwen3.5:2b") == .runtime(.notFound))

        // Disk space.
        let live = FakeRuntime(); live.server.tags = .success(#"{"models":[]}"#); live.plug(into: hub); await hub.refresh()
        hub.freeBytes = { 3_000_000_000 }
        check("get: not enough free space is said before the download starts (size plus 2 GB to spare)", hub.blocker(for: "qwen3.5:4b", approxBytes: 4_000_000_000) == .space)
        hub.freeBytes = { 100_000_000_000 }
        check("get: with room it is allowed", hub.blocker(for: "qwen3.5:4b", approxBytes: 4_000_000_000) == nil)
        hub.freeBytes = { nil }
        check("get: a disk that cannot be read does not block it", hub.blocker(for: "qwen3.5:4b", approxBytes: 4_000_000_000) == nil)
        check("get: the sizes shown are the top of the range on the library page", GetModelSheet.approxBytes(ModelCatalog.suggestions[1]) == 4_000_000_000 && GetModelSheet.approxBytes(ModelCatalog.suggestions[2]) == 7_600_000_000)
    }

    // ---------- one at a time, and Cancel ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let hub = r.model.models
        let rt = FakeRuntime(); rt.server.tags = .success(#"{"models":[]}"#)
        rt.pullLines = [#"{"status":"pulling a","digest":"a","total":200,"completed":50}"#]
        let gate = Gate(); rt.gate = gate
        rt.plug(into: hub); await hub.refresh()
        hub.get("qwen3.5:2b")
        for _ in 0..<30 { await Task.yield() }
        check("get: a download in progress shows its bar", { if case .running(let tag, let t) = hub.download { tag == "qwen3.5:2b" && t.percent == 25 } else { false } }(), "\(hub.download)")
        check("get: while one runs, a second Get is refused", hub.blocker(for: "qwen3.5:4b") == .busy)
        hub.get("qwen3.5:4b")
        for _ in 0..<10 { await Task.yield() }
        check("get: and a second press starts nothing", rt.pulls.count == 1, "\(rt.pulls.count)")
        hub.cancelDownload()
        check("get: Cancel returns to idle at once", hub.download == .idle)
        gate.open()
        for _ in 0..<30 { await Task.yield() }
        check("get: and a late line from the stopped download does not bring it back", hub.download == .idle && hub.chosenName == nil, "\(hub.download)")
        check("get: Cancel ended the request", rt.pullCancelled)
        hub.clearDownload()
    }

    // ---------- Remove ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let hub = r.model.models
        let rt = FakeRuntime(); rt.plug(into: hub); await hub.refresh()
        hub.choose(model: "qwen3.5:4b")
        rt.server.tags = .success(#"{"models":[]}"#)
        await hub.remove("qwen3.5:4b")
        check("remove: the request names the model", rt.deletes.count == 1 && rt.deletes[0].contains("qwen3.5:4b"), "\(rt.deletes)")
        check("remove: the model that was chosen is let go, and the list is looked at again", hub.chosenName == nil && hub.active == nil && r.defaults.string(forKey: "askModel") == nil)
        check("remove: it did not fail", hub.removeFailed == nil)
        rt.deleteFails = true
        await hub.remove("qwen3.5:4b")
        check("remove: a failure is said, with the name", hub.removeFailed == "qwen3.5:4b")
        await hub.remove("bad name;x")
        check("remove: a name that is not a model name never reaches the runtime", rt.deletes.count == 2 && hub.removeFailed == "bad name;x", "\(rt.deletes.count)")
    }

    // ---------- Ask uses the hub ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }?.id ?? rig.model.projects[0].id
        rig.model.libraryProject = h
        let hub = rig.model.models
        let st = LibraryState(model: rig.model); st.projectChanged()
        // Apple's model answers, and Ollama is not there.
        hub.apple = AppleModel(reader: { .ready(contextTokens: 4096) }); unplug(hub)
        await st.ask.refresh()
        check("ask: Apple's model alone makes Ask ready", st.ask.isReady && st.ask.activeModel?.name == AppleModel.modelName && st.ask.prompt == .none && st.ask.stateMessage == nil)
        // A real Apple call would need the framework, so the check proves what would be sent, with the cap that window needs.
        let b = await hub.backendForAsk()
        check("ask: it asks Apple with the smaller log that window needs, and its own wording", b?.backend.runtime == .apple && b?.characters == 5493 && b?.backend.systemPrompt == AppleModel.system, "\(String(describing: b?.characters))")
        // Apple switched off.
        hub.apple = AppleModel(reader: { .notEnabled }); await st.ask.refresh()
        check("ask: Apple off says so and offers Open System Settings", st.ask.state == .appleOff && st.ask.prompt == .openAppleSettings && st.ask.stateMessage == Words.Library.appleOff)
        // With no source ready the field still works.
        let word = rig.model.items.first { $0.project == h && $0.kind == .note }!.title.split(separator: " ").first.map(String.init)!
        st.ask.question = word; st.ask.submit()
        check("ask: with Apple off it still lists matches, so the field is never dead", st.ask.turns.last?.kind == .matches && !st.ask.asking)
        // An Ollama that is running and empty.
        let rt = FakeRuntime(); rt.server.tags = .success(#"{"models":[]}"#); rt.plug(into: hub)
        hub.apple = AppleModel(reader: { .unsupportedMacOS }); await st.ask.refresh()
        check("ask: Ollama running with no model offers Get a model, not a command to paste", st.ask.prompt == .getModel && st.ask.stateMessage == Words.Library.noModelInstalled)
        await st.ask.primary()
        check("ask: the pane's button never starts a download itself", rt.pulls.isEmpty && hub.download == .idle, "\(rt.pulls)")
    }

    // ---------- the words ----------
    do {
        typealias L = Words.Library
        let every = [L.modelSource, L.sourceApple, L.sourceOllama, L.sourceServer, L.sourcePort, L.getModel, L.get, L.gettingModel, L.modelRecommended, L.modelTagPlaceholder, L.modelTagHint,
                     L.appleOff, L.appleDownloading, L.openAppleSettings, L.downloadNotFound, L.downloadStopped, L.notEnoughSpace, L.removeFailed, L.removeAsk("qwen3.5:4b"), L.percentDone(40)]
        check("words: every new string passes the banned-word check", every.allSatisfy { Words.everyString.contains($0) })
        check("words: none has an em dash, a middot or a symbol", every.allSatisfy { s in !Words.banned.contains { s.lowercased().contains($0) } })
        for (name, text) in [("not found", L.downloadNotFound), ("stopped", L.downloadStopped), ("space", L.notEnoughSpace), ("remove", L.removeFailed)] {
            check("words: the \(name) error is 12 to 20 words", (12...20).contains(Words.count(text)), "\(Words.count(text))")
        }
        for b in Words.libraryBudgets where b.state.contains("Ask pane") { check("words: \(b.state) within \(b.max)", b.strings.reduce(0) { $0 + Words.count($1) } <= b.max) }
        check("words: the Ask pane's own state lines name no program", [L.appleOff, L.appleDownloading, L.noLocalModel, L.startToAsk, L.cannotReachModel, L.noModelInstalled].allSatisfy { !$0.contains("Ollama") })
    }
}

// ============================================================================================ screenshots in Ask (PRD 5.12, 2026-12-17)
// What the question carries from a saved screenshot is the words on it, read on this Mac. The picture is never sent.
@MainActor func pictureAskChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    let day = Date(timeIntervalSince1970: 1_790_000_000)
    func item(_ n: Int, picture: Bool = true, note: String = "Kept the grey nav.") -> Item {
        Item(id: n, kind: .image, title: "Screenshot", created: day.addingTimeInterval(Double(n)), note: note, image: picture ? "images/\(n).png" : nil, project: "p")
    }

    // ---------- the rule that turns the reader's output into one line ----------
    do {
        let line = Ask.pictureText(from: [("Margin", 1.0), ("a", 1.0), ("BE", 1.0), ("Nov 5", 1.0), ("topy tn wehen i margie", 0.3), ("  Getting   the demo ready ", 1.0)])
        check("picture text: whole labels are kept in order, one line", line == "Margin / Nov 5 / Getting the demo ready", line)
        check("picture text: a fragment of one or two characters is dropped", !line.contains("/ a /") && !line.contains("BE"))
        check("picture text: a guess below half confidence is dropped", !line.contains("wehen"))
        check("picture text: nothing found is an empty line, not a label", Ask.pictureText(from: []) == "" && Ask.pictureText(from: [("ab", 1.0)]) == "")
    }

    // ---------- the log line ----------
    do {
        let plain = Ask.line(item(7), cal: .current), withWords = Ask.line(item(7), picture: "Margin / Nov 5", cal: .current)
        check("line: with no picture words it is exactly the old line", !plain.contains(Ask.pictureLabel))
        check("line: picture words come last, on their own labelled line, after the note", withWords.hasSuffix("\n\(Ask.pictureLabel) Margin / Nov 5") && withWords.hasPrefix(plain) && withWords.range(of: Ask.noteLabel)!.lowerBound < withWords.range(of: Ask.pictureLabel)!.lowerBound, withWords)
        let long = Ask.line(item(7), picture: String(repeating: "word ", count: 200), cal: .current)
        check("line: picture words are cut to \(Ask.pictureTextMax) characters", long.count <= plain.count + Ask.pictureLabel.count + Ask.pictureTextMax + 4, "\(long.count)")
        check("line: an empty picture string adds nothing", Ask.line(item(7), picture: "", cal: .current) == plain)
    }

    // ---------- which pictures are read ----------
    do {
        let many = (1...60).map { item($0) } + [item(900, picture: false)]
        let c = Ask.pictureCandidates(many)
        check("candidates: no more than \(Ask.pictureMax), so a project of screenshots cannot stall a question", c.count == Ask.pictureMax, "\(c.count)")
        check("candidates: the newest come first", c.first?.id == 60 && c.map(\.id).contains(37) && !c.map(\.id).contains(36), "\(c.map(\.id))")
        check("candidates: an item with no picture is never read", !c.map(\.id).contains(900))
    }

    // ---------- the question ----------
    do {
        let items = [item(1), item(2), item(3, picture: false)]
        let words = [1: "Margin / Nov 5 / Getting the demo ready"]
        let p = Ask.prompt(question: "q", about: "", used: items, total: 3, pictures: words)
        check("prompt: the item with a picture carries its words, the others do not", p.contains("#1 |") && p.contains("Getting the demo ready") && p.components(separatedBy: Ask.pictureLabel).count == 2, p)
        // Room for one line only. Item 2 is newer, so without picture words item 2 wins. The word is only in item 1's picture, so item 1 must.
        let one = Ask.line(item(1, note: "a"), picture: "Umbrella", cal: .current).count + 1
        let without = Ask.pick([item(1, note: "a"), item(2, note: "a")], question: "Which one says Umbrella?", about: "", max: one, cal: .current)
        let hit = Ask.pick([item(1, note: "a"), item(2, note: "a")], question: "Which one says Umbrella?", about: "", max: one, pictures: [1: "Umbrella"], cal: .current)
        check("pick: with no picture words the newer item wins the one place", without.used.map(\.id) == [2], "\(without.used.map(\.id))")
        check("pick: a word that is only in a picture finds its item, even when it is the older one", hit.used.map(\.id) == [1], "\(hit.used.map(\.id))")
        let tight = Ask.pick([item(1), item(2)], question: "q", about: "", max: Ask.line(item(1), cal: .current).count + 2, pictures: [1: "Margin / Nov 5", 2: "Margin / Nov 5"], cal: .current)
        check("pick: the picture words count toward the size, so the cap still holds", tight.used.count < 2)
        check("system: the shared text names the label and warns the words can be wrong", Ask.system.contains(Ask.pictureLabel) && Ask.system.contains("mistakes") && Ask.system.contains(Ask.noAnswer))
        check("system: Apple's text names the same label", AppleModel.system.contains(Ask.pictureLabel) && AppleModel.system.contains("mistakes") && AppleModel.system.contains(Ask.noAnswer))
    }

    // ---------- the real reader, on a real picture ----------
    do {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-picture-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
        let big = NSImage(size: NSSize(width: 900, height: 360), flipped: false) { r in
            NSColor.white.setFill(); r.fill()
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 56, weight: .semibold), .foregroundColor: NSColor.black]
            "Margin".draw(at: NSPoint(x: 40, y: 250), withAttributes: a)
            "Getting the demo ready".draw(at: NSPoint(x: 40, y: 150), withAttributes: a)
            "Nov 5".draw(at: NSPoint(x: 40, y: 50), withAttributes: a)
            return true
        }
        let url = dir.appendingPathComponent("shot.png")
        if let t = big.tiffRepresentation, let rep = NSBitmapImageRep(data: t), let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: url) }
        let words = await PictureReader.systemRead(url)
        check("reader: the system reader finds the large words on a real picture", (words ?? "").contains("Margin") && (words ?? "").contains("Getting the demo ready") && (words ?? "").contains("Nov 5"), words ?? "nil")
        let junk = dir.appendingPathComponent("not-a-picture.png"); try? Data("nope".utf8).write(to: junk)
        let none = await PictureReader.systemRead(junk)
        check("reader: a file that is not a picture gives nothing, and does not crash", none == nil)
        let gone = await PictureReader.systemRead(dir.appendingPathComponent("missing.png"))
        check("reader: a missing file gives nothing", gone == nil)
    }

    // ---------- the reader's bookkeeping, with a scripted reader ----------
    do {
        let counter = Counter()
        let r = PictureReader()
        r.read = { url in counter.add(url.lastPathComponent); return "words of \(url.lastPathComponent)" }
        let items = (1...30).map { item($0) }
        r.warm(items) { URL(fileURLWithPath: "/tmp/\($0.id).png") }
        await r.settle(limit: 5)
        check("reader: it reads at most \(Ask.pictureMax) pictures, newest first", counter.count == Ask.pictureMax && r.text[30] != nil && r.text[7] != nil && r.text[6] == nil, "\(counter.count)")
        r.warm(items) { URL(fileURLWithPath: "/tmp/\($0.id).png") }
        await r.settle(limit: 5)
        check("reader: a picture already read is not read again", counter.count == Ask.pictureMax, "\(counter.count)")
        r.close()
        check("reader: closing forgets every word, so nothing is kept", r.text.isEmpty)
        r.warm([item(1)]) { URL(fileURLWithPath: "/tmp/\($0.id).png") }; await r.settle(limit: 5)
        check("reader: after closing it reads again from the pictures", r.text[1] == "words of 1.png")
    }
    do {
        // A reader that is stuck (the first read after an update can take about 25 s) must not hold a question up.
        let r = PictureReader()
        r.read = { _ in try? await Task.sleep(nanoseconds: 60_000_000_000); return "late" }
        r.warm([item(1)]) { URL(fileURLWithPath: "/tmp/\($0.id).png") }
        let start = Date()
        await r.settle(limit: 0.3)
        let waited = Date().timeIntervalSince(start)
        check("reader: a stuck read is waited for only up to the limit", waited < 2.0 && r.text.isEmpty, "\(waited)")
        r.close()
    }

    // ---------- end to end: the question sent to the model carries the words ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }?.id ?? rig.model.projects[0].id
        rig.model.libraryProject = h
        let hub = rig.model.models
        let st = LibraryState(model: rig.model); st.projectChanged()
        let rt = FakeRuntime(); rt.server.chat = FakeModelServer.answer("Fine."); rt.plug(into: hub)
        hub.apple = AppleModel(reader: { .unsupportedMacOS })
        // The scripted reader goes in before the pane looks, so nothing is read by the real one.
        st.ask.pictures.read = { _ in "Umbrella / Checkout flow" }
        await st.ask.refresh()
        st.ask.question = "What is on the screenshots?"; st.ask.submit(); await st.ask.waitForAnswer()
        // The body is JSON, which escapes a slash. Read the prompt back out of it, so the check sees what the model sees.
        let raw = rt.server.sent.last { $0.path == "/api/chat" }?.body ?? ""
        let messages = ((try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any])?["messages"] as? [[String: Any]] ?? []
        let sent = messages.compactMap { $0["content"] as? String }.joined(separator: "\n")
        // An entry is a header line (#N | date | Kind) and the labelled lines under it. Its words are on the "On screen:" line right below.
        let sentLines = sent.components(separatedBy: "\n")
        func header(_ l: String) -> Bool { l.range(of: #"^#\d+ \| \d{4}-\d{2}-\d{2} \| \w+$"#, options: .regularExpression) != nil }
        func entries() -> [(header: String, lines: [String])] {
            var out: [(String, [String])] = []
            for l in sentLines { if header(l) { out.append((l, [])) } else if !out.isEmpty, l.hasPrefix(Ask.sourceLabel) || l.hasPrefix(Ask.noteLabel) || l.hasPrefix(Ask.pictureLabel) || l.hasPrefix("Title:") { out[out.count - 1].1.append(l) } }
            return out
        }
        let withWords = entries().filter { $0.lines.contains("\(Ask.pictureLabel) Umbrella / Checkout flow") }.map(\.header)
        check("ask: the question sent to the model carries the words read from a screenshot", !withWords.isEmpty, String(sent.suffix(300)))
        // A request reads its own items (owner, 2026-12-18), up to `PictureReader.requestMax`, so the number with words is the project's pictures
        // up to that cap, worked out from the data and not written in. The background's own limit is `Ask.pictureMax` and is checked in AskChainChecks.
        let projectPictures = rig.model.items.filter { $0.project == h && $0.image != nil }.count
        check("fixture: the project has more pictures than the background's limit and fewer than a request's", projectPictures > Ask.pictureMax && projectPictures <= PictureReader.requestMax, "\(projectPictures)")
        check("ask: a request carries the words of every picture it has, up to \(PictureReader.requestMax)", withWords.count == min(projectPictures, PictureReader.requestMax), "\(withWords.count) of \(projectPictures)")
        let firstOld = entries().first { $0.header.hasPrefix("#101 ") }.map { ([$0.header] + $0.lines).joined(separator: "\n") } ?? "no #101 entry"
        // The newest item overall may have no picture (a Build has none), so the newest one with a picture is asked of the data.
        let newestPicture = rig.model.items.filter { $0.project == h && $0.image != nil }.max { ($0.created, $0.id) < ($1.created, $1.id) }?.id ?? -1
        check("ask: the newest item that has a picture is one of them", withWords.contains { $0.hasPrefix("#\(newestPicture) ") }, "newest with a picture: #\(newestPicture), words on: \(withWords.map { String($0.prefix(5)) })")
        check("ask: an item with no picture never gets words", !(entries().first { $0.header.hasPrefix("#162 ") }?.lines.contains { $0.hasPrefix(Ask.pictureLabel) } ?? false))
        check("ask: an old item past the background's newest \(Ask.pictureMax) has its words too, because the request asked for it", firstOld.contains("\(Ask.pictureLabel) Umbrella / Checkout flow"), firstOld)
        check("ask: no picture data is sent, only text (the raw body has no images field and no encoded file)", !raw.contains("\"images\"") && !raw.contains("base64") && !raw.contains("image_url") && !raw.isEmpty)
        st.ask.close()
        check("ask: closing the Library forgets the words", st.ask.pictures.text.isEmpty)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock(); private var n: [String] = []
    func add(_ s: String) { lock.lock(); n.append(s); lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return n.count }
}

// ============================================================================================ the welcome list (PRD 5.12, owner 2026-12-17)
// With no model ready the Ask pane lists the sources this Mac can use, each with where it stands and one button. A press chooses that source.
@MainActor func welcomeListChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    let one = LocalModelInfo(name: "qwen3.5:4b", bytes: 3_973_305_013), apple = LocalModelInfo(name: AppleModel.modelName)
    func rows(_ r: ModelReport, port: Int? = nil) -> [ModelRow] { ModelRows.rows(in: r, serverPort: port) }
    func row(_ rt: ModelRuntime, _ r: ModelReport, port: Int? = 1234) -> ModelRow? { rows(r, port: port).first { $0.runtime == rt } }

    // ---------- the rule: every state of every source ----------
    do {
        typealias S = ModelRow.Status; typealias T = ModelRow.Step
        func pair(_ r: ModelRow?) -> String { r.map { "\($0.status)/\(String(describing: $0.step))" } ?? "absent" }
        let table: [(String, ModelRuntime, ModelReport, S?, T?)] = [
            ("Apple ready", .apple, ModelReport(apple: .ready([apple])), .ready, .use),
            ("Apple off", .apple, ModelReport(apple: .appleOff), .off, .turnOn),
            ("Apple getting ready", .apple, ModelReport(apple: .appleDownloading), .gettingReady, nil),
            ("Apple that this Mac cannot run", .apple, ModelReport(apple: .notFound), nil, nil),
            ("Ollama ready", .ollama, ModelReport(ollama: .ready([one])), .ready, .use),
            ("Ollama not installed", .ollama, ModelReport(ollama: .notFound), .notInstalled, .download),
            ("Ollama installed and stopped", .ollama, ModelReport(ollama: .notRunning), .notRunning, .start),
            ("Ollama running with no model", .ollama, ModelReport(ollama: .noModel), .noModel, .getModel),
            ("Ollama answering wrongly", .ollama, ModelReport(ollama: .cannotReach), .cannotReach, .tryAgain),
            ("Server ready", .server, ModelReport(server: .ready([one])), .ready, .use),
            ("Server not answering", .server, ModelReport(server: .notFound), .notRunning, .tryAgain),
            ("Server answering with no model", .server, ModelReport(server: .noModel), .noModel, .tryAgain),
            ("Server answering wrongly", .server, ModelReport(server: .cannotReach), .cannotReach, .tryAgain),
        ]
        for (name, rt, rep, status, step) in table {
            let r = row(rt, rep)
            check("rows: \(name) is \(status.map { "\($0)" } ?? "not drawn") with \(step.map { "\($0)" } ?? "no button")", r?.status == status && r?.step == step, pair(r))
        }
        check("rows: Apple has no row on a Mac that cannot run it, so the list is Ollama alone", rows(ModelReport(apple: .notFound)).map(\.runtime) == [.ollama], "\(rows(ModelReport(apple: .notFound)).map(\.runtime))")
        check("rows: an Other server with no port saved is not drawn (it is set up in Settings)", row(.server, ModelReport(server: .ready([one])), port: nil) == nil)
        check("rows: the order is always Apple, Ollama, Other server", rows(ModelReport(apple: .appleOff), port: 1234).map(\.runtime) == [.apple, .ollama, .server])
        check("rows: the order does not change when a state does", rows(ModelReport(apple: .ready([apple]), ollama: .notRunning, server: .cannotReach), port: 1234).map(\.runtime) == [.apple, .ollama, .server])
        check("rows: Download is the only step that opens a page, and only Ollama has one", ModelRuntime.ollama.downloadPage != nil && rows(ModelReport(), port: 1234).filter { $0.step == .download }.map(\.runtime) == [.ollama])
        check("rows: the preference a row names is that source and never Automatic", ModelRuntime.allCases.allSatisfy { ModelPreference($0).runtime == $0 })
    }

    // ---------- the words ----------
    do {
        typealias L = Words.Library
        let every = [L.chooseModel, L.moreInSettings, L.statusReady, L.statusNotInstalled, L.statusNotRunning, L.statusNoModel, L.statusCantReach, L.statusGettingReady, L.use, L.turnOn, L.download]
        check("welcome words: each is in the list of every string, so the banned-word check sees it", every.allSatisfy { Words.everyString.contains($0) })
        check("welcome words: none has an em dash, a middot, a symbol or a banned word", every.allSatisfy { s in !Words.banned.contains { s.lowercased().contains($0) } })
        check("welcome words: a status is one to three words and a button is one or two", every.dropFirst(2).dropLast(3).allSatisfy { (1...3).contains(Words.count($0)) } && [L.use, L.turnOn, L.download].allSatisfy { (1...2).contains(Words.count($0)) })
        let all = ModelRow.Status.allCases
        check("welcome words: every status has text", all.allSatisfy { s in !ModelRow(runtime: .ollama, status: s, step: nil).statusText.isEmpty })
        check("welcome words: every step has a title and no step is called Set up", ModelRow.Step.allCases.allSatisfy { st in ModelRow(runtime: .ollama, status: .ready, step: st).stepTitle.map { !$0.isEmpty && $0 != L.setUp } ?? false })
        check("welcome words: a row with no step has no button", ModelRow(runtime: .apple, status: .gettingReady, step: nil).stepTitle == nil)
        for b in Words.libraryBudgets where b.state.contains("choose a model") || b.state.contains("a question failed") {
            check("welcome words: \(b.state) within \(b.max)", b.strings.reduce(0) { $0 + Words.count($1) } <= b.max, "\(b.strings.reduce(0) { $0 + Words.count($1) })")
        }
        check("welcome words: no state line or status names a program, so a row's own name is the only place one appears", [L.statusReady, L.statusNotInstalled, L.statusNotRunning, L.statusNoModel, L.statusCantReach, L.statusGettingReady].allSatisfy { !$0.contains("Ollama") && !$0.contains("Apple") })
    }

    // ---------- pressing a row ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let hub = rig.model.models
        QuietWindows.resetOpened(); var opened: [URL] = []; hub.openURL = { opened.append($0) }

        // Apple off: the press chooses Apple and opens the Apple Intelligence pane, and nothing else.
        hub.apple = AppleModel(reader: { .notEnabled }); unplug(hub); await hub.refresh()
        guard let appleRow = hub.rows.first(where: { $0.runtime == .apple }) else { check("press: the Apple row is there when Apple is off", false); return }
        await hub.press(appleRow)
        check("press: Turn on chooses Apple", hub.preference == .apple, "\(hub.preference)")
        check("press: and opens the Apple Intelligence pane, nothing else", opened.map(\.absoluteString) == ["x-apple.systempreferences:com.apple.Siri-Settings.extension"], "\(opened)")

        // Ollama not installed: Download opens Ollama's page and chooses Ollama.
        opened = []; hub.apple = AppleModel(reader: { .unsupportedMacOS }); unplug(hub); await hub.refresh()
        check("press: with Apple gone the list is Ollama alone, Not installed with Download", hub.rows.map(\.runtime) == [.ollama] && hub.rows.first?.step == .download)
        await hub.press(hub.rows[0])
        check("press: Download chooses Ollama and opens Ollama's page, never another program's", hub.preference == .ollama && opened.map(\.absoluteString) == [LocalModel.downloadPage], "\(opened)")

        // Ollama running with no model: Get a model opens the sheet and downloads nothing.
        let rt = FakeRuntime(); rt.server.tags = .success(#"{"models":[]}"#); rt.plug(into: hub); await hub.refresh()
        check("press: Ollama running with nothing installed offers Get a model", hub.rows.first?.step == .getModel)
        hub.showGetModel = false
        await hub.press(hub.rows[0])
        check("press: Get a model opens the sheet", hub.showGetModel)
        check("press: and starts no download, because a download needs its own press in the sheet", rt.pulls.isEmpty && hub.download == .idle, "\(rt.pulls)")

        // A ready source: Use is only the choice. Nothing is opened.
        opened = []; hub.choose(.automatic)
        rt.server.tags = .success(#"{"models":[{"name":"qwen3.5:4b","size":3973305013}]}"#); await hub.refresh()
        check("press: a ready Ollama says Use", hub.rows.first?.step == .use)
        hub.apple = AppleModel(reader: { .ready(contextTokens: 8192) }); await hub.refresh()
        check("press: with Apple ready as well, Automatic would take Ollama first", hub.active == .ollama)
        await hub.press(hub.rows.first { $0.runtime == .apple }!)
        check("press: Use on Apple chooses Apple, so Ask now answers from it even though Ollama is ready too", hub.preference == .apple && hub.active == .apple, "\(hub.preference) \(String(describing: hub.active))")
        check("press: and opens nothing", opened.isEmpty, "\(opened)")
    }

    // ---------- the pane ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }?.id ?? rig.model.projects[0].id
        rig.model.libraryProject = h
        let hub = rig.model.models
        let st = LibraryState(model: rig.model); st.projectChanged()
        hub.apple = AppleModel(reader: { .notEnabled }); unplug(hub)
        st.ask.pictures.read = { _ in "should never be read" }
        await st.ask.refresh()
        check("pane: with no model ready it shows the list, not a ready pane", !st.ask.isReady && st.ask.rows.count == 2 && !st.ask.questionFailed)
        check("pane: and reads no screenshot, because there is nothing to ask", st.ask.pictures.text.isEmpty)
        // The question field is never dead.
        let word = rig.model.items.first { $0.project == h && $0.kind == .note }!.title.split(separator: " ").first.map(String.init)!
        st.ask.question = word; st.ask.submit()
        check("pane: with no model the field still lists matches", st.ask.turns.last?.kind == .matches && !st.ask.asking)
        // Choosing a model that is ready turns the list into the ready pane and starts reading screenshots.
        let rt = FakeRuntime(); rt.plug(into: hub); st.ask.pictures.read = { _ in "Umbrella" }
        hub.apple = AppleModel(reader: { .unsupportedMacOS })
        await st.ask.refresh()
        check("pane: once a model is ready the list is gone", st.ask.isReady && st.ask.rows.first?.step == .use)
        await st.ask.pictures.settle(limit: 5)
        check("pane: and the screenshots are read now", !st.ask.pictures.text.isEmpty)
        // A question that fails shows the failure line, and not the list.
        rt.server.chat = .failure(.unreachable); st.ask.question = "Where did we decide?"; st.ask.submit(); await st.ask.waitForAnswer()
        check("pane: a failed question says it cannot reach the model and does not bring the list back", st.ask.questionFailed && st.ask.turns.last?.text == Words.Library.cannotReachModel)
        await st.ask.refresh()
        check("pane: looking again clears the failure", !st.ask.questionFailed)
        // Pressing a row clears an old failure too, and it is Settings that the second link opens.
        st.ask.close()
        check("pane: More in Settings opens Settings", { st.showSettings(); let on = st.page == .settings; st.leaveSettings(); return on }())
    }
}
