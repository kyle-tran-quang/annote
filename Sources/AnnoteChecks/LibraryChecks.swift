import Foundation
import AnnoteCore
@testable import AnnoteApp

// THROWAWAY (library implementer). Synthetic items only. Run: .build/debug/LibraryShots checks
// Written as plain functions so the lead can move them into AnnoteChecks unchanged.
nonisolated(unsafe) var libraryReport: (String, Bool, String) -> Void = { _, _, _ in }
@MainActor func libCheck(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { libraryReport(name, ok(), detail()) }

@MainActor func libraryChecks() async {
    var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { utc.date(from: DateComponents(timeZone: utc.timeZone, year: y, month: m, day: d, hour: h))! }
    let now = at(2026, 12, 8)
    let g = LibraryGrouping(now: now, calendar: utc)

    // ---------- synthetic items: many per day, a year boundary, a previous year, ties ----------
    var items: [Item] = []
    var id = 101
    func add(_ d: Date, _ title: String, kind: Kind = .note, note: String = "", props: Props = Props()) {
        items.append(Item(id: id, kind: kind, title: title, created: d, note: note, props: props, image: nil, project: "p", fileName: "f\(id).md")); id += 1
    }
    for day in [1, 2, 2, 2, 5, 9, 14, 14, 20, 30] { add(at(2026, 10, day, 9 + day % 8), "Oct \(day) item \(id)") }
    for day in [1, 3, 3, 8, 8, 8, 8, 17, 24, 25, 26, 27, 30] { add(at(2026, 11, day, 10 + day % 6), "Nov \(day) item \(id)") }
    for day in [1, 3, 4, 7, 8] { add(at(2026, 12, day, 8 + day), "Dec \(day) item \(id)") }
    add(at(2026, 12, 29), "Dec 29"); add(at(2026, 12, 31), "Dec 31"); add(at(2027, 1, 1), "Jan 1"); add(at(2027, 1, 3), "Jan 3")   // one ISO week across the new year
    add(at(2025, 3, 15), "Last year"); add(at(2025, 3, 16), "Last year two")
    add(at(2026, 12, 8, 13), "Tie A"); add(at(2026, 12, 8, 13), "Tie B")                        // same time, ties break on the number
    let total = items.count

    for stop in ZoomStop.allCases {
        let groups = g.groups(items, by: stop.by)
        let ids = groups.flatMap { $0.items.map(\.id) }
        libCheck("stop \(stop.rawValue): counts add up", groups.reduce(0) { $0 + $1.items.count } == total, "\(groups.reduce(0) { $0 + $1.items.count }) vs \(total)")
        libCheck("stop \(stop.rawValue): every item drawn once", Set(ids).count == ids.count && Set(ids) == Set(items.map(\.id)))
        libCheck("stop \(stop.rawValue): group keys unique and newest first", Set(groups.map(\.key)).count == groups.count && groups.map(\.key) == groups.map(\.key).sorted(by: >), groups.map(\.key).joined(separator: " "))
        libCheck("stop \(stop.rawValue): items inside a group are newest first", groups.allSatisfy { gr in zip(gr.items, gr.items.dropFirst()).allSatisfy { ($0.created, $0.id) >= ($1.created, $1.id) } })
        libCheck("stop \(stop.rawValue): no heading is blank", groups.allSatisfy { !$0.heading.isEmpty && !$0.label.isEmpty })
    }
    let days = g.groups(items, by: .day), weeks = g.groups(items, by: .week), months = g.groups(items, by: .month)
    libCheck("fewer groups as you zoom out", days.count > weeks.count && weeks.count > months.count, "\(days.count) \(weeks.count) \(months.count)")
    libCheck("a day's heading is its date by default", days.allSatisfy { $0.heading == g.shortDate($0.items[0].created) })
    libCheck("a day's label is the short date", days.first { $0.key == "2026-12-08" }?.label == "Dec 8", days.first?.label ?? "")
    libCheck("a day in another year carries the year", days.first { $0.key == "2025-03-16" }?.label == "Mar 16, 2025", days.last?.label ?? "")
    // The capture stamp stands in for the note on a card with none: "Jun 12, 23:45", 24 hour clock, built in the grouping's own calendar.
    func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date { g.calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))! }
    let thisYear = g.calendar.component(.year, from: g.now)
    libCheck("capture stamp: this year reads like Jun 12, 23:45", g.captureStamp(at(thisYear, 6, 12, 23, 45)) == "Jun 12, 23:45", g.captureStamp(at(thisYear, 6, 12, 23, 45)))
    libCheck("capture stamp: the hour and the minute are padded to two digits", g.captureStamp(at(thisYear, 1, 3, 7, 5)) == "Jan 3, 07:05", g.captureStamp(at(thisYear, 1, 3, 7, 5)))
    libCheck("capture stamp: midnight is 00:00, not 24:00 or 12:00", g.captureStamp(at(thisYear, 3, 9, 0, 0)) == "Mar 9, 00:00", g.captureStamp(at(thisYear, 3, 9, 0, 0)))
    libCheck("capture stamp: another year carries the year", g.captureStamp(at(thisYear - 1, 6, 12, 23, 45)) == "Jun 12, \(thisYear - 1), 23:45", g.captureStamp(at(thisYear - 1, 6, 12, 23, 45)))
    let dec8 = days.first { $0.key == "2026-12-08" }
    libCheck("ties are ordered by number, higher first", dec8?.items.map(\.title).filter { $0.hasPrefix("Tie") } == ["Tie B", "Tie A"], "\(dec8?.items.map(\.title) ?? [])")
    let w49 = weeks.first { $0.key == "2026-W49" }
    libCheck("week label is Week N", w49?.label == "Week 49", w49?.label ?? "nil")
    libCheck("week heading is the date range", w49?.heading == "Nov 30 to Dec 4", w49?.heading ?? "nil")
    let w53 = weeks.first { $0.key == "2026-W53" }
    libCheck("one ISO week runs across the new year", w53?.items.count == 4 && w53?.heading == "Dec 29 to Jan 3, 2027" || w53?.heading == "Dec 29 to Jan 3", "\(w53?.items.count ?? -1) \(w53?.heading ?? "nil")")
    libCheck("a week in another year carries the year on both ends", weeks.first { $0.key == "2025-W11" }?.heading == "Mar 15, 2025 to Mar 16, 2025", weeks.last?.heading ?? "")
    libCheck("a week with all its items on one day shows that day, not a range", g.groups([items[0], items[0]].enumerated().map { var i = $1; i.id = 900 + $0; return i }, by: .week)[0].heading == g.shortDate(items[0].created))
    let oct = months.first { $0.key == "2026-10" }
    libCheck("month label is the month, with no year this year", oct?.label == "October" && oct?.items.count == 10, "\(oct?.label ?? "nil") \(oct?.items.count ?? -1)")
    libCheck("month heading is the date range", oct?.heading == "Oct 1 to Oct 30", oct?.heading ?? "nil")
    libCheck("a month in another year carries the year", months.last?.label == "March 2025", months.last?.label ?? "")
    libCheck("a month with items on one day shows that day", g.groups([items[0]], by: .month)[0].heading == g.shortDate(items[0].created))
    libCheck("empty project has no groups at any stop", ZoomStop.allCases.allSatisfy { g.groups([], by: $0.by).isEmpty })
    libCheck("a blank title never gives a blank heading", g.groups([Item(id: 1, kind: .frame, title: "  ", created: now)], by: .day)[0].heading == g.shortDate(now))

    // ---------- zoom stops ----------
    libCheck("four stops, by day, day, week, month", ZoomStop.allCases.map(\.by) == [.day, .day, .week, .month])
    libCheck("one step each way, stopping at both ends", ZoomStop.closeUp.moved(by: 1) == .medium && ZoomStop.closeUp.moved(by: -1) == .closeUp && ZoomStop.bigPicture.moved(by: 1) == .bigPicture && ZoomStop.bigPicture.moved(by: -1) == .small)
    libCheck("the bar maps to the nearest stop", [0.0, 0.2, 0.34, 0.5, 0.67, 0.9, 1.0, -1, 3].map { ZoomStop.nearest(toFraction: $0).rawValue } == [1, 2, 2, 3, 3, 4, 4, 1, 4], "\([0.0, 0.2, 0.34, 0.5, 0.67, 0.9, 1.0, -1, 3].map { ZoomStop.nearest(toFraction: $0).rawValue })")
    libCheck("a stored number outside 1 to 4 means Close-up", ZoomStop.stored(0) == .closeUp && ZoomStop.stored(9) == .closeUp && ZoomStop.stored(3) == .small)
    libCheck("stop names are spoken with what they group by", ZoomStop.small.spoken == "Small, by week" && ZoomStop.closeUp.spoken == "Close-up, by day")

    // ---------- layout rows keep every item once, whatever the width ----------
    for stop in ZoomStop.allCases { for width in [150.0, 320, 520, 800, 1200] {
        let cols = LibraryLayout.columns(stop, width: CGFloat(width)), rows = LibraryLayout.rows(g.groups(items, by: stop.by), columns: cols)
        let rowIDs = rows.flatMap { $0.items.map(\.id) }
        libCheck("rows: stop \(stop.rawValue) at \(Int(width)): each item once, rows no wider than the columns", Set(rowIDs).count == total && rowIDs.count == total && rows.allSatisfy { $0.items.count <= cols }, "cols \(cols)")
        libCheck("rows: one first row per group, one top row, one last row", rows.filter(\.isFirst).count == g.groups(items, by: stop.by).count && rows.filter(\.isTop).count == 1 && rows.filter(\.isLast).count == 1)
    } }
    libCheck("cards get smaller at every stop", LibraryLayout.width(of: .closeUp, columns: 2, available: 800) > LibraryLayout.width(of: .medium, columns: 4, available: 800) && LibraryLayout.width(of: .medium, columns: 4, available: 800) > LibraryLayout.width(of: .small, columns: 4, available: 800) && LibraryLayout.width(of: .small, columns: 4, available: 800) > LibraryLayout.width(of: .bigPicture, columns: 4, available: 800))
    libCheck("decoded size shrinks with the stop", LibraryLayout.pixels(.closeUp) > LibraryLayout.pixels(.medium) && LibraryLayout.pixels(.medium) > LibraryLayout.pixels(.small) && LibraryLayout.pixels(.small) > LibraryLayout.pixels(.bigPicture))

    // ---------- search ----------
    let s1 = Item(id: 1, kind: .frame, title: "Checkout, mobile", created: now, note: "Moved the Button higher", props: Props(link: "https://www.figma.com/design/X/Pay?node-id=1-3", file: "Payments UI"))
    let s2 = Item(id: 2, kind: .build, title: "Build feat/search", created: now, note: "", props: Props(repo: "harbor-app", branch: "feat/search", files: ["Sources/Views/Search.swift"]))
    let s3 = Item(id: 3, kind: .text, title: "Notes", created: now, note: "Café", props: Props(site: "example.com", quote: "People skim."))
    libCheck("search: note, case-insensitive", LibraryGrouping.matches(s1, query: "button") && LibraryGrouping.matches(s1, query: "BUTTON"))
    libCheck("search: title", LibraryGrouping.matches(s1, query: "checkout"))
    libCheck("search: props text (file, repo, branch, changed file, site, quote)", LibraryGrouping.matches(s1, query: "payments") && LibraryGrouping.matches(s2, query: "harbor-app") && LibraryGrouping.matches(s2, query: "feat/search") && LibraryGrouping.matches(s2, query: "Search.swift") && LibraryGrouping.matches(s3, query: "example.com") && LibraryGrouping.matches(s3, query: "skim"))
    libCheck("search: every word has to match", LibraryGrouping.matches(s1, query: "checkout button") && !LibraryGrouping.matches(s1, query: "checkout banana"))
    libCheck("search: accents are ignored", LibraryGrouping.matches(s3, query: "cafe"))
    libCheck("search: empty or blank matches everything", LibraryGrouping.matches(s1, query: "") && LibraryGrouping.matches(s1, query: "   "))
    libCheck("search: filter keeps only matches", LibraryGrouping.filter([s1, s2, s3], query: "search").map(\.id) == [2])

    // ---------- ThemeStore ----------
    let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lib-checks-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let ts = ThemeStore(root: tmp)
    libCheck("themes: no file means no themes", ts.load(project: "harbor", existing: [1, 2, 3]).isEmpty)
    try? ts.save([LibraryTheme(name: "Fewer steps", items: [101, 102, 103]), LibraryTheme(name: "Plain words", items: [102, 104]), LibraryTheme(name: "Empty")], project: "harbor")
    libCheck("themes: file is where the format says", FileManager.default.fileExists(atPath: tmp.appendingPathComponent("harbor/themes.json").path))
    let raw = (try? JSONSerialization.jsonObject(with: Data(contentsOf: ts.url("harbor")))) as? [String: Any]
    libCheck("themes: version 1 and a themes array of name and items", raw?["version"] as? Int == 1 && (raw?["themes"] as? [[String: Any]])?.first?["name"] as? String == "Fewer steps" && ((raw?["themes"] as? [[String: Any]])?.first?["items"] as? [Int]) == [101, 102, 103], "\(String(describing: raw))")
    let back = ts.load(project: "harbor", existing: [101, 102, 103, 104])
    libCheck("themes: round trip, in order", back == [LibraryTheme(name: "Fewer steps", items: [101, 102, 103]), LibraryTheme(name: "Plain words", items: [102, 104]), LibraryTheme(name: "Empty")], "\(back)")
    libCheck("themes: an item can be in several themes", back[0].items.contains(102) && back[1].items.contains(102))
    let dropped = ts.load(project: "harbor", existing: [102, 104])
    libCheck("themes: numbers whose item is gone are dropped", dropped[0].items == [102] && dropped[1].items == [102, 104] && dropped[2].items.isEmpty, "\(dropped)")
    libCheck("themes: other projects do not see them", ts.load(project: "field", existing: [101, 102]).isEmpty)
    try? "{ not json".write(to: ts.url("harbor"), atomically: true, encoding: .utf8)
    libCheck("themes: a damaged file is no themes, not a crash", ts.load(project: "harbor", existing: [101]).isEmpty)
    try? #"{"version":1,"themes":[{"name":"  ","items":[1]},{"items":[1]},{"name":"A","items":[1,"x",true,2.5,1,2,null]},{"name":"a","items":[3]},"junk",{"name":"B"}]}"#.write(to: ts.url("harbor"), atomically: true, encoding: .utf8)
    let tol = ts.load(project: "harbor", existing: [1, 2, 3])
    libCheck("themes: tolerant read skips a blank name, a missing name and junk; merges a repeated name; keeps numbers once", tol.map(\.name) == ["A", "B"] && tol[0].items == [1, 2, 3] && tol[1].items.isEmpty, "\(tol)")
    try? ts.save([LibraryTheme(name: "Dup", items: [5, 5, 6])], project: "harbor")
    libCheck("themes: saving repeats a number once", ts.load(project: "harbor", existing: [5, 6]).first?.items == [5, 6])
    libCheck("themes: a save leaves only themes.json behind (atomic write)", ((try? FileManager.default.contentsOfDirectory(atPath: tmp.appendingPathComponent("harbor").path)) ?? []).sorted() == ["themes.json"])

    // ---------- Hand off: the folder, in a temp directory, with the real Vault ----------
    let root = tmp.appendingPathComponent("vault")
    let vault = Vault(root: root); vault.trasher = Vault.removing
    try? vault.reload()
    let harbor = (try? vault.createProject("Harbor"))!, other = (try? vault.createProject("Studio"))!
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])
    let thisWeekDay = at(2026, 12, 7), lastWeek = at(2026, 11, 20), older = at(2026, 10, 3)
    var made: [Item] = []
    made.append(try! vault.add(kind: .frame, title: "Checkout", props: Props(link: "https://www.figma.com/design/AbC/Pay?node-id=1-3", file: "Pay"), image: png, note: "Cut the extra step.", project: harbor.id, created: older))
    made.append(try! vault.add(kind: .note, title: "Plain words", props: Props(), note: "Save tested better than Capture.", project: harbor.id, created: lastWeek))
    made.append(try! vault.add(kind: .image, title: "Screenshot", props: Props(app: "Notes", window: "Crit", size: "100 x 100"), image: png, note: "", project: harbor.id, created: thisWeekDay))
    made.append(try! vault.add(kind: .build, title: "Build", props: Props(repo: "harbor-app", branch: "feat/x", files: ["A.swift"]), note: "Single page.", project: harbor.id, created: at(2026, 12, 8, 9)))
    _ = try! vault.add(kind: .note, title: "Elsewhere", props: Props(), note: "Not in Harbor.", project: other.id, created: thisWeekDay)
    let b = HandoffBuilder(vaultRoot: root, now: now, calendar: utc)
    let fm = FileManager.default

    let all = try! b.build(projectID: harbor.id, projectName: "Harbor", items: vault.items, scope: .everything)
    let allDir = root.appendingPathComponent("harbor/handoff/all")
    libCheck("handoff: folder is <project>/handoff/all", all.folder.standardizedFileURL == allDir.standardizedFileURL && all.count == 4, all.folder.path)
    let kids = ((try? fm.contentsOfDirectory(atPath: allDir.path)) ?? []).sorted()
    libCheck("handoff: HANDOFF.md, items, images and nothing else", kids == ["HANDOFF.md", "images", "items"], "\(kids)")
    let itemFiles = ((try? fm.contentsOfDirectory(atPath: allDir.appendingPathComponent("items").path)) ?? [])
    libCheck("handoff: one .md per item of this project only", itemFiles.count == 4 && itemFiles.allSatisfy { $0.hasSuffix(".md") } && !itemFiles.contains { $0.contains("elsewhere") }, "\(itemFiles)")
    libCheck("handoff: an item file is a byte copy", made.allSatisfy { m in (try? Data(contentsOf: allDir.appendingPathComponent("items/\(m.fileName)"))) == (try? Data(contentsOf: root.appendingPathComponent("harbor/items/\(m.fileName)"))) })
    let imgs = ((try? fm.contentsOfDirectory(atPath: allDir.appendingPathComponent("images").path)) ?? []).sorted()
    libCheck("handoff: images are named by item number and copied", imgs == ["\(made[0].id).png", "\(made[2].id).png"] && (try? Data(contentsOf: allDir.appendingPathComponent("images/\(made[0].id).png"))) == png, "\(imgs)")
    let md = (try? String(contentsOf: allDir.appendingPathComponent("HANDOFF.md"), encoding: .utf8)) ?? ""
    libCheck("handoff: HANDOFF.md holds one Copy comment per item, using the same template", made.allSatisfy { md.contains(Comment.make($0, vault: root)) })
    let pos = made.map { md.range(of: "#\($0.id) ")?.lowerBound }
    libCheck("handoff: oldest first, newest last", pos.allSatisfy { $0 != nil } && pos[0]! < pos[1]! && pos[1]! < pos[2]! && pos[2]! < pos[3]!, "\(pos.map { $0 != nil })")
    libCheck("handoff: a short header with the count and the dates", md.hasPrefix("# Harbor\n\n4 items, Oct 3 to Dec 8.") , String(md.prefix(60)))
    libCheck("handoff: nothing from another project", !md.contains("Not in Harbor"))
    libCheck("handoff: no leftover work folder", !((try? fm.contentsOfDirectory(atPath: allDir.deletingLastPathComponent().path)) ?? []).contains { $0.hasPrefix(".building") })

    let vendors = try! NSRegularExpression(pattern: "claude|codex|cursor|chatgpt|openai|anthropic|gemini|copilot|windsurf|vs ?code|mcp|aider|llm|gpt", options: .caseInsensitive)
    func hasVendor(_ s: String) -> Bool { vendors.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    let p = all.prompt
    libCheck("prompt: under 560 characters", p.count < HandoffBuilder.promptMax, "\(p.count)")
    libCheck("prompt: names no agent or vendor", !hasVendor(p), p)
    libCheck("prompt: names the folder and HANDOFF.md", p.contains("HANDOFF.md") && p.contains(((allDir.path) as NSString).abbreviatingWithTildeInPath), p)
    libCheck("prompt: says how many items and which dates", p.contains("4 items") && p.contains("Oct 3 to Dec 8"), p)
    libCheck("prompt: the notes are the reasons and no invented decision", p.contains("Treat the notes as the reasons") && p.contains("Do not invent a decision"), p)
    libCheck("prompt: has no em dash, middot or exclamation mark", !p.contains("—") && !p.contains("·") && !p.contains("!"))
    // FINDING for the lead: HANDOFF.md reuses the Copy templates word for word (brief, PRD 5.10), and two of them name a product:
    // Build says "Claude session" and Frame ends with "Read this frame with the Figma MCP." PRD 5.10 also says the folder names no vendor.
    // The two cannot both hold. This check pins exactly where the names come from, so nothing else can sneak in.
    let mdNoTemplates = md.replacingOccurrences(of: Comment.frameLine, with: "").replacingOccurrences(of: "Claude session", with: "")
    libCheck("handoff: the only vendor names in HANDOFF.md come from the Frame and Build Copy templates", !hasVendor(mdNoTemplates) && md.contains("Claude session") && md.contains(Comment.frameLine))

    let wk = try! b.build(projectID: harbor.id, projectName: "Harbor", items: vault.items, scope: .thisWeek)
    libCheck("handoff: This week goes to week-NN and holds only this week", wk.folder.lastPathComponent == "week-50" && wk.count == 2, "\(wk.folder.lastPathComponent) \(wk.count)")
    libCheck("handoff: This week prompt says 2 items and its own dates", wk.prompt.contains("2 items") && wk.prompt.contains("Dec 7 to Dec 8") && wk.prompt.contains("week-50"), wk.prompt)
    libCheck("handoff: This week scoped count matches", b.scoped(vault.items.filter { $0.project == harbor.id }, scope: .thisWeek).count == 2)
    libCheck("handoff: the other scope's folder is left alone", fm.fileExists(atPath: allDir.appendingPathComponent("HANDOFF.md").path))

    try? "old".write(to: allDir.appendingPathComponent("stale.txt"), atomically: true, encoding: .utf8)
    try? fm.createDirectory(at: root.appendingPathComponent("harbor/handoff/mine"), withIntermediateDirectories: true)
    _ = try! b.build(projectID: harbor.id, projectName: "Harbor", items: vault.items, scope: .everything)
    libCheck("handoff: regenerating replaces the folder", !fm.fileExists(atPath: allDir.appendingPathComponent("stale.txt").path) && fm.fileExists(atPath: allDir.appendingPathComponent("HANDOFF.md").path))
    libCheck("handoff: regenerating never touches a sibling folder", fm.fileExists(atPath: root.appendingPathComponent("harbor/handoff/mine").path))

    let empty = (try? vault.createProject("Empty"))!
    var threw = false
    do { _ = try b.build(projectID: empty.id, projectName: "Empty", items: vault.items, scope: .everything) } catch { threw = (error as? HandoffError) == .nothingToShare }
    libCheck("handoff: nothing to share throws and writes no folder", threw && !fm.fileExists(atPath: root.appendingPathComponent("empty/handoff").path))
    libCheck("handoff: a week with nothing in it is nothing to share", (try? b.build(projectID: harbor.id, projectName: "Harbor", items: vault.items.filter { $0.id == made[0].id }, scope: .thisWeek)) == nil)

    try? fm.removeItem(at: root.appendingPathComponent("harbor/images/\(made[0].id).png"))
    libCheck("handoff: a missing image is skipped, never fatal", (try? b.build(projectID: harbor.id, projectName: "Harbor", items: vault.items, scope: .everything)) != nil && !fm.fileExists(atPath: allDir.appendingPathComponent("images/\(made[0].id).png").path))

    let longName = String(repeating: "Very long project name ", count: 12)
    let lp = b.prompt(projectName: longName, folder: URL(fileURLWithPath: "/Users/" + String(repeating: "a", count: 300) + "/Annote/x/handoff/all"), items: made)
    libCheck("prompt: stays under 560 with a very long name and path", lp.count < HandoffBuilder.promptMax && lp.contains("HANDOFF.md"), "\(lp.count)")
    let one = b.prompt(projectName: "Harbor", folder: allDir, items: [made[0]])
    libCheck("prompt: one item reads as 1 item, on one date", one.contains("1 item,") && one.contains("Oct 3.") && !one.contains(" to "), one)

    // ---------- Send to list ----------
    let suite = "lib-checks-\(UUID().uuidString)"; let ud = UserDefaults(suiteName: suite)!
    defer { UserDefaults().removePersistentDomain(forName: suite) }
    let tl = HandoffTargets(defaults: ud)
    libCheck("targets: nothing ships in the list", tl.load().isEmpty && tl.selected == nil)
    let termApp = URL(fileURLWithPath: "/Applications/Utilities/Terminal.app"), editApp = URL(fileURLWithPath: "/Applications/Some Editor.app")
    libCheck("targets: add chooses the app and names it from the file", tl.add(termApp) && tl.load().map(\.name) == ["Terminal"] && tl.selected == termApp)
    libCheck("targets: a second app is added and chosen", tl.add(editApp) && tl.load().map(\.name) == ["Terminal", "Some Editor"] && tl.selected == editApp)
    libCheck("targets: the same app twice is refused", !tl.add(termApp) && tl.load().count == 2)
    libCheck("targets: stored as names and urls under handoffTargets", (ud.array(forKey: "handoffTargets") as? [[String: String]])?.first?["name"] == "Terminal" && (ud.array(forKey: "handoffTargets") as? [[String: String]])?.first?["url"]?.hasPrefix("file://") == true)
    libCheck("targets: remembered by a new reader", HandoffTargets(defaults: ud).load().count == 2)
    tl.remove(tl.load()[1])
    libCheck("targets: remove drops it, and the choice falls back to the first", tl.load().map(\.name) == ["Terminal"] && tl.selected == termApp)
    tl.remove(tl.load()[0])
    libCheck("targets: with none left there is no choice", tl.load().isEmpty && tl.selected == nil)
    ud.set([["name": "Ok", "url": "file:///Applications/Ok.app"], ["name": "", "url": "file:///x.app"], ["name": "Web", "url": "https://example.com/x"], ["url": "file:///y.app"], ["name": "Ok again", "url": "file:///Applications/Ok.app"]], forKey: "handoffTargets")
    libCheck("targets: damaged, empty-named, non-file and repeated entries are skipped", tl.load().map(\.name) == ["Ok"], "\(tl.load().map(\.name))")

    // ---------- HandoffController, with fakes for Finder, the picker and opening an app ----------
    let rig = LibRig(); defer { rig.cleanup() }
    let hid = rig.model.projects.first { $0.name == "Harbor" }!.id
    let hc = HandoffController(model: rig.model, projectID: hid)
    libCheck("controller: with no apps Send is off and the sheet says what to do", hc.selectedTarget == nil && hc.status == Words.Library.addAppFirst, hc.status)
    var opened: [(URL, URL)] = [], revealed: [URL] = [], order: [String] = []
    hc.reveal = { revealed.append($0); order.append("reveal") }
    hc.openIn = { f, a in opened.append((f, a)); order.append("open:\(FileManager.default.fileExists(atPath: f.appendingPathComponent("HANDOFF.md").path))"); return nil }
    await hc.send()
    libCheck("controller: Send with no app does nothing", opened.isEmpty && rig.clip.text == nil)
    hc.showInFinder()
    libCheck("controller: Show in Finder writes the folder then reveals HANDOFF.md", revealed.count == 1 && revealed[0].lastPathComponent == "HANDOFF.md" && FileManager.default.fileExists(atPath: revealed[0].path) && hc.status == Words.Library.folderReady, "\(revealed) \(hc.status)")
    hc.copyPrompt()
    libCheck("controller: Copy the prompt writes the folder and puts the prompt on the clipboard", rig.clip.text?.contains("HANDOFF.md") == true && (rig.clip.text?.count ?? 999) < 560 && hc.status == "Folder ready. Prompt copied.", rig.clip.text ?? "nil")
    rig.clip.text = nil
    hc.pickApp = { termApp }; hc.addApp()
    libCheck("controller: Add app puts the chosen app in the list and picks it", hc.targets.map(\.name) == ["Terminal"] && hc.selectedTarget?.url == termApp && hc.status == "")
    hc.pickApp = { termApp }; hc.addApp()
    libCheck("controller: adding the same app says so in plain words", hc.targets.count == 1 && hc.status == Words.Library.alreadyListed)
    hc.pickApp = { nil }; hc.addApp()
    libCheck("controller: cancelling the picker changes nothing", hc.targets.count == 1)
    order = []; await hc.send()
    libCheck("controller: Send writes the folder, copies the prompt, then opens the app (in that order)", order == ["open:true"] && rig.clip.text?.contains("HANDOFF.md") == true && opened.count == 1 && opened[0].1 == termApp && opened[0].0.lastPathComponent == "all", "\(order) \(opened)")
    libCheck("controller: the status says where it opened", hc.status == "Folder ready. Prompt copied. Opened in Terminal. Paste the prompt there.", hc.status)
    hc.openIn = { _, _ in NSError(domain: "x", code: 1) }
    await hc.send()
    libCheck("controller: an app that cannot open says so and keeps the prompt", hc.status == Words.Library.appGone && rig.clip.text?.contains("HANDOFF.md") == true)
    let weekNow = WeekID(LibRig.now)
    libCheck("controller: This week counts only this week", hc.weekCount == rig.model.items.filter { $0.project == hid && WeekID($0.created) == weekNow }.count && hc.weekCount > 0 && hc.everythingCount == rig.model.items.filter { $0.project == hid }.count, "\(hc.weekCount)")
    let fid = rig.model.projects.first { $0.name == "Field notes" }!.id
    let fc = HandoffController(model: rig.model, projectID: fid)
    fc.choose(.thisWeek)
    libCheck("controller: a scope with nothing in it cannot be chosen", fc.scope == .everything && fc.weekCount == 0 && fc.everythingCount > 0, "\(fc.weekCount)")
    hc.remove(hc.targets[0])
    libCheck("controller: removing the last app turns Send off again", hc.targets.isEmpty && hc.selectedTarget == nil && hc.status == Words.Library.addAppFirst)
    libCheck("controller: the prompt names no vendor", !hasVendor(rig.clip.text ?? ""))

    // ---------- LibraryState: zoom is remembered, themes, search scope ----------
    let st = LibraryState(model: rig.model)
    rig.model.libraryProject = hid; st.projectChanged()
    libCheck("state: Close-up is the first stop", st.stop == .closeUp)
    st.step(1); st.step(1)
    libCheck("state: a step moves one stop and is remembered", st.stop == .small && rig.defaults.integer(forKey: "libraryZoom") == 3)
    libCheck("state: a new window opens at the remembered stop", LibraryState(model: rig.model).stop == .small)
    st.step(5); st.step(-9)
    libCheck("state: stepping stops at both ends", st.stop == .closeUp)
    let before = st.zoomTick; st.setStop(.closeUp)
    libCheck("state: choosing the same stop does nothing", st.zoomTick == before)
    libCheck("state: All projects with no search is the project grid", { rig.model.libraryProject = nil; st.query = ""; let a = st.showsProjectGrid; st.query = "x"; let b = !st.showsProjectGrid; st.query = ""; rig.model.libraryProject = hid; return a && b }())
    libCheck("state: search works across all projects", { rig.model.libraryProject = nil; st.query = "grey"; let n = st.shownItems.count; st.query = ""; rig.model.libraryProject = hid; return n > 0 && n == rig.model.items.filter { LibraryGrouping.matches($0, query: "grey") }.count }())
    let studioID = rig.model.projects.first { $0.name == "Studio" }!.id
    rig.model.libraryProject = studioID; st.projectChanged()
    libCheck("state: an empty project turns the zoom off and Hand off off", !st.zoomEnabled && !st.canHandOff && st.projectID == studioID)
    st.setStop(.bigPicture)
    libCheck("state: the stop does not change while the project is empty", st.stop == .closeUp)
    rig.model.libraryProject = hid; st.projectChanged()
    st.createTheme("Fewer steps"); st.createTheme("Plain words")
    let hItems = rig.model.items.filter { $0.project == hid }
    libCheck("state: New theme makes one, a blank or repeated name is refused", st.themes.map(\.name) == ["Fewer steps", "Plain words"] && !st.createTheme("  ") && !st.createTheme("fewer STEPS") && st.themes.count == 2)
    st.toggle(item: hItems[0].id, in: "Fewer steps"); st.toggle(item: hItems[0].id, in: "Plain words"); st.toggle(item: hItems[1].id, in: "Fewer steps")
    libCheck("state: an item can be in several themes", st.isIn(item: hItems[0].id, theme: "Fewer steps") && st.isIn(item: hItems[0].id, theme: "Plain words"))
    st.toggle(item: hItems[1].id, in: "Fewer steps")
    libCheck("state: toggling again takes it out", !st.isIn(item: hItems[1].id, theme: "Fewer steps"))
    libCheck("state: rename keeps the items and refuses a taken name", st.renameTheme("Fewer steps", to: "Less steps") && !st.renameTheme("Less steps", to: "plain words") && st.themes[0].name == "Less steps" && st.themes[0].items == [hItems[0].id])
    let st2 = LibraryState(model: rig.model); rig.model.libraryProject = hid; st2.projectChanged()
    libCheck("state: themes are on disk and a new window reads them", st2.themes.map(\.name) == ["Less steps", "Plain words"] && st2.themes[0].items == [hItems[0].id])
    rig.model.delete(hItems[0].id); st2.reloadThemes()
    libCheck("state: a deleted item leaves its themes", st2.themes.allSatisfy { !$0.items.contains(hItems[0].id) } && st2.items(of: st2.themes[0]).isEmpty)

    // ---------- words ----------
    let strings = Words.libraryStrings
    libCheck("words: no banned word or symbol in any Library string", strings.allSatisfy { s in !Words.banned.contains { s.lowercased().contains($0) } }, strings.first { s in Words.banned.contains { s.lowercased().contains($0) } } ?? "")
    for b in Words.libraryBudgets { libCheck("words: \(b.state) within \(b.max)", b.strings.reduce(0) { $0 + Words.count($1) } <= b.max, "\(b.strings.reduce(0) { $0 + Words.count($1) })") }
    print("      library fixed words: " + Words.libraryBudgets.map { "\($0.state): \($0.strings.reduce(0) { $0 + Words.count($1) })/\($0.max)" }.joined(separator: "; "))

}

// MARK: - zoom keeps the item in view (real scroll view, offscreen window)
import AppKit
import SwiftUI

@MainActor func libFindScrollView(_ v: NSView) -> NSScrollView? {
    if let s = v as? NSScrollView, s.documentView != nil, s.documentView!.frame.height > 300 { return s }
    for c in v.subviews { if let f = libFindScrollView(c) { return f } }
    return nil
}
@MainActor func libSpin(_ n: Int = 8) { for _ in 0..<n { RunLoop.current.run(until: Date().addingTimeInterval(0.12)) } }

@MainActor func libraryScrollChecks() {
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    let rig = LibRig(); defer { rig.cleanup() }
    let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
    rig.model.libraryProject = harbor
    let st = LibraryState(model: rig.model); st.projectChanged()
    let host = NSHostingController(rootView: LibraryView(state: st))
    let w = NSWindow(contentViewController: host); w.setContentSize(NSSize(width: 1180, height: 760)); w.orderBack(nil); QuietWindows.apply(w); libSpin(10)
    guard let sv = libFindScrollView(host.view) else { libCheck("scroll: a scroll view exists in the window", false); return }
    let total = sv.documentView!.frame.height
    libCheck("scroll: the timeline is taller than the window at Close-up", total > 2000, "\(total)")
    // Scroll to three different depths and zoom. Two contracts (from check-library.mjs):
    // (1) the item being read stays on screen, (2) the anchored item keeps its height from the top of the view.
    var results: [String] = [], offsets = Set<Int>(), moved = 0, kept = 0, tried = 0
    for (from, to) in [(ZoomStop.closeUp, ZoomStop.medium), (.closeUp, .small), (.closeUp, .bigPicture), (.small, .closeUp), (.medium, .bigPicture), (.bigPicture, .closeUp)] {
        for depth in [0.2, 0.5, 0.8] {
            st.setStop(from); libSpin(8)
            guard let sv = libFindScrollView(host.view) else { continue }
            let target = max(0, (sv.documentView!.frame.height - sv.contentView.bounds.height) * depth)
            sv.contentView.scroll(to: NSPoint(x: 0, y: target)); sv.reflectScrolledClipView(sv.contentView); libSpin(8)
            offsets.insert(Int(sv.contentView.bounds.origin.y / 40))
            guard let a = st.firstVisibleItemID, let before = st.top(of: a) else { libCheck("scroll: \(from)->\(to) at \(depth): an item is anchored", false); continue }
            st.setStop(to); libSpin(12)
            let after = st.top(of: a)
            tried += 1
            libCheck("scroll: \(from)->\(to) at depth \(depth): the item being read (#\(a)) is still on screen", after != nil && st.isOnScreen(a), "before \(before) after \(String(describing: after))")
            if let after { let sv2 = libFindScrollView(host.view)!, maxY = sv2.documentView!.frame.height - sv2.contentView.bounds.height
                let clamped = sv2.contentView.bounds.origin.y >= maxY - 1 || sv2.contentView.bounds.origin.y <= 1      // the view cannot scroll any further
                let ok = abs(after - max(0, before)) < 14 || clamped;
                if clamped && abs(after - max(0, before)) >= 14 { print("      clamped at the end of the scroll: \(from)->\(to) depth \(depth) content \(Int(sv2.documentView!.frame.height)) view \(Int(sv2.contentView.bounds.height)) offset \(Int(sv2.contentView.bounds.origin.y))") }; if !ok { print("      off: \(from)->\(to) depth \(depth) #\(a) before \(Int(before)) after \(Int(after)) rowH \(Int(st.height(of: a) ?? -1)) view \(Int(st.viewHeight))") }; if ok { kept += 1 }; if abs(after - before) > 1 { moved += 1 } }
            results.append("#\(a)")
        }
    }
    libCheck("scroll: the three depths really scrolled to different places", offsets.count >= 3, "\(offsets.sorted())")
    libCheck("scroll: the anchored item keeps its height from the top (within 14 pt) in every case", kept == tried, "\(kept) of \(tried)")
    print("      distinct scroll depths: \(offsets.count); anchored items differ: \(Set(results).count); zooms that had to move the item: \(moved) of \(tried)")
    // Counts add up in the real view too: every item is reachable at every stop (the model, not the drawn rows, because rows are lazy).
    print("      scroll checks anchored: \(results.joined(separator: " "))")
}

@MainActor func libraryWindowChecks() {
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    let rig = LibRig(); defer { rig.cleanup() }
    let key = "NSWindow Frame AnnoteLibrary"
    UserDefaults.standard.removeObject(forKey: key); defer { UserDefaults.standard.removeObject(forKey: key) }
    let c = LibraryWindowController(model: rig.model)
    let w = c.window!
    libCheck("window: titled Annote", w.title == "Annote")
    
    libCheck("window: opens on the active project, which stays active", rig.model.libraryProject == rig.model.activeProject && rig.model.libraryProject != nil)
    libCheck("window: does not force a colour scheme", w.appearance == nil)
    c.show(); libSpin(6)
    libCheck("window: show() brings it on screen", w.isVisible)
    libCheck("window: the content cannot be made smaller than 900 x 600 (after it is on screen)", w.contentMinSize.width >= 900 && w.contentMinSize.height >= 600, "\(w.contentMinSize) \(w.minSize)")
    w.setContentSize(NSSize(width: 300, height: 200)); libSpin(4)
    libCheck("window: shrinking is refused at 900 x 600", w.contentLayoutRect.width >= 899 && w.contentLayoutRect.height >= 599, "\(w.contentLayoutRect.size) frame \(w.frame.size)")
    w.setFrame(NSRect(x: 120, y: 140, width: 1000, height: 700), display: true); libSpin(3)
    NotificationCenter.default.post(name: NSWindow.didResizeNotification, object: w); libSpin(2)
    libCheck("window: the frame is written to the defaults", UserDefaults.standard.string(forKey: key) != nil, "\(String(describing: UserDefaults.standard.string(forKey: key)))")
    w.setFrame(NSRect(x: 120, y: 140, width: 1000, height: 700), display: true)
    let c2 = LibraryWindowController(model: rig.model)
    libCheck("window: a second window comes back at the saved size", abs(c2.window!.frame.width - 1000) < 2 && abs(c2.window!.frame.height - 700) < 2, "\(c2.window!.frame)")
    w.close(); c2.window?.close()
}

// MARK: - feedback round: Settings as a page, the sidebar, Add, login, words

@MainActor final class FakeLogin: LoginItem {
    var state: LoginState = .off
    var fail = false, approval = false
    func set(_ on: Bool) -> String? {
        if fail { return Words.loginFailed }
        state = on ? (approval ? .needsApproval : .on) : .off
        return state == .needsApproval && on ? Words.loginApprove : nil
    }
}

@MainActor func feedbackRoundChecks() {
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    let rig = LibRig(); defer { rig.cleanup() }
    let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
    let rec = FakeRecorder(), login = FakeLogin()
    let st = LibraryState(model: rig.model, recorder: rec, login: login)

    // ---- Settings is a page of the window, not a window ----
    libCheck("settings: the page starts on the library", st.page == .library)
    rig.model.libraryProject = harbor; st.projectChanged()
    st.showSettings()
    libCheck("settings: showSettings opens the page", st.page == .settings)
    libCheck("settings: opening clears a selected item so no detail pane is left open", st.selectedID == nil)
    libCheck("settings: the project in view is unchanged while Settings is open", rig.model.libraryProject == harbor)
    st.select(project: nil)
    libCheck("settings: choosing All projects leaves Settings", st.page == .library && rig.model.libraryProject == nil)
    st.showSettings(); st.select(project: harbor)
    libCheck("settings: choosing a project leaves Settings", st.page == .library && rig.model.libraryProject == harbor)
    let activeBefore = rig.model.activeProject
    let other = rig.model.projects.first { $0.id != activeBefore }!.id
    st.showSettings(); st.select(project: other)
    libCheck("settings: choosing a project here does not make it the active one (PRD 5.6)", rig.model.activeProject == activeBefore && rig.model.libraryProject == other, "\(rig.model.activeProject) vs \(activeBefore)")
    st.select(project: harbor)

    // ---- what closing the old window did still happens when the page is left ----
    st.showSettings()
    st.settings.editor.change()
    libCheck("settings: the shortcut recorder is listening after Change", rec.listening && st.settings.editor.recording)
    st.leaveSettings()
    libCheck("settings: leaving the page stops the recorder (it swallows every key while it listens)", !rec.listening && !st.settings.editor.recording)
    st.showSettings()
    st.settings.projectName = "  Pier  "; st.leaveSettings()
    libCheck("settings: leaving the page saves a typed project name", rig.model.activeName == "Pier", rig.model.activeName)
    libCheck("settings: leaving twice is harmless", { st.leaveSettings(); return st.page == .library }())
    let editorBefore = ObjectIdentifier(st.settings.editor)
    st.showSettings(); st.leaveSettings(); st.showSettings()
    libCheck("settings: opening again keeps the same editor, so a half-made change is not lost", ObjectIdentifier(st.settings.editor) == editorBefore)
    st.leaveSettings()
    st.showSettings(); st.settings.projectName = "Harbor"; st.leaveSettings()

    // ---- open at login ----
    let st2 = LibraryState(model: rig.model, recorder: FakeRecorder(), login: login)
    st2.settings.setLogin(true)
    libCheck("login: on", st2.settings.loginIsOn && st2.settings.loginState == .on && st2.settings.loginMessage == nil)
    st2.settings.setLogin(false)
    libCheck("login: off", !st2.settings.loginIsOn && st2.settings.loginMessage == nil)
    login.approval = true; st2.settings.setLogin(true)
    libCheck("login: waiting for approval shows as on, with the reason", st2.settings.loginIsOn && st2.settings.loginState == .needsApproval && st2.settings.loginMessage == Words.loginApprove)
    login.approval = false; login.state = .off; login.fail = true; st2.settings.setLogin(true)
    libCheck("login: a refusal shows the reason and the switch stays off", !st2.settings.loginIsOn && st2.settings.loginMessage == Words.loginFailed)
    st2.settings.opened()
    libCheck("login: opening the page clears an old message", st2.settings.loginMessage == nil)
    login.fail = false; login.state = .unavailable
    libCheck("login: a copy that is not an app bundle reports it", { st2.settings.opened(); return st2.settings.loginState == .unavailable && !st2.settings.loginIsOn }())

    // ---- the Add button ----
    let st3 = LibraryState(model: rig.model)
    rig.model.libraryProject = nil; st3.projectChanged()
    libCheck("add: All projects adds a project", st3.add == .project && st3.addPlaceholder == Words.Library.newProject)
    let before = rig.model.projects.count
    libCheck("add: an empty name is refused and nothing is made", !st3.submitAdd("   ") && rig.model.projects.count == before)
    libCheck("add: a project name makes a project", st3.submitAdd("  Atlas  ") && rig.model.projects.count == before + 1 && rig.model.projects.contains { $0.name == "Atlas" })
    libCheck("add: the new project is shown in the Library", st3.projectID != nil && rig.model.name(of: st3.projectID!) == "Atlas")
    libCheck("add: inside a project it adds a Note", st3.add == .note && st3.addPlaceholder == Words.addNote)
    let atlas = st3.projectID!, n0 = rig.model.items.filter { $0.project == atlas }.count
    libCheck("add: a note is saved into the project in view", st3.submitAdd("Cut the tour.") && rig.model.items.filter { $0.project == atlas }.count == n0 + 1)
    let made = rig.model.items.first { $0.project == atlas }
    libCheck("add: the note is a Note item whose title and note are the text", made?.kind == .note && made?.note == "Cut the tour." && made?.title == "Cut the tour.", "\(String(describing: made))")
    // The island saves into the ACTIVE project. The Library's Add saves into the project IN VIEW. Make them differ and see where it lands.
    rig.model.setActive(harbor)
    libCheck("add: setup, the active project is not the one in view", rig.model.activeProject == harbor && st3.projectID == atlas)
    libCheck("add: a note goes to the project in view, not the active one", st3.submitAdd("Kept the grey.") && rig.model.items.contains { $0.title == "Kept the grey." && $0.project == atlas } && !rig.model.items.contains { $0.title == "Kept the grey." && $0.project == harbor })
    st3.mode = .themes
    libCheck("add: Themes has its own button, so Add is hidden there", st3.add == nil && !st3.submitAdd("x"))
    st3.mode = .timeline

    // ---- New project in the sidebar (owner, 2026-12-09). It calls createProject directly, from any page and any project ----
    let side = LibraryState(model: rig.model)
    rig.model.libraryProject = harbor; side.projectChanged()
    let sideBefore = rig.model.projects.count
    libCheck("sidebar: an empty name makes no project", !side.createProject("  ") && !side.createProject("") && rig.model.projects.count == sideBefore)
    libCheck("sidebar: a name makes a project and shows it, from inside another project", side.createProject(" Beacon ") && rig.model.projects.count == sideBefore + 1 && side.projectID.map { rig.model.name(of: $0) } == "Beacon")
    side.showSettings()
    let fromSettings = side.createProject("Cobalt")
    libCheck("sidebar: from Settings, a new project leaves Settings and shows the project", fromSettings && side.page == .library && side.projectID.map { rig.model.name(of: $0) } == "Cobalt", "made \(fromSettings), page \(side.page), project \(String(describing: side.projectID)), projects \(rig.model.projects.map(\.name))")

    // ---- clicking a day heading renames the timeline heading, independent of item titles ----
    do {
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        side.select(project: h)
        let g = LibraryGrouping(now: rig.model.now())
        func inView() -> [Item] { rig.model.items.filter { $0.project == h } }
        let day = g.groups(inView(), by: .day).first!, newest = day.items.first!
        libCheck("heading: a day's heading defaults to its date", day.heading == g.shortDate(newest.created))
        let oldItemTitle = newest.title
        let renamedOk = side.renameTimelineGroup(day.key, to: "  Renamed   day ")
        libCheck("heading: renaming timeline group changes timeline heading", renamedOk && rig.model.timelineHeadings(of: h)[day.key] == "Renamed day", "renamedOk: \(renamedOk), side.projectID: \(String(describing: side.projectID)), h: \(h), headings: \(rig.model.timelineHeadings(of: h))")
        libCheck("heading: item title is unaffected by timeline rename", rig.model.items.first { $0.id == newest.id }?.title == oldItemTitle)
        let after = g.groups(inView(), by: .day, headings: side.timelineHeadings).first { $0.key == day.key }!
        libCheck("heading: the day now shows the new timeline name", after.heading == "Renamed day" && after.items.map(\.id) == day.items.map(\.id))
        libCheck("heading: renaming item does not change timeline heading", side.commitRename(newest.id, "New Image Name") && rig.model.items.first { $0.id == newest.id }?.title == "New Image Name" && rig.model.timelineHeadings(of: h)[day.key] == "Renamed day")
        let fresh = Vault(root: rig.root); try? fresh.reload()
        libCheck("heading: the timeline heading is saved in project.json, so a fresh Vault shows it", fresh.timelineHeading(h, key: day.key) == "Renamed day")
        libCheck("heading: item title is saved in item file", fresh.item(newest.id)?.title == "New Image Name")
    }

    // ---- the sidebar toggle is remembered ----
    let st4 = LibraryState(model: rig.model)
    libCheck("sidebar: starts open", st4.sidebarVisible)
    st4.setSidebar(false)
    libCheck("sidebar: folding is remembered by a new window", LibraryState(model: rig.model).sidebarVisible == false)
    st4.setSidebar(true)
    libCheck("sidebar: opening is remembered too", LibraryState(model: rig.model).sidebarVisible)

    // ---- sidebar project carries over the set thumbnail ----
    do {
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        let pics = rig.model.images(in: h)
        if let pick = pics.last {
            st4.chooseThumbnail(pick, for: h)
            libCheck("sidebar: project thumbnailURL carries over chosen item picture", rig.model.thumbnailURL(of: h) == rig.model.vault.imageURL(pick) && rig.model.hasChosenThumbnail(h))
            st4.chooseThumbnail(nil, for: h)
            libCheck("sidebar: automatic fallback returns newest picture", rig.model.thumbnailURL(of: h) == rig.model.vault.imageURL(pics.first!) && !rig.model.hasChosenThumbnail(h))
        }
    }

    // ---- the island's Open Annote button ----
    libCheck("island: Open Annote is a fixed word already in the menu", Words.menuOpen == "Open Annote")
}
