import Foundation

/// An answer, with its references moved out of the sentences (owner, 2026-12-18: "the reference numbers look very distracting. The
/// references can be at the bottom").
///
/// This does three things and nothing else:
///   1. It removes a last line that starts with "Entries:" and reads the numbers on it. That is what the model is asked to write
///      (`Ask.system`), so it is the usual case.
///   2. It removes a bracket that holds only numbers, like "(#117)" or "(#117, #118)", and reads them. Models still write these.
///   3. It leaves every other number where it is. "Entry #117 is a list, while entry #118 is a form" keeps both numbers, because taking them
///      out would not say which entry is which. Those numbers stay in the sentence and stay links (`AskAnswerText`).
/// A first design rewrote such sentences ("One entry is a list, while one entry is a form"). Measured, and rejected: for a compare answer
/// that is exactly the wrong output.
///
/// If nothing is left once the references are taken out, the answer is returned as it was, so a bubble is never blank.
public struct CitedAnswer: Equatable, Sendable {
    /// The answer to draw. References from 1 and 2 are gone. Numbers from 3 are still in it.
    public var prose: String
    /// The numbers named by 1 and 2, in the order they first appear, with no repeats. Only numbers in `allowed`.
    public var cited: [Int]
}

public enum AskCitations {
    private static let num = #"#\d{1,7}"#
    private static let sep = #"(?:\s*,\s*(?:and\s+|or\s+)?|\s+and\s+|\s+or\s+|\s*&\s*|\s*;\s*)"#
    private static let list = num + "(?:" + sep + num + ")*"

    private static func re(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: o) }
    /// A last line: "Entries: #117, #118", "**Sources:** #117", "See #117". Nothing else may be on it.
    private static let entriesLine = re(#"(?:^|\n)[ \t]*(?:\*\*)?(?:entries|sources|see)(?:\*\*)?[ \t]*:[ \t]*(?:\*\*)?[ \t]*"# + list + #"[ \t]*\.?[ \t]*\s*$"#, .caseInsensitive)
    /// A bracket with nothing but numbers in it, and the space in front of it.
    private static let bracket = re(#"[ \t]*[(\[][ \t]*(?:(?:see|cf\.?|e\.g\.)[ \t]+)?"# + list + #"[ \t]*[)\]]"#, .caseInsensitive)
    private static let anyNum = re(#"#(\d{1,7})"#)

    /// The numbers named in a piece of text, in order, once each, and only those in `allowed`.
    static func ids(in s: String, allowed: Set<Int>) -> [Int] {
        let ns = s as NSString
        var out: [Int] = []
        for m in anyNum.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if let n = Int(ns.substring(with: m.range(at: 1))), allowed.contains(n), !out.contains(n) { out.append(n) }
        }
        return out
    }

    /// `allowed` is the entries the question carried, not every item in the vault, so a number the model made up is never a reference.
    public static func split(_ original: String, allowed: Set<Int>) -> CitedAnswer {
        let full = NSRange(location: 0, length: (original as NSString).length)
        var text = original as NSString
        var cited: [Int] = []

        // 1. The last line.
        if let m = entriesLine.firstMatch(in: original, range: full) {
            cited += ids(in: text.substring(with: m.range), allowed: allowed)
            text = text.replacingCharacters(in: m.range, with: "") as NSString
        }
        // 2. Brackets that hold only numbers. Taken out one at a time, from the end, so the ranges stay true.
        let afterLine = text as String
        let ms = bracket.matches(in: afterLine, range: NSRange(location: 0, length: text.length))
        for m in ms { for n in ids(in: text.substring(with: m.range), allowed: allowed) where !cited.contains(n) { cited.append(n) } }
        for m in ms.reversed() { text = text.replacingCharacters(in: m.range, with: "") as NSString }

        // Spaces the removals left in front of punctuation.
        var out = text as String
        out = out.replacingOccurrences(of: #"[ \t]+([,.;:!?])"#, with: "$1", options: .regularExpression)
        out = out.replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
        out = out.trimmingCharacters(in: .whitespacesAndNewlines)
        // Nothing left: keep the answer as it was and say nothing was cited, so the bubble is not blank and no row stands for numbers still in view.
        guard !out.isEmpty else { return CitedAnswer(prose: original.trimmingCharacters(in: .whitespacesAndNewlines), cited: []) }
        return CitedAnswer(prose: out, cited: cited)
    }
}
