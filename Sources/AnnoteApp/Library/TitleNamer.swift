import Foundation
import Observation
import AnnoteCore

/// Names saved pictures from what is on them (owner, 2026-12-18: "the tile itself can be derived from the content of the image using AI").
/// A button in the Library starts it, never a save and never in the background, because a model's time is a cost the person should choose.
///
/// What it makes is a NAME, kept in memory for the session and thrown away when the Library closes. It is never written to the item file,
/// so `Item.title` and everything that reads it (Copy, Ask, Themes, search, Hand off) stay exactly as they were. It is shown beside the
/// person's note in a quieter style and never as the heading, because the rule that accepts it (`PictureTitle.accept`) catches words the
/// picture does not have and cannot catch a wrong meaning (design study: 2 of 17 accepted titles were wrong by eye).
///
/// MEASURED 2026-12-18 on this Mac: Apple's model 0.31 to 0.56 s a title, Ollama qwen3.5:4b 0.21 s, so a project of 24 is about 5 to 9 s. Two at once
/// on Apple is the useful limit (four tripled each one's wait). UNVERIFIED: the first call after a cold start, and any other project.
@MainActor @Observable
public final class TitleNamer {
    /// The names made so far, by item number. Observed, so a tile redraws when its name arrives.
    public private(set) var names: [Int: String] = [:]
    /// Work in progress: how many are done of how many were started on. nil when idle.
    public private(set) var progress: (done: Int, of: Int)?
    public var isRunning: Bool { progress != nil }

    /// Items that were asked about and got nothing, so a second press does not ask again for the same ones in a session.
    @ObservationIgnored private var asked: Set<Int> = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    @ObservationIgnored let model: AppModel
    @ObservationIgnored let pictures: PictureReader
    @ObservationIgnored let hub: ModelHub
    /// How many may be asked at once. The Apple model's measured limit is two. A program on this Mac takes one at a time.
    @ObservationIgnored var concurrency: (ModelRuntime) -> Int = { $0 == .apple ? 2 : 1 }
    /// Whether a question is running. The two share one model, so a run does not start beside a question: `willAsk` stops a run when a question
    /// starts, and this keeps one from starting while a question is running (found by a review, 2026-12-18: only the first half existed).
    @ObservationIgnored var isAsking: () -> Bool = { false }
    /// How long to wait for the pictures to be read before naming the ones that are. A name never holds the Library up.
    @ObservationIgnored static let pictureWait: TimeInterval = 6

    init(model: AppModel, pictures: PictureReader, hub: ModelHub) { self.model = model; self.pictures = pictures; self.hub = hub }

    /// The name to show for an item, or nil. The person's own title is never replaced: only a template title has one.
    public func name(for item: Item) -> String? {
        ThemeGrouper.isTemplateTitle(item.title) ? names[item.id] : nil
    }

    /// Items among `items` that this could name now: a template title and a picture, not already named or tried.
    public func candidates(in items: [Item]) -> [Item] {
        let pool = items.filter { $0.image != nil && ThemeGrouper.isTemplateTitle($0.title) && names[$0.id] == nil && !asked.contains($0.id) }
        return Array(pool.sorted { ($0.created, $0.id) > ($1.created, $1.id) }.prefix(Ask.pictureMax))
    }
    public func canName(_ items: [Item]) -> Bool { !candidates(in: items).isEmpty && hub.active != nil && hub.activeModel != nil && !isAsking() }

    /// Names these items, newest first. Safe to call while running: it does nothing.
    public func start(_ items: [Item]) {
        guard task == nil, hub.active != nil, hub.activeModel != nil, !isAsking() else { return }
        let todo = candidates(in: items)
        guard !todo.isEmpty else { return }
        generation += 1; let mine = generation
        progress = (0, todo.count)
        let vault = model.vault
        task = Task { [weak self] in
            guard let self else { return }
            guard let (backend, modelName, _) = await hub.backendForAsk() else { finishRun(mine); return }
            // The words on each picture, from the one reader Ask uses: nothing is read twice.
            let ids = pictures.readFirst(todo) { vault.imageURL($0) }
            await pictures.settle(ids: ids, limit: Self.pictureWait)
            guard mine == generation, !Task.isCancelled else { return }
            let limit = max(1, concurrency(backend.runtime))
            // What each item will be asked, decided here on the main actor: an item whose picture gave too few words is not asked at all.
            // `nil` is an item that is not asked now, for a reason that is in `Outcome`. An item whose picture was NOT read in time, or whose model
            // call failed, is not marked as tried: it is offered again, because nothing was learned about it (found by a review, 2026-12-18: on a
            // cold reader every item timed out, was marked tried, and the project menu then said there was nothing left to name).
            let jobs: [(id: Int, evidence: String, window: String?, app: String?)?] = todo.map { item in
                guard let words = pictures.text[item.id], PictureTitle.wantsName(item, pictureWords: words) else { return nil }
                return (item.id, PictureTitle.evidence(for: item, pictureWords: words), item.props.window, item.props.app)
            }
            // Which of the items that are not asked were read at all, decided here on the main actor with the rest.
            let wasRead: Set<Int> = Set(todo.map(\.id).filter { pictures.isRead($0) })
            await withTaskGroup(of: (Int, Outcome).self) { group in
                var next = 0
                func launch() {
                    guard next < jobs.count else { return }
                    let job = jobs[next], item = todo[next]; next += 1
                    let id = item.id
                    guard let job else {
                        // Not asked. Read, but too few words: a settled answer that waiting will not change. Not read: try again later.
                        let outcome: Outcome = wasRead.contains(id) ? .skipped : .unread
                        group.addTask { (id, outcome) }; return
                    }
                    group.addTask {
                        guard let raw = try? await backend.chat(model: modelName, system: PictureTitle.system, user: PictureTitle.user(evidence: job.evidence)) else { return (id, .failed) }
                        return (id, .answered(PictureTitle.accept(raw, evidence: job.evidence, window: job.window, app: job.app)))
                    }
                }
                for _ in 0..<min(limit, jobs.count) { launch() }
                while let (id, outcome) = await group.next() {
                    if mine != generation || Task.isCancelled { group.cancelAll(); break }
                    switch outcome {
                    case .answered(let title): asked.insert(id); if let title { names[id] = title }
                    case .skipped: asked.insert(id)
                    case .unread, .failed: break          // nothing was learned, so it can be asked again
                    }
                    progress = (min(todo.count, (progress?.done ?? 0) + 1), todo.count)
                    launch()
                }
            }
            finishRun(mine)
        }
    }

    /// What came of one item in a run. Only `answered` and `skipped` mean the item was dealt with.
    private enum Outcome: Sendable { case answered(String?), skipped, unread, failed }

    private func finishRun(_ g: Int) { guard g == generation else { return }; progress = nil; task = nil }

    /// Stop, a project change, a question and closing the Library all end it here. Names already made stay, so a stopped run keeps its work.
    public func stop() { generation += 1; task?.cancel(); task = nil; progress = nil }

    /// Takes one name away.
    public func remove(_ id: Int) { names[id] = nil; asked.remove(id) }
    /// Takes every name away and forgets what was tried.
    public func removeAll() { stop(); names = [:]; asked = [] }
    /// The Library closes: nothing is kept.
    public func close() { removeAll() }
    public func waitForRun() async { await task?.value }
}
