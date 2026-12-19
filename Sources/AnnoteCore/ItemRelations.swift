import Foundation

/// How items relate, for the lines on the Themes canvas (owner, 2026-12-12: lines that "make sense", and only on hover). Item kind does not
/// say what an item is about, so it is not used. Two items are related when they share what the grouping reads (`ThemeGrouper.texts` and
/// `source`): the same distinctive words, and the same source (a site, file, repo or app).
///
/// - A word counts for what it is worth: `ln(items / items that have it)`. A word in 2 of 40 items is worth 3.0, in 20 of 40 it is worth 0.7.
///   A word in more than 60 percent of the items (or in only one) counts for nothing, like the grouping's own rule.
/// - A shared source counts `sourceWeight`, less than any useful word. A line needs `minShared` things in common (a source is one of
///   them), so one shared word, or one shared app, makes no line: "slow" alone does not make two notes about the same thing.
/// - A line also has to carry at least `keepFraction` of the strongest line the item has, so a card's best matches show and its weak
///   ones, which would only fill the lines to the cap, do not. A card with one clear match draws one line.
/// - What the theme already says is left out: a word or source that is the name of an item's own theme adds nothing for it, because the
///   cluster shows that. So the lines show how items relate across themes, and inside one by what is NOT its name.
/// - Each item keeps its best `limit`, strongest first, ties by number, so the lines stay few and mean something.
///
/// Deterministic: the same items and themes give the same lines, in any input order. No model, no network, nothing stored. All the
/// numbers are ASSUMED and were set by looking at renders on invented notes, not at real ones.
public struct ItemRelations: Sendable {
    public static let limit = 4
    public static let minScore = 0.6
    public static let sourceWeight = 0.5
    public static let minShared = 2
    public static let keepFraction = 0.55

    private let terms: [Int: Set<String>]
    private let weight: [String: Double]
    private let posting: [String: [Int]]
    private let source: [Int: String]
    private let bySource: [String: [Int]]
    private let ownTerms: [Int: Set<String>]
    private let ownSource: [Int: String]

    public init(items: [Item], themes: [LibraryTheme]) {
        let n = items.count
        var sets: [Int: Set<String>] = [:], df: [String: Int] = [:]
        var src: [Int: String] = [:], bySrc: [String: [Int]] = [:]
        for it in items.sorted(by: { $0.id < $1.id }) {
            var set = Set<String>()
            for raw in ThemeGrouper.texts(of: it) { for token in ThemeGrouper.tokens(raw) { set.insert(ThemeGrouper.stem(token)) } }
            sets[it.id] = set
            for s in set { df[s, default: 0] += 1 }
            if let s = ThemeGrouper.source(of: it)?.lowercased() { src[it.id] = s; bySrc[s, default: []].append(it.id) }
        }
        let ceiling = max(ThemeGrouper.minGroup, Int((Double(n) * ThemeGrouper.ubiquity).rounded(.down)))
        var w: [String: Double] = [:]
        for (t, d) in df where d >= 2 && d <= ceiling { w[t] = log(Double(n) / Double(d)) }
        var post: [String: [Int]] = [:]
        for (id, set) in sets.sorted(by: { $0.key < $1.key }) { for t in set where w[t] != nil { post[t, default: []].append(id) } }
        var own: [Int: Set<String>] = [:], ownSrc: [Int: String] = [:]
        for theme in themes where !theme.isOther {
            let name = Set(ThemeGrouper.tokens(theme.name).map(ThemeGrouper.stem))
            for id in theme.items { own[id] = name; ownSrc[id] = theme.name.lowercased() }
        }
        terms = sets; weight = w; posting = post; source = src; bySource = bySrc; ownTerms = own; ownSource = ownSrc
    }

    /// What ties two items, strongest first, as the words and the source that `related` counts, each with its weight. For a person judging
    /// the lines (the shots tool prints it). Empty for items that share nothing it counts.
    public func why(_ id: Int, _ other: Int) -> [String] {
        guard let mine = terms[id], let theirs = terms[other] else { return [] }
        let own: Set<String> = ownTerms[id] ?? [], ownOther: Set<String> = ownTerms[other] ?? []
        // Written out step by step with the types named: one long chained closure here took the compiler about 3 s to type-check.
        var weighted: [(term: String, weight: Double)] = []
        for t in mine.intersection(theirs) where !own.contains(t) && !ownOther.contains(t) {
            if let w = weight[t] { weighted.append((term: t, weight: w)) }
        }
        weighted.sort { (a: (term: String, weight: Double), b: (term: String, weight: Double)) -> Bool in
            a.weight != b.weight ? a.weight > b.weight : a.term < b.term
        }
        let words: [String] = weighted.map { (entry: (term: String, weight: Double)) -> String in
            "\(entry.term) \(String(format: "%.1f", entry.weight))"
        }
        let shared = source[id] != nil && source[id] == source[other] && source[id] != ownSource[id] && ownSource[other] != source[id]
        return words + (shared ? ["source \(source[id]!) \(Self.sourceWeight)"] : [])
    }

    /// The items most related to `id`, strongest first. Empty for an item that is not here, or that shares nothing worth a line.
    public func related(to id: Int) -> [Int] {
        guard let mine = terms[id] else { return [] }
        var score: [Int: Double] = [:], shared: [Int: Int] = [:]
        let own = ownTerms[id] ?? []
        // Sorted, so the sum for each item is added in the same order every time and a tie is a real tie.
        for t in mine.sorted() where !own.contains(t) {
            guard let w = weight[t], let list = posting[t] else { continue }
            for other in list where other != id && !(ownTerms[other]?.contains(t) ?? false) { score[other, default: 0] += w; shared[other, default: 0] += 1 }
        }
        if let s = source[id], s != ownSource[id] {
            for other in bySource[s] ?? [] where other != id && ownSource[other] != s { score[other, default: 0] += Self.sourceWeight; shared[other, default: 0] += 1 }
        }
        let ranked = score.filter { $0.value >= Self.minScore && (shared[$0.key] ?? 0) >= Self.minShared }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        guard let best = ranked.first?.value else { return [] }
        return ranked.prefix(Self.limit).filter { $0.value >= best * Self.keepFraction }.map(\.key)
    }
}
