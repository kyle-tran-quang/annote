import AppKit
import Foundation
import AnnoteCore
@testable import AnnoteApp

/// The reference click (owner, 2026-12-18: "clicking on a reference seems buggy"). The link itself worked: the study that found the cause
/// clicked it in a real Library window. The bug was where it landed. Opening an item closed the Ask pane, and Back came back to a list with
/// no chat. These checks pin the rule (`AskReturn`) and the Library's use of it.
@MainActor func askClickChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report("reference click: " + name, ok(), detail()) }

    // The pure rule.
    do {
        typealias R = AskReturn
        check("rule: from the chat it remembers the chat", R.remembers(route: .fromAsk, chatShowing: true, was: false))
        check("rule: from an item that came from the chat it still remembers", R.remembers(route: .fromAsk, chatShowing: false, was: true))
        check("rule: from a reference with no chat showing and no memory it remembers nothing", !R.remembers(route: .fromAsk, chatShowing: false, was: false))
        check("rule: an arrow or the strip keeps what was remembered", R.remembers(route: .navigate, chatShowing: false, was: true) && !R.remembers(route: .navigate, chatShowing: false, was: false))
        check("rule: an arrow never starts a memory, even with the chat showing", !R.remembers(route: .navigate, chatShowing: true, was: false))
        check("rule: any other route forgets", !R.remembers(route: .other, chatShowing: true, was: true) && !R.remembers(route: .other, chatShowing: false, was: true))
    }

    let rig = LibRig(); defer { rig.cleanup() }
    let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
    rig.model.libraryProject = harbor
    let st = LibraryState(model: rig.model); st.projectChanged()
    let inHarbor = rig.model.items.filter { $0.project == harbor }.map(\.id)
    let other = rig.model.items.first { $0.project != harbor }
    check("fixture: Harbor has several items to move between", inHarbor.count >= 3, "\(inHarbor.count)")
    guard inHarbor.count >= 3 else { return }
    let a = inHarbor[0], b = inHarbor[1]

    // The bug: a reference closed the chat, and Back did not bring it back.
    st.openAsk()
    check("start: the chat is open", st.pane == .ask && st.selectedID == nil)
    st.show(item: a, fromAsk: true)
    check("a reference opens the item", st.selectedID == a && st.showsItemPage)
    check("and it remembers that it came from the chat", st.returnToAsk)
    st.closeItem()
    check("Back brings the chat back in one click", st.pane == .ask && st.selectedID == nil && !st.showsItemPage, "pane \(st.pane) selected \(String(describing: st.selectedID))")
    check("and the memory is spent, so the next Back does not open a chat again", !st.returnToAsk)

    // An item opened any other way does not bring the chat back.
    st.pane = .detail
    st.open(item: a)
    check("a card opens the item and remembers nothing", st.showsItemPage && !st.returnToAsk)
    st.closeItem()
    check("Back from a card leaves the chat closed", st.pane == .detail && !st.showsItemPage)

    // Arrows and the strip are the same page. The chat must survive them (the first design lost it here).
    st.openAsk(); st.show(item: a, fromAsk: true)
    st.navigate(to: b)
    check("the strip moves to another item and keeps the memory", st.selectedID == b && st.returnToAsk)
    check("the arrow keys do too", { _ = st.openNeighbour(1); return st.returnToAsk }())
    st.closeItem()
    check("Back after moving between neighbours still brings the chat back", st.pane == .ask && !st.showsItemPage, "pane \(st.pane)")

    // Leaving the page another way forgets, so a later Back never opens a chat nobody asked for.
    st.openAsk(); st.show(item: a, fromAsk: true)
    st.showSettings()
    check("Settings forgets it", !st.returnToAsk)
    st.leaveSettings()
    st.openAsk(); st.show(item: a, fromAsk: true); st.projectChanged()
    check("a project change forgets it", !st.returnToAsk)
    st.openAsk(); st.show(item: a, fromAsk: true)
    st.openAsk()
    check("opening the chat again forgets it", !st.returnToAsk && st.selectedID == nil)
    st.show(item: a, fromAsk: true)
    st.windowClosed()
    check("closing the window forgets it", !st.returnToAsk && st.pane == .detail)
    st.openAsk(); st.show(item: a, fromAsk: true)
    st.beginNote(b)
    check("starting a note on another item forgets it", !st.returnToAsk)

    // A delete or a move from the page leaves it the same way Back does.
    st.pane = .detail; st.selectedID = nil
    st.openAsk(); st.show(item: a, fromAsk: true)
    st.deleteItem(a)
    check("deleting the open item from its page returns to the chat", st.pane == .ask && st.selectedID == nil && !st.returnToAsk, "pane \(st.pane)")

    // The scope: a reference to an item in another project must not move the Library under the answer.
    if let other {
        let r2 = LibRig(); defer { r2.cleanup() }
        let h2 = r2.model.projects.first { $0.name == "Harbor" }!.id
        r2.model.libraryProject = h2
        let s2 = LibraryState(model: r2.model); s2.projectChanged()
        let foreign = r2.model.items.first { $0.project != h2 }
        s2.openAsk()
        if let foreign {
            s2.show(item: foreign.id, fromAsk: true)
            check("a reference to another project leaves the Library on this project", s2.projectID == h2, "now \(String(describing: s2.projectID))")
            check("and still opens that item", s2.selectedID == foreign.id)
            s2.closeItem()
            let s3 = LibraryState(model: r2.model); r2.model.libraryProject = h2; s3.projectChanged()
            s3.show(item: foreign.id)
            check("the island's route (no chat) still follows the item to its project", s3.projectID == foreign.project, "now \(String(describing: s3.projectID))")
        }
        _ = other
    }

    // The pane's own link handler passes the flag. Read from the source, because the handler is a closure inside a view.
    let src = (try? String(contentsOfFile: "Sources/AnnoteApp/Library/LibraryAskPane.swift", encoding: .utf8)) ?? ""
    check("the pane's reference handler opens with fromAsk", src.contains("state.show(item: id, fromAsk: true)"))
    let page = (try? String(contentsOfFile: "Sources/AnnoteApp/Library/LibraryItemPage.swift", encoding: .utf8)) ?? ""
    check("the strip on the item page navigates and does not reopen", page.contains("state.navigate(to: it.id)") && !page.contains("state.open(item: it.id)"))
}

/// Where an answer's references go (owner, 2026-12-18: "the references can be at the bottom"). The model is asked for one `Entries:` line,
/// `AskCitations` takes it off, and the numbers become the Sources row. Numbers a sentence needs stay in it.
@MainActor func askSourcesChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report("sources: " + name, ok(), detail()) }
    let allowed: Set<Int> = [10, 100, 117, 118, 119]
    func split(_ s: String) -> CitedAnswer { AskCitations.split(s, allowed: allowed) }

    // The parser. Three jobs, and it must do nothing else.
    do {
        let a = split("You compared two layouts.\nEntries: #117, #118")
        check("parser: the Entries line comes off and its numbers are the sources", a.prose == "You compared two layouts." && a.cited == [117, 118], "\(a)")
        let b = split("A story.\n\n**Entries:** #117, #118, #119.")
        check("parser: a bold label and a full stop still count", b.prose == "A story." && b.cited == [117, 118, 119], "\(b)")
        let c = split("You looked at the feedback page (#117) and then the dashboard (#118).")
        check("parser: a bracket of numbers comes out with the space before it", c.prose == "You looked at the feedback page and then the dashboard." && c.cited == [117, 118], "\(c)")
        let d = split("You compared them (#117, #118). They differ.")
        check("parser: a bracket of two numbers keeps the sentence after it", d.prose == "You compared them. They differ." && d.cited == [117, 118], "\(d)")
        let e = split("It is a form (see #117), and a list (#118).")
        check("parser: see inside the bracket goes too", e.prose == "It is a form, and a list." && e.cited == [117, 118], "\(e)")
    }
    do {
        // The reason the first design was rejected: a number that says which entry is which must stay where it is.
        let s = "Entry #117 is a feedback list, while entry #118 is a detail form."
        let a = split(s)
        check("parser: a number a sentence needs stays in the sentence", a.prose == s, a.prose)
        check("parser: and is not turned into a source, because it is still in view", a.cited.isEmpty, "\(a.cited)")
        check("parser: a compare answer is never reworded into counts", !a.prose.lowercased().contains("one entry"), a.prose)
        let b = split("Item #10 and item #100 are different.")
        check("parser: #10 and #100 are not confused", b.prose == "Item #10 and item #100 are different.")
        let c = split("On December 10 you saved #117, #118 and #119 from Brave.")
        check("parser: a list of numbers inside a sentence stays", c.prose == "On December 10 you saved #117, #118 and #119 from Brave." && c.cited.isEmpty)
    }
    do {
        // A number the model made up is not a source. "allowed" is what was sent.
        let a = split("You saved a page (#999).\nEntries: #999, #117")
        check("parser: a number that was not sent is not a source", a.cited == [117], "\(a.cited)")
        check("parser: and its bracket still comes out of the sentence", !a.prose.contains("999"), a.prose)
        // Never a blank bubble.
        let b = split("Entries: #117, #118")
        check("parser: an answer that is only the line is kept as written", b.prose == "Entries: #117, #118" && b.cited.isEmpty, "\(b)")
        let c = split("(#117)")
        check("parser: an answer that is only a bracket is kept as written", c.prose == "(#117)", "\(c)")
        check("parser: an empty answer stays empty and cites nothing", split("").prose.isEmpty && split("").cited.isEmpty)
        let d = split("Nothing in the log answers that.")
        check("parser: text with no numbers passes through untouched", d.prose == "Nothing in the log answers that." && d.cited.isEmpty)
        let e = split("A line.\nEntries: #117\nEntries: #118")
        check("parser: a repeated line does not make a number twice", e.cited.filter { $0 == 117 }.count <= 1 && e.cited.filter { $0 == 118 }.count <= 1, "\(e.cited)")
        let f = split("See the list (#117, #117, #118).")
        check("parser: a number named twice is one source", f.cited == [117, 118], "\(f.cited)")
    }

    // The prompt asks for it.
    do {
        check("prompt: it asks for no numbers in sentences and one Entries line", Ask.system.contains("Do not write entry numbers inside sentences") && Ask.system.contains("final line that starts with Entries:"))
        let plans = ["tell the story", "summarise this", "why did I save this", "what is going on"].map { AskPlan.make($0, previous: nil, now: Date()).shape }
        check("prompt: no shape still tells the model to cite in brackets", plans.allSatisfy { !$0.contains("in brackets") && !$0.contains("like (#") }, plans.joined(separator: " | ").prefix(200).description)
        let followUp = AskPlan.make("make it shorter", previous: AskPlan.make("tell the story", previous: nil, now: Date()), now: Date()).shape
        check("prompt: a rewrite keeps the Entries line, not citations", followUp.contains("Entries line") && !followUp.contains("citations"), followUp)
    }

    // The turns AskState makes.
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }?.id ?? rig.model.projects[0].id
        rig.model.libraryProject = h
        let server = FakeModelServer(); server.plug(into: rig.model.models)
        let st = LibraryState(model: rig.model); st.projectChanged()
        st.ask.pictures.read = { _ in nil }
        await st.ask.refresh()
        let ids = st.scopeItems.map(\.id)
        guard ids.count >= 3 else { check("fixture: three items", false, "\(ids.count)"); return }
        let (x, y, z) = (ids[0], ids[1], ids[2])
        func ask(_ q: String, _ answer: String) async { server.chat = FakeModelServer.answer(answer); st.ask.question = q; st.ask.submit(); await st.ask.waitForAnswer() }
        func lastAnswer() -> AskState.Turn? { st.ask.turns.last(where: { $0.kind == .answer }) }

        await ask("tell the story of this project", "You read feedback on a design.\nEntries: #\(x), #\(y)")
        var t = lastAnswer()
        check("turn: the sources are the Entries line", t?.cited == [x, y], "\(String(describing: t?.cited))")
        check("turn: the prose drawn has no line of numbers", t?.prose == "You read feedback on a design.", t?.prose ?? "nil")
        check("turn: the raw text is kept for a follow-up to lean on", t?.text.contains("Entries: #\(x), #\(y)") == true)

        await ask("tell the story of this project", "You read feedback on a design.\nEntries: #\(x), #99999")
        t = lastAnswer()
        check("turn: a number that exists nowhere is not a source", t?.cited == [x], "\(String(describing: t?.cited))")

        // The stronger case: an item that EXISTS in the vault but was not part of the request. The request names one day, so only that day's
        // entries are sent, and an entry from another day is a real item the model was never shown. It must not become a chip.
        let cal = Calendar.current
        let day = cal.date(from: DateComponents(year: 2026, month: 12, day: 7))!
        let sent = st.scopeItems.filter { cal.isDate($0.created, inSameDayAs: day) }.map(\.id)
        let notSent = st.scopeItems.first { !cal.isDate($0.created, inSameDayAs: day) }?.id
        check("fixture: one day is sent and another real item is not", !sent.isEmpty && notSent != nil, "sent \(sent.count) notSent \(String(describing: notSent))")
        if let notSent, let first = sent.first {
            await ask("tell the story of the December 7 entries", "A day of work.\nEntries: #\(first), #\(notSent)")
            t = lastAnswer()
            check("turn: a real item that was not sent is not a source", t?.cited == [first], "\(String(describing: t?.cited)) not sent: \(notSent)")
        }

        await ask("tell the story of this project", "\(Ask.noAnswer)\nEntries: #\(x), #\(y), #\(z)")
        t = lastAnswer()
        check("turn: Nothing in the log answers that has no sources, even with numbers on it", t?.cited.isEmpty == true, "\(String(describing: t?.cited))")

        await ask("tell the story of this project", "No decision was recorded here.")
        t = lastAnswer()
        check("turn: an answer that names nothing has no row, and no entry is added to it", t?.cited.isEmpty == true && t?.prose == "No decision was recorded here.", "\(String(describing: t))")
        check("turn: the sources are not filled in from everything that was sent", t?.cited.isEmpty == true)

        // Copy writes the words and, last, the line.
        await ask("tell the story of this project", "A story.\nEntries: #\(x), #\(y)")
        if let copied = lastAnswer() { st.ask.copy(copied) }
        check("copy: the words, then the Entries line", rig.clip.text == "A story.\n\nEntries: #\(x), #\(y)", rig.clip.text ?? "nil")
        check("copy: with no sources the line is not added", AskState.clipboardText(prose: "A story.", cited: []) == "A story.")
        check("copy: the text for the clipboard never carries a link or a marker", !AskState.clipboardText(prose: "A story.", cited: [1]).contains("annote-item"))
    }

    // The row's own words, and what it will not do.
    do {
        check("row: the caption is one word", Words.Library.sources == "Sources" && Words.count(Words.Library.sources) == 1)
        check("row: more says how many", Words.Library.moreSources(3) == "3 more" && Words.count(Words.Library.moreSources(3)) == 2)
        check("row: shows five or fewer as they are, and more as four and a count",
              LibraryAskSources.limit == 5)
        check("row: its words are held to the banned list", [Words.Library.sources, Words.Library.moreSources(3)].allSatisfy { Words.everyString.contains($0) })
        check("row: VoiceOver gets the number, the note and the day", Words.Library.sourceSpoken(id: 117, note: "No note", day: "December 10") == "Entry 117, No note, December 10")
    }
}

/// The buttons under an answer, and the "no note" request that code answers (owner, 2026-12-18: "needs some follow up options after the
/// first response"). A button is a request a person could have typed, so every one is read back through the same planner.
@MainActor func askFollowUpChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report("follow-ups: " + name, ok(), detail()) }
    let now = { var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 18; c.hour = 12; return Calendar.current.date(from: c)! }()
    func plan(_ i: AskIntent, follow: Bool = false, length: AskLength? = nil) -> AskPlan { AskPlan(intent: i, range: nil, label: nil, followUp: follow, length: length) }
    func facts(_ i: AskIntent, noNote: [Int] = [], cited: [Int] = [117], chars: Int = 600, none: Bool = false, day: String? = "December 7", follow: Bool = false, length: AskLength? = nil) -> AskFacts {
        AskFacts(plan: plan(i, follow: follow, length: length), usedIDs: [117, 118, 119], noNoteIDs: noNote, cited: cited, answerChars: chars, answerIsNone: none, otherDay: day)
    }

    // The table: what is offered after what.
    do {
        let story = AskFollowUps.make(facts(.story, noNote: [118, 119]))
        check("story: shorter, which have no note, a weekly update", story == [AskFollowUps.shorter, AskFollowUps.noNote, AskFollowUps.asUpdate], "\(story)")
        let shortStory = AskFollowUps.make(facts(.story, noNote: [118, 119], chars: 200))
        check("story: a short story is not offered Make it shorter", !shortStory.contains(AskFollowUps.shorter), "\(shortStory)")
        let oneMissing = AskFollowUps.make(facts(.story, noNote: [118]))
        check("story: one missing note is not worth a button", !oneMissing.contains(AskFollowUps.noNote), "\(oneMissing)")
        let summary = AskFollowUps.make(facts(.summary, noNote: [118]))
        check("summary: a story first, then why for the first cited", summary.first == AskFollowUps.asStory && summary.contains(AskFollowUps.why(117)), "\(summary)")
        let why = AskFollowUps.make(facts(.why, cited: [118, 119]))
        check("why: asks about the first cited entry", why.first == AskFollowUps.why(118), "\(why)")
        let none = AskFollowUps.make(facts(.general, cited: [], none: true))
        check("no answer: only a day that has something", none == [AskFollowUps.summarize("December 7")], "\(none)")
        check("no answer and no other day: no buttons", AskFollowUps.make(facts(.general, cited: [], none: true, day: nil)).isEmpty)
        check("at most three, whatever the facts", AskFollowUps.make(facts(.story, noNote: [1, 2, 3])).count <= AskFollowUps.limit)
        check("never the same button twice", { let r = AskFollowUps.make(facts(.story, noNote: [1, 2])); return Set(r).count == r.count }())
    }
    do {
        // What was just asked is not offered again.
        let r = AskFollowUps.make(facts(.story, noNote: [118, 119]), justAsked: AskFollowUps.noNote)
        check("a button is never the request just made", !r.contains(AskFollowUps.noNote), "\(r)")
        let r2 = AskFollowUps.make(facts(.story, noNote: [118, 119]), justAsked: "make it shorter")
        check("and that holds whatever the capital letters", !r2.contains(AskFollowUps.shorter), "\(r2)")
        // After a rewrite, the other length, not the same one again.
        let after = AskFollowUps.make(facts(.story, follow: true, length: .shorter))
        check("after Make it shorter the offer is the other way", after.contains("Make it longer") && !after.contains(AskFollowUps.shorter), "\(after)")
        let afterLong = AskFollowUps.make(facts(.story, chars: 900, follow: true, length: .longer))
        check("after a longer rewrite, shorter is offered again", afterLong.contains(AskFollowUps.shorter), "\(afterLong)")
    }

    // The round trip. Every phrase that can be offered must be read by the planner as the thing it says.
    do {
        let typed: [(String, (AskPlan) -> Bool)] = [
            (AskFollowUps.shorter, { $0.length == .shorter }),
            (AskFollowUps.asStory, { $0.intent == .story }),
            (AskFollowUps.asUpdate, { $0.intent == .summary }),
            (AskFollowUps.noNote, { $0.intent == .missing }),
            (AskFollowUps.why(117), { $0.intent == .why }),
            (AskFollowUps.summarize("December 7"), { $0.intent == .summary && $0.range != nil }),
            ("Make it longer", { $0.length == .longer }),
        ]
        for (text, ok) in typed {
            check("round trip: \"\(text)\" is understood as what it says", ok(AskPlan.make(text, now: now)), "\(AskPlan.make(text, now: now))")
        }
        // A rewrite button keeps the shape and days of the answer before it.
        let story = AskPlan.make("tell the story of December 7", now: now)
        let shorter = AskPlan.make(AskFollowUps.shorter, previous: story, now: now)
        check("round trip: Make it shorter keeps the story and its day", shorter.followUp && shorter.intent == .story && shorter.range == story.range, "\(shorter)")
        let update = AskPlan.make(AskFollowUps.asUpdate, previous: story, now: now)
        check("round trip: Write it as a weekly update is a rewrite of that answer", update.followUp, "\(update)")
    }

    // The day a button offers has to read back as that day. Measured: with the clock at December 18 the planner reads every day back except
    // December 31 (it would be in the future, so it means last year's), and "February 29" becomes March 1 in a year with no such day.
    do {
        let cal = Calendar.current
        func it(_ id: Int, _ m: Int, _ d: Int) -> Item {
            Item(id: id, kind: .image, title: "x", created: cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: 10))!, project: "p")
        }
        let covered = AskPlan.make("tell the story of December 7", now: now)
        check("day: the newest other day is offered", AskState.otherDay(excluding: AskPlan.general, in: [it(1, 12, 7), it(2, 12, 3)], now: now) == "December 7")
        check("day: the day the request covered is not offered", AskState.otherDay(excluding: covered, in: [it(1, 12, 7), it(2, 12, 3)], now: now) == "December 3")
        let yearEnd = AskState.otherDay(excluding: AskPlan.general, in: [it(1, 12, 31), it(2, 12, 7)], now: now)
        check("day: December 31 reads back as last year, so it is skipped and the next day is offered", yearEnd == "December 7", "\(String(describing: yearEnd))")
        check("day: with only an unreadable day there is no button", AskState.otherDay(excluding: AskPlan.general, in: [it(1, 12, 31)], now: now) == nil)
        let lastYear = Item(id: 3, kind: .image, title: "x", created: cal.date(from: DateComponents(year: 2025, month: 12, day: 20, hour: 10))!, project: "p")
        check("day: a day from another year is not offered", AskState.otherDay(excluding: AskPlan.general, in: [lastYear], now: now) == nil)
        check("day: no items, no day", AskState.otherDay(excluding: AskPlan.general, in: [], now: now) == nil)
    }

    // "No note" is counted in code.
    do {
        func it(_ id: Int, note: String, day: Int = 7) -> Item {
            var i = Item(id: id, kind: .image, title: "Screenshot of Brave", created: Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 10))!, project: "p")
            i.note = note; return i
        }
        let items = [it(1, note: "kept the old name"), it(2, note: ""), it(3, note: "  "), it(4, note: "decided"), it(5, note: "")]
        let m = Ask.missingNotes(items)
        check("count: only items with no note", m.map(\.id).sorted() == [2, 3, 5], "\(m.map(\.id))")
        check("count: a note of spaces is no note", m.contains { $0.id == 3 })
        check("count: newest first", m.map(\.id) == m.sorted { ($0.created, $0.id) > ($1.created, $1.id) }.map(\.id))
        check("count: the line says how many", Words.Library.noNoteOn(3) == "No note on 3 items." && Words.Library.noNoteOn(1) == "No note on 1 item.")
        check("count: none missing says so", Words.Library.noNoteOn(0) == "Every item has a note.")
        check("count: an empty list has no missing notes", Ask.missingNotes([]).isEmpty)
        for q in ["which items have no note", "show me the ones without a note", "any entries missing a note", "what has no note on December 7"] {
            check("intent: \"\(q)\" is the missing-note request", AskPlan.make(q, now: now).intent == .missing, "\(AskPlan.make(q, now: now).intent)")
        }
        for q in ["what do the notes say", "why did I add a note to this", "summarize December 7", "show the feedback", "tell the story"] {
            check("intent: \"\(q)\" is not", AskPlan.make(q, now: now).intent != .missing, "\(AskPlan.make(q, now: now).intent)")
        }
        check("intent: a day in the request still narrows it", AskPlan.make("which items have no note on December 7", now: now).range != nil)
    }

    // In the chat: no model is asked, it works with none, and the buttons follow.
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }?.id ?? rig.model.projects[0].id
        rig.model.libraryProject = h
        let server = FakeModelServer(); server.plug(into: rig.model.models)
        let st = LibraryState(model: rig.model); st.projectChanged()
        st.ask.pictures.read = { _ in nil }
        await st.ask.refresh()
        func chats() -> Int { server.sent.filter { $0.path == "/api/chat" }.count }
        let before = chats()
        let expected = Ask.missingNotes(st.scopeItems)
        st.ask.question = "which items have no note"; st.ask.submit(); await st.ask.waitForAnswer()
        check("chat: no model was asked", chats() == before, "\(chats() - before) requests")
        let t = st.ask.turns.last
        check("chat: the answer is the count", t?.text == Words.Library.noNoteOn(expected.count), t?.text ?? "nil")
        check("chat: the sources are exactly the items with no note", Set(t?.cited ?? []) == Set(expected.map(\.id)) && t?.kind == .matches, "\(String(describing: t?.cited)) vs \(expected.map(\.id))")
        check("chat: and the count is right for this fixture", expected.count == (t?.cited.count ?? -1) && !expected.isEmpty, "\(expected.count)")
        // Buttons are not shown while a question runs, and are cleared by New chat.
        server.chat = FakeModelServer.answer("A story.\nEntries: #\(expected.first?.id ?? 0)")
        st.ask.question = "tell the story of this project"; st.ask.submit(); await st.ask.waitForAnswer()
        check("chat: a model answer has buttons under it", !st.ask.followUps.isEmpty, "\(st.ask.followUps)")
        let gate = Gate(); let held = LocalModel(transport: { path, _ in
            if path == "/api/tags" { return Data(#"{"models":[{"name":"qwen3.5:4b","size":1}]}"#.utf8) }
            await gate.wait(); return Data(#"{"message":{"role":"assistant","content":"Late."}}"#.utf8) })
        rig.model.models.ollama = held; rig.model.models.askOllama = held
        st.ask.question = "tell me more"; st.ask.submit()
        check("chat: a question is running", st.ask.asking)
        check("chat: while it runs the buttons under the earlier answer are gone", st.ask.followUps.isEmpty, "\(st.ask.followUps)")
        st.ask.stop()
        check("chat: after Stop the earlier buttons do not come back for a turn that is not an answer", st.ask.followUps.isEmpty, "\(st.ask.followUps)")
        gate.open(); await st.ask.waitForAnswer(); for _ in 0..<30 { await Task.yield() }
        server.plug(into: rig.model.models)
        st.ask.question = "which items have no note"; st.ask.submit(); await st.ask.waitForAnswer()
        check("chat: a counted answer has buttons under it", !st.ask.followUps.isEmpty && st.ask.followUps.count <= 3, "\(st.ask.followUps)")
        check("chat: and none of them is the request just made", !st.ask.followUps.contains(AskFollowUps.noNote), "\(st.ask.followUps)")
        st.ask.newChat()
        check("chat: New chat clears the buttons", st.ask.followUps.isEmpty)

        // With no model ready at all, the count still answers.
        let r2 = LibRig(); defer { r2.cleanup() }
        r2.model.libraryProject = r2.model.projects.first { $0.name == "Harbor" }?.id ?? r2.model.projects[0].id
        r2.model.models.apple = AppleModel(reader: { .notEnabled })
        let s2 = LibraryState(model: r2.model); s2.projectChanged()
        s2.ask.question = "which items have no note"; s2.ask.submit(); await s2.ask.waitForAnswer()
        check("chat: with no model ready the count still answers", s2.ask.turns.last?.kind == .matches && s2.ask.turns.last?.text.hasPrefix("No note on") == true, "\(String(describing: s2.ask.turns.last))")
    }
}
