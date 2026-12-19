import Foundation
import ImageIO
import Vision
import AnnoteCore

/// Reads the words in a saved screenshot, on this Mac, with the system's own text reader (PRD 5.12). It gives Ask what a plain text model
/// cannot see: the names, dates and labels on screen. No model is downloaded, no network is used, and the picture is never sent anywhere.
///
/// The words are kept in memory for the session and never written to disk, so the item files and the vault are unchanged. They can always
/// be read again from the picture, which stays the source of truth.
///
/// MEASURED 2026-12-17 on this Mac (macOS 27.3, M4 Max), one 2168 by 1516 design screenshot: every large label came out right (project name,
/// dates, titles, tabs) in 0.2 to 0.3 s. The tiny text inside thumbnails came out garbled. A read took 25 to 28 s three times and 0.2 to 0.3 s
/// every other time (cause not found: a new image shape, content, path, language correction and a busy GPU were all ruled out), so a
/// read is never waited for past `limit`. Against it, Qwen3-VL 4B and 8B got the same screens' numbers wrong (PRD 5.12), so no model is used.
/// UNVERIFIED: other languages, a Mac that is not Apple silicon, and a screenshot of dense text.
@MainActor public final class PictureReader {
    /// The words read for each item, by item number. Only what was finished in time.
    public private(set) var text: [Int: String] = [:]
    /// Items already read, or that have nothing to read, so one is never read twice in a session.
    private var done: Set<Int> = []
    /// Items that have a picture to read, asked for or finished: what a progress count is out of. An item with no picture file is never here.
    private var known: Set<Int> = []
    private var queue: [(id: Int, url: URL)] = []
    private var queued: Set<Int> = []
    /// Changes when the session closes, so a read that finishes afterwards can tell it belongs to a session that is gone.
    private var epoch = 0

    /// Reads one picture's file. Injected so a check can answer without a real picture or a real reader.
    public var read: @Sendable (URL) async -> String? = PictureReader.systemRead

    /// A run of the checks must never read this Mac's pictures with the real reader (the same rule as the model sources and QuietWindows):
    /// it starts with nothing to read, and a check swaps in a scripted one. The app itself never sets `QuietWindows.on`.
    public init() { if QuietWindows.on { read = { _ in nil } } }

    /// The most pictures one request reads. More than the background's `Ask.pictureMax`, because a request names its items (a day, a few
    /// picks) and wants all of them read, and 40 at four a time is about three seconds once the reader is warm.
    public static let requestMax = 40

    /// Starts reading the pictures of `items` that have not been read, newest first and no more than `Ask.pictureMax`, behind anything a
    /// request asked for first. Returns at once. Safe to call again. `location` says where an item's picture is.
    public func warm(_ items: [Item], location: @escaping (Item) -> URL?) {
        enqueue(Ask.pictureCandidates(items), front: false, location)
    }

    /// The items a request is about, ahead of everything waiting (owner, 2026-12-18). Before this the background read the project's 24 newest
    /// whatever the question named, so a question about an older day waited on pictures it did not need and went out without its own. It joins
    /// the pool that is already running, so nothing is read twice and nothing is started twice.
    /// Returns the item numbers it is reading, for `progress` and `settle`.
    @discardableResult
    public func readFirst(_ items: [Item], location: @escaping (Item) -> URL?) -> [Int] {
        let own = Array(items.filter { $0.image != nil }.sorted { ($0.created, $0.id) > ($1.created, $1.id) }.prefix(Self.requestMax))
        enqueue(own, front: true, location)
        return own.map(\.id)
    }

    private func enqueue(_ items: [Item], front: Bool, _ location: (Item) -> URL?) {
        var added: [(id: Int, url: URL)] = []
        for i in items {
            guard !done.contains(i.id), let url = location(i) else { continue }
            known.insert(i.id)
            if queued.contains(i.id) {
                // Already waiting: a request that wants it now moves it to the front.
                if front, let k = queue.firstIndex(where: { $0.id == i.id }) { added.append(queue.remove(at: k)) }
                continue
            }
            queued.insert(i.id); added.append((i.id, url))
        }
        if front { queue.insert(contentsOf: added, at: 0) } else { queue.append(contentsOf: added) }
        start()
    }

    /// Four readers at most, each taking the next picture until none is waiting and then ending. The pool is topped up whenever work is added, so
    /// a read that is stuck holds one slot and no more: a request made while one is stuck still gets the other three. Before, a single runner
    /// refilled a slot only as a read finished, so after the queue had drained one stuck read left the others empty and a later request read
    /// one picture at a time (found by a review, 2026-12-18).
    private func start() {
        // At most the pool size, and no more than there are pictures waiting. A reader is counted until it ends, so a stuck one holds its slot
        // and the rest are free for new work. A reader that starts after the queue was emptied finds nothing and ends, which costs nothing.
        var pending = queue.count
        while workers.count < Self.poolSize, pending > 0 {
            pending -= 1
            let id = nextWorker; nextWorker += 1
            let mine = epoch, reader = read
            workers[id] = Task { @MainActor [weak self] in
                // The next job is taken on the main actor, so a request that moves an item to the front is seen by the very next one.
                while !Task.isCancelled, let j = self?.take(for: mine) {
                    let words = await reader(j.url)
                    guard let self, self.epoch == mine, !Task.isCancelled else { return }
                    self.finish(j.id, words)
                }
                guard let self, self.epoch == mine else { return }
                self.workers[id] = nil
                // Something was asked for while this one was ending.
                if !self.queue.isEmpty { self.start() }
            }
        }
    }
    /// The most readers at once. The reader is fast once warm, and four keeps the Mac responsive while the first one pays its start-up.
    public static let poolSize = 4
    private var workers: [Int: Task<Void, Never>] = [:]
    private var nextWorker = 0
    /// How many readers are running now. For the checks.
    var activeReaders: Int { workers.count }

    /// The next picture to read, or nil when the session it belongs to has ended or nothing is waiting.
    private func take(for session: Int) -> (id: Int, url: URL)? {
        guard epoch == session, !queue.isEmpty else { return nil }
        return queue.removeFirst()
    }

    private func finish(_ id: Int, _ words: String?) {
        done.insert(id)
        if let w = words, !w.isEmpty { text[id] = w }
    }

    /// Whether this item's picture has been read, whether or not it gave any words. A picture with no text is read and has nothing in `text`,
    /// which is a settled answer, not an unfinished read.
    public func isRead(_ id: Int) -> Bool { done.contains(id) }

    /// How many of these items' pictures are read, out of how many have one. An item with no picture file is in neither number.
    public func progress(for ids: [Int]) -> (read: Int, of: Int) {
        let mine = ids.filter { known.contains($0) }
        return (mine.filter { done.contains($0) }.count, mine.count)
    }

    /// Waits until these items' pictures are read, but never longer than `limit` seconds, and not at all once the caller is cancelled
    /// (Stop). Returns true when the limit ended the wait with some still unread. A question must not hang on a picture: what is not
    /// finished is simply left out of this question, and is there for the next one.
    @discardableResult
    public func settle(ids: [Int], limit: TimeInterval) async -> Bool {
        let wanted = Set(ids).intersection(known)
        // A monotonic clock, as `AskTrace` uses: if the wall clock is set back during the wait, the limit must still end it.
        let began = ProcessInfo.processInfo.systemUptime
        while !wanted.isSubset(of: done) {
            if Task.isCancelled { return false }
            if ProcessInfo.processInfo.systemUptime - began >= limit { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return false
    }

    /// Waits for everything asked for so far. Used by the checks and by nothing that holds a question.
    public func settle(limit: TimeInterval) async { await settle(ids: Array(known), limit: limit) }

    /// The session ends: stop reading and forget the words. Nothing is kept.
    public func close() { epoch += 1; workers.values.forEach { $0.cancel() }; workers = [:]; queue = []; queued = []; known = []; text = [:]; done = [] }

    // MARK: the system reader

    /// VNRecognizeTextRequest, accurate level. Language correction is on: measured the same on every large label and no worse on the rest.
    /// Returns nil when the file is not a picture or the reader fails.
    @Sendable public static func systemRead(_ url: URL) async -> String? {
        await Task.detached(priority: .utility) { () -> String? in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            guard (try? VNImageRequestHandler(cgImage: cg).perform([req])) != nil else { return nil }
            let found = (req.results ?? []).compactMap { $0.topCandidates(1).first }.map { (text: $0.string, confidence: Double($0.confidence)) }
            let words = Ask.pictureText(from: found)
            return words.isEmpty ? nil : words
        }.value
    }
}
