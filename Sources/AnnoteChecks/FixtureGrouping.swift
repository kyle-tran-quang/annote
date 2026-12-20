import Foundation
import AnnoteCore
@testable import AnnoteApp

// AREA: timeline. Owner: the timeline agent. Parity fixtures for `LibraryGrouping`, `ZoomStop` and `LibraryLayout` (core/src/grouping.rs).
// Everything is UTC and every "now" is written into the case, so nothing comes from the machine. A file that shares one item list for all its
// cases carries it as a top level `items` array, and a case names the items it uses with `itemIds`, in the order the case gives them.

private func iso(_ d: Date) -> String { FX.iso(d) }
private func byName(_ b: LibraryGroupBy) -> String { switch b { case .day: "day"; case .week: "week"; case .month: "month" } }
private func grouping(now: Date) -> LibraryGrouping { LibraryGrouping(now: now, calendar: FX.utc) }

private func gItem(_ id: Int, _ d: Date, title: String = "", note: String = "", kind: Kind = .note, props: Props = Props(), starred: Bool = false) -> Item {
    Item(id: id, kind: kind, title: title.isEmpty ? "Item \(id)" : title, created: d, note: note, props: props, image: nil, project: "p", fileName: "f\(id).md", starred: starred)
}

private func groupJSON(_ g: LibraryGroup) -> [String: Any] { ["key": g.key, "label": g.label, "heading": g.heading, "items": g.items.map(\.id)] }

/// Many items per day, a year boundary, a week that crosses the new year, an earlier year, and two items at the same second.
private func timelineItems() -> [Item] {
    var out: [Item] = []
    var id = 101
    func add(_ d: Date, note: String = "") { out.append(gItem(id, d, note: note)); id += 1 }
    for day in [1, 2, 2, 2, 5, 9, 14, 14, 20, 30] { add(FX.at(2026, 10, day, 9 + day % 8, day % 5 * 7)) }
    for day in [1, 3, 3, 8, 8, 8, 8, 17, 24, 25, 26, 27, 30] { add(FX.at(2026, 11, day, 10 + day % 6, day % 4 * 11), note: day % 2 == 0 ? "Nov \(day) note" : "") }
    for day in [1, 3, 4, 7, 8] { add(FX.at(2026, 12, day, 8 + day)) }
    add(FX.at(2026, 12, 29)); add(FX.at(2026, 12, 31, 23, 59, 59)); add(FX.at(2027, 1, 1, 0, 0, 0)); add(FX.at(2027, 1, 3))
    add(FX.at(2025, 3, 15)); add(FX.at(2025, 3, 16))
    add(FX.at(2026, 12, 8, 13)); add(FX.at(2026, 12, 8, 13))
    return out
}

func fixtureGrouping(_ w: FixtureWriter) {
    let now = FX.at(2026, 12, 8)
    let all = timelineItems()
    let allIDs = all.map(\.id)
    func ids(where f: (Item) -> Bool) -> [Int] { all.filter(f).map(\.id) }
    func subset(_ ids: [Int]) -> [Item] { ids.map { id in all.first { $0.id == id }! } }
    let dec8 = ids { $0.created >= FX.at(2026, 12, 8, 0) && $0.created < FX.at(2026, 12, 9, 0) }
    let reversed = Array(allIDs.reversed())

    // ---- groups: items, zoom grouping and headings in, the groups out ----
    func groupsCase(_ name: String, now: Date = now, by: LibraryGroupBy, headings: [String: String] = [:], ids: [Int]? = nil) -> [String: Any] {
        let use = ids ?? allIDs
        let g = grouping(now: now).groups(subset(use), by: by, headings: headings)
        return FX.kase(name, ["now": iso(now), "by": byName(by), "headings": headings, "itemIds": use], ["groups": g.map(groupJSON)])
    }
    var gc: [[String: Any]] = []
    for by in [LibraryGroupBy.day, .week, .month] { gc.append(groupsCase("\(byName(by)), no headings", by: by)) }
    gc.append(groupsCase("day, custom headings, an empty one is ignored", by: .day, headings: ["2026-12-08": "Launch day", "2026-11-08": "", "2026-10-02": "Kickoff and more", "2099-01-01": "No such day"]))
    gc.append(groupsCase("week, custom heading", by: .week, headings: ["2026-W49": "Sprint three", "2026-W53": "", "2025-W11": "Spring"]))
    gc.append(groupsCase("month, custom heading", by: .month, headings: ["2026-10": "October work", "2026-11": ""]))
    gc.append(groupsCase("day, heading with accents and an emoji", by: .day, headings: ["2026-12-08": "Café \u{1F600} naïve"]))
    gc.append(groupsCase("a heading for another zoom stop does not apply", by: .day, headings: ["2026-W49": "Week only", "2026-12": "Month only"]))
    for by in [LibraryGroupBy.day, .week, .month] { gc.append(groupsCase("\(byName(by)), no items", by: by, ids: [])) }
    for by in [LibraryGroupBy.day, .week, .month] { gc.append(groupsCase("\(byName(by)), items given oldest first", by: by, ids: reversed)) }
    gc.append(groupsCase("one item, day", by: .day, ids: [101]))
    gc.append(groupsCase("one item, week", by: .week, ids: [101]))
    gc.append(groupsCase("one item, month", by: .month, ids: [101]))
    gc.append(groupsCase("same second, higher number first (day)", by: .day, ids: dec8))
    gc.append(groupsCase("same second, higher number first (week)", by: .week, ids: dec8))
    gc.append(groupsCase("same second, higher number first (month)", by: .month, ids: dec8))
    gc.append(groupsCase("a week and a month on one day show that day, not a range", by: .week, ids: [101, 102, 103, 104]))
    gc.append(groupsCase("the week that runs across the new year", by: .week, ids: ids { $0.created >= FX.at(2026, 12, 28, 0) && $0.created < FX.at(2027, 1, 4, 0) }))
    gc.append(groupsCase("the month across the year end", by: .month, ids: ids { $0.created >= FX.at(2026, 12, 29, 0) }))
    for by in [LibraryGroupBy.day, .week, .month] { gc.append(groupsCase("\(byName(by)), now is in 2027 so 2026 carries its year", now: FX.at(2027, 1, 2), by: by)) }
    for by in [LibraryGroupBy.day, .week, .month] { gc.append(groupsCase("\(byName(by)), now is in 2025 so 2026 carries its year", now: FX.at(2025, 6, 1), by: by)) }
    w.json("grouping/groups.json", ["note": "Items in, groups out (`LibraryGrouping.groups`). `items` is the list every case draws from, `itemIds` is the order the case passes them in. `by` is day, week or month. `headings` is the project's custom headings by group key. `now` decides which dates carry a year. Every item is in exactly one group, groups are newest first, and items inside a group are newest first with the higher number first on a tie.", "items": all.map(FX.item), "cases": gc])

    // ---- dates: shortDate, captureStamp and the three keys ----
    let dateSpecs: [Date] = [
        FX.at(2026, 1, 1, 0, 0, 0), FX.at(2026, 1, 3, 7, 5), FX.at(2026, 2, 28, 23, 59, 59), FX.at(2024, 2, 29, 12), FX.at(2026, 6, 12, 23, 45), FX.at(2026, 3, 9, 0, 0),
        FX.at(2026, 12, 8), FX.at(2026, 12, 28, 0), FX.at(2026, 12, 31, 23, 59, 59), FX.at(2027, 1, 1, 0, 0, 0), FX.at(2027, 1, 3, 23, 59, 59), FX.at(2027, 1, 4, 0, 0, 0),
        FX.at(2020, 12, 31), FX.at(2021, 1, 3), FX.at(2025, 12, 29), FX.at(2024, 12, 30), FX.at(2026, 7, 4, 15, 30), FX.at(2025, 3, 16), FX.at(1999, 12, 31, 23, 59, 59), FX.at(2026, 9, 9, 9, 9, 9),
    ]
    var dc: [[String: Any]] = []
    for n in [FX.at(2026, 12, 8), FX.at(2027, 1, 2)] {
        let g = grouping(now: n)
        for d in dateSpecs {
            dc.append(FX.kase("\(iso(d)) with now \(iso(n))", ["now": iso(n), "date": iso(d)],
                              ["shortDate": g.shortDate(d), "captureStamp": g.captureStamp(d), "keyDay": g.key(d, by: .day), "keyWeek": g.key(d, by: .week), "keyMonth": g.key(d, by: .month)]))
        }
    }
    w.json("grouping/dates.json", ["note": "A date and a `now` in, the short date (\"Dec 8\", with the year when it is not now's year), the capture stamp (\"Jun 12, 23:45\"), and the day, ISO week and month keys out. UTC.", "cases": dc])

    // ---- title: an item with no title is named by its kind ----
    var tc: [[String: Any]] = []
    for (name, kind, title) in [("plain", Kind.note, "Cut the tour"), ("padded", .frame, "  Checkout  "), ("empty", .frame, ""), ("spaces", .text, "   "), ("newline and tab", .build, "\n\t "), ("no break space", .image, "\u{00A0}"), ("inner space kept", .note, " a  b "), ("accents", .note, "\u{00C9}t\u{00E9}")] {
        let it = Item(id: 1, kind: kind, title: title, created: now, project: "p", fileName: "f.md")
        tc.append(FX.kase(name, FX.item(it), ["title": LibraryGrouping.title(it)]))
    }
    w.json("grouping/title.json", ["note": "`LibraryGrouping.title`: the item's title trimmed of spaces and newlines, or its kind's name when nothing is left.", "cases": tc])

    // ---- search ----
    let search: [Item] = [
        gItem(1, now, title: "Checkout, mobile", note: "Moved the Button higher", kind: .frame, props: Props(link: "https://www.figma.com/design/X/Pay?node-id=1-3", file: "Payments UI")),
        gItem(2, now, title: "Build feat/search", kind: .build, props: Props(repo: "harbor-app", branch: "feat/search", files: ["Sources/Views/Search.swift", "Sources/Views/Cart.swift"])),
        gItem(3, now, title: "Notes", note: "Caf\u{00E9}", kind: .text, props: Props(site: "example.com", quote: "People skim.")),
        gItem(4, now, title: "Screenshot of Safari", note: "Stra\u{00DF}e und \u{0130}stanbul", kind: .image, props: Props(app: "Safari", window: "Docs \u{2013} \u{00C5}ngstr\u{00F6}m", size: "1,586 x 1,026", dropped: "Mock up v2.png")),
        gItem(5, now, title: "Plain", note: "a b\tc"),
        gItem(6, now, title: "Decomposed", note: "Cafe\u{0301} menu"),
        gItem(7, now, title: "\u{304B}\u{306A}", note: "\u{65E5}\u{672C}\u{8A9E}\u{306E}\u{30E1}\u{30E2}"),
        gItem(8, now, title: "Accents", note: "na\u{00EF}ve r\u{00E9}sum\u{00E9} \u{00C0}\u{00C9}\u{00CE}\u{00D5}\u{00DC}"),
        gItem(9, now, title: "Item 9"),
        gItem(10, now, title: "Ligature", note: "\u{FB01}nal \u{01C5}ungla"),
        gItem(11, now, title: "Emoji", note: "Ship it \u{1F680} now"),
        gItem(12, now, title: "Upper", note: "SHOUT and Whisper"),
    ]
    let matchQueries: [(Int, String)] = [
        (1, "button"), (1, "BUTTON"), (1, "checkout"), (1, "payments"), (1, "figma.com"), (1, "node-id"), (1, "checkout button"), (1, "checkout banana"), (1, ""), (1, "   "), (1, "\t\n"),
        (1, "mobile  higher"), (1, "mobile,"), (1, "moved the"), (1, "\u{00A0}button\u{00A0}"), (1, "Item"),
        (2, "harbor-app"), (2, "feat/search"), (2, "Search.swift"), (2, "cart"), (2, "harbor swift"), (2, "build"), (2, "views/cart"), (2, "repo"),
        (3, "example.com"), (3, "skim"), (3, "cafe"), (3, "CAFE"), (3, "caf\u{00E9}"), (3, "CAF\u{00C9}"), (3, "people notes"), (3, "cafes"),
        (4, "strasse"), (4, "stra\u{00DF}e"), (4, "istanbul"), (4, "\u{0130}stanbul"), (4, "angstrom"), (4, "ANGSTROM"), (4, "safari docs"), (4, "1,586"), (4, "mock"), (4, "v2.png"), (4, "\u{2013}"),
        (5, "a b c"), (5, "b\tc"), (5, "plain a"), (5, "ab"),
        (6, "cafe"), (6, "caf\u{00E9}"), (6, "cafe\u{0301}"), (6, "menu cafe"), (3, "cafe\u{0301}"),
        (7, "\u{304B}\u{306A}"), (7, "\u{65E5}\u{672C}"), (7, "\u{30AB}\u{30CA}"), (7, "\u{30E1}\u{30E2}"),
        (8, "naive"), (8, "resume"), (8, "RESUME"), (8, "aeiou"), (8, "\u{00E0}\u{00E9}\u{00EE}\u{00F5}\u{00FC}"), (8, "na\u{00EF}ve resume"),
        (9, "item"), (9, "9"), (9, "note"), (9, "kind"),
        (10, "final"), (10, "\u{FB01}nal"), (10, "fi"), (10, "ungla"),
        (11, "\u{1F680}"), (11, "ship \u{1F680}"), (11, "ship it"),
        (12, "shout"), (12, "SHOUT whisper"), (12, "whisper shout"), (12, "SHOUTING"),
    ]
    var mc: [[String: Any]] = []
    for (id, q) in matchQueries {
        let it = search.first { $0.id == id }!
        mc.append(FX.kase("item \(id), query \(q.debugDescription)", ["itemId": id, "query": q], ["matches": LibraryGrouping.matches(it, query: q)]))
    }
    w.json("grouping/matches.json", ["note": "`LibraryGrouping.matches`: every word of the query (split on white space) has to be found in the note, title, props text or changed files. Case and accents are ignored. A query with no words matches everything. `items` is the list the cases draw from.", "items": search.map(FX.item), "cases": mc])

    let filterQueries = ["", "   ", "cafe", "search", "button checkout", "swift", "caf\u{00E9} menu", "item", "zzz", "e", "strasse istanbul", "shout"]
    var fc: [[String: Any]] = []
    for q in filterQueries {
        fc.append(FX.kase("query \(q.debugDescription)", ["query": q, "itemIds": search.map(\.id)], ["ids": LibraryGrouping.filter(search, query: q).map(\.id)]))
    }
    fc.append(FX.kase("the order of the list is kept", ["query": "e", "itemIds": Array(search.map(\.id).reversed())], ["ids": LibraryGrouping.filter(search.reversed(), query: "e").map(\.id)]))
    w.json("grouping/filter.json", ["note": "`LibraryGrouping.filter`: the items that match, in the order they were given. `items` is the list the cases draw from.", "items": search.map(FX.item), "cases": fc])

    // ---- zoom stops ----
    var sc: [[String: Any]] = []
    for s in ZoomStop.allCases {
        sc.append(FX.kase("stop \(s.rawValue)", ["stop": s.rawValue], [
            "by": byName(s.by), "name": s.name, "spoken": s.spoken, "fraction": s.fraction,
            "gap": FX.d(LibraryLayout.gap[s] ?? 10), "cellWidth": orNull(LibraryLayout.cellWidth(s).map(FX.d)), "pixels": LibraryLayout.pixels(s),
        ]))
    }
    w.json("grouping/stops.json", ["note": "The four zoom stops (1 Close-up, 2 Medium, 3 Small, 4 Big picture): what each groups by, its name and spoken form, where it sits on the bar, and its layout numbers. `cellWidth` is null at Close-up, where the cells share the width.", "cases": sc])

    var mv: [[String: Any]] = []
    for s in ZoomStop.allCases { for steps in [-5, -2, -1, 0, 1, 2, 5] { mv.append(FX.kase("stop \(s.rawValue) by \(steps)", ["stop": s.rawValue, "steps": steps], ["stop": s.moved(by: steps).rawValue])) } }
    w.json("grouping/zoom-moved.json", ["note": "`ZoomStop.moved(by:)`: one step toward Big picture is +1. It stops at both ends.", "cases": mv])

    let fractions: [Double] = [-1, -0.0001, 0, 0.1, 1.0 / 6.0, 0.2, 0.3333333333333333, 0.34, 0.5, 0.6666666666666666, 0.67, 0.8333333333333334, 0.9, 1, 1.0001, 3]
    w.json("grouping/zoom-nearest.json", ["note": "`ZoomStop.nearest(toFraction:)`: the bar's position, clamped to 0...1, to the nearest stop. Halves round away from zero.", "cases": fractions.map { f in FX.kase("fraction \(f)", ["fraction": f], ["stop": ZoomStop.nearest(toFraction: f).rawValue]) }])

    w.json("grouping/zoom-stored.json", ["note": "`ZoomStop.stored`: a number from the preferences. Anything outside 1 to 4 means Close-up.", "cases": [-1, 0, 1, 2, 3, 4, 5, 99, Int(Int32.max)].map { n in FX.kase("stored \(n)", ["value": n], ["stop": ZoomStop.stored(n).rawValue]) }])

    // ---- layout: columns, card width, rows ----
    var cc: [[String: Any]] = []
    let widths: [Double] = [0, 1, 59.5, 60, 119.99, 120, 149, 150, 159.5, 160, 199.5, 219.9, 220, 239.99, 240, 366, 400, 419.99, 420, 426, 520, 800, 1200, 2000, 5000]
    for s in ZoomStop.allCases { for wd in widths { cc.append(FX.kase("stop \(s.rawValue) at \(wd)", ["stop": s.rawValue, "width": wd], ["columns": LibraryLayout.columns(s, width: CGFloat(wd))])) } }
    w.json("grouping/columns.json", ["note": "`LibraryLayout.columns`: how many cards sit in a row at a stop, from the width the cards have.", "cases": cc])

    var wc: [[String: Any]] = []
    for s in ZoomStop.allCases { for cols in [1, 2, 3, 4, 7] { for avail in [10.0, 120.0, 333.3, 800.0, 1200.5] {
        wc.append(FX.kase("stop \(s.rawValue), \(cols) columns in \(avail)", ["stop": s.rawValue, "columns": cols, "available": avail], ["width": FX.d(LibraryLayout.width(of: s, columns: cols, available: CGFloat(avail)))]))
    } } }
    w.json("grouping/card-width.json", ["note": "`LibraryLayout.width(of:columns:available:)`: a card's width. Fixed at the three smaller stops, shared out at Close-up (never under 60).", "cases": wc])

    let rowItems = subset([101, 102, 103, 104, 105, 111, 112, 113, 114, 120, 121, 122, 123, 124, 129, 130, 131, 132, 133, 134] + dec8)
    let rowIDs = rowItems.map(\.id)
    var rc: [[String: Any]] = []
    for s in ZoomStop.allCases { for cols in [1, 2, 3, 5, 0, -2] {
        let rows = LibraryLayout.rows(grouping(now: now).groups(rowItems, by: s.by), columns: cols)
        let out: [[String: Any]] = rows.map { ["id": $0.id, "group": $0.group.key, "items": $0.items.map(\.id), "isFirst": $0.isFirst, "isTop": $0.isTop, "isLast": $0.isLast] }
        rc.append(FX.kase("stop \(s.rawValue), \(cols) columns", ["now": iso(now), "stop": s.rawValue, "columns": cols, "itemIds": rowIDs], ["rows": out]))
    } }
    rc.append(FX.kase("no items", ["now": iso(now), "stop": 1, "columns": 3, "itemIds": []], ["rows": []]))
    w.json("grouping/rows.json", ["note": "`LibraryLayout.rows`: the groups of the stop cut into rows of at most `columns` cards (fewer than 1 counts as 1). A group's first row carries `isFirst`, the first row of all `isTop`, the last row of all `isLast`. A row's id is the group key, `#`, and its number in the group. `items` is the list the cases draw from.", "items": rowItems.map(FX.item), "cases": rc])
}
