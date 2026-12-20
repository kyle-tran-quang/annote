import Foundation
import AnnoteCore
@testable import AnnoteApp

// Parity fixtures for `HandoffBuilder` and `HandoffTargets` (core/src/handoff.rs). Real code over fixed synthetic items, a fixed `now`, a fixed vault root
// string and a fixed temp folder. Nothing comes from the machine: the build runs in /tmp/annote-fixture-handoff (removed before and after), and the one
// machine-dependent step, `abbreviatingWithTildeInPath`, is recorded with a home folder of /Users/fixture (the run uses the real home, the answer has the same shape).
// UNVERIFIED: that the Rust port of the tilde rule and of the folder swap match on Windows. The swap is not in the fixtures, only its result.

private let fixedRoot = "/tmp/annote-fixture-handoff/vault"
private let rootURL = URL(fileURLWithPath: fixedRoot, isDirectory: true)
private let workBase = URL(fileURLWithPath: "/tmp/annote-fixture-handoff", isDirectory: true)

// MARK: items

private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ mi: Int = 0, _ s: Int = 0) -> Date { FX.at(y, m, d, h, mi, s) }

private func it(_ id: Int, _ kind: Kind, _ created: Date, title: String, note: String = "", props: Props = Props(), image: String? = nil,
                project: String = "harbor", starred: Bool = false, edited: String? = nil) -> Item {
    Item(id: id, kind: kind, title: title, created: created, note: note, props: props, image: image, project: project,
         fileName: "item-\(id).md", starred: starred, edited: edited)
}

/// Harbor, deliberately not in date order. Now is Wednesday 2026-12-09 (ISO week 50): 103, 104, 105, 106, 110 and 108 are this week.
private func harborItems() -> [Item] {
    [
        it(109, .note, at(2026, 12, 14, 0, 0, 0), title: "Monday", note: "Week 51."),
        it(104, .build, at(2026, 12, 8, 9), title: "Build", note: "Single page.", props: Props(repo: "harbor-app", branch: "feat/x", files: ["A.swift"]), starred: true),
        it(101, .frame, at(2025, 10, 3, 14), title: "Checkout", note: "Cut the extra step.",
           props: Props(link: "https://www.figma.com/design/AbC/Pay?node-id=1-3", file: "Pay"), image: "images/101.png"),
        it(106, .text, at(2026, 12, 9, 11, 30), title: "Quote", note: "Matches our tone", props: Props(site: "example.com", quote: "Skim, then decide")),
        it(103, .image, at(2026, 12, 7, 10), title: "Screenshot", props: Props(app: "Notes", window: "Crit", size: "100 x 100"), image: "images/103.jpg"),
        it(110, .note, at(2026, 12, 9, 11, 30), title: "Same minute", note: "Tie broken by number."),
        it(102, .note, at(2026, 11, 20, 10), title: "Plain words", note: "Save tested better than Capture."),
        it(105, .image, at(2026, 12, 9, 8), title: "Styled", props: Props(app: "Safari", size: "10 x 10"), image: "images/105.png", starred: true, edited: "images/105-edit-0a1b2c3d.png"),
        it(107, .note, at(2026, 12, 6, 23, 59, 59), title: "Late Sunday", note: "Week 49."),
        it(108, .frame, at(2026, 12, 13, 23, 59, 59), title: "Last second", note: "Image file is missing.", props: Props(file: "Pay"), image: "images/108.png"),
    ]
}
private func studioItems() -> [Item] { [it(201, .note, at(2026, 12, 8, 8), title: "Elsewhere", note: "Not in Harbor.", project: "studio")] }
/// 2026 has 53 ISO weeks: 28 Dec and 1 Jan 2027 are in 2026-W53, 4 Jan 2027 starts 2027-W01.
private func newYearItems() -> [Item] {
    [
        it(111, .note, at(2026, 12, 28, 9), title: "Year end", note: "Last week of the year.", project: "newyear"),
        it(112, .note, at(2027, 1, 1, 9), title: "New Year's Day", note: "Still week 53.", project: "newyear"),
        it(113, .note, at(2027, 1, 4, 9), title: "Week one", note: "First Monday.", project: "newyear"),
    ]
}
private func allItems() -> [Item] { harborItems() + studioItems() + newYearItems() }

private func bytes(_ seed: UInt8, _ n: Int) -> Data { Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + (0..<n).map { UInt8(truncatingIfNeeded: Int(seed) &+ $0 &* 7) }) }

/// What is on disk before a build: an item file for every item but 107, and pictures for 101, 103 and 105 (and the styled 105). 108's picture is missing.
private func vaultFiles() -> [(path: String, data: Data)] {
    var out: [(String, Data)] = []
    for i in allItems() where i.id != 107 { out.append(("\(i.project)/items/\(i.fileName)", Data(ItemFile.encode(i).utf8))) }
    out.append(("harbor/images/101.png", bytes(1, 6)))
    out.append(("harbor/images/103.jpg", bytes(2, 5)))
    out.append(("harbor/images/105.png", bytes(3, 4)))
    out.append(("harbor/images/105-edit-0a1b2c3d.png", bytes(4, 3)))
    return out
}

// MARK: JSON helpers

private func fileJSON(_ path: String, _ d: Data) -> [String: Any] {
    if path.hasSuffix(".md") || path.hasSuffix(".txt") { return ["path": path, "text": String(decoding: d, as: UTF8.self)] }
    return ["path": path, "hex": d.map { String(format: "%02x", $0) }.joined()]
}
private func storyOrNull(_ s: Story?) -> Any { s.map(FX.story) ?? NSNull() }
private func scopeName(_ s: HandoffScope) -> String { s.rawValue }

// MARK: the fixture

func fixtureHandoff(_ w: FixtureWriter) {
    let fm = FileManager.default
    func builder(_ now: Date) -> HandoffBuilder { HandoffBuilder(vaultRoot: rootURL, now: now, calendar: FX.utc) }
    let wed = at(2026, 12, 9)
    let harbor = harborItems()
    let story = Story(title: "Story", entries: [.section("Why"), .item(106), .item(101), .section("Then"), .item(999), .item(104)])

    // ---- scoped ----
    var sc: [[String: Any]] = []
    func scoped(_ name: String, items: [Item], scope: HandoffScope, now: Date, story: Story? = nil) {
        let r = builder(now).scoped(items, scope: scope, story: story)
        sc.append(FX.kase(name, ["items": items.map(FX.item), "scope": scopeName(scope), "now": FX.iso(now), "story": storyOrNull(story)], ["ids": r.map(\.id)]))
    }
    scoped("everything, no story", items: harbor, scope: .everything, now: wed)
    scoped("everything ignores a story", items: harbor, scope: .everything, now: wed, story: story)
    scoped("this week, no story", items: harbor, scope: .thisWeek, now: wed)
    scoped("this week ignores a story", items: harbor, scope: .thisWeek, now: wed, story: story)
    scoped("story, none given", items: harbor, scope: .story, now: wed)
    scoped("story keeps the story's order and drops numbers that are gone", items: harbor, scope: .story, now: wed, story: story)
    scoped("story with no items in it", items: harbor, scope: .story, now: wed, story: Story(title: "Story", entries: [.section("Only a heading")]))
    scoped("story with an empty entry list", items: harbor, scope: .story, now: wed, story: Story(title: "Story"))
    scoped("story of numbers that are all gone", items: harbor, scope: .story, now: wed, story: Story(title: "Story", entries: [.item(900), .item(901)]))
    scoped("this week, the last second of Sunday is still week 50", items: harbor, scope: .thisWeek, now: at(2026, 12, 13, 23, 59, 59))
    scoped("this week, Monday 00:00:00 starts week 51", items: harbor, scope: .thisWeek, now: at(2026, 12, 14, 0, 0, 0))
    scoped("this week, the last second of Sunday before is week 49", items: harbor, scope: .thisWeek, now: at(2026, 12, 6, 23, 59, 59))
    scoped("this week, a week with nothing in it", items: harbor, scope: .thisWeek, now: at(2026, 3, 2))
    scoped("this week, 2 Jan 2027 is in week 53 of 2026", items: newYearItems(), scope: .thisWeek, now: at(2027, 1, 2))
    scoped("this week, 4 Jan 2027 is week 1 of 2027", items: newYearItems(), scope: .thisWeek, now: at(2027, 1, 4))
    scoped("this week, an empty list", items: [], scope: .thisWeek, now: wed)
    w.json("handoff/scoped.json", ["note": "Items, a scope, `now` and maybe a story in; the numbers of the items in scope out, in the order Swift answers. Everything and This week keep the order given. Story is the story's order, and a number with no item is dropped. This week is the ISO week that holds `now` (Monday first), decided in UTC here.",
                                  "constants": ["promptMax": HandoffBuilder.promptMax], "cases": sc])

    // ---- folder name and folder url ----
    var fn: [[String: Any]] = []
    for (label, now) in [("Wednesday of week 50", wed), ("1 Jan 2026, week 1", at(2026, 1, 1)), ("Sunday 4 Jan 2026, still week 1", at(2026, 1, 4, 23, 59, 59)),
                          ("Monday 29 Dec 2025 is week 1 of 2026", at(2025, 12, 29)), ("3 Jan 2021 is week 53 of 2020", at(2021, 1, 3)), ("31 Dec 2026, week 53", at(2026, 12, 31)),
                          ("2 Mar 2026, week 10", at(2026, 3, 2)), ("29 Feb 2024, week 9", at(2024, 2, 29))] {
        let b = builder(now)
        var urls: [String: Any] = [:]
        for project in ["harbor", "my-project-2"] { for s in HandoffScope.allCases { urls["\(project)/\(s.rawValue)"] = b.folderURL(project: project, scope: s).path } }
        fn.append(FX.kase(label, ["now": FX.iso(now), "vaultRoot": fixedRoot], ["names": Dictionary(uniqueKeysWithValues: HandoffScope.allCases.map { ($0.rawValue, b.folderName($0)) }), "folders": urls]))
    }
    w.json("handoff/folder.json", ["note": "`folderName` is `all`, `week-NN` (two digits, from the ISO week of `now`) or `story`. `folders` is `folderURL(project:scope:)` as a path, under the fixed vault root, keyed `<project>/<scope>`.", "cases": fn])

    // ---- prompt ----
    var pr: [[String: Any]] = []
    let realHome = NSHomeDirectory()
    func prompt(_ name: String, project: String, folder: String, items: [Item], now: Date = wed, underHome: Bool = false) {
        // A folder under the home folder is made with the real home, then the real home is swapped for /Users/fixture, so nothing of this Mac is recorded.
        let real = underHome ? realHome + folder : folder
        var p = builder(now).prompt(projectName: project, folder: URL(fileURLWithPath: real), items: items)
        if underHome { p = p.replacingOccurrences(of: realHome, with: "/Users/fixture") }
        pr.append(FX.kase(name, ["projectName": project, "folder": underHome ? "/Users/fixture" + folder : folder, "home": "/Users/fixture", "items": items.map(FX.item), "now": FX.iso(now)],
                          ["prompt": p, "length": p.count]))
    }
    let fold = "\(fixedRoot)/harbor/handoff/all"
    prompt("several days", project: "Harbor", folder: fold, items: harbor)
    prompt("one item", project: "Harbor", folder: fold, items: [harbor[2]])
    prompt("two items on one day", project: "Harbor", folder: fold, items: [harbor[3], harbor[5]])
    prompt("two items on two days in this year", project: "Harbor", folder: "\(fixedRoot)/harbor/handoff/week-50", items: [harbor[4], harbor[1]])
    prompt("a date from last year shows its year", project: "Harbor", folder: fold, items: [harbor[2], harbor[0]])
    prompt("both dates from last year", project: "Harbor", folder: fold, items: [harbor[2]], now: at(2027, 6, 1))
    prompt("across the new year", project: "Year", folder: "\(fixedRoot)/newyear/handoff/week-53", items: Array(newYearItems().prefix(2)), now: at(2027, 1, 2))
    prompt("no items has no dates", project: "Harbor", folder: fold, items: [])
    prompt("a folder under the home folder is written with a tilde", project: "Harbor", folder: "/Annote/harbor/handoff/all", items: harbor, underHome: true)
    prompt("a folder that only starts like the home folder keeps its path", project: "Harbor", folder: "-other/Annote/harbor/handoff/all", items: harbor, underHome: true)
    prompt("a project name of 41 characters is cut at 40 with three dots", project: String(repeating: "n", count: 41), folder: fold, items: harbor)
    prompt("a project name of exactly 40 characters is kept", project: String(repeating: "n", count: 40), folder: fold, items: harbor)
    prompt("a long name with spaces is cut and trimmed", project: String(repeating: "Very long project name ", count: 12), folder: fold, items: harbor)
    prompt("whitespace and line breaks in the name become single spaces", project: "  Two\n\nlines \t here  ", folder: fold, items: harbor)
    prompt("a family emoji counts as one character", project: "Family \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466} board with a long tail that crosses the cut", folder: fold, items: harbor)
    prompt("a quote in the name is kept", project: "The \"big\" one", folder: fold, items: harbor)
    prompt("a long folder path drops the optional line to stay under the cap", project: "Harbor", folder: "/srv/" + String(repeating: "a", count: 300) + "/Annote/x/handoff/all", items: made(harbor, 4))
    prompt("a long name and a long path", project: String(repeating: "Very long project name ", count: 12), folder: "/srv/" + String(repeating: "a", count: 300) + "/Annote/x/handoff/all", items: harbor)
    // The five lines are kept while they are under 560, and the third line is dropped from 560 on. Probe the length of the five lines, then pad the path to land on each side.
    let probe = builder(wed).prompt(projectName: "Harbor", folder: URL(fileURLWithPath: "/p"), items: harbor).count
    prompt("the five lines at 559 characters are kept", project: "Harbor", folder: "/p/" + String(repeating: "a", count: 558 - probe), items: harbor)
    prompt("the five lines at 560 characters lose the optional line", project: "Harbor", folder: "/p/" + String(repeating: "a", count: 559 - probe), items: harbor)
    prompt("a path of 440 characters is still over the cap after the optional line is dropped", project: "Harbor", folder: "/srv/" + String(repeating: "a", count: 440), items: harbor)
    prompt("a path of 700 characters", project: "Harbor", folder: "/srv/" + String(repeating: "a", count: 700), items: harbor)
    w.json("handoff/prompt.json", ["note": "Project name, folder, items and `now` in; the prompt out. `home` is the home folder the tilde rule uses (Swift reads the real one: the fixture was made with it and recorded as /Users/fixture). The prompt is under 560 characters because the optional third line is dropped when the five lines reach 560. A path of more than about 350 characters is still over the cap after that (the two longest cases): Swift does not cut the path, and neither does the port. UNVERIFIED for graphemes: `length` is Swift's Character count.",
                                 "constants": ["promptMax": HandoffBuilder.promptMax], "cases": pr])

    // ---- build ----
    let vault = vaultFiles()
    var bc: [[String: Any]] = []
    func tree(_ base: URL) -> (dirs: [String], files: [[String: Any]]) {
        var dirs: [String] = [], files: [[String: Any]] = []
        guard let en = fm.enumerator(atPath: base.path) else { return ([], []) }
        for case let rel as String in en {
            var isDir: ObjCBool = false
            _ = fm.fileExists(atPath: base.appendingPathComponent(rel).path, isDirectory: &isDir)
            if isDir.boolValue { dirs.append(rel) } else { files.append(fileJSON(rel, try! Data(contentsOf: base.appendingPathComponent(rel)))) }
        }
        return (dirs.sorted(), files.sorted { ($0["path"] as! String) < ($1["path"] as! String) })
    }
    func build(_ name: String, project: String, projectName: String, about: String = "", scope: HandoffScope, story: Story? = nil, now: Date = wed, extra: [(String, String)] = []) {
        try? fm.removeItem(at: workBase)
        defer { try? fm.removeItem(at: workBase) }
        try! fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        for (p, d) in vault + extra.map({ ($0.0, Data($0.1.utf8)) }) {
            let u = rootURL.appendingPathComponent(p)
            try! fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try! d.write(to: u)
        }
        var result: Any = NSNull(), error: Any = NSNull()
        do {
            let r = try builder(now).build(projectID: project, projectName: projectName, about: about, items: allItems(), scope: scope, story: story)
            result = ["folder": r.folder.path, "count": r.count, "prompt": r.prompt]
        } catch let e as HandoffError { error = e == .nothingToShare ? "nothingToShare" : "unsafeFolder" } catch { fatalError("\(error)") }
        let t = tree(rootURL.appendingPathComponent(project).appendingPathComponent("handoff"))
        bc.append(FX.kase(name, ["project": project, "projectName": projectName, "about": about, "scope": scopeName(scope), "story": storyOrNull(story), "now": FX.iso(now),
                                 "extraFiles": extra.map { fileJSON($0.0, Data($0.1.utf8)) }],
                          ["result": result, "error": error, "dirs": t.dirs, "files": t.files]))
    }
    build("everything", project: "harbor", projectName: "Harbor", scope: .everything)
    build("this week", project: "harbor", projectName: "Harbor", scope: .thisWeek)
    build("story, with sections, an order of its own and a number that is gone", project: "harbor", projectName: "Harbor", scope: .story, story: story)
    build("about text is kept as typed, trimmed at the ends", project: "harbor", projectName: "Harbor", about: "  For the checkout team.\n\nGoal: fewer steps.  \n", scope: .everything)
    build("a long project name is cut at 60 in the header and at 40 in the prompt", project: "harbor", projectName: String(repeating: "Harbor checkout ", count: 6), scope: .everything)
    build("regenerating replaces the folder and leaves a sibling alone", project: "harbor", projectName: "Harbor", scope: .everything,
          extra: [("harbor/handoff/all/stale.txt", "old"), ("harbor/handoff/all/items/stale.md", "old"), ("harbor/handoff/mine/keep.md", "mine")])
    build("the week folder is named from the week of now, across the new year", project: "newyear", projectName: "New year", scope: .thisWeek, now: at(2027, 1, 2))
    build("the other project is not in the folder", project: "studio", projectName: "Studio", scope: .everything)
    build("a project with nothing in it has nothing to share", project: "empty", projectName: "Empty", scope: .everything)
    build("a week with nothing in it has nothing to share", project: "harbor", projectName: "Harbor", scope: .thisWeek, now: at(2026, 3, 2))
    build("story scope with no story has nothing to share", project: "harbor", projectName: "Harbor", scope: .story)
    build("story scope with only headings has nothing to share", project: "harbor", projectName: "Harbor", scope: .story, story: Story(title: "Story", entries: [.section("Only a heading")]))
    w.json("handoff/build.json", ["note": "What `build` writes. Every case starts from the same vault under the fixed root (`vault`: the item files and pictures that exist; the item files are only checked for existence, 107 has none and 108's picture is missing) and the same `items` (every project), plus its own `extraFiles`. `expected.files` is everything under `<project>/handoff` after the call (text for .md and .txt, hex for the rest), `dirs` its folders, `result.folder` and the prompt use the fixed root. A leftover `.building-*` folder would show in `dirs`. Item files in the folder are written from the item with `starred` off and `edited` removed, so they differ from the vault's. An error leaves no `handoff` folder behind unless one was there. The Rust test builds under its own temp folder and swaps that folder's path for the fixed root before comparing.",
                                "fixedRoot": fixedRoot, "vault": vault.map { fileJSON($0.path, $0.data) }, "items": allItems().map(FX.item), "cases": bc])

    // ---- the list of apps ----
    let targetName = HandoffTargets.name(for:)
    let nameCases = ["/Applications/Utilities/Terminal.app", "/Applications/Some.Editor.app", "/opt/tool", "/x/Name.with.dots.app", "/Applications/Dir.app/", "/a/b/.hidden"]
    w.json("handoff/target-name.json", ["note": "The label for an app: its file name without the last extension. A Windows path ending in .exe is read the same way by the Rust port, which also splits at a backslash (not in these cases).",
                                         "cases": nameCases.map { FX.kase($0, ["url": "file://" + $0], targetName(URL(fileURLWithPath: $0))) }])

    func suite() -> (UserDefaults, () -> Void) {
        let n = "annote-fixture-handoff-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: n)!
        return (d, { UserDefaults().removePersistentDomain(forName: n) })
    }
    func entry(_ e: [String: String]) -> [String: Any] { e }
    var load: [[String: Any]] = []
    for (label, raw) in [
        ("nothing stored", [] as [[String: String]]),
        ("one good entry", [["name": "Ok", "url": "file:///Applications/Ok.app"]]),
        ("the name is trimmed", [["name": "  Padded \n", "url": "file:///a/Padded.app"]]),
        ("an empty or blank name is skipped", [["name": "", "url": "file:///x.app"], ["name": "   ", "url": "file:///y.app"]]),
        ("a url that is not a file is skipped", [["name": "Web", "url": "https://example.com/x"]]),
        ("an entry with no name or no url is skipped", [["url": "file:///y.app"], ["name": "No url"]]),
        ("the same url twice keeps the first", [["name": "Ok", "url": "file:///Applications/Ok.app"], ["name": "Ok again", "url": "file:///Applications/Ok.app"]]),
        ("order is kept", [["name": "B", "url": "file:///b.app"], ["name": "A", "url": "file:///a.app"]]),
    ] {
        let (d, done) = suite(); defer { done() }
        d.set(raw, forKey: HandoffTargets.key)
        let l = HandoffTargets(defaults: d).load()
        load.append(FX.kase(label, ["stored": raw.map(entry)], ["targets": l.map { ["name": $0.name, "url": $0.url.absoluteString] }]))
    }
    w.json("handoff/target-load.json", ["note": "What is stored (a list of name and url) in, the list that is kept out. A damaged entry is skipped, never fatal. Only file URLs are kept. On Windows the Rust port stores a name and a path, and reads `file://` followed by the path as the same thing, and refuses a path that is not absolute.", "cases": load])

    var scripts: [[String: Any]] = []
    func script(_ label: String, _ ops: [[String: String]]) {
        let (d, done) = suite(); defer { done() }
        let store = HandoffTargets(defaults: d)
        var steps: [[String: Any]] = []
        for op in ops {
            let url = URL(string: op["url"]!)!
            var added: Any = NSNull()
            switch op["op"]! {
            case "add": added = store.add(url)
            case "addAgain": added = store.add(url); if !(added as! Bool) { store.select(url) }   // what the controller does when the app is already listed
            case "remove": if let t = store.load().first(where: { $0.url == url }) { store.remove(t) }
            case "select": store.select(url)
            default: fatalError("op")
            }
            steps.append(["op": op["op"]!, "url": op["url"]!, "added": added, "targets": store.load().map { ["name": $0.name, "url": $0.url.absoluteString] }, "selected": orNull(store.selected?.absoluteString)])
        }
        scripts.append(FX.kase(label, ["ops": ops], ["steps": steps]))
    }
    script("nothing ships in the list", [])
    script("add chooses the app and names it from the file, a second is chosen too", [["op": "add", "url": "file:///Applications/Terminal.app"], ["op": "add", "url": "file:///Applications/Editor.app"]])
    script("the same app twice is refused and then chosen", [["op": "add", "url": "file:///Applications/Terminal.app"], ["op": "add", "url": "file:///Applications/Editor.app"], ["op": "addAgain", "url": "file:///Applications/Terminal.app"]])
    script("select moves the choice", [["op": "add", "url": "file:///a/A.app"], ["op": "add", "url": "file:///b/B.app"], ["op": "select", "url": "file:///a/A.app"]])
    script("a choice that is not in the list falls back to the first", [["op": "add", "url": "file:///a/A.app"], ["op": "add", "url": "file:///b/B.app"], ["op": "select", "url": "file:///zzz/Gone.app"]])
    script("remove drops it and the choice falls back to the first, then to none", [["op": "add", "url": "file:///a/A.app"], ["op": "add", "url": "file:///b/B.app"], ["op": "remove", "url": "file:///b/B.app"], ["op": "remove", "url": "file:///a/A.app"]])
    script("removing the app that is not chosen keeps the choice", [["op": "add", "url": "file:///a/A.app"], ["op": "add", "url": "file:///b/B.app"], ["op": "remove", "url": "file:///a/A.app"]])
    w.json("handoff/target-script.json", ["note": "Operations on a fresh list and the list and the chosen app after each. `add` answers true when the app was new and chooses it. `addAgain` is what the sheet does with an app already in the list: add is refused (false), then the app is chosen. `selected` is the chosen app if it is still in the list, otherwise the first, otherwise null.", "cases": scripts])
}

private func made(_ items: [Item], _ n: Int) -> [Item] { Array(items.prefix(n)) }
