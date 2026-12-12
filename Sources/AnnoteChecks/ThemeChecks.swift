import Foundation
import AnnoteCore

/// `ThemeGrouper` (owner, 2026-12-12): themes worked out from the items with fixed rules, no model. Synthetic items only, no vault.
/// What these cannot say is whether the names read well on a real person's notes. The shots tool prints the fixture's theme names for a person to judge.
@MainActor func themeGroupingChecks() {
    var next = 100
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    func it(_ note: String = "", title: String = "", app: String? = nil, site: String? = nil, file: String? = nil, window: String? = nil, minutes: Int = 0, id: Int? = nil) -> Item {
        let n = id ?? { next += 1; return next }()
        return Item(id: n, kind: app != nil || site != nil || file != nil ? .image : .note, title: title.isEmpty ? (note.isEmpty ? "Screenshot of \(app ?? "Notes")" : note) : title, created: base.addingTimeInterval(Double(minutes) * 60), note: note,
                    props: Props(file: file, site: site, app: app, window: window), project: "p")
    }
    func notes(_ words: [String]) -> [Item] { words.enumerated().map { i, w in it(w, minutes: i) } }
    func names(_ t: [LibraryTheme]) -> [String] { t.map { $0.isOther ? "(other)" : $0.name } }

    libCheck("themes: fewer than 3 items gives none", ThemeGrouper.group([]).isEmpty && ThemeGrouper.group(notes(["onboarding steps", "onboarding copy"])).isEmpty)
    let onboarding = notes(["Onboarding copy is too long", "Onboarding steps cut to three", "Onboarding tour removed", "Pricing table kept", "Settings icons"])
    let a = ThemeGrouper.group(onboarding)
    libCheck("themes: 3 notes sharing a word make one theme named for it", a.first?.name == "Onboarding" && a.first?.items.count == 3, "\(names(a))")
    libCheck("themes: the items of a theme are newest first", a.first.map { $0.items == onboarding.prefix(3).reversed().map(\.id) } ?? false, "\(String(describing: a.first?.items))")
    libCheck("themes: what fits no theme goes to Other, last", a.last?.isOther == true && a.last?.items.count == 2, "\(names(a))")
    libCheck("themes: a word in 2 items is no theme", ThemeGrouper.group(notes(["pricing page", "pricing table", "alpha", "beta", "gamma", "delta"])).isEmpty)
    libCheck("themes: a word in nearly every item is no theme", ThemeGrouper.group(notes(Array(repeating: "checkout flow", count: 9) + ["other"])).isEmpty, "\(names(ThemeGrouper.group(notes(Array(repeating: "checkout flow", count: 9) + ["other"]))))")
    let stopOnly = notes(["the screenshot of figma", "the screenshot of figma", "the screenshot of figma", "the screenshot of figma"])
    libCheck("themes: stop words and template words never name a theme", ThemeGrouper.group(stopOnly).isEmpty)
    let forms = ThemeGrouper.group(notes(["Cut a step", "Cutting the tour", "Cuts to copy", "Fresh idea", "Something else", "Totally different"]))
    let stemCases: [(String, String)] = [("cutting", "cut"), ("cuts", "cut"), ("boxes", "box"), ("matches", "match"), ("status", "status"), ("access", "access"), ("copies", "copy"), ("states", "state"), ("state", "state")]
    let stemBad = stemCases.filter { ThemeGrouper.stem($0.0) != $0.1 }.map { "\($0.0)->\(ThemeGrouper.stem($0.0))" }
    libCheck("themes: stems meet across forms", stemBad.isEmpty, "\(stemBad)")
    libCheck("themes: plural and -ing forms meet", forms.first.map { $0.items.count == 3 } ?? false, "\(names(forms))")

    let shots = (0..<4).map { it(app: "Safari", minutes: $0) } + [it(app: "Slack", minutes: 9), it(app: "Clipboard", minutes: 10)]
    let sh = ThemeGrouper.group(shots)
    libCheck("themes: noteless screenshots from one app group by the app", sh.first?.name == "Safari" && sh.first?.items.count == 4, "\(names(sh))")
    libCheck("themes: two screenshots from an app do not make a theme", ThemeGrouper.group(shots.filter { $0.props.app != "Safari" } + [shots[0], shots[1]]).allSatisfy { $0.name != "Slack" })
    libCheck("themes: a lone item and a noteless item with no source land in Other, last", sh.last?.isOther == true && sh.last?.items.count == 2, "\(names(sh))")
    libCheck("themes: the clipboard is not a source", ThemeGrouper.group((0..<5).map { it(app: "Clipboard", minutes: $0) }).isEmpty)
    libCheck("themes: no Other and no themes when nothing groups", ThemeGrouper.group(notes(["red", "green", "blue", "gold"])).isEmpty)

    let mixed = notes(["Onboarding copy", "Onboarding steps", "Onboarding tour", "Pricing table", "Pricing page", "Pricing tiers", "Lone note"]) + shots
    let m = ThemeGrouper.group(mixed)
    let placed: [Int] = m.flatMap { $0.items }
    libCheck("themes: every item is in exactly one theme, and the counts add up", placed.count == mixed.count && Set(placed) == Set(mixed.map(\.id)), "\(names(m))")
    var shuffledSame = true
    for k in 0..<6 {
        var rng = LibSplitMix(s: UInt64(k + 1)); var arr = mixed
        for i in stride(from: arr.count - 1, to: 0, by: -1) { arr.swapAt(i, Int(rng.next() * Double(i + 1)) % (i + 1)) }
        if ThemeGrouper.group(arr) != m { shuffledSame = false }
    }
    libCheck("themes: shuffled input gives the same output", shuffledSame)
    var repeatable = true
    for _ in 0..<20 where ThemeGrouper.group(mixed) != m { repeatable = false }
    libCheck("themes: 20 runs give the same output", repeatable)
    let real = m.filter { !$0.isOther }
    var ordered = true
    for k in 1..<max(1, real.count) {
        let p = real[k - 1], q = real[k]
        if !(p.items.count > q.items.count || (p.items.count == q.items.count && p.name < q.name)) { ordered = false }
    }
    libCheck("themes: real themes are ordered by size, then name", ordered, "\(names(m))")

    let nine = notes((0..<9).map { "topic\($0 / 3) idea\($0 % 3)" })
    let nineThemes = ThemeGrouper.group(nine).filter { !$0.isOther }
    libCheck("themes: 9 items give at most 3 themes", nineThemes.count <= 3, "\(nineThemes.count)")
    var many: [Item] = []; for g in 0..<30 { for k in 0..<3 { many.append(it("group\(g)word extra\(k)", minutes: g * 3 + k)) } }
    libCheck("themes: 90 items give at most 12 themes", ThemeGrouper.group(many).filter { !$0.isOther }.count <= ThemeGrouper.maxThemes)

    let before = ThemeGrouper.group(onboarding)
    let more = onboarding + [it("Onboarding video added", minutes: 30), it("Colour tokens", minutes: 31)]
    let after = ThemeGrouper.group(more)
    libCheck("themes: adding an item with a theme's word joins that theme", after.first?.name == "Onboarding" && after.first?.items.count == 4 && Set(after.first!.items).isSuperset(of: Set(before.first!.items)))
    libCheck("themes: and what was in Other stays in Other", Set(before.last?.items ?? []).isSubset(of: Set(after.last?.items ?? [])) && after.last?.isOther == true, "\(names(after))")

    let clash = notes(["Safari tweaks one", "Safari tweaks two", "Safari tweaks three"]) + (0..<3).map { it(app: "Safari", minutes: 20 + $0) }
    let clashed = ThemeGrouper.group(clash)
    let clashNames: [String] = clashed.map { $0.name.lowercased() }
    libCheck("themes: a name that a word and a source both give is not used twice", Set(clashNames).count == clashed.count, "\(clashNames)")
    libCheck("themes: a theme's id is stable, and Other has its own", m.map(\.id).count == Set(m.map(\.id)).count && m.last?.id == "other")
    libCheck("themes: letters with accents and capitals group with the plain word", ThemeGrouper.group(notes(["Café menu", "cafe hours", "CAFE photos", "x", "y", "z"])).first?.items.count == 3)
    libCheck("themes: Library words in the Themes view are checked for banned words", Words.everyString.contains(Words.Library.otherTheme))
}
