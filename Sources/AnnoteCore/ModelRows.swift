import Foundation

// The Ask pane's welcome list (PRD 5.12, owner 2026-12-17): with no model chosen and ready, the pane lists the sources this Mac can use,
// each with where it stands and the one step that moves it forward. Pure, so AnnoteChecks proves every state without a window.
//
// A row is only drawn for a source that can work here. Apple's model is absent on macOS 14 and 15 and on a Mac that cannot run it, and
// an Other server is absent until the person has set a port in Settings (it is set up there, not in the pane). Ollama is always listed,
// because "Not installed" with a Download button is the way in for a person who has nothing.

public struct ModelRow: Equatable, Sendable, Identifiable {
    public enum Status: Equatable, Sendable, CaseIterable { case ready, off, notInstalled, notRunning, noModel, cannotReach, gettingReady }
    /// The one button of a row. Each one chooses the row's source first (owner, 2026-12-17), then does its step.
    public enum Step: Equatable, Sendable, CaseIterable { case use, turnOn, download, start, getModel, tryAgain }

    public let runtime: ModelRuntime
    public let status: Status
    /// nil when there is nothing for the person to press (Apple is still getting ready).
    public let step: Step?
    public var id: ModelRuntime { runtime }

    public init(runtime: ModelRuntime, status: Status, step: Step?) { self.runtime = runtime; self.status = status; self.step = step }
}

public enum ModelRows {
    /// The rows to draw, always in the same order (Apple, Ollama, Other server) so a row never moves under the pointer when its state changes.
    /// `serverPort` is the port saved in Settings, or nil.
    public static func rows(in report: ModelReport, serverPort: Int?) -> [ModelRow] {
        var out: [ModelRow] = []
        if let r = apple(report.apple) { out.append(r) }
        out.append(ollama(report.ollama))
        if serverPort != nil { out.append(server(report.server)) }
        return out
    }

    /// Nil when this Mac cannot run it, so the row is not drawn at all.
    private static func apple(_ s: LocalModelState) -> ModelRow? {
        switch s {
        case .notFound: nil
        case .ready: ModelRow(runtime: .apple, status: .ready, step: .use)
        case .appleOff: ModelRow(runtime: .apple, status: .off, step: .turnOn)
        case .appleDownloading: ModelRow(runtime: .apple, status: .gettingReady, step: nil)
        case .notRunning, .noModel, .cannotReach: ModelRow(runtime: .apple, status: .cannotReach, step: .tryAgain)
        }
    }

    private static func ollama(_ s: LocalModelState) -> ModelRow {
        switch s {
        case .ready: ModelRow(runtime: .ollama, status: .ready, step: .use)
        case .notFound: ModelRow(runtime: .ollama, status: .notInstalled, step: .download)
        case .notRunning: ModelRow(runtime: .ollama, status: .notRunning, step: .start)
        case .noModel: ModelRow(runtime: .ollama, status: .noModel, step: .getModel)
        case .cannotReach, .appleOff, .appleDownloading: ModelRow(runtime: .ollama, status: .cannotReach, step: .tryAgain)
        }
    }

    /// An Other server has no download and no start: it is a program the person runs. The only step is to look again.
    private static func server(_ s: LocalModelState) -> ModelRow {
        switch s {
        case .ready: ModelRow(runtime: .server, status: .ready, step: .use)
        case .notFound, .notRunning: ModelRow(runtime: .server, status: .notRunning, step: .tryAgain)
        case .noModel: ModelRow(runtime: .server, status: .noModel, step: .tryAgain)
        case .cannotReach, .appleOff, .appleDownloading: ModelRow(runtime: .server, status: .cannotReach, step: .tryAgain)
        }
    }
}

public extension ModelRow {
    /// What a person calls it.
    var name: String {
        switch runtime { case .apple: Words.Library.sourceApple; case .ollama: Words.Library.sourceOllama; case .server: Words.Library.sourceServer }
    }
    var statusText: String {
        switch status {
        case .ready: Words.Library.statusReady
        case .off: Words.off
        case .notInstalled: Words.Library.statusNotInstalled
        case .notRunning: Words.Library.statusNotRunning
        case .noModel: Words.Library.statusNoModel
        case .cannotReach: Words.Library.statusCantReach
        case .gettingReady: Words.Library.statusGettingReady
        }
    }
    var stepTitle: String? {
        switch step {
        case .use: Words.Library.use
        case .turnOn: Words.Library.turnOn
        case .download: Words.Library.download
        case .start: Words.Library.start
        case .getModel: Words.Library.getModel
        case .tryAgain: Words.Library.tryAgain
        case nil: nil
        }
    }
}
