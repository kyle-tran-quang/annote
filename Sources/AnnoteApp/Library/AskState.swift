import AppKit
import Observation
import AnnoteCore

/// Ask (PRD 5.12): a question field in the Library that answers about the project on screen, or all projects.
/// Read-only. It cannot edit, move or delete anything. Runs only in the Library, never when saving.
/// The conversation lasts until the Library closes and is never written to disk. With no model, Ask matches words in titles and notes.
@MainActor @Observable
public final class AskState {
    public struct Turn: Equatable, Identifiable {
        public enum Kind: Equatable { case question, working, answer, matches, status }
        public let id: Int
        public var kind: Kind
        public var text: String
        /// The items this answer used, for the Sources row under it (owner, 2026-12-18). Only entries that were sent to the model, so a
        /// number it made up is never a chip. For a list of matches, the items listed.
        public var cited: [Int] = []
        /// An answer as drawn: the references taken out of the sentences (`AskCitations`). `text` stays what the model wrote, because a
        /// follow-up leans on it and Copy writes it back with its Entries line. Empty for any turn that is not an answer.
        public var prose: String = ""
        /// What was done for this request, step by step (`AskTrace`). Numbers and the model's name only, never a note. nil for a question, for
        /// Stop, and for a line the code said on its own.
        public var trace: AskTrace?
        /// The items this request was about, when the chat had a subject (owner, 2026-12-18: "ask about these"). Shown as small pictures above the
        /// question. Empty for a question about the whole project.
        public var subject: [Int] = []
    }

    let model: AppModel
    let scope: () -> (project: String?, items: [Item])
    /// Called when a question starts that will use the model, so naming pictures (which shares it) steps aside.
    @ObservationIgnored var willAsk: () -> Void = {}
    public private(set) var turns: [Turn] = []
    public private(set) var asking = false
    public var question = ""
    private var nextTurn = 0
    private var task: Task<Void, Never>?
    /// The generation of the last question. A late answer for an older one is dropped.
    private var generation = 0
    /// Set when a question failed. The pane then says it cannot reach the model until the next look.
    private var failed = false
    /// Seconds on a steady clock, for the steps' times. A check swaps it so a request takes exactly as long as the check says.
    var clock: () -> Double = { ProcessInfo.processInfo.systemUptime }
    /// The turn a running request draws its steps into. It becomes the answer (or the failure) in place, so the page does not jump.
    private var workingID: Int?

    /// Which models there are and which one answers. The app's one hub, so Settings and this pane always agree (PRD 5.12).
    var hub: ModelHub { model.models }

    init(model: AppModel, scope: @escaping () -> (project: String?, items: [Item])) {
        self.model = model; self.scope = scope
    }

    // MARK: finding the model

    /// Looks at every source. Called when the pane opens, from "Check again" and from Settings. Never during a save.
    /// It also starts reading the words in the screenshots, in the background, so a question does not wait for the first read.
    /// Screenshots are read only once a model is ready to be asked, so a pane with nothing to ask reads nothing.
    public func refresh() async { failed = false; await hub.refresh(); if isReady { warmPictures() } }

    /// The words on screen in each item's saved screenshot, read on this Mac (PRD 5.12). Memory only, gone when the Library closes.
    public let pictures = PictureReader()
    private func warmPictures() {
        let vault = model.vault
        pictures.warm(scope().items) { vault.imageURL($0) }
    }

    /// What the pane describes. A question that failed shows as "cannot reach" until the next look.
    public var state: LocalModelState { failed ? .cannotReach : hub.shown.state }
    public var models: [LocalModelInfo] { hub.models }
    public var activeModel: LocalModelInfo? { hub.activeModel }
    public var isReady: Bool { hub.active != nil && activeModel != nil }
    /// The welcome list: the sources this Mac can use, each with its one step. Drawn when no model is ready (owner, 2026-12-17).
    public var rows: [ModelRow] { hub.rows }
    /// A question went unanswered, so the pane says it cannot reach the model until the next look.
    public var questionFailed: Bool { failed }
    /// A row's button: chooses that source, does its step, and once a model is ready starts reading the screenshots.
    public func press(_ row: ModelRow) async {
        failed = false
        await hub.press(row)
        if isReady { warmPictures() }
    }

    /// What the pane says and does for each state (PRD 5.12 table).
    public typealias Prompt = ModelHub.Action
    public var prompt: Prompt { failed ? .tryAgain : hub.action }
    public var stateMessage: String? {
        switch state {
        case .notFound: Words.Library.noLocalModel
        case .notRunning: Words.Library.startToAsk
        case .noModel: Words.Library.noModelInstalled
        case .cannotReach: Words.Library.cannotReachModel
        case .appleOff: Words.Library.appleOff
        case .appleDownloading: Words.Library.appleDownloading
        case .ready: nil
        }
    }
    /// The pane's button. Annote downloads nothing itself unless the person presses Get (the runtime does the work, PRD 5.12).
    public func primary() async {
        if failed { await refresh(); return }
        await hub.perform(prompt) { model.clipboard.write($0) }
    }

    // MARK: the subject

    /// Whether "Ask about this" can do anything now. With no model ready it still opens the chat, which lists matching words in the items, so
    /// it is always offered: the person is told in the pane what is missing, not refused at the menu.
    public var canAskAbout: Bool { true }

    /// The items the chat is about, in the order they were added (owner, 2026-12-18). Empty means the question is about the project on screen.
    /// It stays until its cross is pressed or New chat, so a second question is about the same items. Items that no longer exist drop out.
    public private(set) var subject: [Int] = []
    /// What a subject chip shows: the items still there, in the order they happened.
    public var subjectItems: [Item] {
        let byID = Dictionary(model.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return subject.compactMap { byID[$0] }.sorted { ($0.created, $0.id) < ($1.created, $1.id) }
    }
    /// Whether the chat is about chosen items that still exist. The field, the suggestions and a request all use this one answer: `subject` alone
    /// can still hold an item that was deleted (Undo brings it back), and a pane that said "these items" while a request went out about the whole
    /// project was found by a review on 2026-12-18.
    public var hasSubject: Bool { !subjectItems.isEmpty }
    /// "Ask about this": these items and no others. The question starts from a clean plan, and what was asked before is not leaned on.
    public func setSubject(_ ids: [Int]) {
        var seen = Set<Int>()
        let existing = Set(model.items.map(\.id))
        let next = ids.filter { existing.contains($0) && seen.insert($0).inserted }
        // The same items again (a drop of what is already there, a second "Add to chat") changes nothing: it must not wipe the buttons or the plan.
        guard next != subject else { return }
        subject = next
        subjectChanged()
    }
    /// "Add to chat": these items as well as the ones already there.
    public func attach(_ ids: [Int]) { setSubject(subject + ids) }
    public func detach(_ id: Int) { subject.removeAll { $0 == id }; subjectChanged() }
    public func clearSubject() { subject = []; subjectChanged() }
    /// A new set is a new question: the answer before it was about other items, so it is not rewritten, and its buttons go.
    private func subjectChanged() { facts = nil; last = last.map { ($0.question, $0.answer, AskPlan(intent: $0.plan.intent)) }; subjectEpoch += 1 }
    /// Changes whenever the set does, so the next request plans with nothing before it.
    private var subjectEpoch = 0
    private var plannedWith = 0

    // MARK: asking

    /// The request before this one and its answer, for a short follow-up. Only the last pair is kept: a small model's window is small.
    private var last: (question: String, answer: String, plan: AskPlan)?
    /// What can be said about the newest answer, and the request that made it. The buttons under it are chosen from this (`AskFollowUps`).
    /// nil while a question runs, and after anything that is not an answer.
    private var facts: (facts: AskFacts, asked: String)?
    /// The buttons under the newest answer: at most three, none while a question runs or when the last turn is not an answer.
    public var followUps: [String] {
        // Two guards, on purpose: `submit` clears `facts` before it sets `asking`, so while a question runs `facts` is already nil. `!asking` is
        // the second layer, so a later change that keeps facts across a question cannot show buttons under an answer that is being replaced.
        guard !asking, let f = facts, let end = turns.last else { return [] }
        // The newest turn has to be the answer the facts describe: an answer, or a list the code made. A "Read 8 items" line after an answer
        // is not a reason to hide the buttons, so a status that follows one is looked past.
        let newest = end.kind == .status ? turns.dropLast().last : end
        guard let kind = newest?.kind, kind == .answer || kind == .matches else { return [] }
        return AskFollowUps.make(f.facts, justAsked: f.asked)
    }

    /// Return in the field. Empty text does nothing. Without a model it lists items that match the words.
    public func submit() {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !asking else { return }
        question = ""
        let chosen = subjectItems
        add(.question, q, subject: chosen.map(\.id))
        let (project, scoped) = scope()
        generation += 1; let mine = generation
        facts = nil
        // A request about a chosen set that has just changed leans on nothing before it: "how do these differ" after a story would be read as a
        // rewrite of that story (measured). The same plan is used for the early branches and the model's, so the two can never disagree.
        let fresh = subjectEpoch != plannedWith; plannedWith = subjectEpoch
        let askedEpoch = subjectEpoch
        let early = AskPlan.make(q, previous: fresh ? nil : last?.plan, aboutSet: !chosen.isEmpty, now: model.now())
        // "Which items have no note" is counted, not asked: a model miscounts, and this needs no model at all, so it also works with none.
        if early.intent == .missing {
            // About the chosen items when there are some, wherever they live. Otherwise the days the request names in the project on screen.
            let about = chosen.isEmpty ? early.filter(scoped) : chosen
            let missing = Ask.missingNotes(about)
            let text = Words.Library.noNoteOn(missing.count)
            last = (q, text, early)
            var tr = AskTrace(at: clock())
            tr.add(.plan, AskTrace.planText(early), at: clock()); tr.add(.pick, AskTrace.pickText(about.count, of: chosen.isEmpty ? scoped.count : about.count), at: clock())
            tr.add(.check, AskTrace.countedText, at: clock()); tr.finish(at: clock())
            add(.matches, text, cited: missing.map(\.id), trace: tr)
            facts = (AskFacts(plan: early, usedIDs: about.map(\.id), noNoteIDs: missing.map(\.id), cited: missing.map(\.id), answerChars: text.count,
                              answerIsNone: false, otherDay: chosen.isEmpty ? otherDay(excluding: early, in: scoped) : nil), q)
            return
        }
        guard hub.active != nil, hub.activeModel != nil else {
            let hits = Ask.wordMatch(chosen.isEmpty ? scoped : chosen, question: q)
            var tr = AskTrace(at: clock())
            tr.add(.plan, AskTrace.matchingText, at: clock()); tr.add(.check, AskTrace.matchedText(hits.count), at: clock()); tr.finish(at: clock())
            add(hits.isEmpty ? .status : .matches, hits.isEmpty ? Words.Library.noMatchingItems : Words.Library.wordMatchNote, cited: hits.map(\.id), trace: tr)
            return
        }
        // What the request is, and which days it names. A follow-up keeps the days and the shape of the question before it.
        var plan = early
        // A rewrite of an answer that never came has nothing to rewrite, and its days were the earlier request's, not its own. It is planned
        // again as a fresh request, so "make it shorter" after "Nothing saved on December 10" does not say that again.
        if plan.followUp, (last?.answer ?? "").isEmpty { plan = AskPlan.make(q, previous: nil, aboutSet: !chosen.isEmpty, now: model.now()) }
        // With a subject, the request is about exactly those items, wherever they live and whatever days the words name.
        let items = chosen.isEmpty ? plan.filter(scoped) : chosen
        guard !items.isEmpty else {
            last = (q, "", plan)
            add(.status, Words.Library.nothingSaved(plan.label))
            return
        }
        willAsk()
        asking = true
        // The About text and the name belong to the project on screen. A chosen set can reach into other projects, and a prompt that opens with
        // "Project: Harbor" over an entry from another one would have the model place it there (review, 2026-12-18), so they go only when every
        // chosen item is from that project.
        let sameProject = chosen.allSatisfy { $0.project == project }
        let about = project.flatMap { sameProject ? model.about(of: $0) : nil } ?? ""
        let projectName = project.flatMap { sameProject ? model.name(of: $0) : nil }
        let earlier = plan.followUp ? last.map { (question: $0.question, answer: $0.answer) } : nil
        // The chain starts with what the request was taken to be, and fills in as each step starts and ends.
        var chain = AskTrace(at: clock())
        chain.add(.plan, AskTrace.planText(plan), at: clock())
        startWorking(chain)
        let vault = model.vault
        var modelName: String?
        task = Task { [weak self] in
            guard let self else { return }
            do {
                guard let (backend, name, characters) = await hub.backendForAsk() else { throw LocalModelError.unreachable }
                modelName = name
                guard mine == generation else { return }
                // The screenshots of THIS request's items are read first, and waited for a few seconds at most (owner, 2026-12-18: it read the
                // project's 24 newest whatever was asked). A question never hangs on a picture: what is not finished is left out of this one and
                // is there for the next. A Stop during the wait ends it, and the request is never sent.
                let wanted = pictures.readFirst(items) { vault.imageURL($0) }
                let before = pictures.progress(for: wanted)
                if before.read < before.of {
                    trace { $0.begin(.pictures, AskTrace.readingText(before.of - before.read), at: self.clock()) }
                    let timedOut = await pictures.settle(ids: wanted, limit: Self.pictureWait)
                    guard mine == generation else { return }
                    let after = pictures.progress(for: wanted)
                    trace { $0.done(.pictures, timedOut ? AskTrace.readText(after.read, of: after.of) : AskTrace.readText(after.of, of: after.of), at: self.clock()) }
                }
                let words = pictures.text
                let used: [Item], total: Int, caps: Ask.Caps, left: [Int]
                if chosen.isEmpty {
                    // A follow-up that rewrites an answer needs the same entries that answer used, so it picks by the earlier question's words too.
                    (used, total) = Ask.pick(items, question: earlier.map { $0.question + " " + q } ?? q, about: about, max: characters - (earlier?.answer.count ?? 0), pictures: words)
                    caps = .full; left = []
                } else {
                    // The person chose these, so none is dropped for matching the words badly: every line is shortened a step at a time, and
                    // only if that is not enough do the oldest go, and the answer says which.
                    let f = Ask.fit(items, about: about, max: characters - (earlier?.answer.count ?? 0), pictures: words)
                    used = f.used; total = f.total; caps = Ask.Caps.tiers[f.tier]; left = f.left
                }
                trace { $0.add(.pick, left.isEmpty ? AskTrace.pickText(used.count, of: total) : AskTrace.leftOutText(used.count, of: total), at: self.clock()) }
                let user = Ask.prompt(question: q, about: about, used: used, total: total, pictures: words, plan: plan, project: projectName, earlier: earlier, caps: caps, chosen: !chosen.isEmpty)
                trace { $0.begin(.model, AskTrace.waitingText(name), at: self.clock()) }
                let a = try await backend.chat(model: name, system: backend.systemPrompt, user: user)
                guard mine == generation else { return }
                asking = false
                // The chosen set changed while this ran (an item was added or taken out): the answer is about the old set, so what the next
                // request would lean on (`last`) and its buttons (`facts`) are not set from it. The answer itself is still shown.
                let stale = askedEpoch != subjectEpoch
                if !stale { last = (q, a, plan) }
                // Only entries that were sent can be sources: a number the model made up has nothing behind it, and "no decision recorded"
                // answers must not list the ten entries that were merely sent (measured: Apple did, once).
                let split = AskCitations.split(a, allowed: Set(used.map(\.id)))
                // A "no answer" has no sources, whatever numbers the model put on it.
                let noAnswer = split.prose == Ask.noAnswer
                let cited = noAnswer ? [] : split.cited
                trace { t in
                    t.done(.model, AskTrace.answeredText(name), at: self.clock())
                    if !cited.isEmpty { t.add(.check, AskTrace.foundText(cited.count), at: self.clock()) }
                    t.finish(at: self.clock())
                }
                settleWorking(.answer, a, cited: cited, prose: split.prose)
                // A "Summarize <day>" button reads the days of the project on screen, but a request about chosen items ignores days, so it would
                // summarize the same items again. It is not offered for a set (review, 2026-12-18).
                if !stale {
                    facts = (AskFacts(plan: plan, usedIDs: used.map(\.id), noNoteIDs: used.filter { !$0.hasNote }.map(\.id), cited: cited,
                                      answerChars: split.prose.count, answerIsNone: noAnswer, otherDay: chosen.isEmpty ? otherDay(excluding: plan, in: scoped) : nil), q)
                }
                if !chosen.isEmpty {
                    if let said = Words.Library.askReadChosen(used.count, of: total, left: left) { add(.status, said) }
                } else if let said = Words.Library.askRead(used.count, of: total, on: plan.label) { add(.status, said) }
            } catch {
                guard mine == generation else { return }
                asking = false
                failed = true
                trace { $0.fail(AskTrace.failedText(modelName), at: self.clock()) }
                settleWorking(.status, Words.Library.cannotReachModel)
            }
        }
    }

    // MARK: the chain

    /// The request's steps, as far as they have gone. Nil when nothing is running.
    public var workingTrace: AskTrace? { workingID.flatMap { id in turns.first { $0.id == id }?.trace } }
    private func startWorking(_ trace: AskTrace) { add(.working, "", trace: trace); workingID = turns.last?.id }
    private func trace(_ change: (inout AskTrace) -> Void) {
        guard let id = workingID, let i = turns.firstIndex(where: { $0.id == id }), var t = turns[i].trace else { return }
        change(&t); turns[i].trace = t
    }
    /// The working turn becomes what the request came to, in the same place. Without one it is added.
    private func settleWorking(_ kind: Turn.Kind, _ text: String, cited: [Int] = [], prose: String = "") {
        guard let id = workingID, let i = turns.firstIndex(where: { $0.id == id }) else { add(kind, text, cited: cited, prose: prose); return }
        turns[i].kind = kind; turns[i].text = text; turns[i].cited = cited; turns[i].prose = prose
        workingID = nil
    }

    /// A question still running when the Library closes is dropped. Nothing is kept.
    /// A project's folder was renamed, so the record of what was already read for it moves to the new name.
    public func close() { task?.cancel(); generation += 1; asking = false; turns = []; question = ""; last = nil; facts = nil; workingID = nil; subject = []; pictures.close() }
    /// The longest a question waits for screenshots to be read, in seconds. Measured: 0.3 s each once warm, about 25 s for the first read
    /// after the app changes. Long enough for a warm project, short enough that a cold one answers without them.
    static let pictureWait: TimeInterval = 4
    public func waitForAnswer() async { await task?.value }

    /// Stop while a question is running (every chat has it). The question stays, the answer never comes, and one line says so. The next
    /// question starts clean, and a rewrite of the answer before it still works, because that answer was never replaced.
    public func stop() {
        guard asking else { return }
        task?.cancel(); generation += 1; asking = false; facts = nil
        // The steps are dropped with the request: a stopped one has no answer to explain, and the line says so.
        if let id = workingID, let i = turns.firstIndex(where: { $0.id == id }) { turns[i].trace = nil }
        settleWorking(.status, Words.Library.stopped)
    }

    /// New chat: forgets the conversation and the answer a follow-up would lean on. The model and the screenshots already read are kept.
    public func newChat() {
        task?.cancel(); generation += 1; asking = false; turns = []; question = ""; last = nil; facts = nil; workingID = nil; subject = []
    }

    /// An answer's text for the clipboard: the words, then one last line that names the entries it used, like `Entries: #117, #118`, so a
    /// person who pastes it to an agent keeps the references (owner decision, 2026-12-18, assumed). Numbers inside a sentence stay as written.
    public func copy(_ turn: Turn) {
        guard turn.kind == .answer else { return }
        model.clipboard.write(Self.clipboardText(prose: turn.prose.isEmpty ? turn.text : turn.prose, cited: turn.cited)); model.show(.confirm(Words.copied))
    }
    /// The words, a blank line, and `Entries: #117, #118`. Nothing is added when no entry was cited.
    static func clipboardText(prose: String, cited: [Int]) -> String {
        cited.isEmpty ? prose : prose + "\n\nEntries: " + cited.map { "#\($0)" }.joined(separator: ", ")
    }

    /// The newest day that has items and that this request did not already cover, written the way a person would type it ("December 7"), or nil.
    /// It is offered as "Summarize December 7", so it must read back as that day: a day whose year is not this year is skipped, because a request
    /// with no year means the one before today.
    private func otherDay(excluding plan: AskPlan, in items: [Item]) -> String? { Self.otherDay(excluding: plan, in: items, now: model.now()) }
    /// The same, with the clock passed in so a check can give it the days that are hard: one a year-end run reads as last year's, and one that
    /// does not exist this year.
    static func otherDay(excluding plan: AskPlan, in items: [Item], now: Date, cal: Calendar = .current) -> String? {
        let thisYear = cal.component(.year, from: now)
        let f = DateFormatter(); f.dateFormat = "MMMM d"; f.locale = Locale(identifier: "en_US_POSIX")
        for it in items.sorted(by: { $0.created > $1.created }) {
            if let r = plan.range, r.contains(it.created) { continue }
            guard cal.component(.year, from: it.created) == thisYear else { continue }
            let text = f.string(from: it.created)
            // Read back through the plan: it has to find this day, or the button would ask for something else.
            let back = AskPlan.make("Summarize \(text)", now: now, cal: cal)
            if let r = back.range, r.contains(it.created) { return text }
        }
        return nil
    }

    /// The numbers an answer can link, for drawing it: every item that exists, whether or not this project holds it (a click shows it).
    public var existingItems: Set<Int> { Set(model.items.map(\.id)) }

    private func add(_ kind: Turn.Kind, _ text: String, cited: [Int] = [], prose: String = "", trace: AskTrace? = nil, subject: [Int] = []) {
        turns.append(Turn(id: nextTurn, kind: kind, text: text, cited: cited, prose: prose, trace: trace, subject: subject)); nextTurn += 1
    }
}

/// Arrange (PRD 5.13). One ordered story per project, saved in `stories/story.md`. Edits are saved at once.
@MainActor @Observable
public final class ArrangeState {
    let model: AppModel
    let project: () -> String?
    public private(set) var story = Story()
    /// True when the file on disk was written by a newer build. It is shown, never rewritten.
    public private(set) var readOnly = false
    private var loadedFor: String?

    /// What the last edit changed, for the list to draw (owner, 2026-12-12: the builder felt rough). `rows` are the rows that arrived or were
    /// moved, lit for a moment. `scrollTo` is the row to bring into view, and is nil for an edit that sends a row out of the story, because
    /// the person did not ask to be taken to the bottom of the list. `serial` changes on every edit, so the same row landing twice lights twice.
    public struct Landing: Equatable, Sendable {
        public let serial: Int
        public let rows: Set<StoryRowID>
        public let scrollTo: StoryRowID?
        /// True when coming back from an item's page: the row is put in the middle of the list, with no slide, because the list was just
        /// rebuilt at the top. An edit that lands a row scrolls only as far as needed.
        public let centered: Bool
    }
    public private(set) var landing: Landing?
    private var landingSerial = 0
    /// The list calls this when it leaves the screen, so coming back never lights a row from the last visit.
    public func clearLanding() { landing = nil }

    /// The item whose page was open when it closed. Back returns to its row (owner, 2026-12-12: click an item to preview and edit it).
    private var opened: Int?
    func opening(_ id: Int) { opened = id }
    /// Called when the list comes back on screen. If an item's page was open, lights its row and puts it in the middle of the list. It is used
    /// once. It does nothing when the item has since left this project or been deleted.
    public func showReturn() {
        guard let id = opened else { return }
        opened = nil
        guard byID[id] != nil else { return }
        landingSerial += 1
        landing = Landing(serial: landingSerial, rows: [.item(id)], scrollTo: .item(id), centered: true)
    }

    init(model: AppModel, project: @escaping () -> String?) { self.model = model; self.project = project }
    private var store: StoryStore { StoryStore(root: model.vault.root) }

    public func load() {
        landing = nil                       // coming back to the list must not light a row from the last visit
        guard let p = project() else { story = Story(); loadedFor = nil; readOnly = false; return }
        loadedFor = p
        readOnly = store.isNewer(project: p)
        story = store.load(project: p) ?? Story()
    }

    private var projectItems: [Item] { project().map { p in model.items.filter { $0.project == p } } ?? [] }
    private var byID: [Int: Item] { Dictionary(uniqueKeysWithValues: projectItems.map { ($0.id, $0) }) }

    /// What is shown: the story without the items that were deleted (the file keeps their numbers until it is next edited).
    public var shown: Story { story.present(Set(projectItems.map(\.id))) }
    public var notPlaced: [Item] { story.notPlaced(projectItems) }
    public func item(_ id: Int) -> Item? { byID[id] }
    public var isEmpty: Bool { shown.entries.isEmpty }

    /// Every edit starts from `shown`, the list the person is looking at, never from the raw story. The raw story still holds the numbers of
    /// deleted items (so Undo can put one back), and a position the view passes counts only what it draws. Starting from the raw story put
    /// a drop, Move up and Remove section on the wrong row after any delete. The stale numbers leave the file with the first edit.
    ///
    /// `lands` names the row that should light up besides the ones that are new, such as the row that was moved. `scrolls` is false for an
    /// edit that sends a row out of the story.
    @discardableResult
    private func commit(_ change: (inout Story) -> Void, lands: (Story) -> StoryRowID? = { _ in nil }, scrolls: Bool = true) -> Bool {
        guard !readOnly, let p = project(), loadedFor == p else { return false }
        var s = shown; let was = s.rowIDs; change(&s)
        s = s.present(Set(projectItems.map(\.id)))
        do { try store.save(s, project: p) } catch { model.tellLibrary(Words.saveFailed); return false }
        story = s
        land(from: was, to: s, extra: lands(s), scrolls: scrolls)
        return true
    }

    /// Rows that were not there before are new, and they light up. Several can arrive at once (Add theme), and the first one is scrolled to.
    private func land(from was: [StoryRowID], to s: Story, extra: StoryRowID?, scrolls: Bool) {
        let now = s.rowIDs, before = Set(was)
        let fresh = now.filter { !before.contains($0) }
        var rows = Set(fresh)
        if let extra { rows.insert(extra) }
        let target = fresh.first ?? extra.flatMap { now.contains($0) ? $0 : nil }
        landingSerial += 1
        landing = rows.isEmpty ? nil : Landing(serial: landingSerial, rows: rows, scrollTo: scrolls ? target : nil, centered: false)
    }

    /// The identity of the row at a place in `s`, for an edit that knows where it put something.
    private static func rowID(_ s: Story, at i: Int?) -> StoryRowID? {
        guard let i else { return nil }
        let ids = s.rowIDs
        return ids.indices.contains(i) ? ids[i] : nil
    }

    public func place(_ id: Int, at index: Int? = nil) { commit({ $0.place(id, at: index) }, lands: { _ in .item(id) }) }
    public func remove(_ id: Int) {
        let row = shown.entries.firstIndex(of: .item(id))
        // The row lights up under "Not placed", where it went. The view does not scroll there.
        guard commit({ $0.remove(id) }, lands: { _ in .item(id) }, scrolls: false), let row else { return }
        remember(.item(id: id, row: row))
    }
    public func move(_ e: StoryEntry, by n: Int) {
        if case .item(let id) = e { commit({ $0.move(e, by: n) }, lands: { _ in .item(id) }) } else { commit { $0.move(e, by: n) } }
    }
    /// Move up and Move down on a row. By the row's place in what is shown, not by what it says, so the last of two equal headings moves itself.
    /// A heading takes its items with it (UX review, 2026-12-09). An item moves one row.
    public func moveRow(at row: Int, by n: Int) {
        guard shown.entries.indices.contains(row) else { return }
        if case .section(let name) = shown.entries[row], case .section(_, let k) = shown.rowIDs[row] {
            commit({ $0.moveGroup(at: row, by: n) }, lands: { _ in .section(name, k) }); return
        }
        reorder(from: row, to: min(max(0, row + n), shown.entries.count - 1))
    }
    /// The heading's own X. Its items stay, now under the heading above (or loose at the top). Undo for 6 seconds, in the Library's one bar.
    public func removeHeading(at row: Int) {
        let before = shown, name: String
        guard before.entries.indices.contains(row), case .section(let t) = before.entries[row] else { return }
        name = t
        guard commit({ $0.removeHeadingKeepingItems(at: row) }) else { return }
        remember(.heading(name: name, before: before))
    }
    @discardableResult public func renameHeading(at row: Int, to raw: String) -> Bool {
        guard Story.cleanSection(raw) != nil, shown.entries.indices.contains(row) else { return false }
        return commit { $0.renameSection(at: row, to: raw) }
    }
    /// The plus on a Not placed row, and Add under a heading: the item goes to the END of that section.
    public func place(_ id: Int, underHeadingAt row: Int) { commit({ $0.place(id, underHeadingAt: row) }, lands: { _ in .item(id) }) }
    /// The heading each Not placed row can be added under, in story order, for the plus's menu. Empty when the story has no headings.
    public var headings: [(row: Int, name: String)] {
        shown.entries.enumerated().compactMap { i, e in if case .section(let t) = e { (i, t) } else { nil } }
    }

    // MARK: Undo for taking something out of the story
    public enum Removed: Equatable {
        case item(id: Int, row: Int)
        case heading(name: String, before: Story)
    }
    /// What Undo would put back. It lasts 6 seconds, like Delete, and is shown in the Library's one Undo bar (PRD 5.17).
    public private(set) var removed: Removed?
    private func remember(_ r: Removed) {
        removed = r
        model.scheduler.after(6, "undo-story") { [weak self] in self?.removed = nil }
    }
    /// The Undo bar's text: "Removed #106." or "Removed Process." Words are fixed, the number and the name are data.
    public var removedText: String? {
        switch removed {
        case .item(let id, _)?: Words.Library.removedNumber(id)
        case .heading(let name, _)?: Words.Library.removedName(name)
        case nil: nil
        }
    }
    @discardableResult public func undoRemoved() -> Bool {
        guard let r = removed else { return false }
        let ok: Bool
        switch r {
        case .item(let id, let row): ok = commit({ $0.place(id, at: row) }, lands: { _ in .item(id) })
        case .heading(_, let before): ok = commit { $0 = before }
        }
        if ok { removed = nil; model.scheduler.cancel("undo-story") }
        return ok
    }
    @discardableResult public func addSection(_ raw: String) -> Bool { Story.cleanSection(raw) != nil && commit { $0.addSection(raw) } }
    public func removeSection(at i: Int) { commit { $0.removeSection(at: i) } }
    public func addTheme(_ t: LibraryTheme) {
        let ids = Set(t.items)
        commit { $0.add(theme: t.name, items: projectItems.filter { ids.contains($0.id) }) }
    }
    /// Moves the entry at `from` so it lands at `to` in the shown story (a drag within the story, or from "Not placed" up).
    public func reorder(from: Int, to: Int) {
        guard shown.entries.indices.contains(from) else { return }
        var landed: Int?
        commit({ s in
            let e = s.entries.remove(at: from)
            let i = min(max(0, to), s.entries.count)
            s.entries.insert(e, at: i)
            landed = i
        }, lands: { Self.rowID($0, at: landed) })
    }

    /// What a drop does (PRD 5.13 point 3). `payload` is what the drag carried, `target` is where it landed. Returns false when nothing
    /// happened, so the list does not claim a drop it ignored.
    ///
    /// - An item dropped on a story row goes above that row, or below it when it landed on the lower half. The lower half of the LAST row is
    ///   the only way to put an item at the end of the story by dragging. Without it the end can be reached only by the Add button.
    /// - An item dropped on the empty story, or from "Not placed" onto the story, is placed. An item already in the story is moved.
    /// - Anything dropped on the divider or "Not placed" leaves the story. A heading cannot leave: it is ignored there.
    /// - A heading dropped on a row moves to that row.
    @discardableResult
    func drop(_ payload: String, on target: ArrangeTarget) -> Bool {
        guard !readOnly, let drag = ArrangeDrag.parse(payload) else { return false }
        let count = shown.entries.count
        switch (drag, target) {
        case (.item(let id), .notPlaced):
            guard inStory(id) else { return false }
            remove(id); return true
        case (.item(let id), .emptyStory):
            guard byID[id] != nil else { return false }
            place(id, at: 0); return true
        case (.item(let id), .storyRow(let row, let after)):
            guard byID[id] != nil, (0..<count).contains(row) else { return false }
            let at = row + (after ? 1 : 0)
            // `place` removes the item first. When it sits above the target, that shifts the target up by one.
            let fromAbove = shown.entries.firstIndex(of: .item(id)).map { $0 < at } ?? false
            place(id, at: fromAbove ? at - 1 : at); return true
        case (.section(let from), .storyRow(let row, let after)):
            guard shown.entries.indices.contains(from), (0..<count).contains(row), let own = shown.group(at: from) else { return false }
            // A heading takes its items with it, so it lands on a boundary between groups. The boundary is the start of the heading the
            // target row sits under (dropped on the top half), or the end of that heading's group (dropped on the lower half). Dropped on a
            // row above the first heading, the boundary is the top of the story or the first heading.
            let target = shown.headingRow(ofItemAt: row)
            let boundary: Int
            if let h = target, let g = shown.group(at: h) { boundary = after ? g.upperBound : g.lowerBound }
            else { boundary = after ? (shown.entries.indices.first { if case .section = shown.entries[$0] { true } else { false } } ?? count) : 0 }
            if (own.lowerBound...own.upperBound).contains(boundary) { return true }       // dropped where it already is: a drop, but no change
            var landed: Int?
            commit({ s in
                let moved = Array(s.entries[own]); s.entries.removeSubrange(own)
                let at = boundary > own.lowerBound ? boundary - own.count : boundary
                let i = min(max(0, at), s.entries.count)
                s.entries.insert(contentsOf: moved, at: i)
                landed = i                                   // the heading is the first of the group
            }, lands: { Self.rowID($0, at: landed) })
            return true
        case (.section, _):
            return false
        }
    }

    public func inStory(_ id: Int) -> Bool { shown.contains(id) }
    /// The name of the heading an item sits under, or nil when it is above the first heading or not in the story.
    public func headingOf(_ id: Int) -> String? {
        guard let row = shown.entries.firstIndex(of: .item(id)), let h = shown.headingRow(ofItemAt: row), case .section(let t) = shown.entries[h] else { return nil }
        return t
    }
    public func outline() -> String { shown.outline(byID) }
    public func copyOutline() {
        guard !isEmpty else { return }
        model.clipboard.write(outline()); model.show(.confirm(Words.copied))
    }
}
