import Foundation

// Where Ask gets its answers (PRD 5.12). Three sources behind one interface, so nothing in Ask is tied to one program:
//   apple   the model that ships with macOS 26 or later (Apple Intelligence). Nothing to download.
//   ollama  Ollama's own API. The only source that can also download a model for the person.
//   server  any program on this Mac that speaks the OpenAI-style API (LM Studio, llama.cpp, Jan), at a port the person types.
// Every address is this Mac (127.0.0.1). Annote keeps no model files and runs no engine of its own. Pure code: AnnoteChecks runs it
// with fake transports, so no check touches a network or a real model.
//
// VERIFIED 2026-12-17 on this Mac (Ollama 0.40.23): GET /v1/models and POST /v1/chat/completions answer, and a pull of a name that does
// not exist streams {"status":"pulling manifest"} then {"error":"pull model manifest: file does not exist"}.
// UNVERIFIED: the OpenAI-style paths against LM Studio or any other server (none installed here), LM Studio's default port 1234 (from
// memory, the docs page read did not say), and the progress objects of a real download (only the documented shape was parsed).

public enum ModelRuntime: String, Sendable, CaseIterable, Hashable {
    case apple, ollama, server
    /// Where to get the program, for Set up. Apple's model is part of macOS, so there is nothing to get. An Other server is whatever program
    /// the person already runs, so there is no page to send them to: it used to open lmstudio.ai, which named one chat app and told a person
    /// who runs another nothing about how to connect it (owner, 2026-12-17).
    public var downloadPage: String? {
        switch self {
        case .apple: nil
        case .ollama: LocalModel.downloadPage
        case .server: nil
        }
    }
}

public protocol ModelBackend: Sendable {
    var runtime: ModelRuntime { get }
    func state(installed: Bool) async -> LocalModelState
    func chat(model: String, system: String, user: String) async throws -> String
    /// How many characters of notes one question may carry. A small context window needs a small number (PRD 5.12 Limits).
    func contextCharacters() async -> Int
    /// The instructions sent with every question. Each model gets the wording it was tried with.
    var systemPrompt: String { get }
}
public extension ModelBackend { var systemPrompt: String { Ask.system } }

// MARK: - any server on this Mac that speaks the OpenAI-style API

public struct OpenAIModel: ModelBackend {
    /// LM Studio's default. UNVERIFIED, from memory. The person can type another.
    public static let defaultPort = 1234
    public static let installPaths = ["/Applications/LM Studio.app", "/Applications/Jan.app"]

    public let transport: LocalTransport
    public init(transport: @escaping LocalTransport) { self.transport = transport }
    public var runtime: ModelRuntime { .server }

    /// A port someone typed, or nil when it is not one a program can listen on.
    public static func port(_ text: String) -> Int? {
        guard let n = Int(text.trimmingCharacters(in: .whitespaces)), (1024...65535).contains(n) else { return nil }
        return n
    }

    public func state(installed: Bool) async -> LocalModelState {
        do {
            let models = try Self.parseModels(try await transport("/v1/models", nil))
            return models.isEmpty ? .noModel : .ready(models)
        } catch LocalModelError.badAnswer { return .cannotReach }
        catch { return installed ? .notRunning : .notFound }
    }

    public static func parseModels(_ data: Data) throws -> [LocalModelInfo] {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let list = o["data"] as? [[String: Any]] else { throw LocalModelError.badAnswer }
        return list.compactMap { m in (m["id"] as? String).flatMap { $0.isEmpty ? nil : LocalModelInfo(name: $0) } }
    }

    public func chat(model: String, system: String, user: String) async throws -> String {
        // `reasoning_effort: "none"` is the standard way to say "do not think first". VERIFIED 2026-12-17 against Ollama's OpenAI-style
        // port: the same question took 0.56 s with it and 18.4 s without (30 tokens against 1,647). UNVERIFIED on any other server. One that
        // refuses a field it does not know answers with an error, so a refusal is retried once without the field and the question still works.
        do { return try await ask(model: model, system: system, user: user, quick: true) }
        catch LocalModelError.badAnswer { return try await ask(model: model, system: system, user: user, quick: false) }
    }

    private func ask(model: String, system: String, user: String, quick: Bool) async throws -> String {
        var body: [String: Any] = ["model": model, "stream": false, "temperature": 0,
                                   "messages": [["role": "system", "content": system], ["role": "user", "content": user]]]
        if quick { body["reasoning_effort"] = "none" }
        let data = try await transport("/v1/chat/completions", try JSONSerialization.data(withJSONObject: body))
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let c = (o["choices"] as? [[String: Any]])?.first,
              let m = c["message"] as? [String: Any], let text = m["content"] as? String else { throw LocalModelError.badAnswer }
        return Self.withoutThinking(text)
    }

    /// Some models put their reasoning in the answer between think tags. The person asked a question, not for the reasoning.
    public static func withoutThinking(_ text: String) -> String {
        var s = text
        while let open = s.range(of: "<think>") {
            if let close = s.range(of: "</think>", range: open.upperBound..<s.endIndex) { s.removeSubrange(open.lowerBound..<close.upperBound) }
            else { s.removeSubrange(open.lowerBound..<s.endIndex) }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func contextCharacters() async -> Int { Ask.contextMax }
}

// MARK: - downloading, which only Ollama's own API offers

/// One line of a download, as the runtime streams it. The runtime does the downloading from its own library. Annote only asks.
public enum PullEvent: Equatable, Sendable {
    case status(String)
    case progress(digest: String, completed: Int64, total: Int64)
    case done
    case failed(String)

    /// One JSON line. Nil for a line that says nothing (an empty line, or text that is not JSON).
    public static func parse(_ line: Data) -> PullEvent? {
        guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        if let e = o["error"] as? String { return .failed(e) }
        let status = (o["status"] as? String) ?? ""
        if status == "success" { return .done }
        if let total = (o["total"] as? NSNumber)?.int64Value, total > 0 {
            return .progress(digest: (o["digest"] as? String) ?? "", completed: (o["completed"] as? NSNumber)?.int64Value ?? 0, total: total)
        }
        return status.isEmpty ? nil : .status(status)
    }
}

/// Turns the lines of a download into one bar. A model is several files, each with its own total, announced as the runtime reaches them,
/// so the bar adds up what it has been told. VERIFIED 2026-12-17 against a real pull on this Mac (smollm2:135m, 126 lines): the first file is
/// the weights, 270,885,952 bytes, and five more of 68 to 11,357 bytes follow it, so in practice the first file is the whole bar.
///
/// The bar shows the true ratio. A small step back (a late file joining) is held, so it does not twitch. A real step back (a second large
/// file turning up) is shown, because a bar that stays at 50 while half the model is still to come is wrong, not calm.
public struct PullTracker: Equatable, Sendable {
    private struct Layer: Equatable, Sendable { var completed: Int64, total: Int64 }
    private var layers: [String: Layer] = [:]
    public private(set) var fraction = 0.0
    public private(set) var status = ""
    public init() {}
    public var percent: Int { Int((fraction * 100).rounded(.down)) }
    /// The most the bar will hold against: 2 points.
    static let hold = 0.02

    public mutating func apply(_ e: PullEvent) {
        switch e {
        case .status(let s): status = s
        case .progress(let digest, let c, let t):
            layers[digest] = Layer(completed: min(c, t), total: t)
            let total = layers.values.reduce(0) { $0 + $1.total }, done = layers.values.reduce(0) { $0 + $1.completed }
            guard total > 0 else { return }
            let now = min(1, Double(done) / Double(total))
            fraction = now >= fraction || fraction - now > Self.hold ? now : fraction
        case .done: fraction = 1
        case .failed: break
        }
    }
}

public extension LocalModel {
    /// Asks the runtime to download `tag`. The stream ends at `.done` or `.failed`, or throws if the runtime cannot be reached.
    /// Cancelling the task that reads it stops the request. The tag is checked first, so a typed line never reaches the runtime as anything else.
    func pull(_ tag: String) -> AsyncThrowingStream<PullEvent, Error> {
        guard let name = ModelCatalog.validTag(tag), let body = try? JSONSerialization.data(withJSONObject: ["model": name, "stream": true]) else {
            return AsyncThrowingStream { $0.yield(.failed("invalid name")); $0.finish() }
        }
        let lines = stream("/api/pull", body)
        return AsyncThrowingStream { cont in
            let task = Task {
                do {
                    for try await line in lines {
                        guard let e = PullEvent.parse(line) else { continue }
                        cont.yield(e)
                        switch e { case .done, .failed: cont.finish(); return; default: break }
                    }
                    cont.finish()
                } catch { cont.finish(throwing: error) }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }
}

public extension LocalModel {
    /// Removes a downloaded model from the runtime's store. The name is checked first, like a download's.
    func remove(_ tag: String) async throws {
        guard let name = ModelCatalog.validTag(tag), let body = try? JSONSerialization.data(withJSONObject: ["model": name]) else { throw LocalModelError.badAnswer }
        try await deleter("/api/delete", body)
    }
}

// MARK: - what to offer

public struct ModelSuggestion: Equatable, Sendable, Identifiable {
    public var tag: String
    /// "2.7 to 3.1 GB". From the runtime's library page, read 2026-12-17. A range, because the page gives one.
    public var size: String
    /// The Mac memory the PRD table assumed for this size. ASSUMED, not measured.
    public var memoryGB: Int
    public var id: String { tag }
}

public enum ModelCatalog {
    /// Three sizes of one family, so one name covers every Mac (PRD 5.12). Data, not code: the list can change without a release.
    public static let suggestions: [ModelSuggestion] = [
        ModelSuggestion(tag: "qwen3.5:2b", size: "2.7 to 3.1 GB", memoryGB: 8),
        ModelSuggestion(tag: "qwen3.5:4b", size: "3.3 to 4.0 GB", memoryGB: 16),
        ModelSuggestion(tag: "qwen3.5:9b", size: "6.6 to 7.6 GB", memoryGB: 32),
    ]

    /// The largest one that the PRD table says fits this Mac's memory, or the smallest if none does.
    public static func recommended(memoryBytes: UInt64) -> String {
        let gb = Int(memoryBytes / 1_073_741_824)
        return (suggestions.last { gb >= $0.memoryGB } ?? suggestions[0]).tag
    }

    /// A model name as the runtime writes it: `name`, `name:tag`, or `owner/name:tag`, and `hf.co/owner/repo:quant` for a Hugging Face file.
    /// Returns the trimmed name, or nil. Nothing else is ever sent to the runtime.
    public static func validTag(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...120).contains(t.count), t.range(of: #"^[A-Za-z0-9][A-Za-z0-9._\-/]*(:[A-Za-z0-9._\-]+)?$"#, options: .regularExpression) != nil else { return nil }
        return t
    }

    /// The reason a download stopped, in words the person can act on. The runtime's own text is never shown.
    public static func failure(_ runtimeText: String) -> DownloadFailure {
        let s = runtimeText.lowercased()
        return s.contains("does not exist") || s.contains("not found") || s.contains("invalid name") ? .notFound : .stopped
    }
    public enum DownloadFailure: Equatable, Sendable { case notFound, stopped }
}
