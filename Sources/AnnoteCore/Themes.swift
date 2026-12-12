import Foundation

/// A theme: a name and the numbers of the items in it. Made by `ThemeGrouper` from the items themselves (owner, 2026-12-12), never
/// stored. `id` is a stable key for a view, so a redraw keeps the same cluster when its name does not change.
public struct LibraryTheme: Equatable, Identifiable, Sendable {
    public var name: String
    public var items: [Int]
    /// The last group, which holds what fits no theme. Never named by a word of the person's.
    public var isOther = false
    public var id: String { isOther ? "other" : "t:" + name.lowercased() }
    public init(name: String, items: [Int] = [], isOther: Bool = false) { self.name = name; self.items = items; self.isOther = isOther }
}

/// Groups a project's items into themes with fixed rules (owner, 2026-12-12: "hardcoded", works with no local model, updates by itself as
/// screenshots are added). The same items always give the same themes, in any input order. No network, no model, no OS language framework,
/// so the result does not vary by machine or macOS version.
///
/// What it reads: the note, the title (unless it is one of Annote's own template titles), a quote, a window title, a file name and a
/// branch. There is no text recognition, so a screenshot with no note and no window title can only be grouped by where it came from.
/// Time is not a signal: the Timeline already groups by day, week and month.
///
/// The numbers are ASSUMED and not yet felt on real notes: a theme needs 3 items, a word in more than 60 percent of the items names
/// nothing, and there are at most 12 themes, fewer for a small project (one per 3 items).
/// Each item is in exactly one theme, so the counts add up. A name that is recomputed cannot be renamed, so nothing here can be.
public enum ThemeGrouper {
    public static let minGroup = 3
    public static let maxThemes = 12
    public static let ubiquity = 0.6

    public static func group(_ input: [Item]) -> [LibraryTheme] {
        let items = input.sorted { ($0.created, $0.id) > ($1.created, $1.id) }     // newest first, ties by number
        let n = items.count
        guard n >= minGroup else { return [] }
        let cap = min(maxThemes, max(1, n / minGroup))

        // 1. the terms of each item, and how each stem is usually written
        var terms: [Int: Set<String>] = [:]
        var forms: [String: [String: Int]] = [:]
        for it in items {
            var set = Set<String>()
            for raw in texts(of: it) {
                for token in tokens(raw) {
                    let s = stem(token)
                    set.insert(s)
                    forms[s, default: [:]][token, default: 0] += 1
                }
            }
            terms[it.id] = set
        }

        // 2. words: a stem in enough items, and not in nearly all of them, takes the items no earlier theme took
        var df: [String: Int] = [:]
        for set in terms.values { for s in set { df[s, default: 0] += 1 } }
        let ceiling = max(minGroup, Int((Double(n) * ubiquity).rounded(.down)))
        let ranked = df.filter { $0.value >= minGroup && $0.value <= ceiling }
            .sorted { a, b in a.value != b.value ? a.value > b.value : (a.key.count != b.key.count ? a.key.count > b.key.count : a.key < b.key) }
        var taken = Set<Int>(), out: [LibraryTheme] = [], names = Set<String>()
        for (stem, _) in ranked where out.count < cap {
            let mine = items.filter { !taken.contains($0.id) && (terms[$0.id]?.contains(stem) ?? false) }
            guard mine.count >= minGroup else { continue }
            let name = display(stem, forms[stem] ?? [:])
            guard names.insert(name.lowercased()).inserted else { continue }
            out.append(LibraryTheme(name: name, items: mine.map(\.id)))
            mine.forEach { taken.insert($0.id) }
        }

        // 3. source: what no word placed is grouped by where it came from (the site, the file, the repo, the app)
        let left = items.filter { !taken.contains($0.id) }
        var bySource: [String: [Item]] = [:], sourceName: [String: String] = [:], order: [String] = []
        for it in left {
            guard let s = source(of: it) else { continue }
            let key = s.lowercased()
            if bySource[key] == nil { order.append(key); sourceName[key] = s }
            bySource[key, default: []].append(it)
        }
        for key in order where out.count < cap {
            guard let mine = bySource[key], mine.count >= minGroup, let name = sourceName[key], names.insert(name.lowercased()).inserted else { continue }
            out.append(LibraryTheme(name: name, items: mine.map(\.id)))
            mine.forEach { taken.insert($0.id) }
        }

        // 4. nothing formed: no themes, rather than one group holding everything
        guard !out.isEmpty else { return [] }
        out.sort { $0.items.count != $1.items.count ? $0.items.count > $1.items.count : $0.name < $1.name }
        let rest = items.filter { !taken.contains($0.id) }
        if !rest.isEmpty { out.append(LibraryTheme(name: "", items: rest.map(\.id), isOther: true)) }
        return out
    }

    /// A number that changes when anything the grouping, or the relations (`ItemRelations`), read about these items changes. A star, a new
    /// date or a picture's file changes none of it. Stable within one run only.
    public static func signature(of items: [Item]) -> Int {
        var h = Hasher()
        for i in items {
            h.combine(i.id); h.combine(i.title); h.combine(i.note)
            let p = i.props
            h.combine(p.quote); h.combine(p.window); h.combine(p.file); h.combine(p.branch); h.combine(p.site); h.combine(p.repo); h.combine(p.app)
        }
        return h.finalize()
    }

    // MARK: reading an item

    /// Annote's own titles ("Screenshot of Safari", "Figma frame") say where an item came from, not what it is about.
    private static func isTemplateTitle(_ t: String) -> Bool {
        t == "Screenshot" || t == "Figma frame" || t.hasPrefix("Screenshot of ")
    }
    static func texts(of it: Item) -> [String] {
        let p = it.props
        var out = [it.note]
        if !isTemplateTitle(it.title) { out.append(it.title) }
        out += [p.quote, p.window, p.file, p.branch].compactMap { $0 }
        return out
    }
    /// A source worth a theme: a site, a file, a repo or an app. The clipboard is not one.
    static func source(of it: Item) -> String? {
        let p = it.props
        for s in [p.site, p.file, p.repo, p.app] {
            let t = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty, t.lowercased() != "clipboard" { return t }
        }
        return nil
    }

    // MARK: words

    static func tokens(_ s: String) -> [String] {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var out: [String] = [], cur = ""
        for ch in folded.unicodeScalars {
            if CharacterSet.letters.contains(ch) || CharacterSet.decimalDigits.contains(ch) { cur.unicodeScalars.append(ch) }
            else { if !cur.isEmpty { out.append(cur); cur = "" } }
        }
        if !cur.isEmpty { out.append(cur) }
        return out.filter { $0.count >= 3 && !$0.allSatisfy(\.isNumber) && !stop.contains($0) }
    }

    /// A light stem so plural and -ing forms meet: ies to y, then -ing, -ed, -es after s x z ch sh, and -s, while the stem keeps enough letters, and a doubled
    /// last consonant dropped after -ing and -ed ("cutting" and "cuts" both give "cut"). A word ending in ss, us or is keeps its s.
    public static func stem(_ w: String) -> String {
        var s = w
        if s.hasSuffix("ies"), s.count > 4 { return String(s.dropLast(3)) + "y" }
        for suffix in ["ing", "ed"] where s.hasSuffix(suffix) && s.count - suffix.count >= 4 {
            s = String(s.dropLast(suffix.count))
            if let last = s.last, s.dropLast().last == last, !"lszf".contains(last), !"aeiou".contains(last) { s = String(s.dropLast()) }
            return s
        }
        // "boxes", "fixes", "matches" lose the whole -es. "states", "tiles" lose only the s, so they meet "state" and "tile".
        if s.hasSuffix("es"), s.count >= 5, ["sses", "xes", "zes", "ches", "shes"].contains(where: { s.hasSuffix($0) }) { return String(s.dropLast(2)) }
        if s.hasSuffix("s"), s.count >= 4, !s.hasSuffix("ss"), !s.hasSuffix("us"), !s.hasSuffix("is") { s = String(s.dropLast()) }
        return s
    }

    /// The commonest written form of a stem (ties: the shortest, then alphabetical), capitalised.
    private static func display(_ stem: String, _ forms: [String: Int]) -> String {
        let best = forms.sorted { a, b in a.value != b.value ? a.value > b.value : (a.key.count != b.key.count ? a.key.count < b.key.count : a.key < b.key) }.first?.key ?? stem
        return best.prefix(1).uppercased() + best.dropFirst()
    }

    /// English function words and Annote's own template words. ASSUMED to be enough for a first look. Other languages still group by
    /// repeated words, but a language written without spaces forms one long token per phrase and mostly falls to a source or Other.
    static let stop: Set<String> = Set("""
    the and for are but not you your all any can had her was one our out has have him his how its let may new now old see she too use
    who why did get got its off own per put say set yet also been both does done each else from into just like made make many more most
    much must only over same some such than that their them then there these they this those very want well were what when where which
    while will with would about after again being below could doing down during every first going other should still their through under
    until using while whose because before between another around across against along among almost already always anyway maybe might
    never often please quite rather really since something someone though today tomorrow together upon whether without within yesterday
    screenshot screenshots image images frame frames note notes build builds figma untitled clipboard window windows com www http https
    feat fix fixes fixed todo wip
    """.split(whereSeparator: { $0.isWhitespace }).map(String.init))
}
