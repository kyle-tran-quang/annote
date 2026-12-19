import Foundation

/// What can be said about an answer once it is there, so the next buttons can be chosen (owner, 2026-12-18: "needs some follow up options
/// after the first response"). Numbers and the plan only. It holds no note, no title and no word read from a picture.
public struct AskFacts: Equatable, Sendable {
    public var plan: AskPlan
    /// The entries the request was about, as sent to the model.
    public var usedIDs: [Int]
    /// Of those, the ones with no note written.
    public var noNoteIDs: [Int]
    /// The entries the answer named, for "Why did I save #117".
    public var cited: [Int]
    /// The answer's length in characters, so "Make it shorter" is offered only when it would help.
    public var answerChars: Int
    /// True for "Nothing in the log answers that."
    public var answerIsNone: Bool
    /// The latest day with entries in the log that the request did NOT already cover, as a request a person could type ("December 7"), or nil.
    public var otherDay: String?

    public init(plan: AskPlan, usedIDs: [Int], noNoteIDs: [Int], cited: [Int], answerChars: Int, answerIsNone: Bool, otherDay: String?) {
        self.plan = plan; self.usedIDs = usedIDs; self.noNoteIDs = noNoteIDs; self.cited = cited
        self.answerChars = answerChars; self.answerIsNone = answerIsNone; self.otherDay = otherDay
    }
}

/// The few buttons under an answer. Pure: the same facts always give the same buttons, and nothing here asks a model. A button is a request
/// the person could have typed, and sends as one. At most three, so the row stays one line of choices (every chat people know has that).
public enum AskFollowUps {
    public static let limit = 3

    /// Fixed phrases. Each is run through `AskPlan.make` by a check, so a button never offers what Ask would not understand.
    public static let shorter = "Make it shorter"
    public static let asStory = "Write it as a story"
    public static let asUpdate = "Write it as a weekly update"
    public static let noNote = "Which items have no note"
    public static func why(_ id: Int) -> String { "Why did I save #\(id)" }
    public static func summarize(_ day: String) -> String { "Summarize \(day)" }

    /// The buttons for an answer, best first. What was just asked is never offered again, so a button never repeats the last request.
    public static func make(_ f: AskFacts, justAsked: String = "") -> [String] {
        let again = justAsked.lowercased()
        var rows: [String] = []
        func add(_ s: String?) { if let s, !rows.contains(s), s.lowercased() != again { rows.append(s) } }

        if f.answerIsNone {
            // Nothing answered. The only useful next step is a day that has something.
            add(f.otherDay.map(summarize))
            return Array(rows.prefix(limit))
        }
        switch f.plan.intent {
        case .story:
            add(f.answerChars > 400 ? shorter : nil)
            add(f.noNoteIDs.count >= 2 ? noNote : nil)
            add(asUpdate)
            add(f.otherDay.map(summarize))
        case .summary:
            // A summary is already short, so "shorter" is a weak button here: only for an answer that ran long. A question about one entry is
            // the more useful next step, so it comes before the missing-note count.
            add(asStory)
            add(f.cited.first.map(why))
            add(f.noNoteIDs.count >= 1 ? noNote : nil)
            add(f.answerChars > 700 ? shorter : nil)
        case .why, .find, .general, .missing, .describe:
            add(f.cited.first.map(why))
            add(asStory)
            add(f.answerChars > 400 ? shorter : nil)
        case .compare, .common:
            add(f.cited.first.map(why))
            add(asStory)
            add(f.noNoteIDs.count >= 1 ? noNote : nil)
        }
        // A rewrite offers the other length and the story, not what it just did.
        if f.plan.followUp {
            rows.removeAll { $0 == shorter && f.plan.length == .shorter || $0 == shorter && f.plan.length == .oneLine }
            add(f.plan.length == .shorter || f.plan.length == .oneLine ? "Make it longer" : shorter)
            add(asStory)
        }
        return Array(rows.prefix(limit))
    }
}
