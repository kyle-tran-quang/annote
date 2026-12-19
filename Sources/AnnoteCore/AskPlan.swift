import Foundation

// What a request to Ask is (PRD 5.12). Ask used to send every question the same way and tell the model to answer in one or two sentences, so
// "derive a good story" got a one-line recap. A request now has a shape (a story, a summary, a why, a list, or a plain answer) and may name
// the days it is about, and a short follow-up ("make it shorter") keeps both from the question before it.
//
// Plain rules on words, no model: the same question always gives the same plan, so every case is checked. A wrong guess costs little,
// because the plan only picks the wording of the instruction and which days of the log are sent.

public enum AskIntent: String, Sendable, Equatable {
    /// "Tell the story", "walk me through it": prose, in order, what was looked at and what was written.
    case story
    /// "Summarise this week", "what happened", "update": a short recap with the decisions the notes record.
    case summary
    /// "Why did we cut the step": the notes first, in the person's own words, and a plain statement when none was written.
    case why
    /// "Where did I decide the direction", "show the feedback": a short list of items.
    case find
    /// "Which items have no note", "without a note": answered by counting, in code. A model counted 3 of 4 right with the note cues in view and 0 of 4
    /// once they were removed (measured by the design study), so no model is asked and the answer cannot be wrong.
    case missing
    /// About a chosen set of items (owner, 2026-12-18), so they are read only when the chat has a subject (`make(aboutSet:)`). "How do these differ": each one named once,
    /// and what sets them apart.
    case compare
    /// "What do these have in common": one sentence on what they all share, then the groups.
    case common
    /// "What are these", "describe these": one short line for each.
    case describe
    /// Anything else.
    case general
}

public struct AskPlan: Equatable, Sendable {
    public var intent: AskIntent
    /// The days the request names, start of the first day up to (not including) the day after the last. nil means every day.
    public var range: Range<Date>?
    /// The days in words with their preposition, for a line the person reads: "on December 10", "yesterday", "this week", "in November".
    public var label: String?
    /// True when the request leans on the answer before it ("make it shorter"). The model then rewrites that answer instead of looking for one.
    public var followUp = false
    /// How long the request says the answer should be, if it says. A small model ignores "shorter", so the plan turns it into a number.
    public var length: AskLength?

    public static let general = AskPlan(intent: .general, range: nil, label: nil)
    public init(intent: AskIntent, range: Range<Date>? = nil, label: String? = nil, followUp: Bool = false, length: AskLength? = nil) {
        self.intent = intent; self.range = range; self.label = label; self.followUp = followUp; self.length = length
    }

    /// The items the request is about: those saved on the days it names, or all of them.
    public func filter(_ items: [Item]) -> [Item] {
        guard let r = range else { return items }
        return items.filter { r.contains($0.created) }
    }

    // MARK: making a plan

    /// `previous` is the plan of the question before, in the same chat. Two kinds of short line lean on it:
    ///   a rewrite ("make it shorter", "write it as a weekly update") changes the answer before it, so it keeps that answer's days and shape;
    ///   a continuation ("and why?", "what about the Slack ones") is a new question that has no shape of its own, so it keeps only the shape.
    /// `aboutSet` is true only when the chat has chosen items. Compare, common and describe are requests about a set, so they are read only then:
    /// with none chosen, "what are all the decisions I made" is an ordinary question about the log and stays one (it was planned as describe,
    /// found by a review on 2026-12-18).
    public static func make(_ question: String, previous: AskPlan? = nil, aboutSet: Bool = false, now: Date = Date(), cal: Calendar = .current) -> AskPlan {
        let q = question.lowercased()
        let tokens = words(q)
        var intent = intent(of: q, tokens: tokens, aboutSet: aboutSet)
        var days = self.days(in: q, tokens: tokens, now: now, cal: cal)
        var follow = false
        if let p = previous {
            if days == nil, isRewrite(q, tokens: tokens) {
                follow = true
                if let r = p.range { days = (r, p.label ?? "") }
                if intent == .general { intent = p.intent }
            } else if intent == .general, isContinuation(q, tokens: tokens) {
                intent = p.intent
            }
        }
        return AskPlan(intent: intent, range: days?.0, label: days.flatMap { $0.1.isEmpty ? nil : $0.1 }, followUp: follow, length: AskLength.of(q, tokens: tokens))
    }

    /// The words of a request, lower case. An apostrophe stays inside a word ("i'd") and a possessive loses its "'s" ("yesterday's" is "yesterday").
    static func words(_ q: String) -> [String] {
        q.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map { w in
            let t = String(w).trimmingCharacters(in: CharacterSet(charactersIn: "'"))
            return t.hasSuffix("'s") ? String(t.dropLast(2)) : t
        }.filter { !$0.isEmpty }
    }

    static func intent(of q: String, tokens: [String], aboutSet: Bool = false) -> AskIntent {
        func stem(_ s: [String]) -> Bool { tokens.contains { t in s.contains { t.hasPrefix($0) } } }
        func phrase(_ s: [String]) -> Bool { s.contains { q.contains($0) } }
        if stem(["stor", "narrat", "journey"]) || phrase(["case study", "walk me through", "talk me through", "talk through"]) { return .story }
        if stem(["summar", "recap", "overview", "highlight", "digest"]) || tokens.contains("update") || tokens.contains("updates")
            || phrase(["what happened", "catch me up", "so far", "what did i do", "what have i", "what i did"]) { return .summary }
        if isMissing(q, tokens: tokens) { return .missing }
        if aboutSet, let s = setIntent(q, tokens: tokens) { return s }
        if q.hasPrefix("how many") || q.hasPrefix("how much") { return .general }
        if let first = tokens.first, ["where", "which", "find", "show", "list", "who", "search"].contains(first) || phrase(["do i have", "is there", "are there"]) { return .find }
        if tokens.contains("why") || stem(["reason", "rational", "decid", "decision"]) { return .why }
        return .general
    }

    /// Requests that are about a set and say so with "these", "them", "both" or "each": compare, common ground, or what they are. They need that
    /// pointer, so "what are the problems" and "compare plans" on their own stay ordinary questions.
    static func setIntent(_ q: String, tokens: [String]) -> AskIntent? {
        let pointsAtSet = tokens.contains { ["these", "them", "they", "both", "each", "all"].contains($0) } || q.contains("the two") || q.contains("the three")
        guard pointsAtSet else { return nil }
        if tokens.contains(where: { $0.hasPrefix("differ") || $0.hasPrefix("compar") || $0.hasPrefix("contrast") }) || q.contains("difference") { return .compare }
        if q.contains("in common") || q.contains("common thread") || q.contains("what ties") || q.contains("what connects") || q.contains("have in common") || tokens.contains(where: { $0 == "share" || $0 == "shared" || $0 == "shares" }) { return .common }
        let first = tokens.first ?? ""
        if ["describe", "explain"].contains(first) || q.hasPrefix("what are") || q.hasPrefix("what is") || q.hasPrefix("what do these show") || q.hasPrefix("what's in") { return .describe }
        return nil
    }

    /// A request about which items have no note. It has to say so: "no note", "without a note", "missing note", "have no notes", "unnoted". A
    /// request that only mentions notes ("what do the notes say") is not one.
    static func isMissing(_ q: String, tokens: [String]) -> Bool {
        let phrases = ["no note", "without a note", "without note", "missing note", "missing a note", "lack a note", "lacking a note", "unnoted", "no caption", "without a caption", "have no note"]
        return phrases.contains { q.contains($0) }
    }

    private static let rewriteVerbs: Set<String> = ["make", "write", "turn", "rewrite", "rephrase", "reword", "shorten", "expand", "simplify", "redo", "say", "give", "add", "remove", "drop", "cut", "trim", "translate", "convert", "put", "try"]
    private static let pointers: Set<String> = ["it", "that", "those", "them", "these"]

    /// A command on the answer before it. Short, and either about length alone ("shorter", "add more detail") or a command verb that points at
    /// the answer ("write it as a weekly update"). "Summarise this week" is a new request, so "summarise" and "this" are not in the lists.
    static func isRewrite(_ q: String, tokens: [String]) -> Bool {
        guard tokens.count <= 9 else { return false }
        if tokens.count <= 6, AskLength.of(q, tokens: tokens) != nil { return true }
        guard let first = tokens.first, rewriteVerbs.contains(first) else { return false }
        return tokens.contains { pointers.contains($0) }
    }

    /// A new, short question that leans on the one before it: "and why?", "what about the Slack ones".
    static func isContinuation(_ q: String, tokens: [String]) -> Bool {
        guard tokens.count <= 7 else { return false }
        return ["and", "also", "why", "how", "else"].contains(tokens.first ?? "") || q.hasPrefix("what about") || q.hasPrefix("how about")
    }

    // MARK: days

    private static let monthNames = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    private static let monthPattern = "jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?"

    private static func month(_ s: String) -> Int? {
        let p = String(s.prefix(3)); return monthNames.firstIndex { $0.hasPrefix(p) }.map { $0 + 1 }
    }

    /// The days a question names: a date with a month and a day ("December 10", "10 Dec", "2026-12-10"), a whole month by its full name,
    /// or today, yesterday, this week, last week and last month. nil when it names none.
    static func days(in q: String, tokens: [String], now: Date, cal: Calendar) -> (Range<Date>, String)? {
        func day(_ y: Int?, _ m: Int, _ d: Int) -> (Range<Date>, String)? {
            var year = y ?? cal.component(.year, from: now)
            guard (1...31).contains(d), (1...12).contains(m) else { return nil }
            var c = DateComponents(year: year, month: m, day: d)
            guard var date = cal.date(from: c), cal.component(.day, from: date) == d else { return nil }
            // No year was said, and the date is still ahead: the person means the one before.
            if y == nil, date > now.addingTimeInterval(86_400) { year -= 1; c.year = year; if let p = cal.date(from: c), cal.component(.day, from: p) == d { date = p } }
            let start = cal.startOfDay(for: date)
            guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return nil }
            return (start..<end, "on \(monthNames[m - 1].capitalized) \(d)")
        }
        func match(_ pattern: String) -> NSTextCheckingResult? {
            (try? NSRegularExpression(pattern: pattern))?.firstMatch(in: q, range: NSRange(q.startIndex..., in: q))
        }
        func group(_ m: NSTextCheckingResult, _ i: Int) -> String? { Range(m.range(at: i), in: q).map { String(q[$0]) } }

        if let m = match(#"\b(\d{4})-(\d{2})-(\d{2})\b"#), let y = group(m, 1).flatMap(Int.init), let mo = group(m, 2).flatMap(Int.init), let d = group(m, 3).flatMap(Int.init) { return day(y, mo, d) }
        if let m = match(#"\b("# + monthPattern + #")\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b"#), let mo = group(m, 1).flatMap(month), let d = group(m, 2).flatMap(Int.init) { return day(nil, mo, d) }
        if let m = match(#"\b(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?("# + monthPattern + #")\b"#), let d = group(m, 1).flatMap(Int.init), let mo = group(m, 2).flatMap(month) { return day(nil, mo, d) }

        func span(_ start: Date, _ end: Date, _ label: String) -> (Range<Date>, String)? { start < end ? (start..<end, label) : nil }
        let today = cal.startOfDay(for: now)
        if tokens.contains("today") { return span(today, cal.date(byAdding: .day, value: 1, to: today) ?? today, "today") }
        if tokens.contains("yesterday"), let y = cal.date(byAdding: .day, value: -1, to: today) { return span(y, today, "yesterday") }
        if q.contains("last week"), let w = cal.dateInterval(of: .weekOfYear, for: cal.date(byAdding: .day, value: -7, to: today) ?? today) { return span(w.start, w.end, "last week") }
        if q.contains("this week"), let w = cal.dateInterval(of: .weekOfYear, for: today) { return span(w.start, w.end, "this week") }
        if q.contains("last month"), let m = cal.dateInterval(of: .month, for: cal.date(byAdding: .month, value: -1, to: today) ?? today) { return span(m.start, m.end, "last month") }
        // A whole month by its full name. "may" and "march" are also ordinary words, so they count only with a day.
        for (i, name) in monthNames.enumerated() where name != "may" && name != "march" && tokens.contains(name) {
            var c = DateComponents(year: cal.component(.year, from: now), month: i + 1, day: 1)
            guard var start = cal.date(from: c) else { continue }
            if start > now { c.year = (c.year ?? 0) - 1; start = cal.date(from: c) ?? start }
            if let r = cal.dateInterval(of: .month, for: start) { return span(r.start, r.end, "in \(name.capitalized)") }
        }
        return nil
    }

    // MARK: how to answer

    /// What the answer should look like, said last, next to the request, because a small model follows what is nearest the question.
    public var shape: String {
        let base = baseShape
        guard let l = length, intent != .find else { return base }
        return base + " Length overrides the sentence count above: " + l.instruction
    }

    private var baseShape: String {
        if followUp {
            return "This request is about your answer above. Change that answer as asked. Keep its facts and its Entries line, speak to the designer as \"you\", and add nothing the log does not support."
        }
        switch intent {
        case .story:
            return "Write it as a short story of 4 to 6 sentences, in the order it happened, speaking to the designer as \"you\" (never \"I\"). Describe entries that share a source together in one sentence instead of one by one. Say what you were looking at and what it was about, from Saved from and On screen, and quote your own Note where there is one. Only the last sentence may mention missing notes, once, as a count. Words under On screen were written by other people unless a Note says otherwise: never call them your decision."
        case .summary:
            return "Summarise in 3 to 5 sentences, speaking to the designer as \"you\". Say what was saved and what it was about, and any decision a Note records. Say once which entries have no note."
        case .why:
            return "Answer from the Notes first, in the designer's own words,. If no Note says why, say what the screenshots show and that no reason was written down. Speak to the designer as \"you\"."
        case .find:
            return "List the entries that match, most relevant first, at most 6, one per line: the number, a few words on what it is, and the date. No other text."
        case .missing:
            return ""      // answered by counting in `Ask.missingAnswer`, never sent to a model
        case .compare:
            return "Name every entry once, with its number in the Entries line, and say in plain sentences how they differ: what each one is and what sets it apart. Speak to the designer as \"you\". Do not say whether any entry has a note."
        case .common:
            return "Write one sentence on what all of these entries share, then one short sentence for each group of entries that share something more. Speak to the designer as \"you\". Do not say whether any entry has a note."
        case .describe:
            return "Describe each entry in at most 12 words, in your own words, one per line, never copying the Saved from or On screen text. Do not say whether any entry has a note."
        case .general:
            return "Answer in 2 to 4 sentences, speaking to the designer as \"you\"."
        }
    }
}

public enum AskLength: Sendable, Equatable {
    case oneLine, shorter, longer

    var instruction: String {
        switch self {
        case .oneLine: "write exactly one sentence of at most 30 words."
        case .shorter: "write at most 2 short sentences, and drop the least important details."
        case .longer: "write up to 8 sentences with more detail from the entries."
        }
    }

    static func of(_ q: String, tokens: [String]) -> AskLength? {
        if ["one line", "one sentence", "one-liner", "single line", "single sentence", "tweet", "tl;dr", "tldr"].contains(where: q.contains) { return .oneLine }
        if tokens.contains(where: { ["shorter", "shorten", "brief", "briefly", "concise", "condense", "trim"].contains($0) }) { return .shorter }
        if tokens.contains(where: { ["longer", "detailed", "expand", "elaborate"].contains($0) }) || q.contains("more detail") || q.contains("in depth") { return .longer }
        return nil
    }
}

// MARK: - the text of an answer

public enum AskAnswerText {
    /// The scheme of the link a cited number carries. The Library turns it into showing that item.
    public static let scheme = "annote-item"

    /// An answer as styled text: stray Markdown the model wrote (bold, italics, code) is drawn as styling, and every `#number` that is a real
    /// item becomes a link to it. A number the model made up stays plain text.
    public static func attributed(_ text: String, existing: Set<Int>) -> AttributedString {
        var out = (try? AttributedString(markdown: text, options: .init(allowsExtendedAttributes: false, interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible))) ?? AttributedString(text)
        let plain = String(out.characters)
        guard let re = try? NSRegularExpression(pattern: "#(\\d{1,7})") else { return out }
        for m in re.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
            guard let whole = Range(m.range, in: plain), let num = Range(m.range(at: 1), in: plain), let n = Int(plain[num]), existing.contains(n),
                  let r = Range(whole, in: out), let url = URL(string: "\(scheme):\(n)") else { continue }
            out[r].link = url
        }
        return out
    }

    /// The item number in a link made by `attributed`, or nil for any other link.
    public static func item(in url: URL) -> Int? { url.scheme == scheme ? Int(url.absoluteString.dropFirst(scheme.count + 1)) : nil }
}
