import AppKit
import Observation
import AnnoteCore

/// Ask (PRD 5.12): a question field in the Library that answers about the project on screen, or all projects.
/// Read-only. It cannot edit, move or delete anything. Runs only in the Library, never when saving.
/// The conversation lasts until the Library closes and is never written to disk. With no model, Ask matches words in titles and notes.
@MainActor @Observable
public final class AskState {
    public struct Turn: Equatable, Identifiable {
        public enum Kind: Equatable { case question, answer, matches, status }
        public let id: Int
        public var kind: Kind
        public var text: String
        /// Item numbers to show as links. Only numbers of items that exist (`Ask.citations`).
        public var cited: [Int] = []
    }

    let model: AppModel
    let scope: () -> (project: String?, items: [Item])
    public private(set) var state: LocalModelState = .notFound
    public private(set) var turns: [Turn] = []
    public private(set) var asking = false
    public var question = ""
    /// The model the user chose in Settings. nil means the first one.
    public private(set) var chosen: String?
    private var nextTurn = 0
    private var task: Task<Void, Never>?
    /// The generation of the last question. A late answer for an older one is dropped.
    private var generation = 0

    @ObservationIgnored public var client = LocalModel(transport: LocalModel.localTransport())
    /// Whether a runtime is on disk. A closure so checks can say yes or no without a disk.
    @ObservationIgnored public var runtimeInstalled: () -> Bool = { LocalModel.installPaths.contains { FileManager.default.fileExists(atPath: $0) } }
    @ObservationIgnored public var openURL: (URL) -> Void = { QuietWindows.open($0) }
    @ObservationIgnored public var launchRuntime: () -> Void = {
        if let u = LocalModel.installPaths.first(where: { $0.hasSuffix(".app") && FileManager.default.fileExists(atPath: $0) }) { QuietWindows.open(URL(fileURLWithPath: u)) }
    }

    static let chosenKey = "askModel"

    init(model: AppModel, scope: @escaping () -> (project: String?, items: [Item])) {
        self.model = model; self.scope = scope
        chosen = model.defaults.string(forKey: Self.chosenKey)
    }

    // MARK: finding the model

    /// Looks at the runtime. Called when the pane opens, from "Check again" and from Settings. Never during a save.
    /// A look that was cancelled (the view that asked went away) says nothing about the runtime, so it changes nothing.
    public func refresh() async { let s = await client.state(installed: runtimeInstalled()); if !Task.isCancelled { state = s } }

    public var models: [LocalModelInfo] { if case .ready(let m) = state { m } else { [] } }
    public var activeModel: LocalModelInfo? { LocalModel.pick(chosen, from: models) }
    public var isReady: Bool { activeModel != nil }

    public func choose(_ name: String) { chosen = name; model.defaults.set(name, forKey: Self.chosenKey) }

    /// What the pane says and does for the five states (PRD 5.12 table).
    public enum Prompt: Equatable { case none, setUp, start, copyCommand, tryAgain }
    public var prompt: Prompt {
        switch state { case .notFound: .setUp; case .notRunning: .start; case .noModel: .copyCommand; case .cannotReach: .tryAgain; case .ready: .none }
    }
    public var stateMessage: String? {
        switch state {
        case .notFound: Words.Library.noLocalModel
        case .notRunning: Words.Library.startToAsk
        case .noModel: Words.Library.noModelInstalled
        case .cannotReach: Words.Library.cannotReachModel
        case .ready: nil
        }
    }
    /// The pane's button. Set up opens the download page, Start opens the app, Copy command puts `ollama pull` on the clipboard.
    /// Annote downloads nothing itself. A model is several GB and the runtime does the network work (PRD 5.12, open #13).
    public func primary() async {
        switch prompt {
        case .setUp: if let u = URL(string: LocalModel.downloadPage) { openURL(u) }
        case .start: launchRuntime(); try? await Task.sleep(nanoseconds: 1_500_000_000); await refresh()
        case .copyCommand: model.clipboard.write(LocalModel.pullCommand())
        case .tryAgain: await refresh()
        case .none: break
        }
    }

    // MARK: asking

    /// Return in the field. Empty text does nothing. Without a model it lists items that match the words.
    public func submit() {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !asking else { return }
        question = ""
        add(.question, q)
        let (project, items) = scope()
        generation += 1; let mine = generation
        guard let m = activeModel else {
            let hits = Ask.wordMatch(items, question: q)
            add(hits.isEmpty ? .status : .matches, hits.isEmpty ? Words.Library.noMatchingItems : Words.Library.wordMatchNote, cited: hits.map(\.id))
            return
        }
        asking = true
        let about = project.map { model.about(of: $0) } ?? ""
        let (used, total) = Ask.pick(items, question: q, about: about)
        let user = Ask.prompt(question: q, about: about, used: used, total: total)
        let existing = Set(model.items.map(\.id))
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let a = try await client.chat(model: m.name, system: Ask.system, user: user)
                guard mine == generation else { return }
                asking = false
                add(.answer, a, cited: Ask.citations(in: a, existing: existing))
                if used.count < total { add(.status, Words.Library.askingModel(used.count, total)) }
            } catch {
                guard mine == generation else { return }
                asking = false
                state = .cannotReach
                add(.status, Words.Library.cannotReachModel)
            }
        }
    }

    /// A question still running when the Library closes is dropped. Nothing is kept.
    /// A project's folder was renamed, so the record of what was already read for it moves to the new name.
    public func close() { task?.cancel(); generation += 1; asking = false; turns = []; question = "" }
    public func waitForAnswer() async { await task?.value }

    private func add(_ kind: Turn.Kind, _ text: String, cited: [Int] = []) {
        turns.append(Turn(id: nextTurn, kind: kind, text: text, cited: cited)); nextTurn += 1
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
