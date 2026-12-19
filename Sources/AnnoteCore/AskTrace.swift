import Foundation

// What Ask did for one request, in order (owner, 2026-12-18: "the thinking chain can have some 4-5 simple words. It has to show something").
//
// These are the REAL steps of the code (read the request, read the screenshots, pick the items, ask the model, find what it used), each in
// four or five plain words. They are not the model's own reasoning: Apple's model reports none, and turning a local model's reasoning on cost
// 18.4 s against 0.56 s in the design study. A line holds numbers and the model's name only, never a note, a title or words read from a
// screenshot, so showing the chain shows nothing the person did not already see.
//
// Pure. The clock is passed in (seconds from any steady source), so every case is checked without waiting.

public struct AskStep: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable { case plan, pictures, pick, model, check }
    public enum State: Equatable, Sendable { case running, done, failed }
    public let id: Int
    public let kind: Kind
    public var text: String
    public var state: State
    /// When it began and how long it took, once it ended. Seconds on the caller's clock.
    public var began: Double
    public var seconds: Double?
}

public struct AskTrace: Equatable, Sendable {
    public private(set) var steps: [AskStep] = []
    public let began: Double
    public private(set) var ended: Double?
    private var nextID = 0

    public init(at now: Double) { began = now }

    /// How the request ended, from its steps. A request that was stopped has no chain at all: the line "Stopped." says it.
    public enum Outcome: Equatable, Sendable { case worked, failed }
    public var outcome: Outcome { steps.contains { $0.state == .failed } ? .failed : .worked }
    /// How long it ran. A trace still running reports nothing yet.
    public var seconds: Double { max(0, (ended ?? began) - began) }
    public var running: AskStep? { steps.last { $0.state == .running } }
    public var isEmpty: Bool { steps.isEmpty }

    /// A step that takes time: it shows as running until `done`.
    public mutating func begin(_ kind: AskStep.Kind, _ text: String, at now: Double) {
        steps.append(AskStep(id: nextID, kind: kind, text: text, state: .running, began: now)); nextID += 1
    }
    /// The running step of this kind ends, with new words. If none is running, one is added already done.
    public mutating func done(_ kind: AskStep.Kind, _ text: String, at now: Double) {
        if let i = steps.lastIndex(where: { $0.kind == kind && $0.state == .running }) {
            steps[i].text = text; steps[i].state = .done; steps[i].seconds = max(0, now - steps[i].began)
        } else {
            add(kind, text, at: now)
        }
    }
    /// A step that took no time (the code decided it at once): added already done.
    public mutating func add(_ kind: AskStep.Kind, _ text: String, at now: Double) {
        steps.append(AskStep(id: nextID, kind: kind, text: text, state: .done, began: now, seconds: 0)); nextID += 1
    }
    /// The request is over. Whatever was still running ends here.
    public mutating func finish(at now: Double) {
        ended = now
        for i in steps.indices where steps[i].state == .running { steps[i].state = .done; steps[i].seconds = max(0, now - steps[i].began) }
    }
    /// The request failed. The step that was running says so in its own words, so it never keeps saying "Waiting".
    /// When nothing was running (the model was found to be gone before its step began), the failure is a step of its own, so the header cannot
    /// say "Worked" over a request that failed (found by a review, 2026-12-18).
    public mutating func fail(_ text: String, at now: Double) {
        ended = now
        var hit = false
        for i in steps.indices where steps[i].state == .running { steps[i].state = .failed; steps[i].text = text; steps[i].seconds = max(0, now - steps[i].began); hit = true }
        if !hit { steps.append(AskStep(id: nextID, kind: .model, text: text, state: .failed, began: now, seconds: 0)); nextID += 1 }
    }

    // MARK: the words

    /// The line above the steps once the answer is in: "Worked for 3 seconds" or "Failed after 3 seconds". A request under a second says so,
    /// because "1 second" would claim more than was measured.
    public var header: String { Self.header(outcome, seconds: seconds) }
    public static func header(_ o: Outcome, seconds: Double) -> String {
        // Chosen from the time as measured, not rounded first: 0.7 s rounds to 1 and would read "1 second", which claims more than was measured.
        let s = seconds < 1 ? 0 : Int(seconds.rounded())
        let span: String
        switch s {
        case ..<1: span = ""
        case 1: span = "1 second"
        case 2..<120: span = "\(s) seconds"
        default: span = "\(s / 60) minutes"
        }
        switch o {
        case .worked: return span.isEmpty ? "Worked for under a second" : "Worked for \(span)"
        case .failed: return span.isEmpty ? "Failed within a second" : "Failed after \(span)"
        }
    }

    /// What the request is, said as the plan. A rewrite is the one case named by what it does to the answer before it.
    public static func planText(_ plan: AskPlan) -> String {
        if plan.followUp { return "Rewriting your last answer" }
        switch plan.intent {
        case .story: return "Planning a short story"
        case .summary: return "Planning a short summary"
        case .why: return "Looking for your reasons"
        case .find: return "Looking for matching items"
        case .missing: return "Counting items without notes"
        case .compare: return "Comparing the chosen items"
        case .common: return "Looking for common ground"
        case .describe: return "Describing the chosen items"
        case .general: return "Planning a plain answer"
        }
    }
    /// The screenshots still to read, then what was read. "Read words in 12 screenshots", or "Read 9 of 12 screenshots" when the wait ended first.
    public static func readingText(_ n: Int) -> String { "Reading words in \(shots(n))" }
    public static func readText(_ read: Int, of n: Int) -> String { read >= n ? "Read words in \(shots(n))" : "Read \(read) of \(shots(n))" }
    private static func shots(_ n: Int) -> String { n == 1 ? "1 screenshot" : "\(n) screenshots" }
    /// The items that went to the model: "Using all 8 items" or "Choosing 8 of 20 items".
    public static func pickText(_ used: Int, of total: Int) -> String {
        used >= total ? "Using all \(Words.Library.itemCount(total))" : "Choosing \(used) of \(Words.Library.itemCount(total))"
    }
    /// A chosen set that did not all fit: "Using 6 of 9 items".
    public static func leftOutText(_ used: Int, of total: Int) -> String { "Using \(used) of \(Words.Library.itemCount(total))" }
    /// The model's name is cut, so a long name from another server cannot make the line long.
    public static func waitingText(_ model: String) -> String { "Waiting for \(name(model))" }
    public static func answeredText(_ model: String) -> String { "Answered by \(name(model))" }
    /// The step that was running when the model could not be reached. `model` is nil before one was chosen.
    public static func failedText(_ model: String?) -> String { model.map { "Could not reach \(name($0))" } ?? "Could not reach the model" }
    private static func name(_ m: String) -> String { Comment.oneLine(m, 24) }
    /// The items the answer named, which the Sources row shows.
    public static func foundText(_ n: Int) -> String { "Found \(Words.Library.itemCount(n)) it used" }
    /// The two requests the code answers with no model: a word match, and a count.
    public static let matchingText = "Matching words, no model", countedText = "Counted with no model"
    public static func matchedText(_ n: Int) -> String { n == 0 ? "No items matched" : "Matched \(Words.Library.itemCount(n))" }
}
