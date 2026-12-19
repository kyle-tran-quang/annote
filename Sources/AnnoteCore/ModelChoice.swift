import Foundation

// Which source Ask uses, as a pure rule. The person's choice wins. With no choice, Automatic takes a source that is ready, and the order
// is the order the person is most likely to have set up on purpose: a model they installed themselves, then a server they pointed at,
// then Apple's own (which needs nothing from them). Nothing is chosen on behalf of a person who chose.

public enum ModelPreference: String, Sendable, CaseIterable, Hashable {
    case automatic, apple, ollama, server
    public var runtime: ModelRuntime? { ModelRuntime(rawValue: rawValue) }
    /// The choice that names one source. Pressing a row's button in the Ask pane makes this choice.
    public init(_ r: ModelRuntime) { self = ModelPreference(rawValue: r.rawValue) ?? .automatic }
}

/// What each source reported the last time it was looked at.
public struct ModelReport: Equatable, Sendable {
    public var apple: LocalModelState
    public var ollama: LocalModelState
    public var server: LocalModelState
    public init(apple: LocalModelState = .notFound, ollama: LocalModelState = .notFound, server: LocalModelState = .notFound) {
        self.apple = apple; self.ollama = ollama; self.server = server
    }
    public func state(_ r: ModelRuntime) -> LocalModelState { switch r { case .apple: apple; case .ollama: ollama; case .server: server } }
    public func isReady(_ r: ModelRuntime) -> Bool { if case .ready = state(r) { true } else { false } }
}

public enum ModelChoice {
    /// The order Automatic tries.
    public static let automaticOrder: [ModelRuntime] = [.ollama, .server, .apple]

    /// The source Ask will use, or nil when none is ready. A person's choice that is not ready gives nil, not another source: it says why
    /// instead of quietly answering from a model they did not pick.
    public static func resolve(_ preference: ModelPreference, in report: ModelReport) -> ModelRuntime? {
        if let r = preference.runtime { return report.isReady(r) ? r : nil }
        return automaticOrder.first { report.isReady($0) }
    }

    /// The state the pane describes. For a chosen source it is that source's. For Automatic it is the best one, so the pane never says
    /// "No local model found" while another source is ready, and says what to do about the most hopeful one when none is.
    public static func shown(_ preference: ModelPreference, in report: ModelReport) -> (runtime: ModelRuntime, state: LocalModelState) {
        if let r = preference.runtime { return (r, report.state(r)) }
        if let r = resolve(.automatic, in: report) { return (r, report.state(r)) }
        // Nothing is ready. Point at the closest to ready, so the one button is the shortest way to a working model.
        // Fewest steps first: start it, wait for it, switch it on, download a model, mend it, install it. A tie keeps `automaticOrder`.
        let closeness: [LocalModelState] = [.notRunning, .appleDownloading, .appleOff, .noModel, .cannotReach, .notFound]
        func rank(_ r: ModelRuntime) -> Int { closeness.firstIndex(of: report.state(r)) ?? closeness.count }
        let best = automaticOrder.enumerated().min { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }?.element ?? .ollama
        return (best, report.state(best))
    }
}
