import Foundation
import CoreGraphics
@testable import AnnoteCore

// Fixtures: themes, relations, the canvas, the story, the picture editor's numbers, plain geometry.
// Floating point: sin, cos, pow, log and exp come from the platform's libm. The Rust port must match to 1e-9 for positions and to 1e-12 for
// colours, and exactly for integers, strings and orders. The README says so.

// MARK: Themes and relations

/// Synthetic notes. Same shape as the ones the Mac checks use. Nothing here is a real person's note.
private func themeItems() -> [Item] {
    var next = 100
    let base = FX.at(2026, 12, 1, 9, 0, 0)
    func it(_ note: String = "", title: String = "", app: String? = nil, site: String? = nil, file: String? = nil, window: String? = nil, branch: String? = nil, repo: String? = nil, quote: String? = nil, minutes: Int = 0, kind: Kind? = nil) -> Item {
        next += 1
        let k = kind ?? (app != nil || site != nil || file != nil ? .image : .note)
        let t = title.isEmpty ? (note.isEmpty ? "Screenshot of \(app ?? "Notes")" : note) : title
        return Item(id: next, kind: k, title: t, created: base.addingTimeInterval(Double(minutes) * 60), note: note, props: Props(repo: repo, branch: branch, site: site, quote: quote, app: app, window: window, dropped: nil).with(file: file), project: "p")
    }
    var out: [Item] = []
    for (i, n) in ["Onboarding copy is too long", "Onboarding steps cut to three", "Onboarding tour removed", "Pricing table kept", "Pricing page layout", "Pricing tiers renamed", "Settings icons", "Search is slow on mobile", "Search results cut off", "Search filter hidden"].enumerated() { out.append(it(n, minutes: i)) }
    for i in 0..<4 { out.append(it(app: "Safari", minutes: 20 + i)) }
    out.append(it(app: "Slack", minutes: 30)); out.append(it(app: "Clipboard", minutes: 31))
    out.append(it("Cutting the tour", minutes: 40)); out.append(it("Cuts to copy", minutes: 41)); out.append(it("Cut a step", minutes: 42))
    out.append(it("Accessibility contrast on buttons", window: "Button states", minutes: 50)); out.append(it("Accessibility labels missing", window: "Button states", minutes: 51)); out.append(it("Contrast of the error text", window: "Button states", minutes: 52))
    out.append(it("Café menu layout", minutes: 60)); out.append(it("Cafe menu colors", minutes: 61)); out.append(it("Menu of the cafe", minutes: 62))
    out.append(it("Fix crash on save", branch: "fix/crash-on-save", repo: "annote", minutes: 70, kind: .build)); out.append(it("Fix crash on load", branch: "fix/crash-on-load", repo: "annote", minutes: 71, kind: .build)); out.append(it("Crash report", minutes: 72))
    out.append(it(site: "example.com", quote: "Pricing should be simple", minutes: 80, kind: .text)); out.append(it(site: "example.com", quote: "Pricing is hard to read", minutes: 81, kind: .text)); out.append(it(site: "example.com", quote: "Simple pricing wins", minutes: 82, kind: .text))
    out.append(it("The the the and and", minutes: 90)); out.append(it("", minutes: 91, kind: .note)); out.append(it("日本語のメモ", minutes: 92)); out.append(it("Lone thought", minutes: 93))
    return out
}

private extension Props {
    func with(file: String?) -> Props { var p = self; p.file = file; return p }
}

func fixtureThemes(_ w: FixtureWriter) {
    let items = themeItems()
    func grouping(_ name: String, _ subset: [Item]) -> [String: Any] {
        let themes = ThemeGrouper.group(subset)
        return FX.kase(name, ["items": subset.map(FX.item)], ["themes": themes.map(FX.theme)])
    }
    // Several subsets, so size-dependent rules (cap, ubiquity) are covered.
    let sets: [(String, [Item])] = [
        ("empty", []), ("two items", Array(items.prefix(2))), ("onboarding only", Array(items.prefix(3))), ("first five", Array(items.prefix(5))), ("first ten", Array(items.prefix(10))),
        ("screenshots by app", items.filter { $0.props.app != nil }), ("cut forms", items.filter { $0.title.lowercased().contains("cut") }), ("accents", items.filter { $0.title.lowercased().contains("caf") || $0.title.lowercased().contains("menu") }),
        ("builds and crash", items.filter { $0.title.lowercased().contains("crash") }), ("quotes", items.filter { $0.kind == .text }), ("everything", items), ("everything, reversed", items.reversed()),
        ("everything twice the items", items + items.map { var c = $0; c.id += 1000; return c }),
    ]
    w.json("themes/group.json", ["note": "Items in, themes out (names, items newest first, Other last). The same in any input order. Names come from the most common surface form of a stem. UNVERIFIED for non-English text and for scripts without spaces: the Rust port must match these cases and report any difference.",
                                 "constants": ["minGroup": ThemeGrouper.minGroup, "maxThemes": ThemeGrouper.maxThemes, "ubiquity": ThemeGrouper.ubiquity], "cases": sets.map { grouping($0.0, $0.1) }])

    let stems = ["cutting", "cuts", "cut", "boxes", "box", "matches", "match", "status", "access", "copies", "copy", "states", "state", "running", "runs", "run", "hopping", "hoped", "hopes", "stopped", "sing", "ring", "bring", "thing", "bus", "gas", "this", "is", "ss", "ies", "ing", "ed", "es", "s", "ax", "axes", "dishes", "wishes", "buzzes", "fizzing", "glasses", "classes", "pass", "passes", "crashes", "fixed", "fixing", "designs", "designed", "designing", "analysis", "news", "series", "species", "ice", "icing", "needed", "feeding", "agreed", "tries", "tried", "trying", "lies", "dies", "movies", "cafes", "café", "日本語", ""]
    w.json("themes/stem.json", ["cases": stems.map { FX.kase($0.isEmpty ? "(empty)" : $0, ["word": $0], ThemeGrouper.stem($0)) }])

    let tokenTexts = ["Hello, World! 123 4567", "Café déjà vu", "the and for with this that", "A-B C_D e.f", "ab abc abcd", "１２３ 日本語 テスト", "ÀÉÎÕÜ ñandú", "straße STRASSE", "x\u{0301}yz", "", "   ", "it's don't", "emoji \u{1F600} words", "İstanbul ǅ", "tab\tand\nnewline", "UPPER lower MiXed", "a1b2 c3", "123abc abc123", "screenshot figma frame"]
    w.json("themes/tokens.json", ["note": "Text in, the words that count out: folded to lower case without accents, letters and digits only, at least 3 characters, not all digits, not a stop word. UNVERIFIED: Foundation's folding for non-Latin scripts.",
                                  "cases": tokenTexts.map { FX.kase($0.isEmpty ? "(empty)" : $0, ["text": $0], ThemeGrouper.tokens($0)) }])

    let titles = ["Screenshot", "Figma frame", "Screenshot of Safari", "Screenshots", "screenshot", "Figma frames", "Claude session", "Text from example.com", "My note", "", "Screenshot of ", "Figma frame in X", "Image file \"a.png\""]
    w.json("themes/template-title.json", ["cases": titles.map { FX.kase($0.isEmpty ? "(empty)" : $0, ["title": $0], ThemeGrouper.isTemplateTitle($0)) }])

    // What each item is read as: the texts and the source.
    w.json("themes/reading.json", ["note": "What the grouping reads from each item: `texts` (note, title unless it is a template, quote, window, file name, branch) and `source` (site, file, repo or app).",
                                   "cases": items.map { FX.kase(String($0.id), ["item": FX.item($0)], ["texts": ThemeGrouper.texts(of: $0), "source": orNull(ThemeGrouper.source(of: $0))]) }])

    // Relations: for each item, the items it is related to, and why.
    let themes = ThemeGrouper.group(items)
    let rel = ItemRelations(items: items, themes: themes)
    var relCases: [[String: Any]] = []
    for it in items.sorted(by: { $0.id < $1.id }) {
        let r = rel.related(to: it.id)
        relCases.append(FX.kase(String(it.id), ["id": it.id], ["related": r, "why": r.map { rel.why(it.id, $0) }]))
    }
    relCases.append(FX.kase("unknown item", ["id": 99999], ["related": rel.related(to: 99999), "why": [] as [Any]]))
    w.json("themes/relations.json", ["note": "Items and their themes in (the `everything` case of group.json), the related items out, strongest first, with the words and weights that tie them. Weights are printed to one decimal. A tie between two weights is broken by number.",
                                     "constants": ["limit": ItemRelations.limit, "minScore": ItemRelations.minScore, "sourceWeight": ItemRelations.sourceWeight, "minShared": ItemRelations.minShared, "keepFraction": ItemRelations.keepFraction],
                                     "input": ["items": items.map(FX.item), "themes": themes.map(FX.theme)], "cases": relCases])

    // The same items in a different order give the same relations.
    let shuffled = ItemRelations(items: items.reversed(), themes: themes.reversed())
    let same = items.allSatisfy { rel.related(to: $0.id) == shuffled.related(to: $0.id) }
    w.json("themes/relations-order.json", ["note": "Relations do not depend on input order. True in Swift.", "sameInAnyOrder": same])
}

// MARK: Canvas

func fixtureCanvas(_ w: FixtureWriter) {
    func theme(_ name: String, _ ids: [Int], other: Bool = false) -> LibraryTheme { LibraryTheme(name: name, items: ids, isOther: other) }
    let sets: [(String, [LibraryTheme])] = [
        ("none", []), ("empty theme", [theme("x", [])]), ("one theme one item", [theme("Solo", [101])]), ("one theme", [theme("Onboarding", Array(100...113))]),
        ("four themes", [theme("Onboarding", Array(100...113)), theme("Pricing", Array(120...124)), theme("Search", Array(130...132)), theme("", Array(140...143), other: true)]),
        ("long names", [theme("A very long theme name that wraps over several lines of text", Array(1...6)), theme("Short", Array(10...14)), theme("Another extremely long name with unbreakable-supercalifragilisticexpialidocious word", Array(20...24))]),
        ("many themes", (0..<12).map { theme("Theme \($0)", Array((200 + $0 * 20)..<(205 + $0 * 20 + $0 % 4))) } + [theme("", Array(900...905), other: true)]),
        ("unsorted ids", [theme("Mixed", [50, 10, 30, 20, 40]), theme("Other ids", [7, 3, 9, 1])]),
        ("big ids", [theme("Big", [1_000_000, 2_000_000_000, 4_294_967_297, 9_007_199_254_740_993])]),
        ("negative and zero ids", [theme("Odd", [-5, 0, 5])]),
    ]
    func cluster(_ c: ThemeCanvasLayout.Cluster) -> [String: Any] {
        ["themeID": c.themeID, "title": c.title, "isOther": c.isOther, "hub": FX.pt(c.hub), "titleRect": FX.rect(c.titleRect), "bounds": FX.rect(c.bounds),
         "cards": c.cards.map { ["id": $0.id, "rect": FX.rect($0.rect)] as [String: Any] }]
    }
    var cases: [[String: Any]] = []
    for (name, themes) in sets {
        let l = ThemeCanvasLayout.make(themes)
        cases.append(FX.kase(name, ["themes": themes.map(FX.theme)], ["clusters": l.clusters.map(cluster), "bounds": FX.rect(l.bounds), "owner": l.owner.sorted { $0.key < $1.key }.map { ["id": $0.key, "theme": $0.value] as [String: Any] }]))
    }
    w.json("canvas/layout.json", ["note": "Themes in, the canvas out. Rectangles are x, y, w, h in world points. Positions come from sin and cos: compare to 1e-9. The order of clusters and cards is part of the answer. `owner` is sorted by item number.",
                                  "constants": ["cardWidth": FX.d(ThemeCanvasLayout.cardWidth), "aspect": FX.d(ThemeCanvasLayout.aspect)], "cases": cases])

    let ids = [0, 1, 2, 3, 100, 101, 112, 1000, 99999, 1_000_000, 2_147_483_647, -1, -100, 4_294_967_296, Int.max, Int.min]
    w.json("canvas/card-size.json", ["note": "A card's size is fixed by its number through a hash (a 64-bit integer mix). Integer arithmetic wraps. This case is exact.", "cases": ids.map { FX.kase(String($0), ["id": $0], FX.size(ThemeCanvasLayout.cardSize($0))) }])

    var mix: [[String: Any]] = []
    for (a, b) in [(0, 0), (1, 7), (100, 7), (-1, 7), (Int.max, 7), (Int.min, 0), (5, 1000), (12345, 678)] { mix.append(FX.kase("\(a),\(b)", ["a": a, "b": b], ["mix": String(ThemeCanvasLayout.mix(a, b)), "unit": Double(ThemeCanvasLayout.unit(a, b))])) }
    w.json("canvas/mix.json", ["note": "The integer mix behind the sizes and the spiral. `mix` is a 64-bit unsigned integer written as a string. `unit` is mix >> 11 over 2^53 and is exact.", "cases": mix])

    let names = ["", "A", "Onboarding", "Search", "Two words", "Many many words in one name", "Supercalifragilisticexpialidocious", "A very long theme name that wraps over several lines of text", "日本語", String(repeating: "word ", count: 40), "Other"]
    w.json("canvas/title.json", ["note": "How a name is set. `wrap` is the width in canvas points at the base size and `lines` the line count (an estimate from the word lengths). `style` is at several zoom scales.",
                                 "cases": names.map { n in
                                    let wr = ThemeCanvasLayout.titleWrap(n), room = ThemeCanvasLayout.titleRoom(n)
                                    return FX.kase(n.isEmpty ? "(empty)" : String(n.prefix(30)), ["name": n],
                                                   ["wrap": FX.d(wr.width), "lines": wr.lines, "room": FX.size(room),
                                                    "style": [0.05, 0.2, 0.5, 1.0, 1.5, 3.0].map { s in let t = ThemeCanvasLayout.titleStyle(name: n, scale: CGFloat(s)); return ["scale": s, "font": FX.d(t.font), "countFont": FX.d(t.countFont), "wrap": FX.d(t.wrap)] as [String: Any] }])
                                 }])

    // Links between cards.
    let themes = sets[4].1
    let layout = ThemeCanvasLayout.make(themes)
    let linkSets: [(String, Int, [Int])] = [("from 101 to three", 101, [105, 121, 142, 9999, 101]), ("unknown source", 9999, [100]), ("no others", 101, []), ("same theme", 100, [101, 102]), ("far apart", 100, [143, 132])]
    w.json("canvas/links.json", ["note": "Lines from a card to related cards, edge to edge. Uses the `four themes` layout.",
                                 "cases": linkSets.map { n, id, to in FX.kase(n, ["from": id, "to": to, "themes": "four themes"], layout.links(from: id, to: to).map { ["id": $0.id, "from": FX.pt($0.from), "to": FX.pt($0.to)] as [String: Any] }) }])

    let r = CGRect(x: 10, y: 20, width: 200, height: 125)
    let edge: [(String, CGPoint)] = [("right", CGPoint(x: 500, y: 82.5)), ("left", CGPoint(x: -500, y: 82.5)), ("up", CGPoint(x: 110, y: -500)), ("down", CGPoint(x: 110, y: 900)), ("diagonal", CGPoint(x: 500, y: 500)), ("centre", CGPoint(x: 110, y: 82.5)), ("near", CGPoint(x: 111, y: 83)), ("steep", CGPoint(x: 112, y: 1000)), ("flat", CGPoint(x: 1000, y: 84))]
    w.json("canvas/edge-point.json", ["cases": edge.map { FX.kase($0.0, ["rect": FX.rect(r), "toward": FX.pt($0.1)], FX.pt(ThemeCanvasLayout.edgePoint(of: r, toward: $0.1))) }])

    // Focus.
    var focus: [[String: Any]] = []
    for (n, f) in [("none", ThemeFocus.none), ("item on canvas", .item(101)), ("item not on canvas", .item(9999))] {
        let rel: (Int) -> [Int] = { $0 == 101 ? [105, 121] : [] }
        focus.append(FX.kase(n, ["focus": n, "related": "101 is related to 105 and 121"], ["focused": orNull(f.focused(in: layout)), "isFocused101": f.isFocused(item: 101, in: layout), "links": f.links(in: layout, related: rel).map { $0.id }]))
    }
    w.json("canvas/focus.json", ["cases": focus])

    // The window onto the canvas.
    let world = CGRect(x: -400, y: -300, width: 1200, height: 800)
    let vp = CGSize(width: 1000, height: 700)
    var v: [[String: Any]] = []
    func view(_ c: CanvasView) -> [String: Any] { ["scale": FX.d(c.scale), "offset": FX.pt(c.offset)] }
    func v1(_ name: String, _ input: [String: Any], _ out: Any) { v.append(FX.kase(name, input, out)) }
    let home = CanvasView.home(world, in: vp)
    v1("home", ["world": FX.rect(world), "viewport": FX.size(vp)], view(home))
    v1("home of a small world", ["world": FX.rect(CGRect(x: 0, y: 0, width: 300, height: 200)), "viewport": FX.size(vp)], view(CanvasView.home(CGRect(x: 0, y: 0, width: 300, height: 200), in: vp)))
    v1("home of a huge world", ["world": FX.rect(CGRect(x: 0, y: 0, width: 50000, height: 40000)), "viewport": FX.size(vp)], view(CanvasView.home(CGRect(x: 0, y: 0, width: 50000, height: 40000), in: vp)))
    v1("home of nothing", ["world": FX.rect(.zero), "viewport": FX.size(vp)], view(CanvasView.home(.zero, in: vp)))
    for (n, wd, vw) in [("fit", world, vp), ("fit small", CGRect(x: 0, y: 0, width: 100, height: 100), vp), ("fit zero width", CGRect(x: 0, y: 0, width: 0, height: 100), vp), ("fit zero viewport", world, CGSize.zero), ("fit tiny viewport", world, CGSize(width: 100, height: 100)), ("fit huge world", CGRect(x: 0, y: 0, width: 1e7, height: 1e7), vp)] {
        v1(n, ["world": FX.rect(wd), "viewport": FX.size(vw)], FX.d(CanvasView.fitScale(of: wd, in: vw)))
    }
    let cv = CanvasView(scale: 0.8, offset: CGPoint(x: 100, y: 50))
    v1("toScreen", ["view": view(cv), "world": FX.pt(CGPoint(x: 30, y: 40))], FX.pt(cv.toScreen(CGPoint(x: 30, y: 40))))
    v1("toWorld", ["view": view(cv), "screen": FX.pt(CGPoint(x: 124, y: 82))], FX.pt(cv.toWorld(CGPoint(x: 124, y: 82))))
    v1("toScreen rect", ["view": view(cv), "rect": FX.rect(CGRect(x: 10, y: 20, width: 200, height: 125))], FX.rect(cv.toScreen(CGRect(x: 10, y: 20, width: 200, height: 125))))
    v1("panned", ["view": view(cv), "by": FX.size(CGSize(width: -30, height: 12))], view(cv.panned(by: CGSize(width: -30, height: 12))))
    for (f, a, m) in [(1.5, CGPoint(x: 500, y: 350), 0.1), (0.5, CGPoint(x: 500, y: 350), 0.3), (100.0, CGPoint(x: 0, y: 0), 0.1), (0.001, CGPoint(x: 999, y: 699), 0.05), (1.0, CGPoint(x: 10, y: 10), 0.1), (2.0, CGPoint(x: 500, y: 350), 0.9)] {
        v1("zoomed by \(f) min \(m)", ["view": view(cv), "factor": f, "anchor": FX.pt(a), "minScale": m], view(cv.zoomed(by: CGFloat(f), about: a, minScale: CGFloat(m))))
    }
    v1("zoomed to 5", ["view": view(cv), "to": 5.0, "anchor": FX.pt(CGPoint(x: 500, y: 350)), "minScale": 0.1], view(cv.zoomed(to: 5, about: CGPoint(x: 500, y: 350), minScale: 0.1)))
    for big in [0.04, 0.2, 0.7, 1.5, 3.0] {
        v1("stops, big \(big)", ["big": big], (0...3).map { FX.d(CanvasView.stopScale($0, big: CGFloat(big))) })
    }
    v1("stopScale clamps k", ["big": 0.3], [FX.d(CanvasView.stopScale(-1, big: 0.3)), FX.d(CanvasView.stopScale(7, big: 0.3))])
    for s in [0.03, 0.1, 0.3, 0.5, 0.7, 1.0, 1.5, 2.0, 5.0, -1.0, 0.0] {
        v1("nearestStop \(s)", ["scale": s, "big": 0.2], CanvasView.nearestStop(scale: CGFloat(s), big: 0.2))
    }
    v1("nearestStop with big at close-up", ["scale": 1.0, "big": 1.5], CanvasView.nearestStop(scale: 1.0, big: 1.5))
    let target = CanvasView(scale: 1.5, offset: CGPoint(x: -300, y: -200))
    for t in [0.0, 0.25, 0.5, 1.0] { v1("blended t=\(t)", ["from": view(home), "to": view(target), "t": t, "viewport": FX.size(vp)], view(home.blended(to: target, t: CGFloat(t), in: vp))) }
    for (n, c) in [("on screen", home), ("far left", CanvasView(scale: 1, offset: CGPoint(x: -5000, y: 0))), ("far right", CanvasView(scale: 1, offset: CGPoint(x: 5000, y: 0))), ("far up", CanvasView(scale: 1, offset: CGPoint(x: 0, y: -5000))), ("far down", CanvasView(scale: 1, offset: CGPoint(x: 0, y: 5000))), ("far corner", CanvasView(scale: 0.5, offset: CGPoint(x: 9000, y: 9000)))] {
        v1("keeping: \(n)", ["view": view(c), "world": FX.rect(world), "viewport": FX.size(vp), "margin": 140], view(c.keeping(world, in: vp)))
    }
    v1("keeping: empty world", ["view": view(cv), "world": FX.rect(.zero), "viewport": FX.size(vp)], view(cv.keeping(.zero, in: vp)))
    v1("keeping: margin 500", ["view": view(CanvasView(scale: 1, offset: CGPoint(x: -5000, y: 0))), "world": FX.rect(world), "viewport": FX.size(vp), "margin": 500], view(CanvasView(scale: 1, offset: CGPoint(x: -5000, y: 0)).keeping(world, in: vp, margin: 500)))
    w.json("canvas/view.json", ["note": "Zoom and pan. Screen = world * scale + offset. Positions and scales to 1e-9.", "constants": ["maxScale": FX.d(CanvasView.maxScale), "floorScale": FX.d(CanvasView.floorScale), "closeUpScale": FX.d(CanvasView.closeUpScale), "bigPictureCap": FX.d(CanvasView.bigPictureCap)], "cases": v])
}

// MARK: Story

func fixtureStory(_ w: FixtureWriter) {
    let base = FX.at(2026, 12, 1, 9)
    func it(_ id: Int, _ title: String, _ note: String, minutes: Int = 0, kind: Kind = .note) -> Item { Item(id: id, kind: kind, title: title, created: base.addingTimeInterval(Double(minutes) * 60), note: note, project: "p") }
    let items = [it(101, "First", "Cut the tour", minutes: 0), it(102, "Second", "", minutes: 5), it(103, "", "Untitled note", minutes: 10, kind: .image), it(104, String(repeating: "T", count: 100), String(repeating: "word ", count: 80), minutes: 15), it(105, "Same time", "a", minutes: 20), it(106, "Same time too", "b", minutes: 20)]
    let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })

    func s(_ e: [StoryEntry]) -> Story { Story(title: "Story", entries: e) }
    var ops: [[String: Any]] = []
    func op(_ name: String, _ start: Story, _ args: [String: Any], _ f: (inout Story) -> Any?) {
        var st = start
        let r = f(&st)
        ops.append(FX.kase(name, ["story": FX.story(start), "args": args], ["story": FX.story(st), "result": orNull(r), "itemIDs": st.itemIDs]))
    }
    let base1 = s([.item(101), .section("A"), .item(102), .item(103), .section("B"), .item(104), .section("A"), .item(105)])
    op("place at the end", s([.item(101)]), ["id": 102], { $0.place(102); return nil })
    op("place moves an existing item", base1, ["id": 101, "at": 5], { $0.place(101, at: 5); return nil })
    op("place at index past the end", base1, ["id": 109, "at": 99], { $0.place(109, at: 99); return nil })
    op("place at negative index", base1, ["id": 109, "at": -5], { $0.place(109, at: -5); return nil })
    op("remove", base1, ["id": 103], { $0.remove(103); return nil })
    op("remove absent", base1, ["id": 999], { $0.remove(999); return nil })
    for (n, e, by) in [("item down", StoryEntry.item(102), 1), ("item up", .item(102), -1), ("item up past the top", .item(101), -3), ("item down past the end", .item(105), 4), ("section up", .section("B"), -1), ("absent", .item(999), 1), ("zero", .item(102), 0)] {
        op("move \(n)", base1, ["entry": FX.entry(e), "by": by], { $0.move(e, by: by); return nil })
    }
    for (n, text, at) in [("add section", "  New   section  ", Optional(2)), ("add section at the end", "End", nil), ("add empty section", "   ", nil), ("add long section", String(repeating: "S", count: 100), nil), ("add section past the end", "P", Optional(99)), ("add section before the start", "Q", Optional(-4))] {
        op(n, base1, ["text": text, "at": orNull(at)], { $0.addSection(text, at: at) })
    }
    op("remove section", base1, ["index": 1], { $0.removeSection(at: 1); return nil })
    op("remove section on an item row does nothing", base1, ["index": 0], { $0.removeSection(at: 0); return nil })
    op("remove section out of range", base1, ["index": 50], { $0.removeSection(at: 50); return nil })
    var groups: [[String: Any]] = []
    for row in [-1, 0, 1, 4, 6, 7, 8, 20] { let g = base1.group(at: row); groups.append(FX.kase("group at \(row)", ["story": FX.story(base1), "row": row], orNull(g.map { ["lower": $0.lowerBound, "upper": $0.upperBound] as [String: Any] }))) }
    for row in [-1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 20] { groups.append(FX.kase("headingRow of \(row)", ["story": FX.story(base1), "row": row], orNull(base1.headingRow(ofItemAt: row)))) }
    w.json("story/group.json", ["note": "The rows a heading owns, and the heading an item sits under. Row numbers are positions in `entries`.", "cases": groups])
    for (row, by) in [(1, 1), (1, -1), (4, -1), (4, 1), (6, -1), (6, 1), (6, 5), (1, -5), (0, 1), (2, 1), (1, 0)] {
        op("moveGroup row \(row) by \(by)", base1, ["row": row, "by": by], { Optional($0.moveGroup(at: row, by: by)) })
    }
    op("remove heading keeping items", base1, ["row": 4], { $0.removeHeadingKeepingItems(at: 4); return nil })
    op("remove heading on an item does nothing", base1, ["row": 2], { $0.removeHeadingKeepingItems(at: 2); return nil })
    op("rename section", base1, ["row": 1, "text": "  Renamed   heading "], { $0.renameSection(at: 1, to: "  Renamed   heading ") })
    op("rename section to empty", base1, ["row": 1, "text": " "], { $0.renameSection(at: 1, to: " ") })
    op("rename an item row", base1, ["row": 0, "text": "x"], { $0.renameSection(at: 0, to: "x") })
    for (id, row) in [(101, 4), (101, 1), (105, 1), (105, 6), (999, 1), (102, 1), (104, 4), (103, 6), (101, 2)] {
        op("place \(id) under heading row \(row)", base1, ["id": id, "row": row], { $0.place(id, underHeadingAt: row); return nil })
    }
    op("add theme", s([.item(101)]), ["name": "Onboarding", "items": [102, 103, 105, 106, 101]], { $0.add(theme: "Onboarding", items: [byID[102]!, byID[103]!, byID[105]!, byID[106]!, byID[101]!]); return nil })
    op("add theme with nothing new", s([.item(101), .item(102)]), ["name": "T", "items": [101, 102]], { $0.add(theme: "T", items: [byID[101]!, byID[102]!]); return nil })
    op("add theme with an empty name", s([]), ["name": "  ", "items": [102]], { $0.add(theme: "  ", items: [byID[102]!]); return nil })
    op("present drops numbers whose item is gone", base1, ["existing": [101, 103, 105]], { st in st = st.present([101, 103, 105]); return nil })
    w.json("story/edit.json", ["note": "Edits to an Arrange list. Story in, story out. An item is in the story once.", "constants": ["sectionMax": Story.sectionMax], "cases": ops])

    var outl: [[String: Any]] = []
    let st = s([.item(101), .item(102), .section("Mid"), .item(103), .item(104), .item(999), .section("End"), .item(105)])
    outl.append(FX.kase("outline", ["story": FX.story(st), "items": items.map(FX.item)], st.outline(byID)))
    outl.append(FX.kase("outline of nothing", ["story": FX.story(s([])), "items": []], s([]).outline([:])))
    outl.append(FX.kase("outline starting with a section", ["story": FX.story(s([.section("Top"), .item(101)])), "items": items.map(FX.item)], s([.section("Top"), .item(101)]).outline(byID)))
    let np = s([.item(101), .item(104)]).notPlaced(items)
    outl.append(FX.kase("not placed", ["story": FX.story(s([.item(101), .item(104)])), "items": items.map(FX.item)], np.map(\.id)))
    w.json("story/outline.json", ["note": "Copy outline: each section, then `#number title: note` per item. Items that are gone are skipped. An item with no title shows its kind. Titles are cut at 80 and notes at 280. `notPlaced` is newest first, ties by number descending.", "cases": outl])

    // The file.
    let files = ["---\nversion: 1\ntitle: \"My story\"\n---\n# \"Section\"\n#101\n#102\n", "---\nversion: 2\ntitle: \"x\"\n---\n#101\n", "---\nversion: 0\ntitle: \"x\"\n---\n#101\n", "---\ntitle: \"x\"\n---\n#101\n", "#101\n",
                 "---\nversion: 1\n---\n#101\n#101\n#102\n", "---\nversion: 1\ntitle: \"T\"\n---\n# \"A\"\n# not json\n#abc\n#\n#-5\n#103\nplain text\n", "---\nversion: 1\ntitle: \"T\"\n---\n# \"  \"\n# \"ok\"\n", "---\nversion: 1\ntitle: 5\n---\n#101\n", "---\nversion: 1\ntitle: \"T\"\n", "", "---\nversion: 1\ntitle: \"T\"\n---\n"]
    var fcases: [[String: Any]] = []
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("annote-story-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let store = StoryStore(root: tmp)
    for (i, text) in files.enumerated() {
        let u = store.url("p", slug: "s\(i)")
        try! FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! text.write(to: u, atomically: true, encoding: .utf8)
        let loaded = store.load(project: "p", slug: "s\(i)")
        fcases.append(FX.kase("file \(i)", ["text": text], ["story": orNull(loaded.map(FX.story)), "isNewer": store.isNewer(project: "p", slug: "s\(i)")]))
    }
    let stories = [s([]), Story(title: "A \"quoted\" / title", entries: [.section("Sect/ion \"q\""), .item(101), .item(5), .section("é 日本")])]
    var enc: [[String: Any]] = []
    for (i, sty) in stories.enumerated() { enc.append(FX.kase("story \(i)", ["story": FX.story(sty)], store.encode(sty))) }
    w.json("story/file.json", ["note": "The story file. Text in, story out (null: no story). A newer version is not read and never rewritten. A repeated item is kept once. A bad line is skipped. `encode` is byte for byte.", "version": StoryStore.version, "decode": fcases, "encode": enc])

    var ids: [[String: Any]] = []
    let rs = s([.section("A"), .item(1), .section("A"), .item(2), .section("B"), .section("A"), .item(3)])
    ids.append(FX.kase("row ids", ["story": FX.story(rs)], rs.rowIDs.map { r -> [String: Any] in switch r { case .item(let n): return ["item": n]; case .section(let t, let k): return ["section": t, "occurrence": k] } }))
    w.json("story/row-ids.json", ["note": "A stable identity for each row. A heading is its words plus how many headings with the same words sit above it.", "cases": ids])
}

// MARK: Picture editor numbers

func fixturePicture(_ w: FixtureWriter) {
    let colors: [(String, RGB)] = [("white", RGB(1, 1, 1)), ("black", RGB(0, 0, 0)), ("red", RGB(1, 0, 0)), ("green", RGB(0, 1, 0)), ("blue", RGB(0, 0, 1)), ("mid grey", RGB(0.5, 0.5, 0.5)), ("dark grey", RGB(0.1, 0.1, 0.1)), ("a tint", RGB(0.9, 0.85, 0.7)), ("hex 336699", RGB(hex: 0x336699)), ("hex ffffff", RGB(hex: 0xFFFFFF)), ("hex 000000", RGB(hex: 0))]
    func o(_ c: RGB) -> [String: Any] { let k = c.oklch; return ["L": k.L, "C": k.C, "H": k.H, "luma": c.luma] }
    w.json("picture/rgb-to-oklch.json", ["note": "sRGB (0 to 1) in, OKLCH and Rec. 709 luma out. Compare to 1e-12. Hue means nothing when chroma is near 0.", "cases": colors.map { FX.kase($0.0, FX.rgb($0.1), o($0.1)) }])
    let lch: [(Double, Double, Double)] = [(0.5, 0, 0), (0.975, 0.003, 262), (0.915, 0.008, 258), (0.2, 0.05, 40), (0.9, 0.2, 130), (0, 0, 0), (1, 0, 90), (0.7, 0.3, 300), (1.2, 0.1, 10), (-0.1, 0.1, 10), (0.6, 0.1, 400), (0.6, 0.1, -30)]
    w.json("picture/oklch-to-rgb.json", ["note": "OKLCH in, sRGB out, each channel clipped to 0 to 1 and gamma encoded.", "cases": lch.map { l, c, h in FX.kase("\(l) \(c) \(h)", ["L": l, "C": c, "H": h], FX.rgb(RGB(L: l, C: c, H: h))) }])
    w.json("picture/hex.json", ["cases": [0x000000, 0xFFFFFF, 0x336699, 0xFF0000, 0x00FF00, 0x0000FF, 0x123456].map { FX.kase(String($0, radix: 16), ["hex": $0], FX.rgb(RGB(hex: UInt32($0)))) }])

    func stop(_ s: Backdrop.Stop) -> [String: Any] { ["at": s.at, "color": FX.rgb(s.color)] }
    func glow(_ g: Backdrop.Glow) -> [String: Any] { ["x": g.x, "y": g.y, "radius": g.radius, "color": FX.rgb(g.color), "alpha": g.alpha] }
    func backdrop(_ b: Backdrop) -> [String: Any] { ["from": FX.pt(b.from), "to": FX.pt(b.to), "stops": b.stops.map(stop), "glows": b.glows.map(glow), "grain": b.grain, "shadow": FX.rgb(b.shadow), "isLight": b.isLight] }
    w.json("picture/presets.json", ["note": "Every preset backdrop: gradient stops (mixed in OKLCH and eased), glows, grain, shadow colour. Compare colours to 1e-12.",
                                    "cases": PictureBackground.Preset.allCases.map { FX.kase($0.rawValue, ["preset": $0.rawValue], ["title": $0.title, "backdrop": backdrop($0.backdrop)]) }])
    let ramps: [(String, RGB, RGB, Int)] = [("white to grey", RGB(1, 1, 1), RGB(0.5, 0.5, 0.5), 7), ("red to blue", RGB(1, 0, 0), RGB(0, 0, 1), 7), ("grey takes the other's hue", RGB(0.5, 0.5, 0.5), RGB(0.2, 0.3, 0.8), 5), ("two steps", RGB(0, 0, 0), RGB(1, 1, 1), 2), ("one step becomes two", RGB(0, 0, 0), RGB(1, 1, 1), 1), ("zero steps becomes two", RGB(0, 0, 0), RGB(1, 1, 1), 0), ("short way round the wheel", RGB(L: 0.7, C: 0.1, H: 350), RGB(L: 0.7, C: 0.1, H: 10), 5), ("long hue gap", RGB(L: 0.7, C: 0.1, H: 20), RGB(L: 0.7, C: 0.1, H: 200), 5)]
    w.json("picture/ramp.json", ["cases": ramps.map { FX.kase($0.0, ["a": FX.rgb($0.1), "b": FX.rgb($0.2), "steps": $0.3], Backdrop.ramp($0.1, $0.2, steps: $0.3).map(stop)) }])
    let others: [(String, PictureBackground)] = [("colour", .color(RGB(0.2, 0.4, 0.6))), ("image stands in", .image("bg-0a1b2c3d.png"))]
    w.json("picture/other-backdrops.json", ["cases": others.map { FX.kase($0.0, [:] as [String: Any], backdrop($0.1.backdrop)) }])

    // Retired presets and stored styles.
    let stored = ["{\"background\":{\"preset\":{\"_0\":\"mist\"}}}", "\"mist\"", "{}", "not json"]
    _ = stored
    var retired: [[String: Any]] = []
    for name in ["mist", "blush", "slate", "dusk", "cobalt", "aurora", "ember", "ink", "unknown", "", "MIST"] {
        let p = try? JSONDecoder().decode(PictureBackground.Preset.self, from: Data("\"\(name)\"".utf8))
        retired.append(FX.kase(name.isEmpty ? "(empty)" : name, ["name": name], p?.rawValue ?? "mist"))
    }
    w.json("picture/retired-presets.json", ["note": "A preset name from an earlier build gives the preset that stands in for it. An unknown name gives Mist.", "cases": retired])

    // Layout.
    var styles: [(String, PictureStyle)] = []
    func st(_ f: (inout PictureStyle) -> Void) -> PictureStyle { var s = PictureStyle(); f(&s); return s }
    styles.append(("default", PictureStyle()))
    styles.append(("no padding", st { $0.padding = 0 })); styles.append(("full padding", st { $0.padding = 100 })); styles.append(("no corners", st { $0.corners = 0 })); styles.append(("full corners", st { $0.corners = 100 }))
    styles.append(("no shadow", st { $0.shadow = 0 })); styles.append(("full shadow", st { $0.shadow = 100; $0.softness = 100; $0.distance = 100 })); styles.append(("flat", st { $0.shadow = 0; $0.softness = 0; $0.distance = 0; $0.padding = 0; $0.corners = 0 }))
    styles.append(("wide", st { $0.size = .wide })); styles.append(("standard", st { $0.size = .standard })); styles.append(("square", st { $0.size = .square }))
    styles.append(("custom", st { $0.size = .custom; $0.customWidth = 1600; $0.customHeight = 1000 })); styles.append(("custom small", st { $0.size = .custom; $0.customWidth = 64; $0.customHeight = 64 })); styles.append(("custom huge", st { $0.size = .custom; $0.customWidth = 6144; $0.customHeight = 6144 }))
    styles.append(("custom out of range", st { $0.size = .custom; $0.customWidth = 99999; $0.customHeight = -5 })); styles.append(("sliders out of range", st { $0.padding = 500; $0.corners = -20; $0.shadow = .nan; $0.softness = .infinity; $0.distance = 50 }))
    styles.append(("wide with padding", st { $0.size = .wide; $0.padding = 80 }))
    let pictures: [CGSize] = [CGSize(width: 1586, height: 1026), CGSize(width: 100, height: 100), CGSize(width: 1, height: 1), CGSize(width: 0, height: 0), CGSize(width: 4000, height: 300), CGSize(width: 300, height: 4000), CGSize(width: 6000, height: 4000), CGSize(width: 12000, height: 9000), CGSize(width: 2880, height: 1800), CGSize(width: 1920.5, height: 1080.5)]
    var lay: [[String: Any]] = []
    func styleJSON(_ s: PictureStyle) -> [String: Any] {
        func f(_ v: Double) -> Any { v.isFinite ? v : (v.isNaN ? "nan" : (v > 0 ? "inf" : "-inf")) }
        var bg: [String: Any]
        switch s.background { case .preset(let p): bg = ["preset": p.rawValue]; case .color(let c): bg = ["color": FX.rgb(c)]; case .image(let n): bg = ["image": n] }
        return ["background": bg, "padding": f(s.padding), "corners": f(s.corners), "shadow": f(s.shadow), "softness": f(s.softness), "distance": f(s.distance), "size": s.size.rawValue, "customWidth": s.customWidth, "customHeight": s.customHeight]
    }
    for (n, s) in styles { for p in pictures {
        let l = s.layout(for: p)
        lay.append(FX.kase("\(n), \(p.width)x\(p.height)", ["style": styleJSON(s), "picture": FX.size(p)],
                           ["canvas": FX.size(l.canvas), "picture": FX.rect(l.picture), "radius": FX.d(l.radius), "shadowAlpha": FX.d(l.shadowAlpha), "shadowBlur": FX.d(l.shadowBlur), "shadowOffset": FX.d(l.shadowOffset)]))
    } }
    w.json("picture/layout.json", ["note": "The editor's look and the picture's size in pixels in, where everything goes out (canvas size, the picture's rectangle, corner radius, shadow). Rounding follows Swift's .rounded() (half away from zero) and ceil. A NaN or infinite slider is read as 0 and then clamped. The saved file is never above `maxSide` on its long side.",
                                  "constants": ["maxSide": FX.d(PictureStyle.maxSide), "customMin": PictureStyle.customRange.lowerBound, "customMax": PictureStyle.customRange.upperBound], "cases": lay])
    var clamp: [[String: Any]] = []
    for (n, s) in styles { let c = s.clamped(); clamp.append(FX.kase(n, ["style": styleJSON(s)], styleJSON(c))) }
    var bad = PictureStyle(); bad.background = .image("../../etc/passwd")
    clamp.append(FX.kase("a background name that could be a path is replaced", ["style": styleJSON(bad)], styleJSON(bad.clamped())))
    var good = PictureStyle(); good.background = .image("bg-0a1b2c3d.png")
    clamp.append(FX.kase("a valid background name stays", ["style": styleJSON(good)], styleJSON(good.clamped())))
    w.json("picture/clamp.json", ["cases": clamp])

    let ratios = PictureSize.allCases.map { FX.kase($0.rawValue, ["size": $0.rawValue], orNull($0.ratio.map { FX.d($0) })) }
    w.json("picture/size-ratio.json", ["cases": ratios])

    // Export names.
    var names: [[String: Any]] = []
    for (n, taken) in [("none taken", Set<String>()), ("first taken", ["Annote 112.png"]), ("first two taken", ["Annote 112.png", "Annote 112 2.png"]), ("only second taken", ["Annote 112 2.png"]), ("999 taken", Set((1...2000).map { $0 == 1 ? "Annote 112.png" : "Annote 112 \($0).png" }))] as [(String, Set<String>)] {
        names.append(FX.kase(n, ["id": 112, "taken": (taken.count < 10 ? taken.sorted() : ["Annote 112.png", "Annote 112 2.png to Annote 112 2000.png"]) as [String]], PictureExport.fileName(for: 112, isTaken: { taken.contains($0) })))
    }
    w.json("picture/export-name.json", ["note": "'Annote 112.png', then 'Annote 112 2.png', 'Annote 112 3.png'. The tries stop at the first free name, or at number 1000, which is returned even if taken.", "cases": names])
    let sizes: [CGSize] = [CGSize(width: 1586, height: 1026), CGSize(width: 0, height: 0), CGSize(width: 999.5, height: 1000.4), CGSize(width: 1_234_567, height: 12), CGSize(width: 1, height: 1), CGSize(width: 1000, height: 10000), CGSize(width: 0.5, height: 1.5), CGSize(width: 2.5, height: 3.5)]
    w.json("picture/readout.json", ["note": "'1,586 x 1,026': each side is rounded half away from zero (Swift's .rounded()), then written with a comma between thousands (en_US), and a plain x between.", "cases": sizes.map { FX.kase("\($0.width)x\($0.height)", ["size": FX.size($0)], PictureExport.readout($0)) }])

    // Zoom and swipe.
    let content = CGSize(width: 800, height: 600), box = CGSize(width: 400, height: 300)
    var z: [[String: Any]] = []
    func zj(_ p: PictureZoom) -> [String: Any] { ["scale": FX.d(p.scale), "offset": FX.pt(p.offset), "isZoomed": p.isZoomed] }
    let zc = PictureZoom(scale: 3, offset: CGPoint(x: 100, y: -50))
    for (n, s) in [("scale 1", 1.0), ("scale 2", 2.0), ("scale 8", 8.0), ("scale 0.5", 0.5)] { z.append(FX.kase("limit \(n)", ["content": FX.size(content), "viewport": FX.size(box), "scale": s], FX.size(PictureZoom.limit(content: content, scale: CGFloat(s), in: box)))) }
    z.append(FX.kase("clamped inside", ["zoom": zj(zc), "content": FX.size(content), "viewport": FX.size(box)], zj(zc.clamped(content: content, in: box))))
    let far = PictureZoom(scale: 3, offset: CGPoint(x: 9999, y: -9999))
    z.append(FX.kase("clamped far", ["zoom": zj(far), "content": FX.size(content), "viewport": FX.size(box)], zj(far.clamped(content: content, in: box))))
    z.append(FX.kase("clamped at scale 1 resets", ["zoom": zj(PictureZoom(scale: 1, offset: CGPoint(x: 5, y: 5))), "content": FX.size(content), "viewport": FX.size(box)], zj(PictureZoom(scale: 1, offset: CGPoint(x: 5, y: 5)).clamped(content: content, in: box))))
    z.append(FX.kase("panned", ["zoom": zj(zc), "by": FX.size(CGSize(width: 30, height: 30)), "content": FX.size(content), "viewport": FX.size(box)], zj(zc.panned(by: CGSize(width: 30, height: 30), content: content, in: box))))
    z.append(FX.kase("panned past the edge", ["zoom": zj(zc), "by": FX.size(CGSize(width: 900, height: -900)), "content": FX.size(content), "viewport": FX.size(box)], zj(zc.panned(by: CGSize(width: 900, height: -900), content: content, in: box))))
    z.append(FX.kase("panned at scale 1 does nothing", ["zoom": zj(PictureZoom()), "by": FX.size(CGSize(width: 30, height: 30)), "content": FX.size(content), "viewport": FX.size(box)], zj(PictureZoom().panned(by: CGSize(width: 30, height: 30), content: content, in: box))))
    for (f, a) in [(2.0, CGPoint(x: 50, y: 20)), (0.1, CGPoint.zero), (100.0, CGPoint(x: -80, y: 40)), (0.0, CGPoint.zero), (-1.0, CGPoint.zero), (Double.nan, CGPoint.zero), (1.0, CGPoint(x: 10, y: 10)), (4.0, CGPoint(x: 199, y: 149))] {
        z.append(FX.kase("zoomed by \(f)", ["zoom": zj(PictureZoom()), "factor": f.isNaN ? "nan" : f as Any, "anchor": FX.pt(a), "content": FX.size(content), "viewport": FX.size(box)], zj(PictureZoom().zoomed(by: CGFloat(f), about: a, content: content, in: box))))
    }
    z.append(FX.kase("zoomed from 3 by 0.1 falls back to the whole picture", ["zoom": zj(zc), "factor": 0.1, "anchor": FX.pt(.zero), "content": FX.size(content), "viewport": FX.size(box)], zj(zc.zoomed(by: 0.1, about: .zero, content: content, in: box))))
    for s in [1.0, 1.03, 1.04, 1.0401, 2.0] { z.append(FX.kase("settled \(s)", ["zoom": zj(PictureZoom(scale: CGFloat(s), offset: CGPoint(x: 3, y: 3)))], zj(PictureZoom(scale: CGFloat(s), offset: CGPoint(x: 3, y: 3)).settled()))) }
    for (a, b) in [(CGFloat(1.5), CGSize(width: 400, height: 300)), (1.0, CGSize(width: 400, height: 300)), (2.0, CGSize(width: 400, height: 300)), (0.5, CGSize(width: 400, height: 300)), (0, CGSize(width: 400, height: 300)), (1.5, .zero), (.nan, CGSize(width: 400, height: 300)), (1.3333333, CGSize(width: 400, height: 300)), (1.0, CGSize(width: 400, height: 0))] {
        z.append(FX.kase("fitted aspect \(a)", ["aspect": a.isNaN ? "nan" : FX.d(a) as Any, "box": FX.size(b)], FX.size(PictureZoom.fitted(aspect: a, in: b))))
    }
    w.json("picture/zoom.json", ["note": "The item page's picture zoom. Offsets are measured from the box's centre.", "constants": ["maxScale": FX.d(PictureZoom.maxScale), "snap": FX.d(PictureZoom.snap)], "cases": z])

    struct Ev { var dx: Double; var dy: Double; var t: Double; var began: Bool; var momentum = false }
    let swipes: [(String, [Ev])] = [
        ("a sideways swipe to the left", [Ev(dx: -30, dy: 0, t: 0, began: true), Ev(dx: -30, dy: 1, t: 0.05, began: false), Ev(dx: -30, dy: 0, t: 0.1, began: false), Ev(dx: -30, dy: 0, t: 0.15, began: false)]),
        ("a sideways swipe to the right", [Ev(dx: 40, dy: 0, t: 0, began: true), Ev(dx: 40, dy: 0, t: 0.05, began: false)]),
        ("a short move does nothing", [Ev(dx: -20, dy: 0, t: 0, began: true), Ev(dx: -20, dy: 0, t: 0.05, began: false)]),
        ("exactly the distance", [Ev(dx: -70, dy: 0, t: 0, began: true)]), ("one under", [Ev(dx: -69.9, dy: 0, t: 0, began: true)]),
        ("mostly vertical does nothing", [Ev(dx: -80, dy: 50, t: 0, began: true)]), ("exactly twice as sideways does nothing", [Ev(dx: -80, dy: 40, t: 0, began: true)]), ("just over twice fires", [Ev(dx: -80, dy: 39.9, t: 0, began: true)]),
        ("fires once per gesture", [Ev(dx: -80, dy: 0, t: 0, began: true), Ev(dx: -80, dy: 0, t: 0.05, began: false), Ev(dx: -80, dy: 0, t: 0.1, began: false)]),
        ("a new gesture fires again", [Ev(dx: -80, dy: 0, t: 0, began: true), Ev(dx: -80, dy: 0, t: 0.1, began: true)]),
        ("a pause of 0.4 starts a new gesture", [Ev(dx: -80, dy: 0, t: 0, began: true), Ev(dx: -80, dy: 0, t: 0.5, began: false)]),
        ("a pause under 0.4 continues", [Ev(dx: -40, dy: 0, t: 0, began: true), Ev(dx: -40, dy: 0, t: 0.39, began: false)]),
        ("momentum alone never starts a gesture", [Ev(dx: -80, dy: 0, t: 0, began: false, momentum: true)]),
        ("momentum continues a gesture", [Ev(dx: -40, dy: 0, t: 0, began: true), Ev(dx: -40, dy: 0, t: 0.05, began: false, momentum: true)]),
        ("momentum after a fired swipe does not fire again", [Ev(dx: -80, dy: 0, t: 0, began: true), Ev(dx: -80, dy: 0, t: 0.1, began: false, momentum: true), Ev(dx: -80, dy: 0, t: 0.2, began: false, momentum: true)]),
        ("momentum after a long pause is ignored", [Ev(dx: -80, dy: 0, t: 0, began: true), Ev(dx: -80, dy: 0, t: 2, began: false, momentum: true)]),
        ("first event not began, no gesture in hand", [Ev(dx: -80, dy: 0, t: 0, began: false)]), ("drifts sideways then vertical", [Ev(dx: -50, dy: 0, t: 0, began: true), Ev(dx: -10, dy: 100, t: 0.05, began: false)]),
        ("back and forth cancels", [Ev(dx: -60, dy: 0, t: 0, began: true), Ev(dx: 60, dy: 0, t: 0.05, began: false), Ev(dx: -60, dy: 0, t: 0.1, began: false)]),
    ]
    var sw: [[String: Any]] = []
    for (n, evs) in swipes {
        var t = SwipeTracker(); var fired: [[String: Any]] = []; var sideways: [Bool] = []
        for (i, e) in evs.enumerated() { if let r = t.feed(dx: CGFloat(e.dx), dy: CGFloat(e.dy), at: e.t, began: e.began, momentum: e.momentum) { fired.append(["event": i, "step": r]) }; sideways.append(t.isSideways) }
        sw.append(FX.kase(n, ["events": evs.map { ["dx": $0.dx, "dy": $0.dy, "time": $0.t, "began": $0.began, "momentum": $0.momentum] as [String: Any] }], ["fired": fired, "isSidewaysAfterEach": sideways]))
    }
    w.json("picture/swipe.json", ["note": "Events in, steps out. +1 is fingers going left (the older item), -1 right.", "constants": ["distance": FX.d(SwipeTracker.distance), "pause": SwipeTracker.pause, "sideways": FX.d(SwipeTracker.sideways)], "cases": sw])
}

// MARK: Geometry

func fixtureGeometry(_ w: FixtureWriter) {
    let nw: [(CGFloat, CGFloat, CGFloat)] = [(1512, 600, 600), (1512, 0, 0), (1000, 600, 600), (1440, 500, 500), (1440, 700, 800), (1440, -10, 5)]
    w.json("geometry/notch-width.json", ["cases": nw.map { FX.kase("\($0.0),\($0.1),\($0.2)", ["screenWidth": FX.d($0.0), "left": FX.d($0.1), "right": FX.d($0.2)], FX.d(NotchGeometry.width(screenWidth: $0.0, left: $0.1, right: $0.2))) }])
    let q: [(CGPoint, CGFloat)] = [(CGPoint(x: 10, y: 20), 900), (CGPoint(x: 0, y: 0), 900), (CGPoint(x: 0, y: 900), 900), (CGPoint(x: -5, y: 1000), 900)]
    w.json("geometry/quartz.json", ["note": "Cocoa and Quartz coordinates. macOS only. Windows already has a top-left origin.",
                                    "fromCocoa": q.map { FX.kase("\($0.0)", ["p": FX.pt($0.0), "primaryHeight": FX.d($0.1)], FX.pt(Quartz.fromCocoa($0.0, primaryHeight: $0.1))) },
                                    "toCocoa": [CGRect(x: 10, y: 20, width: 100, height: 50), CGRect(x: 0, y: 0, width: 1440, height: 900)].map { FX.kase("\($0)", ["rect": FX.rect($0), "primaryHeight": 900], FX.rect(Quartz.toCocoa($0, primaryHeight: 900))) }])

    let wins = [WindowInfo(id: 1, pid: 10, app: "Annote", title: "island", frame: CGRect(x: 0, y: 0, width: 400, height: 40), layer: 0, alpha: 1),
                WindowInfo(id: 2, pid: 20, app: "Safari", title: "Docs", frame: CGRect(x: 100, y: 100, width: 800, height: 600), layer: 0, alpha: 1),
                WindowInfo(id: 3, pid: 30, app: "Menu", title: "bar", frame: CGRect(x: 0, y: 0, width: 1440, height: 24), layer: 25, alpha: 1),
                WindowInfo(id: 4, pid: 40, app: "Ghost", title: "faded", frame: CGRect(x: 100, y: 100, width: 800, height: 600), layer: 0, alpha: 0.05),
                WindowInfo(id: 5, pid: 50, app: "Tiny", title: "t", frame: CGRect(x: 200, y: 200, width: 39, height: 200), layer: 0, alpha: 1),
                WindowInfo(id: 6, pid: 60, app: "Notes", title: "", frame: CGRect(x: 50, y: 50, width: 1200, height: 800), layer: 0, alpha: 1)]
    func wj(_ w: WindowInfo) -> [String: Any] { ["id": Int(w.id), "pid": Int(w.pid), "app": w.app, "title": w.title, "frame": FX.rect(w.frame), "layer": w.layer, "alpha": w.alpha] }
    var snap: [[String: Any]] = []
    for (n, p, ex) in [("over Safari", CGPoint(x: 300, y: 300), Int32(10)), ("over Annote only, excluded", CGPoint(x: 10, y: 10), Int32(10)), ("over Annote only, not excluded", CGPoint(x: 10, y: 10), Int32(999)), ("menu bar layer skipped", CGPoint(x: 700, y: 10), Int32(10)),
                       ("faded window skipped", CGPoint(x: 150, y: 150), Int32(10)), ("tiny window skipped", CGPoint(x: 210, y: 210), Int32(10)), ("exactly on the edge", CGPoint(x: 100, y: 100), Int32(10)), ("exactly on the far edge", CGPoint(x: 900, y: 700), Int32(10)),
                       ("nothing there", CGPoint(x: 5000, y: 5000), Int32(10)), ("under both Safari and Notes: first in the list wins", CGPoint(x: 300, y: 300), Int32(999))] {
        let t = WindowSnap.topWindow(at: p, in: wins, excludingPID: ex), l = WindowSnap.label(at: p, in: wins, excludingPID: ex)
        snap.append(FX.kase(n, ["point": FX.pt(p), "excludingPID": Int(ex), "windows": "see `windows`"], ["topWindowID": orNull(t.map { Int($0.id) }), "label": orNull(l.map { ["app": $0.app, "window": $0.window] as [String: Any] })]))
    }
    w.json("geometry/window-snap.json", ["note": "Windows front to back and a point in, the window under it out. Layer 0 only, alpha above 0.05, at least 40 x 40. A rectangle contains its left and top edge and not its right and bottom edge.", "windows": wins.map(wj), "cases": snap])

    let drags: [(CGPoint, CGPoint)] = [(CGPoint(x: 0, y: 0), CGPoint(x: 3, y: 3)), (CGPoint(x: 0, y: 0), CGPoint(x: 4, y: 0)), (CGPoint(x: 0, y: 0), CGPoint(x: 2.8, y: 2.8)), (CGPoint(x: 5, y: 5), CGPoint(x: 5, y: 5)), (CGPoint(x: 0, y: 0), CGPoint(x: 0, y: -4))]
    w.json("geometry/is-drag.json", ["cases": drags.map { FX.kase("\($0.0) \($0.1)", ["from": FX.pt($0.0), "to": FX.pt($0.1)], WindowSnap.isDrag(from: $0.0, to: $0.1)) }])
    w.json("geometry/selection-rect.json", ["cases": drags.map { FX.kase("\($0.0) \($0.1)", ["from": FX.pt($0.0), "to": FX.pt($0.1)], FX.rect(WindowSnap.rect(from: $0.0, to: $0.1))) } + [FX.kase("reversed", ["from": FX.pt(CGPoint(x: 100, y: 80)), "to": FX.pt(CGPoint(x: 10, y: 20))], FX.rect(WindowSnap.rect(from: CGPoint(x: 100, y: 80), to: CGPoint(x: 10, y: 20))))]])
    let rects = [CGRect(x: 0, y: 0, width: 1586, height: 1026), CGRect(x: 0, y: 0, width: 99.5, height: 99.4), CGRect(x: 0, y: 0, width: 0.5, height: 1.5), CGRect(x: 0, y: 0, width: 2.5, height: 3.5), CGRect(x: 0, y: 0, width: -2.5, height: 0)]
    w.json("geometry/size-text.json", ["note": "'1586 x 1026': no thousands separator here (the picture editor's readout has one).", "cases": rects.map { FX.kase("\($0.width)x\($0.height)", ["rect": FX.rect($0)], WindowSnap.sizeText($0)) }])
}
