import Foundation

/// Arrange (PRD 5.13): one ordered list of section lines and item numbers. The order is the output. No body text and no formatting.
public enum StoryEntry: Equatable, Sendable {
    case section(String)
    case item(Int)
}

public struct Story: Equatable, Sendable {
    public var title: String
    public var entries: [StoryEntry]
    public init(title: String = "Story", entries: [StoryEntry] = []) { self.title = title; self.entries = entries }

    /// The longest section line (assumed). A section is a heading of one line, not a paragraph.
    public static let sectionMax = 60

    public var itemIDs: [Int] { entries.compactMap { if case .item(let n) = $0 { n } else { nil } } }
    public func contains(_ id: Int) -> Bool { itemIDs.contains(id) }

    /// Cleans one section line: one line, cut at `sectionMax`. nil when nothing is left.
    public static func cleanSection(_ raw: String) -> String? {
        let t = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return t.isEmpty ? nil : String(t.prefix(sectionMax)).trimmingCharacters(in: .whitespaces)
    }

    // MARK: edits. An item is in the story once.

    /// Puts an item in the story at `index` (the end by default). Moves it if it is already there.
    public mutating func place(_ id: Int, at index: Int? = nil) {
        remove(id)
        let i = min(max(0, index ?? entries.count), entries.count)
        entries.insert(.item(id), at: i)
    }
    public mutating func remove(_ id: Int) { entries.removeAll { $0 == .item(id) } }

    /// +1 moves one place later, -1 one place earlier. A section moves like an item. Stops at both ends.
    public mutating func move(_ entry: StoryEntry, by steps: Int) {
        guard let from = entries.firstIndex(of: entry) else { return }
        let to = min(max(0, from + steps), entries.count - 1)
        guard to != from else { return }
        entries.remove(at: from); entries.insert(entry, at: to)
    }

    @discardableResult
    public mutating func addSection(_ raw: String, at index: Int? = nil) -> Bool {
        guard let t = Story.cleanSection(raw) else { return false }
        entries.insert(.section(t), at: min(max(0, index ?? entries.count), entries.count))
        return true
    }
    public mutating func removeSection(at index: Int) {
        guard entries.indices.contains(index), case .section = entries[index] else { return }
        entries.remove(at: index)
    }

    // MARK: headings own their items (UX review 2026-12-09, owner: "continue")
    //
    // The file is one flat list, and a heading owns the rows after it up to the next heading. The earlier code moved a heading as one line,
    // so Move up on "Process" handed the row above it to "Process", and removing it dropped its items into the section above. These work on a
    // heading's whole group. All of them go by ROW, because two headings can have the same words.

    /// The rows a heading owns: its own row, then the rows up to the next heading. nil when `row` is not a heading.
    public func group(at row: Int) -> Range<Int>? {
        guard entries.indices.contains(row), case .section = entries[row] else { return nil }
        var end = row + 1
        while end < entries.count { if case .section = entries[end] { break }; end += 1 }
        return row..<end
    }

    /// Move a heading and its items one heading earlier or later. They land before the previous heading, or after the next heading's group.
    /// Rows above the first heading belong to no heading and do not move with anything. Stops at both ends. Returns where the heading is now.
    @discardableResult
    public mutating func moveGroup(at row: Int, by steps: Int) -> Int {
        guard let g = group(at: row), steps != 0 else { return row }
        let headings = entries.indices.filter { if case .section = entries[$0] { true } else { false } }
        guard let pos = headings.firstIndex(of: row) else { return row }
        let target = min(max(0, pos + steps), headings.count - 1)
        guard target != pos else { return row }
        let moved = Array(entries[g])
        entries.removeSubrange(g)
        // The headings that are left, by row. `target` indexed the old list, and the moved heading is gone from this one, so going up the
        // heading it jumps over keeps its index, and going down the same heading has moved up by one.
        let rest = entries.indices.filter { if case .section = entries[$0] { true } else { false } }
        let insertAt: Int
        if steps < 0 { insertAt = rest[target] }                                   // before the heading it jumps over
        else { let over = rest[target - 1]; insertAt = group(at: over)!.upperBound }   // after the group of the heading it jumps over
        entries.insert(contentsOf: moved, at: insertAt)
        return insertAt
    }

    /// Take a heading out and keep its items. They join the section above, or stand loose at the top when it was the first heading.
    public mutating func removeHeadingKeepingItems(at row: Int) {
        guard entries.indices.contains(row), case .section = entries[row] else { return }
        entries.remove(at: row)
    }

    /// Rename the heading on `row`. False when it is not a heading or the new text is empty (then nothing changes).
    @discardableResult
    public mutating func renameSection(at row: Int, to raw: String) -> Bool {
        guard entries.indices.contains(row), case .section = entries[row], let t = Story.cleanSection(raw) else { return false }
        entries[row] = .section(t); return true
    }

    /// Put an item at the END of the heading on `row`: just before the next heading, or at the end of the story for the last heading.
    /// Moves it if it is already in the story.
    public mutating func place(_ id: Int, underHeadingAt row: Int) {
        guard entries.indices.contains(row), case .section = entries[row] else { return }
        // Removing the item first can shift the heading's row up by one.
        let headingBefore = entries.prefix(row)
        let shift = headingBefore.contains(.item(id)) ? 1 : 0
        remove(id)
        let r = row - shift
        guard let g = group(at: r) else { return }
        entries.insert(.item(id), at: g.upperBound)
    }

    /// The heading an item sits under, as its row. nil when it is above the first heading or not in the story.
    public func headingRow(ofItemAt row: Int) -> Int? {
        guard entries.indices.contains(row) else { return nil }
        var i = row
        while i >= 0 { if case .section = entries[i] { return i }; i -= 1 }
        return nil
    }

    /// "Add theme": puts a theme's items under a section named for it, in date order. Items already in the story stay where they are.
    public mutating func add(theme name: String, items: [Item]) {
        let fresh = items.filter { !contains($0.id) }.sorted { ($0.created, $0.id) < ($1.created, $1.id) }
        guard !fresh.isEmpty else { return }
        if let t = Story.cleanSection(name) { entries.append(.section(t)) }
        entries += fresh.map { .item($0.id) }
    }

    /// Items of the project that are not in the story, newest first (PRD 5.13 point 2).
    public func notPlaced(_ all: [Item]) -> [Item] {
        let inStory = Set(itemIDs)
        return all.filter { !inStory.contains($0.id) }.sorted { ($0.created, $0.id) > ($1.created, $1.id) }
    }

    /// Numbers of items that were deleted drop out when the story is read (PRD 5.17). The file keeps them until it is next edited,
    /// so Undo inside 6 seconds puts the item back in place.
    public func present(_ existing: Set<Int>) -> Story {
        Story(title: title, entries: entries.filter { if case .item(let n) = $0 { existing.contains(n) } else { true } })
    }

    // MARK: outputs

    /// "Copy outline": each section line, then one line per item with its number, title and note. Notes are cut at 280, as in Copy.
    public func outline(_ items: [Int: Item]) -> String {
        var out: [String] = []
        for e in entries {
            switch e {
            case .section(let s): out.append((out.isEmpty ? "" : "\n") + s)
            case .item(let n):
                guard let it = items[n] else { continue }
                let title = it.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? it.kind.rawValue : it.title
                let note = Comment.oneLine(it.note, Comment.noteMax)
                out.append("#\(n) \(Comment.oneLine(title, 80))" + (note.isEmpty ? "" : ": \(note)"))
            }
        }
        return out.joined(separator: "\n")
    }
}

/// `stories/<slug>.md` (PRD 5.13). Frontmatter `version`, `title`, then one entry per line: `# Section` or `#112`.
/// The UI shows one story per project. The file layout allows more later with no migration.
public struct StoryStore {
    public static let version = 1
    public static let slug = "story"
    public let root: URL
    private let fm: FileManager
    public init(root: URL, fileManager: FileManager = .default) { self.root = root; fm = fileManager }

    public func url(_ project: String, slug: String = StoryStore.slug) -> URL {
        root.appendingPathComponent(project, isDirectory: true).appendingPathComponent("stories", isDirectory: true).appendingPathComponent("\(slug).md")
    }

    static func js(_ s: String) -> String {
        let d = try! JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: d, as: UTF8.self)
    }

    public func encode(_ s: Story) -> String {
        var lines = ["---", "version: \(Self.version)", "title: \(Self.js(s.title))", "---"]
        for e in s.entries {
            switch e {
            case .section(let t): lines.append("# \(Self.js(t))")
            case .item(let n): lines.append("#\(n)")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// A missing or unreadable file is "no story". A newer version is not read and never rewritten (`readable` says so).
    /// A bad line is skipped. A repeated item is kept once. Numbers whose item is gone are NOT dropped here (see `Story.present`).
    public func load(project: String, slug: String = StoryStore.slug) -> Story? {
        guard let text = try? String(contentsOf: url(project, slug: slug), encoding: .utf8) else { return nil }
        let lines = text.components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return nil }
        var version = 0, title = "Story"
        for l in lines[1..<end] {
            guard let c = l.firstIndex(of: ":") else { continue }
            let key = String(l[..<c]), val = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)
            guard let d = val.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed]) else { continue }
            if key == "version", let v = o as? Int { version = v }
            if key == "title", let t = o as? String { title = t }
        }
        guard version >= 1, version <= Self.version else { return nil }
        var story = Story(title: title), seen = Set<Int>()
        for l in lines[(end + 1)...] where l.hasPrefix("#") {
            if l.hasPrefix("# ") {
                if let d = String(l.dropFirst(2)).data(using: .utf8), let t = (try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed])) as? String, let c = Story.cleanSection(t) { story.entries.append(.section(c)) }
            } else if let n = Int(l.dropFirst()), seen.insert(n).inserted { story.entries.append(.item(n)) }
        }
        return story
    }

    /// True when a file is there with a version this build does not know. It is left alone.
    public func isNewer(project: String, slug: String = StoryStore.slug) -> Bool {
        guard let text = try? String(contentsOf: url(project, slug: slug), encoding: .utf8) else { return false }
        for l in text.components(separatedBy: "\n").prefix(6) where l.hasPrefix("version:") {
            return (Int(l.dropFirst(8).trimmingCharacters(in: .whitespaces)) ?? 0) > Self.version
        }
        return false
    }

    /// Atomic. Refuses to overwrite a file written by a newer build. An empty story removes the file.
    public func save(_ s: Story, project: String, slug: String = StoryStore.slug) throws {
        if isNewer(project: project, slug: slug) { throw CocoaError(.fileWriteUnknown) }
        let u = url(project, slug: slug)
        if s.entries.isEmpty { try? fm.removeItem(at: u); return }
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encode(s).write(to: u, atomically: true, encoding: .utf8)
    }
}
