import Foundation
import AnnoteCore

// Hand off (PRD 5.10). Writes a plain folder and a short prompt. No agent is named anywhere, so any agent that can read files can use them.
// Pure-ish: it takes the items, the vault root, a scope and a FileManager, so AnnoteChecks can run it in a temp directory.

public enum HandoffScope: String, Sendable, CaseIterable { case everything, thisWeek, story }

public struct HandoffResult: Equatable, Sendable {
    public let folder: URL
    public let prompt: String
    public let count: Int
}

public enum HandoffError: Error, Equatable { case nothingToShare, unsafeFolder }

public struct HandoffBuilder {
    /// Same cap as a Copy comment (PRD 5.10).
    public static let promptMax = 560
    public let vaultRoot: URL
    public var now: Date
    public var calendar: Calendar
    private let fm: FileManager

    public init(vaultRoot: URL, now: Date = Date(), calendar: Calendar = .current, fileManager: FileManager = .default) {
        self.vaultRoot = vaultRoot; self.now = now; self.calendar = calendar; fm = fileManager
    }

    /// Items inside the scope. "This week" is the ISO week that holds `now`, like the Summary.
    public func scoped(_ items: [Item], scope: HandoffScope, story: Story? = nil) -> [Item] {
        switch scope {
        case .everything: return items
        case .thisWeek: let w = WeekID(now); return items.filter { WeekID($0.created) == w }
        case .story:
            // Only items in the story, in the story's order (PRD 5.13).
            let by = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
            return (story?.itemIDs ?? []).compactMap { by[$0] }
        }
    }

    /// `all`, `week-49` or `story`.
    public func folderName(_ scope: HandoffScope) -> String {
        switch scope { case .everything: "all"; case .thisWeek: String(format: "week-%02d", WeekID(now).week); case .story: "story" }
    }

    public func folderURL(project: String, scope: HandoffScope) -> URL {
        vaultRoot.appendingPathComponent(project, isDirectory: true).appendingPathComponent("handoff", isDirectory: true)
            .appendingPathComponent(folderName(scope), isDirectory: true)
    }

    // MARK: the prompt

    /// Names the folder and HANDOFF.md, says how many items and which dates, and tells the agent to treat the notes as the reasons.
    /// Under 560 characters. Names no agent and no vendor.
    public func prompt(projectName: String, folder: URL, items: [Item]) -> String {
        let g = LibraryGrouping(now: now, calendar: calendar)
        let dates = items.map(\.created).sorted()
        var when = ""
        if let a = dates.first, let b = dates.last {
            when = g.key(a, by: .day) == g.key(b, by: .day) ? g.shortDate(a) : Words.Library.dateRange(g.shortDate(a), g.shortDate(b))
        }
        let n = Words.Library.itemCount(items.count)
        let path = (folder.path as NSString).abbreviatingWithTildeInPath
        var lines = [
            "Read HANDOFF.md in this folder first.",
            "Folder: \(path)",
            "It is the decision log for \"\(Comment.oneLine(projectName, 40))\": \(n)" + (when.isEmpty ? "." : ", \(when)."),
            "Each item has a number, a note on why, and often an image.",
            "Treat the notes as the reasons. Do not invent a decision that is not written there.",
        ]
        // A very long folder path must never push the prompt over the cap. Drop the optional line first.
        if lines.joined(separator: "\n").count >= Self.promptMax { lines.remove(at: 3) }
        return lines.joined(separator: "\n")
    }

    // MARK: the folder

    /// `<root>/<project>/handoff/<all or week-NN>/` with HANDOFF.md, items/ and images/. Regenerating replaces the folder:
    /// the new one is built beside it and swapped in, so a failure never leaves a half written folder or loses the old one.
    @discardableResult
    public func build(projectID: String, projectName: String, about: String = "", items all: [Item], scope: HandoffScope,
                      story: Story? = nil, comment: ((Item) -> String)? = nil) throws -> HandoffResult {
        let inScope = scoped(all.filter { $0.project == projectID }, scope: scope, story: story)
        // A story keeps the user's order. The other two are by date, newest last.
        let items = scope == .story ? inScope : inScope.sorted { ($0.created, $0.id) < ($1.created, $1.id) }
        guard !items.isEmpty else { throw HandoffError.nothingToShare }
        let dest = folderURL(project: projectID, scope: scope), parent = dest.deletingLastPathComponent()
        // The only thing this ever deletes is a folder it made: .../handoff/all or .../handoff/week-NN.
        guard parent.lastPathComponent == "handoff", dest.lastPathComponent == folderName(scope) else { throw HandoffError.unsafeFolder }
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let make = comment ?? { Comment.make($0, vault: vaultRoot) }

        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let tmp = parent.appendingPathComponent(".building-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tmp.appendingPathComponent("items"), withIntermediateDirectories: true)
            try fm.createDirectory(at: tmp.appendingPathComponent("images"), withIntermediateDirectories: true)

            let g = LibraryGrouping(now: now, calendar: calendar)
            let dated = items.map(\.created).sorted()
            let first = g.shortDate(dated[0]), last = g.shortDate(dated[dated.count - 1])
            // The project's About text (PRD 5.14) follows the heading, exactly as typed with its line breaks. With none, the file is as before.
            let aboutText = about.trimmingCharacters(in: .whitespacesAndNewlines)
            var md = "# \(Comment.oneLine(projectName, 60))\n\n" + (aboutText.isEmpty ? "" : aboutText + "\n\n")
                + "\(Words.Library.itemCount(items.count)), "
                + (first == last ? first : Words.Library.dateRange(first, last)) + (scope == .story ? ". In story order.\n\n" : ". Newest last.\n\n")
            if scope == .story, let story {
                // The log follows the story's order and headings (PRD 5.10). A section is one line. Nothing is written for it but its text.
                var blocks: [String] = []
                for e in story.entries {
                    switch e {
                    case .section(let t): blocks.append("## \(t)")
                    case .item(let n): if let it = byID[n] { blocks.append(make(it)) }
                    }
                }
                md += blocks.joined(separator: "\n\n") + "\n"
            } else {
                md += items.map(make).joined(separator: "\n\n") + "\n"
            }
            try md.write(to: tmp.appendingPathComponent("HANDOFF.md"), atomically: true, encoding: .utf8)

            let projectDir = vaultRoot.appendingPathComponent(projectID, isDirectory: true)
            for it in items {
                let src = projectDir.appendingPathComponent("items").appendingPathComponent(it.fileName)
                // A star is for finding an item again. It never reaches the folder (PRD 5.17): the file is written from the item with
                // the star removed, so no `starred` key and no version 2 leaves the vault. HANDOFF.md never mentions stars either.
                if fm.fileExists(atPath: src.path) {
                    // The styled picture is not copied either (the original is), so the copy must not point at it.
                    var plain = it; plain.starred = false; plain.edited = nil
                    try ItemFile.encode(plain).write(to: tmp.appendingPathComponent("items").appendingPathComponent(it.fileName), atomically: true, encoding: .utf8)
                }
                if let img = it.image {
                    let from = projectDir.appendingPathComponent(img)
                    let ext = from.pathExtension.isEmpty ? "png" : from.pathExtension
                    if fm.fileExists(atPath: from.path) { try fm.copyItem(at: from, to: tmp.appendingPathComponent("images").appendingPathComponent("\(it.id).\(ext)")) }
                }
            }
            if fm.fileExists(atPath: dest.path) { _ = try fm.replaceItemAt(dest, withItemAt: tmp) }   // one swap: the old folder is never gone while the new one is half there
            else { try fm.moveItem(at: tmp, to: dest) }
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
        return HandoffResult(folder: dest, prompt: prompt(projectName: projectName, folder: dest, items: items), count: items.count)
    }
}

// MARK: - Send to

/// An app the user chose with the file picker. The name is only a label. Nothing is guessed from it (PRD 5.10).
public struct HandoffTarget: Equatable, Identifiable, Sendable {
    public var name: String
    public var url: URL
    public var id: String { url.absoluteString }
    public init(name: String, url: URL) { self.name = name; self.url = url }
}

/// The list the user keeps, in UserDefaults "handoffTargets" as `[["name": ..., "url": ...]]`. The chosen one is "handoffTarget" (its url).
/// Nothing ships in the list. With none, Send is off.
public struct HandoffTargets {
    public static let key = "handoffTargets", selectedKey = "handoffTarget"
    private let defaults: UserDefaults
    public init(defaults: UserDefaults) { self.defaults = defaults }

    /// A damaged entry is skipped, never fatal. Only file URLs are kept.
    public func load() -> [HandoffTarget] {
        guard let raw = defaults.array(forKey: Self.key) as? [[String: String]] else { return [] }
        var seen = Set<String>()
        return raw.compactMap { e in
            guard let n = e["name"]?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty,
                  let s = e["url"], let u = URL(string: s), u.isFileURL, seen.insert(u.absoluteString).inserted else { return nil }
            return HandoffTarget(name: n, url: u)
        }
    }
    public func save(_ list: [HandoffTarget]) { defaults.set(list.map { ["name": $0.name, "url": $0.url.absoluteString] }, forKey: Self.key) }

    /// The app's own name, taken from the file the user picked.
    public static func name(for app: URL) -> String { app.deletingPathExtension().lastPathComponent }

    /// false when the same app is already in the list.
    @discardableResult
    public func add(_ app: URL) -> Bool {
        var list = load()
        guard !list.contains(where: { $0.url.standardizedFileURL == app.standardizedFileURL }) else { return false }
        list.append(HandoffTarget(name: Self.name(for: app), url: app)); save(list)
        select(app)
        return true
    }
    public func remove(_ t: HandoffTarget) {
        save(load().filter { $0.id != t.id })
        if selected?.absoluteString == t.id { defaults.removeObject(forKey: Self.selectedKey) }
    }
    /// The chosen app if it is still in the list, otherwise the first one, otherwise none.
    public var selected: URL? {
        let list = load()
        if let s = defaults.string(forKey: Self.selectedKey), let t = list.first(where: { $0.id == s }) { return t.url }
        return list.first?.url
    }
    public func select(_ url: URL) { defaults.set(url.absoluteString, forKey: Self.selectedKey) }
}
