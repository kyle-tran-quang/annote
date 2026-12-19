import AppKit
import Foundation
import AnnoteCore
@testable import AnnoteApp

/// The thinking chain (owner, 2026-12-18: "the thinking chain can have some 4-5 simple words. It has to show something"). What Ask did for a
/// request, a few plain words a step, drawn as it goes and kept under the answer. These checks pin the pure rules (`AskTrace`), the real
/// `AskState` against a held model and a held picture reader, and the two bugs the design study found in the wait for pictures.
@MainActor func askChainChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report("chain: " + name, ok(), detail()) }

    // ---------- the rig: the scripted model is asked from many threads at once ----------
    // `ModelHub.refresh()` and the namer ask it from the cooperative pool while a check reads what it recorded on the main actor. An unlocked
    // array there segfaulted a full run (exit 139, in `Array.append` inside the fake's transport, 2026-12-18) and lost requests in the runs that
    // survived, so a check that "proved the model was not sent X" could pass because X was never recorded. This pins that the fake keeps all.
    do {
        let server = FakeModelServer(), transport = server.transport()
        let tasks = 32, each = 200
        await withTaskGroup(of: Void.self) { group in
            for t in 0..<tasks { group.addTask { for k in 0..<each { _ = try? await transport(k % 2 == 0 ? "/api/chat" : "/api/tags", Data("t\(t) k\(k)".utf8)) } } }
        }
        report("check rig: the scripted model records every request even when they arrive at once", server.sent.count == tasks * each, "\(server.sent.count) of \(tasks * each)")
        report("check rig: and what it records is what was sent", server.sent.filter { $0.path == "/api/chat" }.count == tasks * each / 2 && server.sent.allSatisfy { $0.body.hasPrefix("t") }, "\(server.sent.filter { $0.path == "/api/chat" }.count)")
    }

    // ---------- the words: four or five plain words, and nothing from a note ----------
    do {
        let plan = { (i: AskIntent, follow: Bool) in AskPlan(intent: i, range: nil, label: nil, followUp: follow) }
        var lines: [String] = [AskTrace.planText(plan(.story, false)), AskTrace.planText(plan(.summary, false)), AskTrace.planText(plan(.why, false)), AskTrace.planText(plan(.find, false)),
                               AskTrace.planText(plan(.missing, false)), AskTrace.planText(plan(.general, false)), AskTrace.planText(plan(.story, true)),
                               AskTrace.planText(plan(.compare, false)), AskTrace.planText(plan(.common, false)), AskTrace.planText(plan(.describe, false)),
                               AskTrace.leftOutText(6, of: 9), AskTrace.leftOutText(1, of: 40),
                               AskTrace.readingText(12), AskTrace.readingText(1), AskTrace.readText(9, of: 12), AskTrace.readText(12, of: 12), AskTrace.readText(1, of: 1),
                               AskTrace.pickText(8, of: 8), AskTrace.pickText(8, of: 20), AskTrace.pickText(1, of: 1),
                               AskTrace.waitingText("Apple Intelligence"), AskTrace.answeredText("Apple Intelligence"), AskTrace.waitingText("qwen3.5:4b"),
                               AskTrace.failedText("Apple Intelligence"), AskTrace.failedText(nil),
                               AskTrace.foundText(3), AskTrace.foundText(1), AskTrace.matchingText, AskTrace.countedText, AskTrace.matchedText(0), AskTrace.matchedText(3)]
        let counts = lines.map(Words.count)
        // The owner asked for 4 or 5 words. A step may be a little longer when it carries a number and a model name, but never a sentence.
        check("every step is 3 to 6 words", counts.allSatisfy { (3...6).contains($0) }, zip(lines, counts).filter { !(3...6).contains($0.1) }.map { "\($0.0) (\($0.1))" }.joined(separator: "; "))
        check("the common steps are 4 or 5 words, as asked", [AskTrace.planText(plan(.story, false)), AskTrace.readingText(12), AskTrace.pickText(8, of: 20), AskTrace.answeredText("Apple Intelligence")].map(Words.count).allSatisfy { (4...5).contains($0) },
              "\([AskTrace.planText(plan(.story, false)), AskTrace.readingText(12), AskTrace.pickText(8, of: 20), AskTrace.answeredText("Apple Intelligence")].map(Words.count))")
        check("none carries a banned word, an em dash or a symbol", lines.allSatisfy { l in !Words.banned.contains { l.lowercased().contains($0) } }, lines.filter { l in Words.banned.contains { l.lowercased().contains($0) } }.joined(separator: "; "))
        check("a long model name is cut, so a step never grows", Words.count(AskTrace.waitingText(String(repeating: "x", count: 200))) <= 3 && AskTrace.waitingText(String(repeating: "x", count: 200)).count < 60)
        check("a plain one is not pluralised wrongly", AskTrace.readingText(1) == "Reading words in 1 screenshot" && AskTrace.readText(1, of: 1) == "Read words in 1 screenshot")
        check("a wait that ended early says how many were read", AskTrace.readText(9, of: 12) == "Read 9 of 12 screenshots")
        lines.append(AskTrace.header(.worked, seconds: 3)); lines.append(AskTrace.header(.failed, seconds: 3)); lines.append(AskTrace.header(.worked, seconds: 0.2))
        check("the headers read as plain English", AskTrace.header(.worked, seconds: 3) == "Worked for 3 seconds" && AskTrace.header(.failed, seconds: 3) == "Failed after 3 seconds"
              && AskTrace.header(.worked, seconds: 1) == "Worked for 1 second" && AskTrace.header(.worked, seconds: 0.2) == "Worked for under a second"
              && AskTrace.header(.worked, seconds: 125) == "Worked for 2 minutes", "\(AskTrace.header(.worked, seconds: 125))")
        check("a request under a second says so, however close to it: 0.7 and 0.99 are not \"1 second\"", AskTrace.header(.worked, seconds: 0.7) == "Worked for under a second" && AskTrace.header(.worked, seconds: 0.99) == "Worked for under a second" && AskTrace.header(.failed, seconds: 0.5) == "Failed within a second", "\(AskTrace.header(.worked, seconds: 0.7)) | \(AskTrace.header(.worked, seconds: 0.99)) | \(AskTrace.header(.failed, seconds: 0.5))")
        check("and from one second it counts: 1.4 is 1 second, 1.6 is 2 seconds", AskTrace.header(.worked, seconds: 1.4) == "Worked for 1 second" && AskTrace.header(.worked, seconds: 1.6) == "Worked for 2 seconds")
        // A failure with no step running still fails: it adds the step that says so, and the header follows it.
        var nf = AskTrace(at: 0); nf.add(.plan, "Planning a story", at: 0); nf.fail("Could not reach the model", at: 1)
        check("a failure while no step is running is a failed step, and the header says it failed", nf.outcome == .failed && nf.steps.last?.state == .failed && nf.steps.last?.text == "Could not reach the model" && nf.header.hasPrefix("Failed"), "\(nf.header) \(nf.steps.map { $0.state })")
        check("and the step that was done before it stays done", nf.steps.first?.state == .done)
        check("and they pass the banned words too", lines.suffix(3).allSatisfy { l in !Words.banned.contains { l.lowercased().contains($0) } })
    }

    // ---------- the trace: order, states, times ----------
    do {
        var t = AskTrace(at: 100)
        t.add(.plan, "Planning a short story", at: 100)
        check("a step that took no time is done at once", t.steps.count == 1 && t.steps[0].state == .done && t.running == nil)
        t.begin(.pictures, "Reading words in 12 screenshots", at: 100.5)
        check("a step that takes time is running until it ends", t.running?.kind == .pictures && t.steps.last?.state == .running)
        t.done(.pictures, "Read words in 12 screenshots", at: 102.5)
        check("it ends with new words and its own duration", t.steps[1].state == .done && t.steps[1].text == "Read words in 12 screenshots" && t.steps[1].seconds == 2)
        t.begin(.model, "Waiting for Apple Intelligence", at: 103)
        check("only one step runs at a time here", t.steps.filter { $0.state == .running }.count == 1)
        t.done(.model, "Answered by Apple Intelligence", at: 106)
        t.finish(at: 106)
        check("the whole request took what the clock says", t.seconds == 6 && t.header == "Worked for 6 seconds", "\(t.seconds) \(t.header)")
        check("steps are in the order they began", t.steps.map(\.kind) == [.plan, .pictures, .model], "\(t.steps.map(\.kind))")
        check("ids are unique, so the list can be drawn", Set(t.steps.map(\.id)).count == t.steps.count)
        // Ending a kind that is not running adds it, so a step that was skipped over still shows.
        var u = AskTrace(at: 0); u.done(.check, "Found 3 items it used", at: 1)
        check("ending a step that never began still shows it", u.steps.count == 1 && u.steps[0].state == .done)
        // A failure ends what was running, in its own words.
        var f = AskTrace(at: 0); f.add(.plan, "Planning a short story", at: 0); f.begin(.model, "Waiting for Apple Intelligence", at: 1)
        f.fail("Could not reach Apple Intelligence", at: 4)
        check("a failure rewrites the running step and says so", f.steps[1].state == .failed && f.steps[1].text == "Could not reach Apple Intelligence" && f.outcome == .failed && f.header == "Failed after 4 seconds", f.header)
        check("and the steps that finished before it stay done", f.steps[0].state == .done)
        // A request that ends leaves nothing spinning, even if a step forgot to end itself (the pane's code ends its own, so only this
        // rule stands between a later change and a step that shows as running under a finished answer).
        var k = AskTrace(at: 0); k.begin(.pictures, "Reading words in 2 screenshots", at: 1); k.finish(at: 3)
        check("finishing a request ends a step that was still running", k.running == nil && k.steps[0].state == .done && k.steps[0].seconds == 2 && k.outcome == .worked, "\(k.steps[0].state)")
        // A trace that never began has nothing to say and nothing to draw.
        check("an empty trace is empty and has no running step", AskTrace(at: 0).isEmpty && AskTrace(at: 0).running == nil)
        // Time never runs backwards, whatever the clock does.
        var g = AskTrace(at: 10); g.begin(.model, "x y z", at: 12); g.done(.model, "x y z", at: 11); g.finish(at: 9)
        check("a clock that steps back never gives a negative time", g.steps[0].seconds == 0 && g.seconds == 0)
    }

    // ---------- the picture reader: a stuck read holds one slot and no more ----------
    // Found by a review (2026-12-18): one runner refilled a slot only as a read finished, so after the queue drained a stuck read left the other
    // slots empty and a later request read its pictures one at a time. The documented cold read takes 25 to 28 s, so it happens on this Mac.
    do {
        func item(_ n: Int) -> Item { Item(id: n, kind: .image, title: "t", created: Date(timeIntervalSince1970: Double(n) * 86_400), note: "", image: "images/\(n).png", project: "p") }
        let stuck = Gate(); let done = Order()
        let r = PictureReader()
        // Picture 1 is the cold read and never finishes until the gate opens. Every other picture reads at once.
        r.read = { url in if url.lastPathComponent == "1.png" { await stuck.wait() }; done.add(url.lastPathComponent); return "words of \(url.lastPathComponent)" }
        let background = (1...6).map(item)
        r.warm(background) { URL(fileURLWithPath: "/tmp/\($0.id).png") }
        await r.settle(ids: [2, 3, 4, 5, 6], limit: 3)
        check("fixture: the other five background pictures are read while one is stuck", [2, 3, 4, 5, 6].allSatisfy { r.text[$0] != nil } && r.text[1] == nil, "read \(r.text.keys.sorted())")
        // The queue has drained and one read is stuck. A request now asks for four more.
        let more = (11...14).map(item)
        let t0 = ProcessInfo.processInfo.systemUptime
        let wanted = r.readFirst(more) { URL(fileURLWithPath: "/tmp/\($0.id).png") }
        let timedOut = await r.settle(ids: wanted, limit: 3)
        let took = ProcessInfo.processInfo.systemUptime - t0
        check("a request made while a read is stuck still gets all of its pictures", !timedOut && wanted.allSatisfy { r.text[$0] != nil } && r.text[1] == nil, "timed out \(timedOut), read \(r.text.keys.sorted())")
        check("and quickly, because the other readers are free: a stuck one holds one slot, not the pool", took < 1.0, "took \(took)")
        check("no more than the pool is ever reading at once", r.activeReaders <= PictureReader.poolSize, "\(r.activeReaders)")
        stuck.open(); await r.settle(ids: [1], limit: 3)
        check("the stuck one is read when it finishes", r.text[1] != nil)
        for _ in 0..<20 { await Task.yield(); if r.activeReaders == 0 { break } }
        check("and no reader is left running once everything is read", r.activeReaders == 0, "\(r.activeReaders)")
        r.close()
    }

    // ---------- the picture reader: the request's own pictures, first ----------
    do {
        func item(_ n: Int) -> Item { Item(id: n, kind: .image, title: "t", created: Date(timeIntervalSince1970: Double(n) * 86_400), note: "", image: "images/\(n).png", project: "p") }
        let gate = Gate(); let order = Order()
        let r = PictureReader()
        r.read = { url in order.add(url.lastPathComponent); await gate.wait(); return "words of \(url.lastPathComponent)" }
        // 30 pictures, newest 24 are the background's. An older day is asked for after the background has started.
        let all = (1...30).map(item)
        r.warm(all) { URL(fileURLWithPath: "/tmp/\($0.id).png") }
        for _ in 0..<20 { await Task.yield() }
        let old = [item(2), item(3), item(4)]
        let ids = r.readFirst(old) { URL(fileURLWithPath: "/tmp/\($0.id).png") }
        check("a request names the items it will read, newest first", ids == [4, 3, 2], "\(ids)")
        check("none of them is read yet, so progress says nothing is read", r.progress(for: ids) == (0, 3), "\(r.progress(for: ids))")
        gate.open()
        let timedOut = await r.settle(ids: ids, limit: 5)
        check("waiting for them ends when they are read, not at the limit", !timedOut)
        check("they were read although they are not among the project's 24 newest", r.text[2] != nil && r.text[3] != nil && r.text[4] != nil)
        let firstNew = order.list.firstIndex(of: "4.png") ?? 99
        check("and they were read before the rest of the queue (position \(firstNew))", firstNew < 12, order.list.joined(separator: " "))
        check("progress counts them read", r.progress(for: ids) == (3, 3))
        await r.settle(limit: 5)
        check("the background still reads its own newest", r.text[30] != nil)
        check("a picture already read is never read twice", Set(order.list).count == order.list.count, order.list.joined(separator: " "))
        // An item with no picture file is in no count.
        let none = r.readFirst([Item(id: 99, kind: .note, title: "n", created: Date(), note: "x", project: "p")]) { _ in nil }
        check("an item with no picture is not counted and is not waited for", none.isEmpty && r.progress(for: [99]) == (0, 0))
        r.close()
        check("closing forgets the progress too", r.progress(for: ids) == (0, 0) && r.text.isEmpty)
    }
    do {
        // Stop during the wait: the wait ends at once and says it was not the limit.
        let r = PictureReader()
        r.read = { _ in try? await Task.sleep(nanoseconds: 60_000_000_000); return "late" }
        let it = Item(id: 1, kind: .image, title: "t", created: Date(), note: "", image: "images/1.png", project: "p")
        let ids = r.readFirst([it]) { _ in URL(fileURLWithPath: "/tmp/1.png") }
        let began = Date()
        let waiter = Task { await r.settle(ids: ids, limit: 30) }
        try? await Task.sleep(nanoseconds: 100_000_000)
        waiter.cancel()
        let result = await waiter.value
        let took = Date().timeIntervalSince(began)
        check("a cancelled wait ends at once and does not claim the limit ended it", took < 2 && result == false, "\(took) \(result)")
        let r2 = PictureReader()
        r2.read = { _ in try? await Task.sleep(nanoseconds: 60_000_000_000); return "late" }
        let ids2 = r2.readFirst([it]) { _ in URL(fileURLWithPath: "/tmp/1.png") }
        let t0 = Date(); let limited = await r2.settle(ids: ids2, limit: 0.3)
        check("a wait that reaches its limit says so", limited && Date().timeIntervalSince(t0) < 2)
        r.close(); r2.close()
    }

    // ---------- the real pane state ----------
    let rig = LibRig(); defer { rig.cleanup() }
    let h = rig.model.projects.first { $0.name == "Harbor" }?.id ?? rig.model.projects[0].id
    rig.model.libraryProject = h
    let server = FakeModelServer(); server.plug(into: rig.model.models)
    let st = LibraryState(model: rig.model); st.projectChanged()
    st.ask.pictures.read = { _ in nil }
    var tick = 0.0
    st.ask.clock = { tick += 1; return tick }
    await st.ask.refresh()
    func ask(_ q: String, answer: String = "You saved it.\nEntries: #1") async { server.chat = FakeModelServer.answer(answer); st.ask.question = q; st.ask.submit(); await st.ask.waitForAnswer() }

    await ask("tell me the story of this project", answer: "You looked at a few things.")
    guard let ans = st.ask.turns.last(where: { $0.kind == .answer }) else { check("an answer arrived", false, "\(st.ask.turns.map(\.kind))"); return }
    let steps = ans.trace?.steps ?? []
    check("a question that was answered keeps its chain on the answer", ans.trace != nil && !steps.isEmpty, "\(steps.map(\.text))")
    check("the chain has the plan first and the model after the pick", steps.first?.kind == .plan && steps.map(\.kind).contains(.pick) && steps.map(\.kind).contains(.model) && steps.firstIndex { $0.kind == .pick }! < steps.firstIndex { $0.kind == .model }!, "\(steps.map(\.kind))")
    check("the model step says which model answered", steps.first { $0.kind == .model }?.text == AskTrace.answeredText(st.ask.activeModel?.name ?? "?"), steps.first { $0.kind == .model }?.text ?? "nil")
    check("every step ended: none is left running under an answer", steps.allSatisfy { $0.state == .done }, "\(steps.map(\.state))")
    check("no step carries a note, a title or a number the model wrote", !steps.contains { $0.text.contains("saved it") || $0.text.contains("#1") }, steps.map(\.text).joined(separator: " | "))

    // The privacy claim in AGENTS.md: a step holds numbers and the model's name, and nothing the person wrote or a picture showed. The check above
    // looks for the model's answer, which the request it ran did not contain, so it could not fail (review, 2026-12-18). This one gives every
    // field a marker nothing else says, and searches every step of three different requests, including a chosen set and a failure.
    do {
        let rigP = LibRig(); defer { rigP.cleanup() }
        let hP = rigP.model.projects.first { $0.name == "Harbor" }!.id
        rigP.model.libraryProject = hP
        let srvP = FakeModelServer(); srvP.plug(into: rigP.model.models)
        let stP = LibraryState(model: rigP.model); stP.projectChanged()
        _ = try? rigP.model.vault.add(kind: .image, title: "MARKTITLE shot", props: Props(app: "MARKAPP", window: "MARKWINDOW", size: "1 x 1"), image: art(hue: 0.3, w: 320, h: 200), note: "MARKNOTE reason", project: hP, created: LibRig.now)
        rigP.model.reload(); stP.projectChanged()
        stP.ask.pictures.read = { _ in "MARKPICTURE words on the screen" }
        await stP.ask.refresh()
        let marked = stP.scopeItems.first { $0.note.contains("MARKNOTE") }
        var seen: [String] = []
        func collect() { for t in stP.ask.turns { seen += (t.trace?.steps ?? []).map(\.text) + [t.trace?.header ?? ""] } }
        srvP.chat = FakeModelServer.answer("MARKANSWER is the answer.\nEntries: #\(marked?.id ?? 0)")
        stP.ask.question = "tell the story of MARKQUESTION"; stP.ask.submit(); await stP.ask.waitForAnswer(); collect()
        stP.ask.newChat(); stP.ask.setSubject([marked?.id ?? 0])
        stP.ask.question = "which of these have no note MARKQUESTION"; stP.ask.submit(); await stP.ask.waitForAnswer(); collect()
        stP.ask.newChat()
        srvP.chat = .failure(.unreachable)
        stP.ask.question = "what happened MARKQUESTION"; stP.ask.submit(); await stP.ask.waitForAnswer(); collect()
        check("fixture: a marked item was found and three requests left steps", marked != nil && seen.count >= 6, "\(seen.count) steps, marked \(marked?.id as Any)")
        let marks = ["MARKTITLE", "MARKAPP", "MARKWINDOW", "MARKNOTE", "MARKPICTURE", "MARKANSWER", "MARKQUESTION"]
        let leaked = seen.filter { t in marks.contains { t.contains($0) } }
        check("no step or header of any request carries a title, app, window, note, picture words, the question or the answer", leaked.isEmpty, leaked.joined(separator: " | "))
        // The words a person sees WHILE it runs are not the finished ones: "Waiting for ..." and "Reading words ..." are replaced when the step ends,
        // so a leak there is invisible to a look at the finished chain. They are read from a request that is held at each of the two waits.
        stP.ask.newChat()
        let holdP = Gate()
        let heldP = LocalModel(transport: { path, _ in
            if path == "/api/tags" { return Data(#"{"models":[{"name":"qwen3.5:4b","size":1}]}"#.utf8) }
            await holdP.wait(); return Data(#"{"message":{"role":"assistant","content":"Done."}}"#.utf8) })
        rigP.model.models.ollama = heldP; rigP.model.models.askOllama = heldP
        await stP.ask.refresh()
        stP.ask.question = "tell the story of MARKQUESTION"; stP.ask.submit()
        var live: [String] = []
        for _ in 0..<60 { await Task.yield(); live = (stP.ask.workingTrace?.steps ?? []).map(\.text); if stP.ask.workingTrace?.running?.kind == .model { break } }
        check("fixture: the request is held at the model and its running step is on screen", stP.ask.workingTrace?.running?.kind == .model && live.contains { $0.hasPrefix("Waiting for") }, live.joined(separator: " | "))
        check("the steps shown while it runs carry no title, app, window, note, picture words or question either", !live.contains { t in marks.contains { t.contains($0) } }, live.joined(separator: " | "))
        holdP.open(); await stP.ask.waitForAnswer()
        // And the picture wait: the step that counts what is being read.
        stP.ask.newChat()
        let readGate = Gate()
        stP.ask.pictures.close()
        stP.ask.pictures.read = { _ in await readGate.wait(); return "MARKPICTURE words on the screen" }
        await stP.ask.refresh()
        stP.ask.question = "tell the story of MARKQUESTION"; stP.ask.submit()
        var live2: [String] = []
        for _ in 0..<60 { await Task.yield(); live2 = (stP.ask.workingTrace?.steps ?? []).map(\.text); if stP.ask.workingTrace?.running?.kind == .pictures { break } }
        check("fixture: the request is held at the pictures and says so", stP.ask.workingTrace?.running?.kind == .pictures, live2.joined(separator: " | "))
        check("the picture step carries no title, app, window, note or picture words", !live2.contains { t in marks.contains { t.contains($0) } }, live2.joined(separator: " | "))
        stP.ask.stop(); readGate.open()
        stP.ask.close()
    }
    check("the header counts the clock, in whole seconds", ans.trace?.header.hasPrefix("Worked for") == true, ans.trace?.header ?? "nil")
    check("the working turn became the answer in place: one turn, not two", st.ask.turns.filter { $0.kind == .working }.isEmpty && st.ask.turns.filter { $0.kind == .answer }.count == 1)
    check("nothing is working once it has answered", st.ask.workingTrace == nil && !st.ask.asking)

    // While it runs, the steps are there, and the model step is the one running.
    let gate = Gate()
    let held = LocalModel(transport: { path, _ in
        if path == "/api/tags" { return Data(#"{"models":[{"name":"qwen3.5:4b","size":1}]}"#.utf8) }
        await gate.wait(); return Data(#"{"message":{"role":"assistant","content":"Held answer."}}"#.utf8) })
    rig.model.models.ollama = held; rig.model.models.askOllama = held
    await st.ask.refresh()
    st.ask.question = "tell me the story"; st.ask.submit()
    for _ in 0..<40 { await Task.yield(); if st.ask.workingTrace?.running?.kind == .model { break } }
    let live = st.ask.workingTrace
    check("while it runs there is a working turn with steps to show", st.ask.turns.last?.kind == .working && live != nil && !(live?.steps.isEmpty ?? true), "\(st.ask.turns.map(\.kind))")
    check("the plan is shown first, already done", live?.steps.first?.kind == .plan && live?.steps.first?.state == .done)
    check("the model step is the one running, and it names the model", live?.running?.kind == .model && live?.running?.text.hasPrefix("Waiting for") == true, live?.running?.text ?? "nil")
    check("the follow-up buttons are not shown while it runs", st.ask.followUps.isEmpty)

    // Stop: the working turn becomes the one Stopped line, with no chain, and the late answer never comes.
    st.ask.stop()
    check("Stop turns the working turn into the Stopped line", st.ask.turns.last?.kind == .status && st.ask.turns.last?.text == Words.Library.stopped && !st.ask.turns.contains { $0.kind == .working })
    check("and that line has no chain to explain", st.ask.turns.last?.trace == nil)
    check("nothing is working after Stop", st.ask.workingTrace == nil && !st.ask.asking)
    gate.open(); await st.ask.waitForAnswer(); for _ in 0..<30 { await Task.yield() }
    check("the late answer is dropped and the line stays", !st.ask.turns.contains { $0.text == "Held answer." } && st.ask.turns.last?.text == Words.Library.stopped)

    // A model that cannot be reached: the step that was running says so, and the line explains.
    server.plug(into: rig.model.models); server.chat = .failure(.unreachable)
    st.ask.newChat(); st.ask.question = "tell me the story"; st.ask.submit(); await st.ask.waitForAnswer()
    let failed = st.ask.turns.last
    check("a failed request is the can't-reach line with its chain", failed?.kind == .status && failed?.text == Words.Library.cannotReachModel && failed?.trace != nil, "\(String(describing: failed?.kind))")
    check("the chain says the model could not be reached, and which one", failed?.trace?.steps.last?.state == .failed && failed?.trace?.steps.last?.text.hasPrefix("Could not reach") == true, failed?.trace?.steps.last?.text ?? "nil")
    check("its header says it failed", failed?.trace?.header.hasPrefix("Failed") == true, failed?.trace?.header ?? "nil")

    // The two requests the code answers with no model still show what was done.
    server.chat = FakeModelServer.answer("x"); st.ask.newChat()
    st.ask.question = "Which items have no note"; st.ask.submit()
    let counted = st.ask.turns.last
    check("a count has a chain that says no model was used", counted?.kind == .matches && counted?.trace?.steps.contains { $0.text == AskTrace.countedText } == true, "\(counted?.trace?.steps.map(\.text) ?? [])")
    check("and it is finished at once", counted?.trace?.steps.allSatisfy { $0.state == .done } == true && !st.ask.asking)

    // New chat and close leave nothing running.
    st.ask.newChat()
    check("new chat clears the working turn", st.ask.workingTrace == nil && st.ask.turns.isEmpty)
    st.ask.close()

    // ---------- the two pipeline bugs ----------
    // The request's own pictures are read, not the project's newest. A held reader shows what was asked for.
    let rig2 = LibRig(); defer { rig2.cleanup() }
    let h2 = rig2.model.projects.first { $0.name == "Harbor" }?.id ?? rig2.model.projects[0].id
    rig2.model.libraryProject = h2
    let server2 = FakeModelServer(); server2.plug(into: rig2.model.models)
    let st2 = LibraryState(model: rig2.model); st2.projectChanged()
    // The scripted reader goes in before the first look, because a run that has started keeps the reader it started with.
    let asked = Order()
    st2.ask.pictures.read = { url in asked.add(url.lastPathComponent); return "words" }
    await st2.ask.refresh()
    let cal = Calendar.current
    let old = cal.date(from: DateComponents(year: 2026, month: 10, day: 6))!
    let oldItems = st2.scopeItems.filter { cal.isDate($0.created, inSameDayAs: old) && $0.image != nil }
    let newest24 = Set(Ask.pictureCandidates(st2.scopeItems).map(\.id))
    check("fixture: an early day has pictures that are not among the newest 24", !oldItems.isEmpty && newest24.isDisjoint(with: oldItems.map(\.id)), "\(oldItems.count) early, \(newest24.intersection(oldItems.map(\.id)).count) of them in the newest 24")
    if let first = oldItems.first {
        server2.chat = FakeModelServer.answer("From the early day.\nEntries: #\(first.id)")
        st2.ask.question = "tell me the story of October 6"; st2.ask.submit(); await st2.ask.waitForAnswer()
        let imageNames = Set(oldItems.compactMap { $0.image.map { URL(fileURLWithPath: $0).lastPathComponent } })
        check("a question about an early day reads that day's pictures", !imageNames.isEmpty && imageNames.isSubset(of: Set(asked.list)), "read \(asked.list.count), wanted \(imageNames.count)")
        let fresh = st2.ask.turns.last(where: { $0.kind == .answer })?.trace?.steps.first { $0.kind == .pictures }
        check("and the chain says so", fresh != nil && fresh?.state == .done, "\(st2.ask.turns.last(where: { $0.kind == .answer })?.trace?.steps.map(\.text) ?? [])")
    }

    // A Stop during the picture wait never sends the request (the second bug).
    let rig3 = LibRig(); defer { rig3.cleanup() }
    let h3 = rig3.model.projects.first { $0.name == "Harbor" }?.id ?? rig3.model.projects[0].id
    rig3.model.libraryProject = h3
    let server3 = FakeModelServer(); server3.plug(into: rig3.model.models)
    let st3 = LibraryState(model: rig3.model); st3.projectChanged()
    // The held reader goes in BEFORE the pane looks: a reader that has started keeps the one it started with, so setting it afterwards left the
    // request's reads going through the instant one and the "wait" was only the 20 ms poll (review, 2026-12-18).
    st3.ask.pictures.read = { _ in try? await Task.sleep(nanoseconds: 60_000_000_000); return "late" }
    await st3.ask.refresh()
    let sentBefore = server3.sent.filter { $0.path == "/api/chat" }.count
    server3.chat = FakeModelServer.answer("Should never be asked.")
    st3.ask.question = "tell me the story"; st3.ask.submit()
    for _ in 0..<60 { await Task.yield(); if st3.ask.workingTrace?.running?.kind == .pictures { break } }
    check("while pictures are read the chain says so", st3.ask.workingTrace?.running?.kind == .pictures, "\(st3.ask.workingTrace?.steps.map(\.text) ?? [])")
    st3.ask.stop()
    await st3.ask.waitForAnswer(); for _ in 0..<60 { await Task.yield() }
    check("Stop during the picture wait never sends the request", server3.sent.filter { $0.path == "/api/chat" }.count == sentBefore, "\(server3.sent.filter { $0.path == "/api/chat" }.count - sentBefore) sent")
    check("and the pane is idle with the one Stopped line", !st3.ask.asking && st3.ask.turns.last?.text == Words.Library.stopped && !st3.ask.turns.contains { $0.kind == .answer })
    st3.ask.pictures.close(); st3.ask.close()
}

/// Collects names in the order they were read, from any thread.
private final class Order: @unchecked Sendable {
    private let lock = NSLock(); private var n: [String] = []
    func add(_ s: String) { lock.lock(); n.append(s); lock.unlock() }
    var list: [String] { lock.lock(); defer { lock.unlock() }; return n }
}
