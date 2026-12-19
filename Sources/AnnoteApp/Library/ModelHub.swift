import Foundation
import Observation
import AnnoteCore

/// The one place that knows which models this Mac has (PRD 5.12). Ask and Settings both read it, so neither holds its own client and
/// neither is tied to one program. It looks at three sources, remembers which one the person chose, and runs a download when asked.
///
/// Library and Settings only, never in the save path. It looks when a pane opens or a button is pressed, never in the background.
/// A download is one the person pressed Get on. The runtime does the downloading from its own library, into its own store: Annote keeps
/// no model files (PRD 5.12, decided 2026-12-08) and runs no engine.
@MainActor @Observable
public final class ModelHub {
    // MARK: what each source said

    public private(set) var report = ModelReport()
    /// Which source the person chose. Automatic until they pick one.
    public private(set) var preference: ModelPreference
    /// The model the person chose inside a source, by name. nil means the first one.
    public private(set) var chosenName: String?
    /// The port of a server that is not Ollama. nil until the person types one, and then LM Studio's default is not guessed at.
    public private(set) var serverPort: Int?

    // MARK: a download

    public enum Download: Equatable {
        case idle
        case running(tag: String, tracker: PullTracker)
        case failed(tag: String, DownloadFailure)
        case finished(tag: String)
        public typealias DownloadFailure = ModelCatalog.DownloadFailure
    }
    public private(set) var download: Download = .idle
    /// Whether the Get a model sheet is open. Either the Ask pane or Settings can ask for it, so it lives here.
    public var showGetModel = false
    /// What the last Remove did, so the pane can say it did not work. Cleared by the next press.
    public private(set) var removeFailed: String?

    // MARK: the world, as closures, so a check can answer for it

    let defaults: UserDefaults
    @ObservationIgnored public var ollama = LocalModel(transport: LocalModel.localTransport(timeout: 4), streamer: LocalModel.localStream(), deleter: LocalModel.localDelete())
    @ObservationIgnored public var apple = AppleModel()
    @ObservationIgnored public var makeServer: (Int) -> any ModelBackend = { OpenAIModel(transport: LocalModel.localTransport(timeout: 4, port: $0)) }
    /// What a question is sent to. A longer wait than a look, because a small model on a busy Mac can take a while.
    @ObservationIgnored public var makeAskServer: (Int) -> any ModelBackend = { OpenAIModel(transport: LocalModel.localTransport(timeout: 90, port: $0)) }
    @ObservationIgnored public var askOllama = LocalModel(transport: LocalModel.localTransport())
    @ObservationIgnored public var ollamaInstalled: () -> Bool = { LocalModel.installPaths.contains { FileManager.default.fileExists(atPath: $0) } }
    @ObservationIgnored public var serverInstalled: () -> Bool = { OpenAIModel.installPaths.contains { FileManager.default.fileExists(atPath: $0) } }
    @ObservationIgnored public var memoryBytes: () -> UInt64 = { ProcessInfo.processInfo.physicalMemory }
    /// Free space on the disk that holds the home folder, in bytes. nil when it cannot be read.
    @ObservationIgnored public var freeBytes: () -> Int64? = {
        (try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }
    @ObservationIgnored public var openURL: (URL) -> Void = { QuietWindows.open($0) }
    @ObservationIgnored public var launchOllama: () -> Void = {
        if let u = LocalModel.installPaths.first(where: { $0.hasSuffix(".app") && FileManager.default.fileExists(atPath: $0) }) { QuietWindows.open(URL(fileURLWithPath: u)) }
    }
    private var pullTask: Task<Void, Never>?

    static let preferenceKey = "askSource", chosenKey = "askModel", portKey = "askServerPort"

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        // A run of the checks must never look at this Mac's real models, ask Apple's, or download anything (the same rule as QuietWindows).
        // It starts with every source absent, and a check swaps in a scripted one. The app itself never sets `QuietWindows.on`.
        if QuietWindows.on {
            let none = LocalModel(transport: { _, _ in throw LocalModelError.unreachable })
            ollama = none; askOllama = none
            apple = AppleModel(reader: { .unsupportedMacOS })
            makeServer = { _ in OpenAIModel(transport: { _, _ in throw LocalModelError.unreachable }) }
            makeAskServer = makeServer
            ollamaInstalled = { false }; serverInstalled = { false }
            freeBytes = { 500_000_000_000 }; memoryBytes = { 16 * 1_073_741_824 }
        }
        preference = ModelPreference(rawValue: defaults.string(forKey: Self.preferenceKey) ?? "") ?? .automatic
        chosenName = defaults.string(forKey: Self.chosenKey)
        let p = defaults.integer(forKey: Self.portKey)
        serverPort = (1024...65535).contains(p) ? p : nil
    }

    // MARK: looking

    /// Looks at all three. Called when the Ask pane or Settings opens, from "Check again", and after a download or a remove.
    /// A look that was cancelled says nothing about a source, so it changes nothing.
    public func refresh() async {
        async let o = ollama.state(installed: ollamaInstalled())
        async let a = apple.state(installed: true)
        let s: LocalModelState
        if let port = serverPort { s = await makeServer(port).state(installed: serverInstalled()) } else { s = .notFound }
        let (ollamaState, appleState) = await (o, a)
        if Task.isCancelled { return }
        report = ModelReport(apple: appleState, ollama: ollamaState, server: s)
    }

    /// The source Ask will use, or nil.
    public var active: ModelRuntime? { ModelChoice.resolve(preference, in: report) }
    /// The source the pane describes, and what it says.
    public var shown: (runtime: ModelRuntime, state: LocalModelState) { ModelChoice.shown(preference, in: report) }

    /// The models of the source in use. Several only for Ollama and a server.
    public var models: [LocalModelInfo] { if let r = active, case .ready(let m) = report.state(r) { m } else { [] } }
    public var activeModel: LocalModelInfo? { LocalModel.pick(chosenName, from: models) }

    // MARK: choosing

    public func choose(_ p: ModelPreference) { preference = p; defaults.set(p.rawValue, forKey: Self.preferenceKey) }
    public func choose(model name: String) { chosenName = name; defaults.set(name, forKey: Self.chosenKey) }
    /// A port the person typed. Returns false, and keeps the old one, if it is not a port.
    @discardableResult public func setServerPort(_ text: String) -> Bool {
        guard let p = OpenAIModel.port(text) else { return false }
        serverPort = p; defaults.set(p, forKey: Self.portKey); return true
    }

    // MARK: asking

    /// The backend a question goes to, and the largest log it may carry. nil when no source is ready.
    public func backendForAsk() async -> (backend: any ModelBackend, model: String, characters: Int)? {
        guard let r = active, let m = activeModel else { return nil }
        let b: any ModelBackend
        switch r {
        case .apple: b = apple
        case .ollama: b = askOllama
        case .server: guard let p = serverPort else { return nil }; b = makeAskServer(p)
        }
        return (b, m.name, await b.contextCharacters())
    }

    // MARK: getting a model (Ollama only: it is the one that can download for us)

    /// The sizes to offer, with the one that suits this Mac first. Memory is read from this Mac. A size that needs more than it has is
    /// still listed, because the person may know better, but it is not the one marked.
    public var suggestions: [ModelSuggestion] { ModelCatalog.suggestions }
    public var recommendedTag: String { ModelCatalog.recommended(memoryBytes: memoryBytes()) }

    /// Whether `tag` can be downloaded now, and if not, why. A model is several GB, so a full disk is said before it starts.
    public enum Block: Equatable { case runtime(LocalModelState), name, busy, space }
    public func blocker(for tag: String, approxBytes: Int64? = nil) -> Block? {
        if ModelCatalog.validTag(tag) == nil { return .name }
        if case .running = download { return .busy }
        if case .ready = report.ollama {} else if report.ollama != .noModel { return .runtime(report.ollama) }
        if let need = approxBytes, let free = freeBytes(), free < need + 2_000_000_000 { return .space }
        return nil
    }

    /// Starts a download. The runtime streams its progress back, and the bar follows it. One at a time. A second press while one runs does nothing.
    public func get(_ tag: String) {
        guard let name = ModelCatalog.validTag(tag), blocker(for: name) == nil else { return }
        download = .running(tag: name, tracker: PullTracker())
        let client = ollama
        pullTask = Task { [weak self] in
            var tracker = PullTracker()
            do {
                for try await e in client.pull(name) {
                    guard let self else { return }
                    if Task.isCancelled { return }
                    switch e {
                    case .failed(let text): self.download = .failed(tag: name, ModelCatalog.failure(text)); return
                    case .done: self.download = .finished(tag: name)
                    default: tracker.apply(e); self.download = .running(tag: name, tracker: tracker)
                    }
                }
                guard let self, !Task.isCancelled else { return }
                // A stream that ended without a word of success is a download that did not finish.
                if case .running = self.download { self.download = .failed(tag: name, .stopped) }
                else { await self.refresh(); self.choose(model: name) }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.download = .failed(tag: name, .stopped)
            }
        }
    }

    /// Stops the download. What was fetched stays with the runtime, and a second Get carries on from there (the runtime's own behaviour,
    /// UNVERIFIED here).
    public func cancelDownload() {
        pullTask?.cancel(); pullTask = nil
        if case .running = download { download = .idle }
    }
    public func clearDownload() { if case .running = download { return }; download = .idle }
    public func waitForDownload() async { await pullTask?.value }

    /// Removes a model from the runtime's store, after the person pressed Remove and said yes. The one that is chosen is let go first.
    public func remove(_ name: String) async {
        removeFailed = nil
        do {
            try await ollama.remove(name)
            if chosenName == name { chosenName = nil; defaults.removeObject(forKey: Self.chosenKey) }
            await refresh()
        } catch { removeFailed = name }
    }

    // MARK: the welcome list (owner, 2026-12-17)

    /// The sources this Mac can use, with where each stands and its one step. Drawn by the Ask pane when no model is ready.
    public var rows: [ModelRow] { ModelRows.rows(in: report, serverPort: serverPort) }

    /// A row's button. It chooses that source first (owner, 2026-12-17: "Yes"), then does the step. A press on Use is only the choice.
    /// Nothing here starts a download: Get a model opens the sheet, and a download still needs its own press there.
    public func press(_ row: ModelRow) async {
        choose(ModelPreference(row.runtime))
        let action: Action
        switch row.step {
        case .use, nil: action = .none
        case .turnOn: action = .openAppleSettings
        case .download: action = .setUp
        case .start: action = .start
        case .getModel: action = .getModel; showGetModel = true
        case .tryAgain: action = .tryAgain
        }
        await perform(action) { _ in }
        await refresh()
    }

    // MARK: the pane's one button

    public enum Action: Equatable { case none, setUp, start, copyCommand, tryAgain, openAppleSettings, getModel }
    /// What the Ask pane's button does for what it shows.
    public var action: Action {
        let s = shown
        switch s.state {
        case .ready: return .none
        // Set up opens a download page. A source with no page (Apple's, or a server the person runs themselves) has nothing to open,
        // so it shows no button. It used to open another program's website for it.
        case .notFound: return s.runtime.downloadPage == nil ? .none : .setUp
        case .notRunning: return .start
        case .noModel: return .getModel
        case .cannotReach: return .tryAgain
        case .appleOff: return .openAppleSettings
        case .appleDownloading: return .tryAgain
        }
    }
    public static let appleIntelligencePane = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")

    /// Runs the button. `getModel` is handled by the caller, which opens the sheet.
    public func perform(_ a: Action, copy: (String) -> Void) async {
        switch a {
        case .setUp:
            if let page = shown.runtime.downloadPage, let u = URL(string: page) { openURL(u) }
        case .start:
            switch shown.runtime { case .ollama: launchOllama(); case .server: break; case .apple: break }
            try? await Task.sleep(nanoseconds: 1_500_000_000); await refresh()
        case .copyCommand: copy(LocalModel.pullCommand())
        case .tryAgain: await refresh()
        case .openAppleSettings: if let u = Self.appleIntelligencePane { openURL(u) }
        case .getModel, .none: break
        }
    }
}
