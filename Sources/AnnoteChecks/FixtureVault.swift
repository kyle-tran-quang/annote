import Foundation
import CoreGraphics
@testable import AnnoteCore

// Fixtures: vault rules, a replayable vault scenario, note timing rules, hot corners, double tap, hotkeys, update rules, the nudge, words.

// MARK: Vault naming rules

func fixtureVaultRules(_ w: FixtureWriter) {
    let names = ["Harbor", "  Harbor  ", "Harbor!", "My Project 2", "a/b\\c", "..", "---", "", "   ", "Ünïcödé Café", "日本語プロジェクト", "UPPER lower", "a--b", "-lead-and-trail-",
                 String(repeating: "x", count: 100), "emoji \u{1F600} name", "tab\tname", "dots.in.name", "under_score", "Harbor 2026-12", "ÀÉÎ", "ß straße", "İstanbul", "ǅ", "x\u{0301}y"]
    w.json("vault/folder-name.json", ["note": "Project display name in, folder name out. Letters and digits (Unicode aware) are kept, lower-cased. Everything else is a dash. Runs of dashes become one. At most 48 characters. Empty gives 'project'. UNVERIFIED: Foundation's lowercased() and CharacterSet.alphanumerics for non-ASCII. The Rust port should match the ASCII and Latin-1 cases exactly and report any difference elsewhere.",
                                     "cases": names.map { FX.kase($0.isEmpty ? "(empty)" : $0, ["name": $0], Vault.folderName($0)) }])

    let titles = ["  Hello   world  ", "", "   ", "a\nb\tc", String(repeating: "x", count: 100), String(repeating: "word ", count: 30), "é\u{0301}", String(repeating: "\u{1F600}", count: 90), "ends with space after cut " + String(repeating: "y", count: 55)]
    w.json("vault/clean-title.json", ["note": "Title rename. null means keep the old title. At most 80 characters, then trailing spaces trimmed.",
                                      "cases": titles.map { FX.kase($0.isEmpty ? "(empty)" : String($0.prefix(30)), ["text": $0], orNull(Vault.cleanTitle($0))) }])

    let editPaths = ["images/112-edit-0a1b2c3d.png", "images/112-edit-0A1B2C3D.png", "images/112-edit-0a1b2c3.png", "images/112-edit-0a1b2c3d4.png", "images/-edit-0a1b2c3d.png", "images/abc-edit-0a1b2c3d.png",
                     "images/112-edit-0a1b2c3d.jpg", "112-edit-0a1b2c3d.png", "images/112-edit-0a1b2c3d.png ", "images/../112-edit-0a1b2c3d.png", "images/112-edit-0a1b2c3g.png", "images/112-edit-0a1b2c3d-edit-0a1b2c3d.png",
                     "images/112.png", "", "images/1-edit-00000000.png", "images/\u{0663}-edit-0a1b2c3d.png", "images/112-edit-\u{0660}a1b2c3d.png"]
    w.json("vault/is-edit-path.json", ["note": "The one shape an edited picture's path may have. Anything else is not read.", "cases": editPaths.map { FX.kase($0.isEmpty ? "(empty)" : $0, ["path": $0], Vault.isEditPath($0)) }])

    let covers = ["images/112.png", "images/1.png", "images/.png", "images/abc.png", "images/112.jpg", "cover-0a1b2c3d.png", "cover-.png", "cover-a/b.png", "cover-..png", "cover-../x.png", "images/1/2.png", "other.png", "", "cover-x", "images/\u{0663}.png"]
    w.json("vault/is-cover-path.json", ["cases": covers.map { FX.kase($0.isEmpty ? "(empty)" : $0, ["path": $0], Vault.isCoverPath($0)) }])

    let bgs = ["bg-0a1b2c3d.png", "bg-0A1B2C3D.png", "bg-0a1b2c3.png", "bg-0a1b2c3d4.png", "bg-0a1b2c3g.png", "bg-0a1b2c3d.jpg", "0a1b2c3d.png", "bg-../x.png", "", "bg-0a1b2c3d.PNG", "bg-\u{0660}a1b2c3d.png"]
    w.json("vault/background-name.json", ["cases": bgs.map { FX.kase($0.isEmpty ? "(empty)" : $0, ["name": $0], BackgroundLibrary.isValid($0)) }])
}

// MARK: Vault scenario

/// Every file under `root`, as a path and its text (md, json) or its size (anything else). Sorted, so two runs compare.
private func snapshot(_ root: URL) -> [String: String] {
    var out: [String: String] = [:]
    let fm = FileManager.default
    // /var is a link to /private/var on macOS, and the enumerator gives the resolved path. Resolve both, or the temp folder leaks into the names.
    let base = root.resolvingSymlinksInPath()
    guard let e = fm.enumerator(at: base, includingPropertiesForKeys: [.isDirectoryKey]) else { return out }
    for case let u as URL in e {
        if (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { continue }
        let rel = String(u.resolvingSymlinksInPath().path.dropFirst(base.path.count + 1))
        if ["md", "json"].contains(u.pathExtension), let s = try? String(contentsOf: u, encoding: .utf8) { out[rel] = s }
        else { out[rel] = "<\((try? Data(contentsOf: u))?.count ?? -1) bytes>" }
    }
    return out
}

func fixtureVaultScenario(_ w: FixtureWriter) {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("annote-fixture-\(UUID().uuidString)", isDirectory: true)
    let trash = tmp.appendingPathComponent("trash-outside", isDirectory: true)
    let root = tmp.appendingPathComponent("vault", isDirectory: true)
    try! fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }
    let vault = Vault(root: root)
    vault.trasher = Vault.removing
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])
    let edited = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 9, 9, 9, 9])

    var steps: [[String: Any]] = []
    var last: [String: String] = snapshot(root)
    func record(_ op: [String: Any], _ result: Any) {
        let now = snapshot(root)
        var changed: [String: Any] = [:]
        for (k, v) in now where last[k] != v { changed[k] = v }
        let removed = last.keys.filter { now[$0] == nil }.sorted()
        last = now
        steps.append(["op": op, "result": result, "filesChanged": changed, "filesRemoved": removed,
                      "items": vault.items.map(\.id), "projects": vault.projects.map { ["id": $0.id, "name": $0.name, "about": $0.about, "cover": orNull($0.cover)] as [String: Any] }])
    }
    func iso(_ d: Date) -> String { FX.iso(d) }
    func add(_ project: String, _ kind: Kind, _ title: String, note: String = "", props: Props = Props(), image: Bool = false, at: Date) {
        let it = try! vault.add(kind: kind, title: title, props: props, image: image ? png : nil, note: note, project: project, created: at)
        record(["do": "add", "project": project, "kind": kind.rawValue, "title": title, "note": note, "props": FX.props(props), "image": image, "created": iso(at)],
               ["id": it.id, "fileName": it.fileName, "imagePath": orNull(it.image)])
    }

    // Projects: the folder name comes from the name, a clash gets -2, -3.
    for n in ["Harbor", "Harbor!", "Harbor", "Notes"] {
        let p = try! vault.createProject(n)
        record(["do": "createProject", "name": n], p.id)
    }
    // Numbers start at 101 and rise across projects.
    add("harbor", .note, "Cut the tour", note: "Three steps", at: FX.at(2026, 12, 14, 9, 30, 5))
    add("harbor", .image, "Screenshot of Safari", props: Props(app: "Safari", window: "Docs", size: "10 x 10"), image: true, at: FX.at(2026, 12, 14, 9, 31, 0))
    add("harbor-2", .text, "Quote", props: Props(site: "example.com", quote: "Hello"), at: FX.at(2026, 12, 13, 8, 0, 0))
    add("notes", .frame, "Figma frame", props: Props(link: "https://www.figma.com/design/AbCdEf1234567/M?node-id=1-3", file: "M"), image: true, at: FX.at(2026, 12, 14, 9, 30, 5))   // same time as 101: ties by number
    add("harbor", .note, "Awkward/Title: with *chars* and a very long tail " + String(repeating: "z", count: 60), at: FX.at(2026, 12, 14, 23, 59, 59))
    add("harbor", .build, "Claude session", props: Props(repo: "annote", branch: "main", files: ["a.swift"]), at: FX.at(2026, 12, 15, 0, 0, 0))

    // Edits.
    try! vault.setNote(101, "  Three steps, not seven.  ")
    record(["do": "setNote", "id": 101, "note": "  Three steps, not seven.  "], "ok")
    try! vault.setStarred(101, true)
    record(["do": "setStarred", "id": 101, "on": true], "ok")
    try! vault.setStarred(101, false)
    record(["do": "setStarred", "id": 101, "on": false], "ok")                                          // unstar: the file goes back to version 1
    try! vault.setStarred(101, true)
    record(["do": "setStarred", "id": 101, "on": true], "ok")
    var r = try! vault.setTitle(105, "  Cut   the\ntour  ")
    record(["do": "setTitle", "id": 105, "text": "  Cut   the\ntour  "], r)
    r = try! vault.setTitle(105, "Cut the tour")
    record(["do": "setTitle", "id": 105, "text": "Cut the tour"], r)                                     // same title: nothing written
    r = try! vault.setTitle(105, "   ")
    record(["do": "setTitle", "id": 105, "text": "   "], r)
    r = try! vault.attachImage(101, png: png, dropped: "From client.png")
    record(["do": "attachImage", "id": 101, "dropped": "From client.png"], r)                           // a Note becomes an Image
    r = try! vault.attachImage(101, png: png, dropped: "Again.png")
    record(["do": "attachImage", "id": 101, "dropped": "Again.png"], r)                                 // refused: it has a picture
    r = try! vault.attachImage(102, png: png, dropped: "x.png")
    record(["do": "attachImage", "id": 102, "dropped": "x.png"], r)                                     // refused: not a Note
    // The edited picture: its file name carries random hex, so the fixture records the SHAPE only and the replay supplies its own.
    // The item is written as version 3 and the item file is not byte-compared for `edited`: see `editedNote` in the output.
    let before = vault.item(102)!
    r = try! vault.setEdited(102, png: edited)
    let afterEdit = vault.item(102)!
    let editShapeOK = afterEdit.edited.map { Vault.isEditPath($0) } ?? false
    steps.append(["op": ["do": "setEdited", "id": 102], "result": ["ok": r, "pathIsEditShape": editShapeOK, "versionAfter": ItemFile.version(of: afterEdit), "versionBefore": ItemFile.version(of: before)],
                  "filesChanged": [:] as [String: Any], "filesRemoved": [] as [String], "items": vault.items.map(\.id), "projects": [] as [Any], "skipSnapshot": true])
    r = try! vault.setEdited(102, png: nil)
    steps.append(["op": ["do": "clearEdited", "id": 102], "result": ["ok": r, "editedAfter": vault.item(102)?.edited as Any? ?? NSNull(), "versionAfter": ItemFile.version(of: vault.item(102)!)],
                  "filesChanged": [:] as [String: Any], "filesRemoved": [] as [String], "items": vault.items.map(\.id), "projects": [] as [Any], "skipSnapshot": true])
    last = snapshot(root)                   // the two steps above are not snapshotted: they carry a random file name
    r = try! vault.setEdited(103, png: edited)
    steps.append(["op": ["do": "setEdited", "id": 103], "result": r, "filesChanged": [:] as [String: Any], "filesRemoved": [] as [String], "items": vault.items.map(\.id), "projects": [] as [Any], "skipSnapshot": true])   // 103 has no picture: refused

    // Move between projects: the picture goes with it.
    try! vault.move(102, to: "notes")
    record(["do": "move", "id": 102, "to": "notes"], "ok")
    try! vault.move(102, to: "notes")
    record(["do": "move", "id": 102, "to": "notes"], "ok")                                             // already there: nothing
    try! vault.move(102, to: "nope")
    record(["do": "move", "id": 102, "to": "nope"], "ok")                                              // no such project: nothing

    // Project metadata.
    try! vault.setAbout("harbor", "  A tool for designers.\n\nSecond paragraph.  ")
    record(["do": "setAbout", "project": "harbor", "text": "  A tool for designers.\n\nSecond paragraph.  "], "ok")
    try! vault.setAbout("harbor", "   ")
    record(["do": "setAbout", "project": "harbor", "text": "   "], "ok")                               // empty removes the key
    try! vault.setTimelineHeading("harbor", key: "2026-12-14", heading: "  Launch week  ")
    record(["do": "setTimelineHeading", "project": "harbor", "key": "2026-12-14", "heading": "  Launch week  "], "ok")
    try! vault.setTimelineHeading("harbor", key: "2026-12-15", heading: "Next")
    record(["do": "setTimelineHeading", "project": "harbor", "key": "2026-12-15", "heading": "Next"], "ok")
    try! vault.setTimelineHeading("harbor", key: "2026-12-14", heading: "")
    record(["do": "setTimelineHeading", "project": "harbor", "key": "2026-12-14", "heading": ""], "ok")  // empty removes it
    try! vault.setCover("harbor", to: "images/102.png")
    record(["do": "setCover", "project": "harbor", "path": "images/102.png"], "ok")
    try! vault.setCover("harbor", to: nil)
    record(["do": "setCover", "project": "harbor"], "ok")

    // Rename: the folder follows the name, a clash gets a number.
    var id = try! vault.renameProject("harbor-2", to: "Harbor Two")
    record(["do": "renameProject", "id": "harbor-2", "name": "Harbor Two"], id)
    id = try! vault.renameProject("harbor-2".isEmpty ? "" : "harbor-two", to: "Notes")
    record(["do": "renameProject", "id": "harbor-two", "name": "Notes"], id)                           // a clash with the "notes" folder
    id = try! vault.renameProject("notes-2", to: "NOTES 2")
    record(["do": "renameProject", "id": "notes-2", "name": "NOTES 2"], id)                            // the same folder: only the name changes
    id = try! vault.renameProject("notes-2", to: "   ")
    record(["do": "renameProject", "id": "notes-2", "name": "   "], id)                                // empty: nothing

    // Trash an item. Its number is not reused.
    try! vault.trash(104)
    record(["do": "trash", "id": 104], "ok")
    add("harbor", .note, "After the trash", at: FX.at(2026, 12, 16, 10, 0, 0))

    // Delete a project that holds the highest number. The counter is written first, so the number is not reused.
    let doomed = try! vault.createProject("Doomed")
    record(["do": "createProject", "name": "Doomed"], doomed.id)
    add("doomed", .note, "Highest number", at: FX.at(2026, 12, 17, 10, 0, 0))
    _ = try! vault.deleteProject("doomed")
    record(["do": "deleteProject", "id": "doomed"], "ok")
    add("harbor", .note, "Number after the deleted project", at: FX.at(2026, 12, 18, 10, 0, 0))

    // The counter is rebuilt when vault.json is lost, from the highest number on disk.
    try! fm.removeItem(at: root.appendingPathComponent("vault.json"))
    record(["do": "deleteFile", "path": "vault.json"], "ok")
    add("harbor", .note, "After vault.json was lost", at: FX.at(2026, 12, 19, 10, 0, 0))

    // vault.json behind the disk: the disk wins.
    try! Data("{\"nextID\":5,\"version\":1}".utf8).write(to: root.appendingPathComponent("vault.json"))
    record(["do": "writeFile", "path": "vault.json", "text": "{\"nextID\":5,\"version\":1}"], "ok")
    add("harbor", .note, "Counter behind the disk", at: FX.at(2026, 12, 19, 11, 0, 0))

    // vault.json ahead of the disk: the counter wins.
    try! Data("{\"nextID\":900,\"version\":1}".utf8).write(to: root.appendingPathComponent("vault.json"))
    record(["do": "writeFile", "path": "vault.json", "text": "{\"nextID\":900,\"version\":1}"], "ok")
    add("harbor", .note, "Counter ahead of the disk", at: FX.at(2026, 12, 19, 12, 0, 0))

    // vault.json that is not JSON: rebuilt from disk.
    try! Data("not json".utf8).write(to: root.appendingPathComponent("vault.json"))
    record(["do": "writeFile", "path": "vault.json", "text": "not json"], "ok")
    add("harbor", .note, "Counter unreadable", at: FX.at(2026, 12, 19, 13, 0, 0))

    // Files the index must skip, never drop: a version 4 file, a broken file, a project folder with no project.json.
    let future = "---\nversion: 4\nid: 5000\nkind: \"Note\"\ntitle: \"From the future\"\ncreated: \"2026-12-20T10:00:00Z\"\nnote: \"x\"\nprops: {}\nmood: \"new\"\n---\n"
    try! future.write(to: root.appendingPathComponent("harbor/items/20261220-100000-5000-from-the-future.md"), atomically: true, encoding: .utf8)
    try! "garbage".write(to: root.appendingPathComponent("harbor/items/broken.md"), atomically: true, encoding: .utf8)
    try! "not an item".write(to: root.appendingPathComponent("harbor/items/readme.txt"), atomically: true, encoding: .utf8)
    try! fm.createDirectory(at: root.appendingPathComponent("not-a-project/items"), withIntermediateDirectories: true)
    try! "---\nversion: 1\nid: 6000\nkind: \"Note\"\ntitle: \"Orphan\"\ncreated: \"2026-12-20T10:00:00Z\"\nnote: \"\"\nprops: {}\n---\n".write(to: root.appendingPathComponent("not-a-project/items/orphan.md"), atomically: true, encoding: .utf8)
    try! vault.reload()
    steps.append(["op": ["do": "writeFiles", "files": ["harbor/items/20261220-100000-5000-from-the-future.md": future, "harbor/items/broken.md": "garbage", "harbor/items/readme.txt": "not an item",
                                                       "not-a-project/items/orphan.md": "(a valid version 1 item in a folder with no project.json)"], "then": "reload"],
                  "result": "ok", "filesChanged": [:] as [String: Any], "filesRemoved": [] as [String], "items": vault.items.map(\.id), "projects": vault.projects.map(\.id), "skipSnapshot": true])
    last = snapshot(root)
    // The next number is above the skipped version 4 file's number too? It is NOT read, so it is not counted. Recorded as it is.
    add("harbor", .note, "After the future file", at: FX.at(2026, 12, 20, 11, 0, 0))
    let future4 = (try? String(contentsOf: root.appendingPathComponent("harbor/items/20261220-100000-5000-from-the-future.md"), encoding: .utf8)) == future
    steps.append(["op": ["do": "check", "what": "the version 4 file is untouched"], "result": future4, "filesChanged": [:] as [String: Any], "filesRemoved": [] as [String], "items": vault.items.map(\.id), "projects": [] as [Any], "skipSnapshot": true])

    // Restore an item that was trashed (Undo) and a whole project.
    let back = Item(id: 104, kind: .text, title: "Quote", created: FX.at(2026, 12, 13, 8, 0, 0), note: "", props: Props(site: "example.com", quote: "Hello"), project: "harbor", fileName: "20261213-080000-104-quote.md")
    try! vault.restore(back, from: "harbor")
    record(["do": "restore", "project": "harbor", "item": FX.item(back)], "ok")

    // Final file tree, for a whole-folder comparison.
    let final = snapshot(root)
    w.json("vault/scenario.json", [
        "note": "A vault built by a script of operations. Replay `steps` in order on an empty folder, with each step's `created` as the clock, and compare the result and `filesChanged` after every step (the item files are byte for byte). Steps marked skipSnapshot are not byte-compared (random hex in a name, or files written outside the app). The trash is a plain delete here. Project order uses a case-insensitive compare: names here are ASCII.",
        "editedNote": "setEdited writes `images/<id>-edit-<8 lower hex>.png` with random hex. Only its shape and the item's version are compared.",
        "steps": steps, "finalFiles": final])
    _ = trash
}

// MARK: Note rules and timing

func fixtureNoteRules(_ w: FixtureWriter) {
    let drafts = ["", "   ", "\n\t", "hello", "  hello  ", "a\nb", "é", "\u{00A0}"]
    var store: [[String: Any]] = []
    for (mode, name) in [(CloseMode.save, "save"), (.skip, "skip"), (.idle, "idle")] {
        for d in drafts { store.append(FX.kase("\(name): \(d.debugDescription)", ["mode": name, "draft": d], orNull(NoteRules.noteToStore(mode, draft: d)))) }
    }
    w.json("note-rules/note-to-store.json", ["note": "What a close writes. null means leave the note as it is. Esc (skip) drops the text, an empty note changes nothing.", "cases": store])

    var idle: [[String: Any]] = []
    for d in drafts { for inside in [false, true] { idle.append(FX.kase("\(d.debugDescription) inside=\(inside)", ["draft": d, "pointerInside": inside], NoteRules.shouldIdleClose(draft: d, pointerInside: inside))) } }
    w.json("note-rules/idle-close.json", ["cases": idle])

    var corner: [[String: Any]] = []
    for s in [0.0, 1.999, 2.0, 2.0001, 8, 1000] { corner.append(FX.kase("\(s) s", ["secondsSinceKey": s], NoteRules.cornerTakesKeyboard(secondsSinceKey: s))) }
    w.json("note-rules/corner-takes-keyboard.json", ["cases": corner])

    w.json("note-rules/constants.json", ["idleSeconds": NoteRules.idleSeconds, "hoverRearmSeconds": NoteRules.hoverRearmSeconds, "cornerDwell": NoteRules.cornerDwell, "cornerCooldown": NoteRules.cornerCooldown,
                                          "typingWindow": NoteRules.typingWindow, "toastSeconds": NoteRules.toastSeconds, "errorSeconds": NoteRules.errorSeconds, "undoSeconds": NoteRules.undoSeconds,
                                          "revealDwell": NoteRules.revealDwell, "revealHideDelay": NoteRules.revealHideDelay])
}

// MARK: Hot corner

func fixtureHotCorner(_ w: FixtureWriter) {
    var out: [[String: Any]] = []
    for v: Int? in [nil, 0, 1, 2, 3, 4, 5, 6, 7, 10, 11, 12, 13, 14, 8, 9, 15, 99, -1, 1000] {
        for c in Corner.allCases {
            let s = HotCornerRule.status(c, value: v)
            out.append(FX.kase("\(c.rawValue) value=\(v.map(String.init) ?? "unset")", ["corner": c.rawValue, "value": orNull(v)], ["macAction": orNull(s.macAction), "isFree": s.isFree]))
        }
    }
    w.json("hot-corner/status.json", ["note": "`defaults read com.apple.dock wvous-<corner>-corner` value in, status out. Unset, 0 and 1 are free (ASSUMED). A value that is not in the table is taken ('another action'), never free. On Windows no corner is taken: that case is added in the Rust port and is not in this file.",
                                      "cornerTitles": Corner.allCases.map { ["corner": $0.rawValue, "title": $0.title, "defaultsKey": $0.defaultsKey] }, "cases": out])
    let all = HotCornerRule.all([.tl: 2, .br: 14, .bl: 0])
    w.json("hot-corner/all.json", ["cases": [FX.kase("tl 2, br 14, bl 0, tr unset", ["values": ["tl": 2, "br": 14, "bl": 0]], all.map { ["corner": $0.corner.rawValue, "macAction": orNull($0.macAction), "isFree": $0.isFree] })]])

    // Where the pointer is, in Cocoa coordinates (origin at the bottom left of the primary display).
    let one = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let two = [CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: 1440, y: 0, width: 1920, height: 1080)]
    let stacked = [CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: -200, y: 900, width: 1920, height: 1080)]
    let points: [(String, CGPoint, [CGRect])] = [
        ("bottom left exact", CGPoint(x: 0, y: 0), [one]), ("bottom left inset", CGPoint(x: 2, y: 2), [one]), ("bottom left past inset", CGPoint(x: 3, y: 0), [one]), ("bottom right exact", CGPoint(x: 1440, y: 0), [one]),
        ("bottom right inset", CGPoint(x: 1438, y: 2), [one]), ("top left exact", CGPoint(x: 0, y: 900), [one]), ("top right exact", CGPoint(x: 1440, y: 900), [one]), ("top right inset", CGPoint(x: 1438, y: 898), [one]),
        ("top edge middle", CGPoint(x: 700, y: 900), [one]), ("left edge middle", CGPoint(x: 0, y: 450), [one]), ("centre", CGPoint(x: 720, y: 450), [one]),
        ("one past the right edge", CGPoint(x: 1441, y: 0), [one]), ("two past the right edge", CGPoint(x: 1442, y: 0), [one]), ("one past the top", CGPoint(x: 0, y: 901), [one]),
        ("second display bottom left", CGPoint(x: 1440, y: 0), two), ("second display bottom right", CGPoint(x: 3360, y: 0), two), ("second display top right", CGPoint(x: 3360, y: 1080), two),
        ("shared edge between displays", CGPoint(x: 1440, y: 500), two), ("shared edge corner", CGPoint(x: 1440, y: 900), two), ("above both", CGPoint(x: 700, y: 2000), two),
        ("stacked top display bottom left", CGPoint(x: -200, y: 900), stacked), ("stacked top display top right", CGPoint(x: 1720, y: 1980), stacked),
        ("negative origin", CGPoint(x: -200, y: 1980), stacked), ("no frames", CGPoint(x: 0, y: 0), []), ("fractional", CGPoint(x: 1.5, y: 1.5), [one]), ("just inside inset", CGPoint(x: 2.0001, y: 0), [one]),
    ]
    func inset(_ n: String) -> CGFloat { n.contains("inset-4") ? 4 : 2 }
    var cs: [[String: Any]] = []
    for (name, p, frames) in points {
        cs.append(FX.kase(name, ["point": FX.pt(p), "frames": frames.map(FX.rect), "inset": 2], orNull(CornerGeometry.corner(at: p, in: frames)?.rawValue)))
        _ = inset
    }
    cs.append(FX.kase("inset 10", ["point": FX.pt(CGPoint(x: 8, y: 8)), "frames": [FX.rect(one)], "inset": 10], orNull(CornerGeometry.corner(at: CGPoint(x: 8, y: 8), in: [one], inset: 10)?.rawValue)))
    cs.append(FX.kase("inset 0", ["point": FX.pt(CGPoint(x: 1, y: 1)), "frames": [FX.rect(one)], "inset": 0], orNull(CornerGeometry.corner(at: CGPoint(x: 1, y: 1), in: [one], inset: 0)?.rawValue)))
    w.json("hot-corner/pointer.json", ["note": "Pointer position and display frames (Cocoa coordinates: origin at the bottom left, y up) in, corner out. Frames are grown by 1 point so a pointer exactly on the top or right edge counts. The Windows shell converts its own coordinates first.", "cases": cs])

    // Autohide reveal zone.
    let screens = [one, CGRect(x: -200, y: 900, width: 1920, height: 1080), CGRect(x: 0, y: 0, width: 800, height: 600)]
    var rz: [[String: Any]] = []
    for s in screens {
        let panel = CGRect(x: s.midX - 100, y: s.maxY - 40, width: 200, height: 32)
        rz.append(FX.kase("screen \(Int(s.width))x\(Int(s.height))", ["screen": FX.rect(s), "panel": FX.rect(panel)], ["zone": FX.rect(RevealGeometry.zone(screen: s)), "keep": FX.rect(RevealGeometry.keep(screen: s, panel: panel))]))
    }
    w.json("hot-corner/reveal.json", ["note": "Autohide zone and keep area, Cocoa coordinates.", "constants": ["zoneWidth": FX.d(RevealGeometry.zoneWidth), "zoneHeight": FX.d(RevealGeometry.zoneHeight), "margin": FX.d(RevealGeometry.margin)], "cases": rz])
}

// MARK: Double tap

func fixtureDoubleTap(_ w: FixtureWriter) {
    let C = Hotkey.cmd, O = Hotkey.option, S = Hotkey.shift, K = Hotkey.control
    struct Sample { var t: Double; var held: UInt32; var activity: Int }
    func s(_ t: Double, _ h: UInt32, _ a: Int = 0) -> Sample { Sample(t: t, held: h, activity: a) }
    let scripts: [(String, UInt32?, [Sample])] = [
        ("two quick command taps fire at the second release", C, [s(0, 0), s(0.10, C), s(0.18, 0), s(0.30, C), s(0.38, 0)]),
        ("one tap does not fire", C, [s(0, 0), s(0.10, C), s(0.18, 0), s(1.0, 0)]),
        ("second tap too late", C, [s(0, 0), s(0.10, C), s(0.18, 0), s(0.70, C), s(0.78, 0)]),
        ("gap exactly 0.4 still counts", C, [s(0, C), s(0.10, 0), s(0.50, C), s(0.60, 0)]),
        ("gap just over 0.4 does not", C, [s(0, C), s(0.10, 0), s(0.5001, C), s(0.60, 0)]),
        ("hold exactly 0.35 is a tap", C, [s(0, C), s(0.35, 0), s(0.40, C), s(0.75, 0)]),
        ("hold just over 0.35 is not", C, [s(0, C), s(0.3501, 0), s(0.40, C), s(0.50, 0)]),
        ("held too long while still down spoils it", C, [s(0, C), s(0.40, C), s(0.45, 0), s(0.50, C), s(0.55, 0)]),
        ("a key during the first tap cancels", C, [s(0, C, 0), s(0.05, C, 1), s(0.10, 0, 1), s(0.20, C, 1), s(0.28, 0, 1)]),
        ("Command C does not count", C, [s(0, C, 0), s(0.10, C, 1), s(0.20, 0, 1), s(0.30, C, 1), s(0.40, 0, 1)]),
        ("a click between the taps cancels", C, [s(0, C, 0), s(0.08, 0, 0), s(0.15, 0, 1), s(0.20, C, 1), s(0.28, 0, 1)]),
        ("a scroll during the second tap cancels", C, [s(0, C, 0), s(0.08, 0, 0), s(0.20, C, 0), s(0.25, C, 1), s(0.30, 0, 1)]),
        ("second tap with activity at its start only", C, [s(0, C, 0), s(0.08, 0, 0), s(0.20, C, 0), s(0.28, 0, 0)]),
        ("two modifiers together spoil it", C, [s(0, C | S), s(0.1, 0), s(0.2, C), s(0.3, 0)]),
        ("a second modifier joining spoils it", C, [s(0, C), s(0.05, C | S), s(0.1, C), s(0.15, 0), s(0.25, C), s(0.3, 0)]),
        ("different modifiers do not make a double tap", C, [s(0, C), s(0.1, 0), s(0.2, O), s(0.3, 0)]),
        ("swapping one modifier for another spoils it", C, [s(0, C), s(0.05, O), s(0.1, 0), s(0.2, C), s(0.3, 0)]),
        ("the watched modifier only", C, [s(0, O), s(0.1, 0), s(0.2, O), s(0.3, 0)]),
        ("option double tap with option watched", O, [s(0, O), s(0.1, 0), s(0.2, O), s(0.3, 0)]),
        ("control double tap", K, [s(0, K), s(0.1, 0), s(0.2, K), s(0.3, 0)]),
        ("shift double tap", S, [s(0, S), s(0.1, 0), s(0.2, S), s(0.3, 0)]),
        ("watch all: command", nil, [s(0, C), s(0.1, 0), s(0.2, C), s(0.3, 0)]),
        ("watch all: shift", nil, [s(0, S), s(0.1, 0), s(0.2, S), s(0.3, 0)]),
        ("watch all: one then another does not fire", nil, [s(0, S), s(0.1, 0), s(0.2, C), s(0.3, 0)]),
        ("fires once, then needs two more taps", C, [s(0, C), s(0.1, 0), s(0.2, C), s(0.3, 0), s(0.4, C), s(0.5, 0), s(0.6, C), s(0.7, 0)]),
        ("three quick taps fire once", C, [s(0, C), s(0.1, 0), s(0.2, C), s(0.3, 0), s(0.4, C), s(0.5, 0)]),
        ("four quick taps fire twice", C, [s(0, C), s(0.1, 0), s(0.2, C), s(0.3, 0), s(0.4, C), s(0.5, 0), s(0.6, C), s(0.7, 0)]),
        ("spoiled waits for all keys up", C, [s(0, C | S), s(0.1, C), s(0.2, 0), s(0.3, C), s(0.4, 0), s(0.5, C), s(0.6, 0)]),
        ("only non-modifier bits are masked off", C, [s(0, C | 0x1), s(0.1, 0), s(0.2, C | 0x1), s(0.3, 0)]),
        ("empty script", C, []),
        ("always idle", C, [s(0, 0), s(1, 0), s(2, 0)]),
        ("first tap is slow, second is fine", C, [s(0, C), s(0.5, 0), s(0.6, C), s(0.7, 0)]),
        ("tap that starts exactly as the gap ends", C, [s(0, C), s(0.1, 0), s(0.5, C), s(0.55, 0)]),
        ("release then press in the same sample", C, [s(0, C), s(0.1, 0), s(0.1, C), s(0.2, 0)]),
        ("time going backwards", C, [s(1.0, C), s(0.5, 0), s(0.6, C), s(0.7, 0)]),
    ]
    var out: [[String: Any]] = []
    for (name, target, samples) in scripts {
        var d = DoubleTapDetector(target: target)
        var fired: [[String: Any]] = []
        for (i, x) in samples.enumerated() { if let m = d.feed(time: x.t, held: x.held, activity: x.activity) { fired.append(["sample": i, "modifier": Int(m)]) } }
        out.append(FX.kase(name, ["target": orNull(target.map { Int($0) }), "samples": samples.map { ["time": $0.t, "held": Int($0.held), "activity": $0.activity] as [String: Any] }], ["fired": fired]))
    }
    // Reset mid-gesture.
    var d = DoubleTapDetector(target: C)
    _ = d.feed(time: 0, held: C, activity: 0); _ = d.feed(time: 0.1, held: 0, activity: 0); d.reset()
    let afterReset = d.feed(time: 0.2, held: C, activity: 0) ?? 0
    let afterReset2 = d.feed(time: 0.3, held: 0, activity: 0) ?? 0
    out.append(FX.kase("reset forgets the first tap (reset after sample 1)", ["target": Int(C), "samples": [["time": 0.0, "held": Int(C), "activity": 0], ["time": 0.1, "held": 0, "activity": 0], ["reset": true], ["time": 0.2, "held": Int(C), "activity": 0], ["time": 0.3, "held": 0, "activity": 0]]],
                       ["fired": afterReset == 0 && afterReset2 == 0 ? [] as [Any] : [["sample": 4, "modifier": Int(afterReset2)]]]))
    w.json("double-tap/detector.json", ["note": "A script of samples (time, modifiers held in Carbon bits, activity counter) in, the taps that fired out. `fired` lists the sample index and the modifier. The Rust port must give the same list for every script.",
                                        "constants": ["maxHold": DoubleTapDetector.maxHold, "gap": DoubleTapDetector.gap, "all": Int(DoubleTapDetector.all)], "cases": out])
}

// MARK: Hotkey

func fixtureHotkey(_ w: FixtureWriter) {
    let C = Hotkey.cmd, S = Hotkey.shift, O = Hotkey.option, K = Hotkey.control
    let sys = [SystemShortcut(id: 64, keyCode: 49, flags: SystemShortcuts.cmdFlag, name: "Spotlight"), SystemShortcut(id: 60, keyCode: 49, flags: SystemShortcuts.controlFlag, name: "the previous input source"),
               SystemShortcut(id: 32, keyCode: 126, flags: SystemShortcuts.controlFlag, name: "Mission Control"), SystemShortcut(id: 28, keyCode: 20, flags: SystemShortcuts.shiftFlag | SystemShortcuts.cmdFlag, name: "screenshots")]
    let keys: [(String, Hotkey)] = [
        ("default control option space", .default), ("cmd space", Hotkey(keyCode: 49, modifiers: C, key: "Space")), ("control space", Hotkey(keyCode: 49, modifiers: K, key: "Space")), ("shift only k", Hotkey(keyCode: 40, modifiers: S, key: "K")),
        ("no modifier", Hotkey(keyCode: 40, modifiers: 0, key: "K")), ("cmd k", Hotkey(keyCode: 40, modifiers: C, key: "K")), ("cmd shift k", Hotkey(keyCode: 40, modifiers: C | S, key: "K")), ("option k", Hotkey(keyCode: 40, modifiers: O, key: "K")),
        ("f5 alone", Hotkey(keyCode: 96, modifiers: 0, key: "F5")), ("f13 alone", Hotkey(keyCode: 105, modifiers: 0, key: "F13")), ("cmd f1", Hotkey(keyCode: 122, modifiers: C, key: "F1")),
        ("control up conflicts with mission control", Hotkey(keyCode: 126, modifiers: K, key: "Up")), ("control up with option is free", Hotkey(keyCode: 126, modifiers: K | O, key: "Up")),
        ("cmd shift 4 conflicts with screenshots", Hotkey(keyCode: 20, modifiers: C | S, key: "4")), ("cmd shift 4 with option is free", Hotkey(keyCode: 20, modifiers: C | S | O, key: "4")),
        ("double tap command", Hotkey.doubleTap(C)!), ("double tap option", Hotkey.doubleTap(O)!), ("double tap shift", Hotkey.doubleTap(S)!), ("double tap control", Hotkey.doubleTap(K)!),
        ("double tap of a non modifier", Hotkey(keyCode: 0, modifiers: 0x2000, key: "?", doubleTap: true)), ("double tap with two modifiers", Hotkey(keyCode: 0, modifiers: C | S, key: "?", doubleTap: true)),
        ("enter alone", Hotkey(keyCode: 36, modifiers: 0, key: "Return")), ("control enter", Hotkey(keyCode: 36, modifiers: K, key: "Return")),
    ]
    var rule: [[String: Any]] = []
    for (name, h) in keys {
        let p = HotkeyRule.validate(h, system: sys)
        rule.append(FX.kase(name, ["hotkey": FX.hotkey(h), "system": sys.map { ["id": $0.id, "keyCode": Int($0.keyCode), "flags": Int($0.flags), "name": $0.name] as [String: Any] }],
                            ["problem": orNull(p.map { String(describing: $0) }), "key": orNull(p?.key), "message": orNull(p?.message), "caps": h.caps, "display": h.display,
                             "settingsLink": orNull(p.flatMap { SystemSettingsPage.link(for: $0) })]))
    }
    w.json("hotkey/validate.json", ["note": "Hotkey and the list of shortcuts the OS holds in, the problem out. Modifier bits are Carbon's (cmd 0x100, shift 0x200, option 0x800, control 0x1000). The Rust model keeps the same bits so a stored shortcut loads on both. `settingsLink` is macOS only and is not ported.", "cases": rule])

    // Stored shortcuts: JSON in, shortcut out. An older file has no doubleTap.
    let stored: [(String, String)] = [
        ("current", "{\"keyCode\":49,\"modifiers\":6144,\"key\":\"Space\",\"doubleTap\":false}"), ("old, no doubleTap", "{\"keyCode\":49,\"modifiers\":6144,\"key\":\"Space\"}"),
        ("double tap", "{\"keyCode\":0,\"modifiers\":256,\"key\":\"⌘\",\"doubleTap\":true}"), ("missing key name", "{\"keyCode\":49,\"modifiers\":6144}"), ("wrong type", "{\"keyCode\":\"49\",\"modifiers\":6144,\"key\":\"Space\"}"),
        ("extra field ignored", "{\"keyCode\":49,\"modifiers\":6144,\"key\":\"Space\",\"x\":1}"), ("not json", "nope"),
    ]
    var st: [[String: Any]] = []
    for (name, text) in stored {
        let h = try? JSONDecoder().decode(Hotkey.self, from: Data(text.utf8))
        st.append(FX.kase(name, ["json": text], orNull(h.map(FX.hotkey))))
    }
    var enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let encoded = [Hotkey.default, Hotkey.doubleTap(C)!].map { String(decoding: try! enc.encode($0), as: UTF8.self) }
    enc = JSONEncoder()
    w.json("hotkey/stored.json", ["note": "A saved shortcut read back. null means unreadable: the default is used. `encoded` is what Swift writes (sorted keys).", "encoded": encoded, "cases": st])

    let names: [UInt32] = [49, 36, 48, 51, 117, 53, 123, 124, 125, 126, 115, 119, 116, 121, 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90, 0, 40, 200]
    w.json("hotkey/key-names.json", ["note": "Names for keys with no printable character. These are macOS virtual key codes: Windows maps its own codes to the same names in the shell.",
                                      "cases": names.map { FX.kase(String($0), ["keyCode": Int($0)], ["name": orNull(Hotkey.specialKeyName($0)), "isFunctionKey": Hotkey.isFunctionKey($0)]) }])

    let flags: [UInt] = [0, UInt(SystemShortcuts.controlFlag), UInt(SystemShortcuts.optionFlag | SystemShortcuts.cmdFlag), UInt(SystemShortcuts.mask), UInt(SystemShortcuts.mask) | 0x10000 | 0x100 | 0x20, 0x10000, 0x800000]
    w.json("hotkey/carbon-from-flags.json", ["note": "macOS only. Not ported to Windows. Kept so the bit layout is written down.", "cases": flags.map { FX.kase(String($0), ["flags": Int($0)], Int(Hotkey.carbon(fromFlags: $0))) }])

    // The plist of macOS shortcuts. macOS only, but the parse is pure.
    let plist: [String: Any] = [
        "64": ["enabled": true, "value": ["parameters": [32, 49, 1048576], "type": "standard"]], "60": ["enabled": false, "value": ["parameters": [32, 49, 262144]]],
        "61": ["enabled": true, "value": ["parameters": [65535, 49, 262144 | 131072]]], "32": ["enabled": true, "value": ["parameters": [65535, 126, 8650752]]],
        "999": ["enabled": true, "value": ["parameters": [65535, 12, 1048576]]], "x": ["enabled": true, "value": ["parameters": [1, 2, 3]]], "28": ["enabled": true, "value": ["parameters": [52, 21, 1179648]]],
        "29": ["enabled": true, "value": ["parameters": [1]]], "30": ["enabled": 1, "value": ["parameters": [65535, 20, 1048576]]],
    ]
    let parsed = SystemShortcuts.parse(plist)
    w.json("hotkey/system-shortcuts-parse.json", ["note": "macOS only. A symbolic hotkeys plist in, the shortcuts that are on out.", "input": plist,
                                                   "expected": parsed.map { ["id": $0.id, "keyCode": Int($0.keyCode), "flags": Int($0.flags), "name": $0.name] as [String: Any] }])
}
// MARK: Update

func fixtureUpdate(_ w: FixtureWriter) {
    let versions = ["1.0.0", "1.0", "1", "v1.2.3", "V1.2.3", " 1.2.3 ", "1.2.3-beta", "1.2.3-beta-2", "1.2.3+build", "1..2", "1.2.", ".1", "", "v", "abc", "1.a", "-1", "1.-2", "01.02.03", "10.0.0", "1.2.3.4", "0", "00", "999999999999999999999", "1.2.3 ", "１.２"]
    var parse: [[String: Any]] = []
    for v in versions { parse.append(FX.kase(v.isEmpty ? "(empty)" : v, ["text": v], orNull(AppVersion(v).map { ["parts": $0.parts, "text": $0.text] as [String: Any] }))) }
    w.json("update/version-parse.json", ["note": "A pre-release label after '-' is ignored. A '+' build tag is NOT split off, so '1.2.3+build' is unreadable. Numbers above Int.max are unreadable.", "cases": parse])

    let pairs: [(String, String)] = [("1.0", "1.0.0"), ("1.0.1", "1.0.0"), ("1.0.0", "1.0.1"), ("1.9", "1.10"), ("2", "1.99.99"), ("1.2.3", "1.2.3-beta"), ("0", "0.0.0.0"), ("1.2.3.4", "1.2.3"), ("v1.3.0", "1.3.0"), ("1.3.9", "1.4.0")]
    var cmp: [[String: Any]] = []
    for (a, b) in pairs {
        let x = AppVersion(a)!, y = AppVersion(b)!
        cmp.append(FX.kase("\(a) vs \(b)", ["a": a, "b": b], ["less": x < y, "greater": x > y, "equal": x == y]))
    }
    w.json("update/version-compare.json", ["note": "Missing parts count as 0.", "cases": cmp])

    func release(tag: String = "v1.3.1", url: String? = "https://github.com/kyle-tran-quang/annote/releases/tag/v1.3.1", assets: Any? = nil) -> [String: Any] {
        var o: [String: Any] = ["tag_name": tag]
        if let url { o["html_url"] = url }
        if let assets { o["assets"] = assets }
        return o
    }
    let hex = String(repeating: "ab", count: 32)
    func asset(name: String = "Annote-1.3.1.zip", size: Any = 1234, state: Any? = "uploaded", digest: Any? = "sha256:" + String(repeating: "ab", count: 32)) -> [String: Any] {
        var a: [String: Any] = ["name": name, "size": size]
        if let state { a["state"] = state }
        if let digest { a["digest"] = digest }
        return a
    }
    let releases: [(String, String, [String: Any]?, Data?)] = [
        ("newer with a package", "1.3.0", release(assets: [asset()]), nil),
        ("same version", "1.3.1", release(assets: [asset()]), nil),
        ("older release than the app", "1.4.0", release(assets: [asset()]), nil),
        ("no assets: page only", "1.3.0", release(), nil),
        ("asset named wrong", "1.3.0", release(assets: [asset(name: "Annote.zip")]), nil),
        ("asset state not uploaded", "1.3.0", release(assets: [asset(state: "open")]), nil),
        ("asset state missing counts as uploaded", "1.3.0", release(assets: [asset(state: nil)]), nil),
        ("asset size zero", "1.3.0", release(assets: [asset(size: 0)]), nil),
        ("asset size exactly the cap", "1.3.0", release(assets: [asset(size: 150_000_000)]), nil),
        ("asset size over the cap", "1.3.0", release(assets: [asset(size: 150_000_001)]), nil),
        ("asset size is a string", "1.3.0", release(assets: [asset(size: "1234")]), nil),
        ("digest missing", "1.3.0", release(assets: [asset(digest: nil)]), nil),
        ("digest wrong algorithm", "1.3.0", release(assets: [asset(digest: "sha1:" + String(repeating: "a", count: 40))]), nil),
        ("digest upper case is lowered", "1.3.0", release(assets: [asset(digest: "SHA256:" + hex.uppercased())]), nil),
        ("digest too short", "1.3.0", release(assets: [asset(digest: "sha256:abcd")]), nil),
        ("digest not hex", "1.3.0", release(assets: [asset(digest: "sha256:" + String(repeating: "g", count: 64))]), nil),
        ("second asset matches", "1.3.0", release(assets: [asset(name: "other.zip"), asset()]), nil),
        ("html_url off github", "1.3.0", release(url: "https://evil.example/x", assets: [asset()]), nil),
        ("html_url http", "1.3.0", release(url: "http://github.com/x", assets: [asset()]), nil),
        ("html_url missing", "1.3.0", release(url: nil, assets: [asset()]), nil),
        ("html_url github subdomain", "1.3.0", release(url: "https://api.github.com/x", assets: [asset()]), nil),
        ("tag with odd characters: no package", "1.3.0", release(tag: "v1.3.1-beta", assets: [asset()]), nil),
        ("tag without v", "1.3.0", release(tag: "1.3.1", assets: [asset()]), nil),
        ("tag unreadable", "1.3.0", release(tag: "latest", assets: [asset()]), nil),
        ("tag missing", "1.3.0", ["html_url": "https://github.com/x"], nil),
        ("current unreadable counts as 0", "dev build", release(assets: [asset()]), nil),
        ("current empty counts as 0", "", release(assets: [asset()]), nil),
        ("body is not json", "1.3.0", nil, Data("not json".utf8)),
        ("body is an array", "1.3.0", nil, Data("[1,2]".utf8)),
        ("body is empty", "1.3.0", nil, Data()),
    ]
    var res: [[String: Any]] = []
    for (name, current, rel, raw) in releases {
        let data = raw ?? (try! JSONSerialization.data(withJSONObject: rel!, options: [.sortedKeys]))
        let r = UpdateCheck.result(current: current, data: data)
        var exp: [String: Any]
        switch r {
        case .upToDate: exp = ["result": "upToDate"]
        case .failed: exp = ["result": "failed"]
        case .available(let v, let page, let pkg):
            exp = ["result": "available", "version": v, "page": page.absoluteString, "package": orNull(pkg.map { ["url": $0.url.absoluteString, "bytes": $0.bytes, "sha256": $0.sha256] as [String: Any] })]
        }
        res.append(FX.kase(name, ["current": current, "body": String(decoding: data, as: UTF8.self)], exp))
    }
    w.json("update/result.json", ["note": "The current version and GitHub's latest-release JSON in, the answer out. The download address is built from the tag and file name and never taken from the release. Owner and repo are fixed.", "owner": UpdateCheck.owner, "repo": UpdateCheck.repo, "maxBytes": UpdateInstall.maxBytes, "cases": res])

    let urls = ["https://github.com/x", "https://github.com/kyle-tran-quang/annote/releases/download/v1/a.zip", "https://release-assets.githubusercontent.com/x", "https://objects.githubusercontent.com/x", "https://github-releases.githubusercontent.com/x",
                "http://github.com/x", "https://github.com:443/x", "https://github.com:8443/x", "https://user@github.com/x", "https://user:pw@github.com/x", "https://GITHUB.COM/x", "https://evil.github.com/x", "https://github.com.evil.example/x", "https://githubusercontent.com/x",
                "https://api.github.com/x", "ftp://github.com/x", "file:///x", "https://raw.githubusercontent.com/x"]
    w.json("update/allowed-download.json", ["note": "Which hosts a download may touch.", "cases": urls.map { FX.kase($0, ["url": $0], UpdateInstall.allowedDownload(URL(string: $0)!)) }])

    let places = ["/Applications/Annote.app", "/Users/x/Applications/Annote.app", "/Volumes/Annote/Annote.app", "/private/var/folders/x/AppTranslocation/ABC/d/Annote.app", "/Applications/Annote", "/Applications/Annote.app/", "/tmp/Annote.app", "/Volumes/Macintosh HD/Applications/Annote.app", ""]
    w.json("update/replaceable-place.json", ["note": "macOS only: where the app may replace itself. The Windows shell has its own rule.", "cases": places.map { FX.kase($0.isEmpty ? "(empty)" : $0, ["path": $0], UpdateInstall.replaceablePlace($0)) }])
}

// MARK: Nudge

func fixtureNudge(_ w: FixtureWriter) {
    // A script of minutes. Each row is one tick. The state after each is written out, so a port can be compared tick by tick.
    struct Tick { var now: Date; var idle: Double; var sinceKey: Double; var lastSave: Date?; var ready: Bool; var dismiss = false }
    func run(_ name: String, _ ticks: [Tick], to out: inout [[String: Any]]) {
        var s = Nudge.State()
        var rows: [[String: Any]] = []
        for t in ticks {
            if t.dismiss { Nudge.dismiss(&s, now: t.now, calendar: FX.utc); rows.append(["dismissAt": FX.iso(t.now), "state": state(s)]); continue }
            let r = Nudge.tick(&s, now: t.now, idle: t.idle, sinceKey: t.sinceKey, lastSave: t.lastSave, ready: t.ready, calendar: FX.utc)
            rows.append(["now": FX.iso(t.now), "idle": t.idle, "sinceKey": t.sinceKey, "lastSave": orNull(t.lastSave.map(FX.iso)), "ready": t.ready, "minutes": orNull(r), "state": state(s)])
        }
        out.append(["name": name, "ticks": rows])
    }
    func state(_ s: Nudge.State) -> [String: Any] {
        ["day": orNull(s.day.map(FX.iso)), "activeSinceSave": s.activeSinceSave, "activeSinceNudge": s.activeSinceNudge, "shownToday": s.shownToday, "lastDismissedDay": orNull(s.lastDismissedDay.map(FX.iso)),
         "streak": s.streak, "quietUntil": orNull(s.quietUntil.map(FX.iso)), "seenSave": orNull(s.seenSave.map(FX.iso))]
    }
    let day1 = FX.at(2026, 12, 14, 9, 0, 0)
    func minutes(_ n: Int, from: Date, idle: Double = 5, sinceKey: Double = 10, save: Date? = FX.at(2026, 12, 14, 8, 0, 0), ready: Bool = true) -> [Tick] {
        (0..<n).map { Tick(now: from.addingTimeInterval(Double($0) * 60), idle: idle, sinceKey: sinceKey, lastSave: save, ready: ready) }
    }
    var out: [[String: Any]] = []
    run("shows after 45 active minutes", minutes(50, from: day1), to: &out)
    run("never saved: never shows", minutes(60, from: day1, save: nil), to: &out)
    run("idle minutes do not count", minutes(60, from: day1, idle: 200), to: &out)
    run("idle exactly 120 does not count, 119.9 does", [Tick(now: day1, idle: 120, sinceKey: 10, lastSave: FX.at(2026, 12, 14, 8), ready: true), Tick(now: day1.addingTimeInterval(60), idle: 119.9, sinceKey: 10, lastSave: FX.at(2026, 12, 14, 8), ready: true)], to: &out)
    run("not ready holds it back and it shows when ready", minutes(46, from: day1, ready: false) + minutes(2, from: day1.addingTimeInterval(46 * 60)), to: &out)
    run("typing blocks it until a pause of 3 seconds", minutes(46, from: day1, sinceKey: 1) + [Tick(now: day1.addingTimeInterval(46 * 60), idle: 5, sinceKey: 2.9, lastSave: FX.at(2026, 12, 14, 8), ready: true), Tick(now: day1.addingTimeInterval(47 * 60), idle: 5, sinceKey: 3, lastSave: FX.at(2026, 12, 14, 8), ready: true)], to: &out)
    run("at most 2 a day", minutes(200, from: day1), to: &out)
    run("a save clears the count", minutes(30, from: day1) + minutes(20, from: day1.addingTimeInterval(30 * 60), save: FX.at(2026, 12, 14, 9, 31)), to: &out)
    run("a new day starts the count again", minutes(40, from: FX.at(2026, 12, 14, 22, 0)) + minutes(40, from: FX.at(2026, 12, 15, 0, 0)), to: &out)
    run("dismiss is quiet for the day", minutes(46, from: day1) + [Tick(now: day1.addingTimeInterval(46 * 60), idle: 0, sinceKey: 0, lastSave: nil, ready: true, dismiss: true)] + minutes(100, from: day1.addingTimeInterval(47 * 60)), to: &out)
    // Dismissed on two days in a row: quiet for 7 days.
    var seq: [Tick] = []
    for d in 0..<2 {
        let start = FX.at(2026, 12, 14 + d, 9, 0)
        seq += minutes(46, from: start, save: FX.at(2026, 12, 14, 8))
        seq.append(Tick(now: start.addingTimeInterval(46 * 60), idle: 0, sinceKey: 0, lastSave: nil, ready: true, dismiss: true))
    }
    seq += minutes(60, from: FX.at(2026, 12, 17, 9, 0), save: FX.at(2026, 12, 14, 8))
    run("dismissed two days in a row: quiet for 7 days", seq, to: &out)
    // A gap of one day between dismissals does not make a streak.
    var gap: [Tick] = []
    for d in [0, 2] {
        let start = FX.at(2026, 12, 14 + d, 9, 0)
        gap += minutes(46, from: start, save: FX.at(2026, 12, 14, 8))
        gap.append(Tick(now: start.addingTimeInterval(46 * 60), idle: 0, sinceKey: 0, lastSave: nil, ready: true, dismiss: true))
    }
    run("dismissed two days apart: no streak", gap, to: &out)
    run("a save after the quiet clears it", seq + [Tick(now: FX.at(2026, 12, 17, 12), idle: 5, sinceKey: 10, lastSave: FX.at(2026, 12, 17, 11), ready: true)] + minutes(50, from: FX.at(2026, 12, 17, 12, 1), save: FX.at(2026, 12, 17, 11)), to: &out)
    w.json("nudge/ticks.json", ["note": "A script of one-minute ticks (and Dismiss presses) in, `minutes` (the number the line says, or null) and the whole state after each out. Days are UTC. The state's date fields are ISO 8601.",
                                 "constants": ["afterMinutes": Nudge.afterMinutes, "perDay": Nudge.perDay, "quietDays": Nudge.quietDays, "activeWithin": Nudge.activeWithin, "pauseFor": Nudge.pauseFor], "scripts": out])

    var ago: [[String: Any]] = []
    for m in [0, 1, 2, 59, 60, 89, 90, 91, 119, 120, 149, 150, 180, 600] { ago.append(FX.kase(String(m), ["minutes": m], Nudge.ago(minutes: m))) }
    w.json("nudge/ago.json", ["cases": ago])

    // Stored state: JSON in, state out. Dates are Foundation's default (seconds since 2001-01-01).
    let stored = Nudge.State()
    let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
    w.json("nudge/state-default.json", ["encoded": String(decoding: try! enc.encode(stored), as: UTF8.self), "note": "A fresh state. Dates in a stored state are seconds since 2001-01-01 (Foundation's default). The Rust port may store its own format: it is app state, not a vault file."])
}

// MARK: Words and language rules

func fixtureWords(_ w: FixtureWriter) {
    // Swift builds part of this list from a dictionary, whose order changes from run to run. The list is a set of strings, so it is written sorted.
    let strings = Array(Set(Words.everyString)).sorted()
    w.json("words/every-string.json", ["note": "Every fixed UI string the Mac app can show. The Windows UI draws these words, so the same list is the source. `banned` must appear in none of them (the check is case-insensitive).",
                                        "banned": Words.banned, "count": strings.count, "strings": strings])
    w.json("words/budgets.json", ["note": "Word budgets per state. Each is the sum of the words in the state's strings.", "states": Words.budgets.map { ["state": $0.state, "strings": $0.strings, "max": $0.max] as [String: Any] }])
    w.json("words/functions.json", ["cases": [
        FX.kase("savedTo", ["project": "Harbor"], Words.savedTo("Harbor")), FX.kase("savedTo empty", ["project": ""], Words.savedTo("")),
        FX.kase("noNoteList", ["ids": "#1, #2"], Words.noNoteList("#1, #2")), FX.kase("hotkeyMacOS", ["what": "Spotlight"], Words.hotkeyMacOS("Spotlight")),
        FX.kase("cornerTakenRow", ["action": "Quick Note"], Words.cornerTakenRow("Quick Note")), FX.kase("cornerTaken", ["corner": "Bottom left", "action": "Mission Control"], Words.cornerTaken("Bottom left", "Mission Control")),
    ]])
}
