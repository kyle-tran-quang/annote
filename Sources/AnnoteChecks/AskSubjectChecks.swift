import AppKit
import Foundation
import AnnoteCore
@testable import AnnoteApp

/// Ask about a chosen set of items (owner, 2026-12-18: "ask about this" from a right-click or the item page, and a selection of several). The chat
/// gets a subject: exactly those items, in the order they happened, whatever project they are in and whatever days the words name. These checks pin
/// the pure rules (the selection, the intents, the cap) and the real `AskState` against a scripted model.
@MainActor func askSubjectChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report("chosen items: " + name, ok(), detail()) }

    // ---------- the selection ----------
    do {
        let order = [10, 11, 12, 13, 14, 15]
        var s = ItemSelection()
        check("it starts empty", s.isEmpty && s.count == 0 && s.anchor == nil)
        s.toggle(11)
        check("Cmd-click picks an item and makes it the anchor", s.ids == [11] && s.anchor == 11)
        s.toggle(13)
        check("another Cmd-click adds to it", s.ids == [11, 13] && s.anchor == 13)
        s.toggle(11)
        check("and Cmd-click on a picked one takes it away", s.ids == [13] && s.anchor == 11, "\(s.ids)")
        s.clear(); s.toggle(11); s.extend(to: 14, order: order)
        check("Shift-click picks everything from the anchor to there, in the order drawn", s.ids == [11, 12, 13, 14], "\(s.ids.sorted())")
        s.extend(to: 10, order: order)
        check("and a second Shift-click ranges from the same anchor, keeping the first range", s.ids == [10, 11, 12, 13, 14], "\(s.ids.sorted())")
        var up = ItemSelection(); up.toggle(14); up.extend(to: 12, order: order)
        check("a range works upwards too", up.ids == [12, 13, 14])
        // A copied item file in the vault can load the same id twice, so the order can hold one id twice. Nothing may trap on it.
        var dup = ItemSelection(); dup.toggle(11); dup.toggle(12)
        check("a repeated id in the order does not trap, and the result is still in the order drawn", dup.targets(for: 11, order: [10, 11, 12, 11, 13]) == [11, 12], "\(dup.targets(for: 11, order: [10, 11, 12, 11, 13]))")
        var none = ItemSelection(); none.extend(to: 13, order: order)
        check("Shift-click with nothing picked is a plain pick", none.ids == [13] && none.anchor == 13)
        var gone = ItemSelection(); gone.toggle(99); gone.extend(to: 13, order: order)
        check("an anchor that is not on screen now makes it a plain pick", gone.ids == [99, 13] || gone.ids == [13, 99], "\(gone.ids)")
        s.clear()
        check("clearing leaves nothing and forgets the anchor", s.isEmpty && s.anchor == nil)
        s.selectAll(order)
        check("select all picks every item shown", s.ids == Set(order))
        s.prune(to: [10, 11])
        check("an item that is gone leaves the pick", s.ids == [10, 11], "\(s.ids)")
        s.remove(10)
        check("one can be removed", s.ids == [11])

        // The menu acts on the pick when the item is in it, and on the item alone when it is not.
        var m = ItemSelection(); m.toggle(15); m.toggle(11); m.toggle(13)
        check("a right-click on a picked item acts on all picks, in the order drawn", m.targets(for: 13, order: order) == [11, 13, 15], "\(m.targets(for: 13, order: order))")
        check("a right-click on an item that is not picked acts on it alone", m.targets(for: 12, order: order) == [12])
        var one = ItemSelection(); one.toggle(12)
        check("a pick of one is the item itself", one.targets(for: 12, order: order) == [12])
        check("with nothing picked it is the item", ItemSelection().targets(for: 12, order: order) == [12])

        // The box.
        let tiles: [Int: CGRect] = [1: CGRect(x: 0, y: 0, width: 100, height: 60), 2: CGRect(x: 120, y: 0, width: 100, height: 60), 3: CGRect(x: 0, y: 80, width: 100, height: 60)]
        check("a box picks every tile it touches", ItemSelection.hits(rect: CGRect(x: 90, y: 10, width: 40, height: 20), tiles: tiles) == [1, 2])
        check("a box over empty space picks nothing", ItemSelection.hits(rect: CGRect(x: 105, y: 65, width: 10, height: 10), tiles: tiles).isEmpty)
        check("a box that only touches an edge picks nothing", ItemSelection.hits(rect: CGRect(x: 100, y: 0, width: 20, height: 10), tiles: tiles).isEmpty, "\(ItemSelection.hits(rect: CGRect(x: 100, y: 0, width: 20, height: 10), tiles: tiles))")
        check("a box with no size picks nothing", ItemSelection.hits(rect: CGRect(x: 10, y: 10, width: 0, height: 0), tiles: tiles).isEmpty)
        check("a box is the same either way it is dragged", ItemSelection.box(from: CGPoint(x: 50, y: 40), to: CGPoint(x: 10, y: 5)) == ItemSelection.box(from: CGPoint(x: 10, y: 5), to: CGPoint(x: 50, y: 40)))
        var b = ItemSelection(); b.toggle(7)
        b.set([1, 2], keeping: [7])
        check("a box on top of earlier picks keeps them", b.ids == [1, 2, 7])
        b.set([2], keeping: [7])
        check("and shrinking the box lets go of what it left", b.ids == [2, 7])
    }

    // ---------- the drag payload ----------
    do {
        check("one item keeps the move payload", ItemsDrag.payload([112]) == "annote-item:112" && LibraryItemDrag.payload(112) == ItemsDrag.payload([112]))
        check("several items are one payload of their own", ItemsDrag.payload([1, 2, 3]) == "annote-items:1,2,3")
        check("both read back", ItemsDrag.ids(from: "annote-item:112") == [112] && ItemsDrag.ids(from: "annote-items:1,2,3") == [1, 2, 3])
        check("a several payload is not a move", LibraryItemDrag.id(from: ItemsDrag.payload([1, 2, 3])) == nil)
        check("text and damage read as nothing", ItemsDrag.ids(from: "1,2,3").isEmpty && ItemsDrag.ids(from: "annote-items:").isEmpty && ItemsDrag.ids(from: "annote-item:x").isEmpty && ItemsDrag.ids(from: "").isEmpty)
        check("a damaged number in a list is skipped, not fatal", ItemsDrag.ids(from: "annote-items:1,x,3") == [1, 3])
    }

    // ---------- the intents ----------
    do {
        // `set` is whether the chat has chosen items. The set shapes are read only then.
        func plan(_ q: String, previous: AskPlan? = nil, set: Bool = true) -> AskPlan { AskPlan.make(q, previous: previous, aboutSet: set) }
        let story = plan("tell the story of this project")
        let table: [(String, AskIntent)] = [
            ("How do these differ", .compare), ("compare them", .compare), ("what is the difference between these", .compare), ("contrast both",.compare),
            ("What do these have in common", .common), ("what is the common thread in them", .common), ("what do they share", .common),
            ("What are these", .describe), ("Describe these", .describe), ("what is in these", .describe), ("explain them", .describe),
            ("Which of these have no note", .missing), ("these have no note", .missing),
        ]
        for (q, want) in table { check("\"\(q)\" is understood as \(want)", plan(q).intent == want, "\(plan(q).intent)") }
        // Questions that merely contain a pointer word must keep the meaning they had before (the pointers are broad, so this is the guard).
        let ordinary: [(String, AskIntent)] = [("show all the feedback I got", .find), ("where did they say the feedback was", .find), ("why did they cut the step", .why),
                                               ("summarize all of last week", .summary), ("tell me the story of all this", .story), ("what did I do this week", .summary)]
        for (q, want) in ordinary { check("\"\(q)\" keeps its meaning", plan(q).intent == want, "\(plan(q).intent)") }
        // With nothing chosen the set shapes are never read, whatever the words. These reach each branch of `setIntent` (a pointer word with "what are",
        // "explain", "differ" or "share"), which the list above never did, so a review found that they had been turned into describe, compare and common.
        let leaning: [(String, AskIntent)] = [("What are all the decisions I made on the nav", .why), ("Explain why they cut the step", .why),
                                              ("Why did they share the file with legal", .why), ("Which screens did they make different", .find),
                                              ("What are the reasons they cut it", .why), ("what is in all of these notes", .general)]
        for (q, want) in leaning {
            check("with nothing chosen, \"\(q)\" is not a set request", ![AskIntent.compare, .common, .describe].contains(plan(q, set: false).intent), "\(plan(q, set: false).intent)")
            check("with nothing chosen, \"\(q)\" means what it meant before", plan(q, set: false).intent == want, "\(plan(q, set: false).intent), wanted \(want)")
        }
        check("the same words about a chosen set are a set request, so the gate is the only difference", plan("What are all the decisions I made on the nav", set: true).intent == .describe && plan("what do they share", set: true).intent == .common)
        check("\"share\" is read as a whole word: \"shared\" and \"shares\" count, \"shareholder\" does not", plan("what do these shared", set: true).intent == .common && plan("do these shareholder reports match", set: true).intent != .common)
        check("a rewrite with a chosen set keeps the set shape, and without one it never starts it", plan("make it shorter", previous: AskPlan(intent: .compare), set: true).intent == .compare && plan("make it shorter", previous: story, set: false).intent == .story)
        check("with no pointer at a set, compare is not guessed", plan("compare plans").intent != .compare && plan("what are the problems").intent != .describe)
        check("an ordinary request still means what it did", plan("tell the story of this project").intent == .story && plan("Why did I cut the step").intent == .why && plan("where did I decide the direction").intent == .find)
        check("a set request after a story is not read as a rewrite of it", { let p = plan("how do these differ", previous: story); return p.intent == .compare && !p.followUp }())
        check("every set shape says not to claim anything about notes", [AskIntent.compare, .common, .describe].allSatisfy { AskPlan(intent: $0).shape.contains("Do not say whether any entry has a note") })
        check("compare asks for every entry to be named once, common for one sentence of what they share", AskPlan(intent: .compare).shape.contains("Name every entry once") && AskPlan(intent: .common).shape.contains("what all of these entries share"))
        check("describe asks for short lines in the model's own words", AskPlan(intent: .describe).shape.contains("at most 12 words") && AskPlan(intent: .describe).shape.contains("never copying"))
    }

    // ---------- the cap ----------
    do {
        func item(_ n: Int, note: String = "", window: String = "A window") -> Item {
            Item(id: n, kind: .image, title: "Screenshot of Safari", created: Date(timeIntervalSince1970: Double(n) * 86_400), note: note, props: Props(app: "Safari", window: window), image: "images/\(n).png", project: "p")
        }
        let long = String(repeating: "word ", count: 400)
        let pics = (1...13).reduce(into: [Int: String]()) { $0[$1] = String(repeating: "label ", count: 80) }
        let items = (1...13).map { item($0, note: long) }
        let full = items.reduce(0) { $0 + Ask.line($1, picture: pics[$1.id], caps: .full).count + 1 }
        let shorter = items.reduce(0) { $0 + Ask.line($1, picture: pics[$1.id], caps: .shorter).count + 1 }
        let bare = items.reduce(0) { $0 + Ask.line($1, picture: pics[$1.id], caps: .bare).count + 1 }
        check("each step makes lines shorter", full > shorter && shorter > bare, "\(full) \(shorter) \(bare)")
        let ample = Ask.fit(items, about: "", max: full + 10, pictures: pics)
        check("what fits at full size is sent at full size, all of it", ample.tier == 0 && ample.used.count == 13 && ample.left.isEmpty)
        let mid = Ask.fit(items, about: "", max: shorter + 10, pictures: pics)
        check("what fits only shortened is shortened, not cut", mid.tier == 1 && mid.used.count == 13 && mid.left.isEmpty, "tier \(mid.tier) used \(mid.used.count)")
        let tight = Ask.fit(items, about: "", max: bare + 10, pictures: pics)
        check("then the picture words go before any entry does", tight.tier == 2 && tight.used.count == 13 && tight.left.isEmpty, "tier \(tight.tier) used \(tight.used.count)")
        let tiny = Ask.fit(items, about: "", max: bare / 2, pictures: pics)
        check("only when even that is too much do entries go", tiny.used.count < 13 && !tiny.left.isEmpty && tiny.total == 13, "used \(tiny.used.count)")
        check("the oldest go first, so the newest of the choice stay", tiny.left == Array(1...(13 - tiny.used.count)) && tiny.used.first.map { $0.id } == 14 - tiny.used.count, "left \(tiny.left) first \(String(describing: tiny.used.first?.id))")
        // The drop loop measures each line once. Same answer as measuring the rest of the list after every drop, and the cost stays linear: a
        // thousand chosen items (Select all in a big project) must not take seconds on the main thread.
        let many = (1...1_000).map { item($0, note: String(repeating: "word ", count: 20)) }
        func slow(_ list: [Item], max: Int) -> [Int] {
            var keep = list.sorted { ($0.created, $0.id) < ($1.created, $1.id) }
            func size(_ l: [Item]) -> Int { l.reduce(0) { $0 + Ask.line($1, picture: nil, caps: .bare).count + 1 } }
            while keep.count > 1, size(keep) > max { keep.removeFirst() }
            return keep.map(\.id)
        }
        let sample = Array(many.prefix(60))
        check("dropping from a running total keeps exactly what measuring the rest after every drop keeps", Ask.fit(sample, about: "", max: 4_000).used.map(\.id) == slow(sample, max: 4_000), "\(Ask.fit(sample, about: "", max: 4_000).used.count) vs \(slow(sample, max: 4_000).count)")
        let t0 = ProcessInfo.processInfo.systemUptime
        let big = Ask.fit(many, about: "", max: 12_000)
        let took = ProcessInfo.processInfo.systemUptime - t0
        check("a thousand chosen items are fitted in well under a second", took < 1.0 && big.used.count < many.count && big.used.count >= 1 && big.total == 1_000, "took \(took), kept \(big.used.count)")
        check("and what is kept is the newest, with the rest listed as left out", big.used.last?.id == 1_000 && big.left.count + big.used.count == 1_000 && big.left.first == 1, "\(big.left.count) left")
        check("at least one entry always stays", Ask.fit(items, about: String(repeating: "x", count: 5_000), max: 100, pictures: pics).used.count == 1)
        check("they are sent in the order they happened, whatever order they were chosen in", Ask.fit(items.reversed(), about: "", max: full + 10, pictures: pics).used.map(\.id) == Array(1...13))
        check("a line at the bare size carries no picture words", !Ask.line(items[0], picture: "SECRETWORDS", caps: .bare).contains("SECRETWORDS") && Ask.line(items[0], picture: "SECRETWORDS", caps: .full).contains("SECRETWORDS"))
        // The format is compared with a literal, not with another call of the same function, so a changed label or order is seen.
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let plain = item(1, note: "Kept the wide grid.", window: "Harbor board")
        check("a line is the number, the date and the kind, then where it came from, the note and the picture words, each on its own labelled line",
              Ask.line(plain, picture: "x y z", cal: utc) == "#1 | 1970-01-02 | Image\nSaved from: Safari, window \"Harbor board\"\nNote: Kept the wide grid.\nOn screen: x y z",
              Ask.line(plain, picture: "x y z", cal: utc))
        check("and the default size is the full one", Ask.line(plain, picture: "x y z", cal: utc) == Ask.line(plain, picture: "x y z", caps: .full, cal: utc))
        check("a line with no note says so, and with no picture words has no such line", Ask.line(item(1), cal: utc) == "#1 | 1970-01-02 | Image\nSaved from: Safari, window \"A window\"\nNote: (none written)", Ask.line(item(1), cal: utc))
        let p = Ask.prompt(question: "how do these differ", about: "", used: Array(items.prefix(3)), total: 5, plan: AskPlan(intent: .compare), caps: .shorter, chosen: true)
        check("a chosen set is named as chosen, with the count code worked out", p.contains("Chosen entries (3 of 5):") && !p.contains("Log ("), p.components(separatedBy: "\n").first(where: { $0.contains("entries") || $0.contains("Chosen") }) ?? "")
        check("and an ordinary request still says Log", Ask.prompt(question: "q", about: "", used: Array(items.prefix(3)), total: 5).contains("Log (3 of 5 entries"))
    }

    // ---------- the pane's state ----------
    let rig = LibRig(); defer { rig.cleanup() }
    let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
    let field = rig.model.projects.first { $0.name == "Field notes" }!.id
    rig.model.libraryProject = harbor
    let server = FakeModelServer(); server.plug(into: rig.model.models)
    let st = LibraryState(model: rig.model); st.projectChanged()
    st.ask.pictures.read = { _ in nil }
    await st.ask.refresh()
    func ask(_ q: String, answer: String = "They differ.\nEntries: #1") async { server.chat = FakeModelServer.answer(answer); st.ask.question = q; st.ask.submit(); await st.ask.waitForAnswer() }
    func body() -> String { server.sent.last(where: { $0.path == "/api/chat" })?.body ?? "" }
    func decoded() -> String { (try? JSONSerialization.jsonObject(with: Data(body().utf8)) as? [String: Any]).flatMap { ($0["messages"] as? [[String: String]])?.last?["content"] } ?? "" }
    func chats() -> Int { server.sent.filter { $0.path == "/api/chat" }.count }
    let inHarbor = rig.model.items.filter { $0.project == harbor }
    let inField = rig.model.items.filter { $0.project == field }
    guard inHarbor.count >= 6, !inField.isEmpty else { check("fixture has items in two projects", false); return }
    let a = inHarbor[2], b = inHarbor[4], c = inField[0]

    check("a chat starts with no subject", st.ask.subject.isEmpty && st.ask.subjectItems.isEmpty)
    // The wiring from the pane to the planner: the planner alone cannot tell whether `submit` says there is a set. A review found that an ordinary
    // question with a pointer word was sent with the describe shape, and a check of the planner alone passed with the flag always on.
    await ask("What are all the decisions I made on the nav", answer: "They cut the step.\nEntries: #1")
    check("with nothing chosen, a question with a pointer word is sent as the question it is, not with the describe shape", !decoded().contains("at most 12 words") && !decoded().contains("Chosen entries") && decoded().contains("Log ("), String(decoded().suffix(260)))
    st.ask.newChat()
    st.ask.setSubject([b.id, a.id])
    check("Ask about this sets the subject", st.ask.subject == [b.id, a.id])
    await ask("What are all of these", answer: "A screen.\nEntries: #\(a.id)")
    check("with items chosen, the same kind of words are sent with the describe shape", decoded().contains("at most 12 words") && decoded().contains("Chosen entries (2 of 2)"), String(decoded().suffix(260)))
    st.ask.newChat(); st.ask.setSubject([b.id, a.id])
    check("the chip lists them in the order they happened", st.ask.subjectItems.map(\.id) == [a.id, b.id].sorted { x, y in (rig.model.items.first { $0.id == x }!.created, x) < (rig.model.items.first { $0.id == y }!.created, y) })
    st.ask.setSubject([a.id, a.id, 999_999, b.id])
    check("a number twice, or one that does not exist, is dropped", st.ask.subject == [a.id, b.id], "\(st.ask.subject)")
    st.ask.attach([c.id])
    check("Add to chat appends, even from another project", st.ask.subject == [a.id, b.id, c.id])
    st.ask.attach([a.id])
    check("adding one that is there changes nothing", st.ask.subject == [a.id, b.id, c.id])
    st.ask.detach(b.id)
    check("the cross on one takes it out", st.ask.subject == [a.id, c.id])
    st.ask.setSubject([a.id, b.id])
    check("Ask about this replaces what was there", st.ask.subject == [a.id, b.id])

    // A request about the set sends exactly those items, and nothing else.
    let before = chats()
    await ask("how do these differ", answer: "One is a screen and one is a note.\nEntries: #\(a.id), #\(b.id)")
    let sent = decoded()
    check("it was sent to the model", chats() == before + 1)
    check("only the chosen items are in what was sent", sent.contains("#\(a.id) |") && sent.contains("#\(b.id) |") && sent.contains("Chosen entries (2 of 2)") && !sent.contains("Log ("), sent.components(separatedBy: "\n").first(where: { $0.contains("entries") || $0.contains("Chosen") }) ?? "")
    let others = rig.model.items.filter { $0.id != a.id && $0.id != b.id }.prefix(30)
    check("none of the others is in it", !others.contains { sent.contains("#\($0.id) |") })
    check("the request is a comparison, and says so", sent.contains("Name every entry once"))
    let q = st.ask.turns.first { $0.kind == .question }
    check("the question remembers what it was about", q?.subject == [a.id, b.id].sorted { x, y in (rig.model.items.first { $0.id == x }!.created, x) < (rig.model.items.first { $0.id == y }!.created, y) }, "\(String(describing: q?.subject))")
    check("the answer names its sources from the chosen set", st.ask.turns.first { $0.kind == .answer }?.cited.sorted() == [a.id, b.id].sorted())
    check("no read line says anything was left out", !st.ask.turns.contains { $0.kind == .status && $0.text.contains("Left out") })

    // An entry the model cites that was not chosen is not a source.
    await ask("what are these", answer: "A screen and a note.\nEntries: #\(a.id), #\(inHarbor[0].id)")
    check("an entry that was not chosen is never a source", st.ask.turns.last(where: { $0.kind == .answer })?.cited == [a.id], "\(String(describing: st.ask.turns.last(where: { $0.kind == .answer })?.cited))")

    // The days the words name do not narrow a chosen set.
    await ask("what happened on December 7 in these", answer: "Both.\nEntries: #\(a.id)")
    check("a day named in the words does not narrow the set", decoded().contains("Chosen entries (2 of 2)"), decoded().components(separatedBy: "\n").first(where: { $0.contains("Chosen") || $0.hasPrefix("Log") }) ?? "")

    // A new set after an answer is a new request: it is not read as a rewrite.
    await ask("tell the story of this project", answer: "A story.\nEntries: #\(a.id)")
    st.ask.setSubject([a.id, b.id, c.id])
    check("changing the set clears the buttons that were under the old answer", st.ask.followUps.isEmpty)
    await ask("how do these differ", answer: "They differ.\nEntries: #\(a.id)")
    check("a comparison after a story is a comparison", decoded().contains("Name every entry once"), decoded().components(separatedBy: "\n").suffix(3).joined(separator: " | "))
    check("it names all three, including the one from another project", decoded().contains("Chosen entries (3 of 3)") && decoded().contains("#\(c.id) |"))
    // The project header belongs to one project, so a set that reaches into another carries none (review, 2026-12-18): "Project: Harbor" over an
    // entry from Field notes would have the model place it in Harbor. A set wholly inside the project on screen still carries it.
    _ = rig.model.setAbout("ABOUTHARBOR a harbour redesign", in: harbor)
    await ask("how do these differ", answer: "They differ.\nEntries: #\(a.id)")
    check("a set that reaches into another project carries no project name and no About text", !decoded().contains("Project: ") && !decoded().contains("ABOUTHARBOR"), decoded().components(separatedBy: "\n").prefix(4).joined(separator: " | "))
    st.ask.setSubject([a.id, b.id])
    await ask("how do these differ", answer: "They differ.\nEntries: #\(a.id)")
    check("a set wholly inside the project on screen still carries them", decoded().contains("Project: Harbor") && decoded().contains("ABOUTHARBOR"), decoded().components(separatedBy: "\n").prefix(4).joined(separator: " | "))
    st.ask.setSubject([a.id, b.id, c.id])
    _ = rig.model.setAbout("", in: harbor)
    // The phrasings that have no intent of their own lean on the answer before them ("turn these into a paragraph" is read as a rewrite of the story,
    // "what about these" as the story itself). After a new set they must not: that is what the plan's fresh start is for.
    await ask("tell the story of this project", answer: "A story.\nEntries: #\(a.id)")
    st.ask.setSubject([a.id, b.id])
    await ask("turn these into a paragraph for my weekly update", answer: "A paragraph.\nEntries: #\(a.id)")
    check("a new set is not a rewrite of the story before it", !decoded().contains("Earlier in this chat") && decoded().contains("Chosen entries (2 of 2)"), decoded().components(separatedBy: "\n").suffix(3).joined(separator: " | "))
    await ask("turn these into a paragraph for my weekly update", answer: "Again.\nEntries: #\(a.id)")
    check("and the same words again, with the set unchanged, are a rewrite of the answer before", decoded().contains("Earlier in this chat"), decoded().components(separatedBy: "\n").suffix(3).joined(separator: " | "))

    // A chosen set that does not fit is cut by date and not by how well the words match: the request says "these", which would score on nothing.
    // Entries whose notes carry the question's own words must not be kept over newer ones that do not.
    do {
        let pool = rig.model.items.filter { $0.project == harbor }.sorted { ($0.created, $0.id) < ($1.created, $1.id) }
        var set = Array(pool.prefix(8))
        // Make the OLDEST entry the one that matches the words best, so a ranking would keep it and a date cut would drop it.
        set[0].note = "differ differ differ differ differ differ differ differ"
        let tiny = Ask.fit(set, about: "", max: 1, pictures: [:])
        check("fixture: a set that cannot fit leaves only the newest", tiny.used.count == 1 && tiny.used[0].id == set.last!.id && tiny.left.contains(set[0].id))
        let ranked = Ask.pick(set, question: "how do these differ", about: "", max: Ask.line(set[0]).count + 2, pictures: [:])
        check("fixture: word ranking would have kept the oldest instead, which is the difference being guarded", ranked.used.first?.id == set[0].id, "\(ranked.used.map(\.id))")
    }

    // The real path with a set too big for the model: 60 items with long notes, so even the shortest lines pass 12,000 characters (a note is cut to 280 at the shortest, so thirty would still fit). The oldest is
    // the one whose note carries the question's own words, so word ranking would keep it and a cut by date drops it first.
    do {
        let rigBig = LibRig(populate: false); defer { rigBig.cleanup() }
        _ = try? rigBig.model.vault.createProject("Big"); rigBig.model.reload()
        let big = rigBig.model.projects.first { $0.name == "Big" }!.id
        for k in 0..<60 {
            let note = k == 0 ? String(repeating: "differ ", count: 80) : String(repeating: "alpha beta gamma ", count: 33)
            _ = try? rigBig.model.vault.add(kind: .note, title: "Note \(k)", props: Props(), note: note, project: big, created: LibRig.now.addingTimeInterval(Double(k) * 60))
        }
        rigBig.model.reload(); rigBig.model.libraryProject = big
        let sb = FakeModelServer(); sb.plug(into: rigBig.model.models)
        let stB = LibraryState(model: rigBig.model); stB.projectChanged(); stB.ask.pictures.read = { _ in nil }
        await stB.ask.refresh()
        let ids = rigBig.model.items.filter { $0.project == big }.sorted { ($0.created, $0.id) < ($1.created, $1.id) }.map(\.id)
        check("fixture: sixty items, the oldest first", ids.count == 60)
        stB.ask.setSubject(ids)
        sb.chat = FakeModelServer.answer("They differ.\nEntries: #\(ids.last!)")
        stB.ask.question = "how do these differ"; stB.ask.submit(); await stB.ask.waitForAnswer()
        let body = sb.sent.last(where: { $0.path == "/api/chat" })?.body ?? ""
        let sentB = (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]).flatMap { ($0["messages"] as? [[String: String]])?.last?["content"] } ?? ""
        check("too big: some of the set was left out", sentB.contains("Chosen entries (") && !sentB.contains("Chosen entries (60 of 60)"), sentB.components(separatedBy: "\n").first(where: { $0.contains("Chosen") }) ?? "none")
        check("the oldest went first, although its words matched the question best", !sentB.contains("#\(ids[0]) |") && sentB.contains("#\(ids.last!) |"), "oldest in: \(sentB.contains("#\(ids[0]) |"))")
        check("what was sent still fits the model's limit", sentB.count <= Ask.contextMax + 1_500, "\(sentB.count)")
        check("and the answer says which were left out", stB.ask.turns.contains { $0.kind == .status && $0.text.hasPrefix("Read ") && $0.text.contains("Left out #\(ids[0])") }, stB.ask.turns.filter { $0.kind == .status }.map(\.text).joined(separator: " | "))
        stB.ask.close()
    }

    // "Which have no note" is counted over the chosen items, with no model.
    let withNote = rig.model.items.first { $0.hasNote && $0.id != c.id }!, without = rig.model.items.first { !$0.hasNote }!
    st.ask.setSubject([withNote.id, without.id])
    let n = chats()
    st.ask.question = "which of these have no note"; st.ask.submit()
    check("it is answered in code, over the chosen items only", chats() == n && st.ask.turns.last?.kind == .matches && st.ask.turns.last?.cited == [without.id] && st.ask.turns.last?.text == Words.Library.noNoteOn(1), "\(String(describing: st.ask.turns.last?.cited)) \(st.ask.turns.last?.text ?? "nil")")

    // New chat, and closing, forget the subject.
    st.ask.newChat()
    check("New chat forgets the subject", st.ask.subject.isEmpty && st.ask.turns.isEmpty)
    st.ask.setSubject([a.id]); st.ask.close()
    check("closing the Library forgets it too", st.ask.subject.isEmpty)

    // Items that are deleted drop out of the chip and the request.
    st.ask.setSubject([a.id, b.id])
    rig.model.delete(b.id)
    check("a deleted item is no longer in the chip", st.ask.subjectItems.map(\.id) == [a.id], "\(st.ask.subjectItems.map(\.id))")
    await ask("what are these", answer: "A screen.\nEntries: #\(a.id)")
    check("and it is not sent", decoded().contains("Chosen entries (1 of 1)") && !decoded().contains("#\(b.id) |"))

    // The cap says what it left out.
    check("the words for what was left out are plain and count the ones that are", Words.Library.askReadChosen(6, of: 9, left: [123, 124, 125]) == "Read 6 of 9 chosen. Left out #123, #124, #125." && Words.Library.askReadChosen(9, of: 9, left: []) == nil)
    check("a long list is cut", Words.Library.askReadChosen(1, of: 9, left: Array(1...8))?.hasSuffix("and 2 more.") == true)

    // Pictures: the chosen ones are read first, whatever their age.
    let rig2 = LibRig(); defer { rig2.cleanup() }
    let h2 = rig2.model.projects.first { $0.name == "Harbor" }!.id
    rig2.model.libraryProject = h2
    let server2 = FakeModelServer(); server2.plug(into: rig2.model.models)
    let st2 = LibraryState(model: rig2.model); st2.projectChanged()
    let readNames = Counter2()
    st2.ask.pictures.read = { url in readNames.add(url.lastPathComponent); return "Words on \(url.lastPathComponent)" }
    await st2.ask.refresh()
    let oldest = st2.scopeItems.filter { $0.image != nil }.sorted { $0.created < $1.created }.prefix(2).map { $0 }
    check("fixture: two old screenshots", oldest.count == 2)
    server2.chat = FakeModelServer.answer("Both.\nEntries: #\(oldest[0].id)")
    st2.ask.setSubject(oldest.map(\.id))
    st2.ask.question = "what are these"; st2.ask.submit(); await st2.ask.waitForAnswer()
    let want = Set(oldest.compactMap { $0.image.map { URL(fileURLWithPath: $0).lastPathComponent } })
    check("the chosen pictures were read, although they are old", want.isSubset(of: Set(readNames.list)), "read \(readNames.list.count), wanted \(want)")
    let sent2 = (try? JSONSerialization.jsonObject(with: Data((server2.sent.last(where: { $0.path == "/api/chat" })?.body ?? "").utf8)) as? [String: Any]).flatMap { ($0["messages"] as? [[String: String]])?.last?["content"] } ?? ""
    check("and their words are in what was sent", sent2.contains("On screen: Words on"), sent2.components(separatedBy: "\n").prefix(6).joined(separator: " | "))
    st2.ask.close(); st.ask.close()

    // ---------- found by the review of 2026-12-18 ----------
    do {
        let rig3 = LibRig(); defer { rig3.cleanup() }
        let h3 = rig3.model.projects.first { $0.name == "Harbor" }!.id
        rig3.model.libraryProject = h3
        let srv3 = FakeModelServer(); srv3.plug(into: rig3.model.models)
        let s3 = LibraryState(model: rig3.model); s3.projectChanged()
        s3.ask.pictures.read = { _ in nil }
        await s3.ask.refresh()
        let mine = rig3.model.items.filter { $0.project == h3 }
        guard mine.count >= 6 else { check("fixture: six items in one project", false); return }
        let x = mine[1], y = mine[3], z = mine[5]
        // A deleted item leaves the pane's idea of a subject too, not only the chip. The field and the suggestions read `hasSubject`.
        s3.ask.setSubject([x.id])
        check("a chosen item that exists is a subject", s3.ask.hasSubject)
        s3.deleteItem(x.id)
        check("when the only chosen item is deleted there is no subject any more, for the field and the suggestions as well as the chip", !s3.ask.hasSubject && s3.ask.subjectItems.isEmpty)
        s3.undo()
        check("and Undo brings it back into the subject", s3.ask.hasSubject, "\(s3.ask.subjectItems.map(\.id))")
        // The same items again change nothing: the buttons and the plan stay.
        srv3.chat = FakeModelServer.answer("A line.\nEntries: #\(x.id)")
        s3.ask.question = "tell the story of these"; s3.ask.submit(); await s3.ask.waitForAnswer()
        let before = s3.ask.followUps
        s3.ask.attach([x.id])
        check("adding an item that is already chosen keeps the buttons under the answer", s3.ask.followUps == before && !before.isEmpty, "\(before) -> \(s3.ask.followUps)")
        s3.ask.attach([y.id])
        check("adding a different one takes them away, because the answer was about the other set", s3.ask.followUps.isEmpty)
        // A "Summarize <day>" button cannot do what it says for a set: the days in the words are ignored, so the same items would be summarized again.
        s3.ask.newChat(); s3.ask.setSubject([x.id, y.id, z.id])
        srv3.chat = FakeModelServer.answer("Nothing in the log answers that.")
        s3.ask.question = "what happened to these"; s3.ask.submit(); await s3.ask.waitForAnswer()
        check("with items chosen no button offers another day", !s3.ask.followUps.contains { $0.hasPrefix("Summarize ") }, "\(s3.ask.followUps)")
        s3.ask.newChat()
        srv3.chat = FakeModelServer.answer("Nothing in the log answers that.")
        s3.ask.question = "what did the feedback say"; s3.ask.submit(); await s3.ask.waitForAnswer()
        check("and for a whole project it still can, so the check above is not empty", s3.ask.followUps.contains { $0.hasPrefix("Summarize ") }, "\(s3.ask.followUps)")
        // A request that is still running when the set changes is about the old set: its answer shows, but it sets nothing the next request leans on.
        s3.ask.newChat(); s3.ask.setSubject([x.id, y.id])
        let hold = Gate()
        let heldModel = LocalModel(transport: { path, _ in
            if path == "/api/tags" { return Data(#"{"models":[{"name":"qwen3.5:4b","size":1}]}"#.utf8) }
            await hold.wait(); return Data(#"{"message":{"role":"assistant","content":"Both are about the same screen.\nEntries: #\#(x.id)"}}"#.utf8) })
        rig3.model.models.ollama = heldModel; rig3.model.models.askOllama = heldModel
        await s3.ask.refresh()
        s3.ask.question = "tell the story of these"; s3.ask.submit()
        for _ in 0..<40 { await Task.yield(); if s3.ask.workingTrace?.running?.kind == .model { break } }
        check("fixture: the request is waiting on the model", s3.ask.asking && s3.ask.workingTrace?.running?.kind == .model)
        s3.ask.attach([z.id])
        hold.open(); await s3.ask.waitForAnswer()
        check("the late answer is still shown", s3.ask.turns.contains { $0.kind == .answer && $0.text.contains("same screen") })
        check("but it gives no buttons, because they would be about the old set", s3.ask.followUps.isEmpty, "\(s3.ask.followUps)")
        // The next request does not lean on it either: a rewrite would carry the old set's answer into a prompt about the new set.
        srv3.chat = FakeModelServer.answer("Short.\nEntries: #\(x.id)")
        s3.ask.question = "make it shorter"; s3.ask.submit(); await s3.ask.waitForAnswer()
        let sentBody = srv3.sent.last(where: { $0.path == "/api/chat" })?.body ?? ""
        let sentText = (try? JSONSerialization.jsonObject(with: Data(sentBody.utf8)) as? [String: Any]).flatMap { ($0["messages"] as? [[String: String]])?.last?["content"] } ?? ""
        check("a rewrite after a late answer does not carry that answer into the prompt", !sentText.contains("Earlier in this chat") && !sentText.contains("Both are about the same screen"), String(sentText.suffix(300)))
        // The counting path sets `otherDay` too, but no button reads it after a count (`AskFollowUps.make` offers a day only for a story or a
        // "nothing answers that" reply), so it cannot be observed from here. It is set the same way as the model path for consistency, and is
        // not claimed as checked: a mutation of it survives, and that is expected.
        s3.ask.close()
    }
}

private final class Counter2: @unchecked Sendable {
    private let lock = NSLock(); private var n: [String] = []
    func add(_ s: String) { lock.lock(); n.append(s); lock.unlock() }
    var list: [String] { lock.lock(); defer { lock.unlock() }; return n }
}
