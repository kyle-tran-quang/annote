import CAnnoteCore
import Foundation

/// Arrange (PRD 5.13): one ordered list of section lines and item numbers. The order is the output. No body text and no formatting.
public enum StoryEntry: Equatable, Sendable {
    case section(String)
    case item(Int)
}

struct StoryEntryDTO: Codable {
    var section: String?
    var item: Int?

    init(_ e: StoryEntry) {
        switch e {
        case .section(let s): section = s
        case .item(let n): item = n
        }
    }

    func toEntry() -> StoryEntry? {
        if let section { return .section(section) }
        if let item { return .item(item) }
        return nil
    }
}

struct StoryDTO: Codable {
    var title: String
    var entries: [StoryEntryDTO]

    init(_ s: Story) {
        title = s.title
        entries = s.entries.map(StoryEntryDTO.init)
    }

    func toStory() -> Story {
        Story(title: title, entries: entries.compactMap { $0.toEntry() })
    }
}

public struct Story: Equatable, Sendable {
    public var title: String
    public var entries: [StoryEntry]
    public init(title: String = "Story", entries: [StoryEntry] = []) { self.title = title; self.entries = entries }

    /// The longest section line (assumed). A section is a heading of one line, not a paragraph.
    public static let sectionMax = 60

    public var itemIDs: [Int] {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let out = sJson.withCString { RustBridge.takeStringOrEmpty(annote_story_item_ids_json($0)) }
        return FFIJSON.decode([Int].self, from: out) ?? []
    }

    public func contains(_ id: Int) -> Bool {
        let sJson = FFIJSON.encode(StoryDTO(self))
        return sJson.withCString { annote_story_contains($0, Int64(id)) }
    }

    /// Cleans one section line: one line, cut at `sectionMax`. nil when nothing is left.
    public static func cleanSection(_ raw: String) -> String? {
        raw.withCString { RustBridge.takeString(annote_story_clean_section($0)) }
    }

    // MARK: edits. An item is in the story once.

    /// Puts an item in the story at `index` (the end by default). Moves it if it is already there.
    public mutating func place(_ id: Int, at index: Int? = nil) {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let out = sJson.withCString {
            RustBridge.takeStringOrEmpty(annote_story_place($0, Int64(id), index != nil, Int64(index ?? 0)))
        }
        if let dto = FFIJSON.decode(StoryDTO.self, from: out) { self = dto.toStory() }
    }

    public mutating func remove(_ id: Int) {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let out = sJson.withCString { RustBridge.takeStringOrEmpty(annote_story_remove($0, Int64(id))) }
        if let dto = FFIJSON.decode(StoryDTO.self, from: out) { self = dto.toStory() }
    }

    /// +1 moves one place later, -1 one place earlier. A section moves like an item. Stops at both ends.
    public mutating func move(_ entry: StoryEntry, by steps: Int) {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let eJson = FFIJSON.encode(StoryEntryDTO(entry))
        let out = sJson.withCString { sC in
            eJson.withCString { eC in
                RustBridge.takeStringOrEmpty(annote_story_move(sC, eC, Int64(steps)))
            }
        }
        if let dto = FFIJSON.decode(StoryDTO.self, from: out) { self = dto.toStory() }
    }

    @discardableResult
    public mutating func addSection(_ raw: String, at index: Int? = nil) -> Bool {
        let sJson = FFIJSON.encode(StoryDTO(self))
        var outStory = AnnoteStr(ptr: nil)
        let ok = sJson.withCString { sC in
            raw.withCString { rC in
                annote_story_add_section(sC, rC, index != nil, Int64(index ?? 0), &outStory)
            }
        }
        let out = RustBridge.takeStringOrEmpty(outStory)
        if ok, let dto = FFIJSON.decode(StoryDTO.self, from: out) { self = dto.toStory() }
        return ok
    }

    public mutating func removeSection(at index: Int) {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let out = sJson.withCString { RustBridge.takeStringOrEmpty(annote_story_remove_section($0, Int64(index))) }
        if let dto = FFIJSON.decode(StoryDTO.self, from: out) { self = dto.toStory() }
    }

    // MARK: headings own their items

    /// The rows a heading owns: its own row, then the rows up to the next heading. nil when `row` is not a heading.
    public func group(at row: Int) -> Range<Int>? {
        let sJson = FFIJSON.encode(StoryDTO(self))
        var start: Int64 = 0, end: Int64 = 0
        let ok = sJson.withCString { annote_story_group($0, Int64(row), &start, &end) }
        return ok ? Int(start)..<Int(end) : nil
    }

    /// Move a heading and its items one heading earlier or later.
    @discardableResult
    public mutating func moveGroup(at row: Int, by steps: Int) -> Int {
        let sJson = FFIJSON.encode(StoryDTO(self))
        var outStory = AnnoteStr(ptr: nil)
        let res = sJson.withCString { annote_story_move_group($0, Int64(row), Int64(steps), &outStory) }
        let out = RustBridge.takeStringOrEmpty(outStory)
        if let dto = FFIJSON.decode(StoryDTO.self, from: out) { self = dto.toStory() }
        return Int(res)
    }

    /// Take a heading out and keep its items. They join the section above, or stand loose at the top when it was the first heading.
    public mutating func removeHeadingKeepingItems(at row: Int) {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let out = sJson.withCString { RustBridge.takeStringOrEmpty(annote_story_remove_heading_keeping_items($0, Int64(row))) }
        if let dto = FFIJSON.decode(StoryDTO.self, from: out) { self = dto.toStory() }
    }

    /// Rename the heading on `row`. False when it is not a heading or the new text is empty (then nothing changes).
    @discardableResult
    public mutating func renameSection(at row: Int, to raw: String) -> Bool {
        let sJson = FFIJSON.encode(StoryDTO(self))
        var outStory = AnnoteStr(ptr: nil)
        let ok = sJson.withCString { sC in
            raw.withCString { rC in
                annote_story_rename_section(sC, Int64(row), rC, &outStory)
            }
        }
        let out = RustBridge.takeStringOrEmpty(outStory)
        if ok, let dto = FFIJSON.decode(StoryDTO.self, from: out) { self = dto.toStory() }
        return ok
    }

    /// Put an item at the END of the heading on `row`: just before the next heading, or at the end of the story for the last heading.
    /// Moves it if it is already in the story.
    public mutating func place(_ id: Int, underHeadingAt row: Int) {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let out = sJson.withCString { RustBridge.takeStringOrEmpty(annote_story_place_under_heading($0, Int64(id), Int64(row))) }
        if let dto = FFIJSON.decode(StoryDTO.self, from: out) { self = dto.toStory() }
    }

    /// The heading an item sits under, as its row. nil when it is above the first heading or not in the story.
    public func headingRow(ofItemAt row: Int) -> Int? {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let r = sJson.withCString { annote_story_heading_row($0, Int64(row)) }
        return r >= 0 ? Int(r) : nil
    }

    /// "Add theme": puts a theme's items under a section named for it, in date order. Items already in the story stay where they are.
    public mutating func add(theme name: String, items: [Item]) {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let iJson = FFIJSON.encode(items.map(ItemDTO.init))
        let out = sJson.withCString { sC in
            name.withCString { nC in
                iJson.withCString { iC in
                    RustBridge.takeStringOrEmpty(annote_story_add_theme(sC, nC, iC))
                }
            }
        }
        if let dto = FFIJSON.decode(StoryDTO.self, from: out) { self = dto.toStory() }
    }

    /// Items of the project that are not in the story, newest first (PRD 5.13 point 2).
    public func notPlaced(_ all: [Item]) -> [Item] {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let iJson = FFIJSON.encode(all.map(ItemDTO.init))
        let out = sJson.withCString { sC in
            iJson.withCString { iC in
                RustBridge.takeStringOrEmpty(annote_story_not_placed_json(sC, iC))
            }
        }
        return (FFIJSON.decode([ItemDTO].self, from: out) ?? []).map { $0.toItem() }
    }

    /// Numbers of items that were deleted drop out when the story is read (PRD 5.17). The file keeps them until it is next edited,
    /// so Undo inside 6 seconds puts the item back in place.
    public func present(_ existing: Set<Int>) -> Story {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let arr = existing.map { Int64($0) }
        let out = sJson.withCString { sC in
            arr.withUnsafeBufferPointer { buf in
                RustBridge.takeStringOrEmpty(annote_story_present(sC, buf.baseAddress, buf.count))
            }
        }
        return FFIJSON.decode(StoryDTO.self, from: out)?.toStory() ?? self
    }

    // MARK: outputs

    /// "Copy outline": each section line, then one line per item with its number, title and note. Notes are cut at 280, as in Copy.
    public func outline(_ items: [Int: Item]) -> String {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let iJson = FFIJSON.encode(items.values.map(ItemDTO.init))
        return sJson.withCString { sC in
            iJson.withCString { iC in
                RustBridge.takeStringOrEmpty(annote_story_outline(sC, iC))
            }
        }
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
        let rel = project.withCString { pC in
            slug.withCString { sC in
                RustBridge.takeStringOrEmpty(annote_story_relative_path(pC, sC))
            }
        }
        return root.appendingPathComponent(rel)
    }

    public func encode(_ s: Story) -> String {
        let sJson = FFIJSON.encode(StoryDTO(s))
        return sJson.withCString { RustBridge.takeStringOrEmpty(annote_story_encode($0)) }
    }

    /// A missing or unreadable file is "no story". A newer version is not read and never rewritten (`readable` says so).
    /// A bad line is skipped. A repeated item is kept once. Numbers whose item is gone are NOT dropped here (see `Story.present`).
    public func load(project: String, slug: String = StoryStore.slug) -> Story? {
        guard let text = try? String(contentsOf: url(project, slug: slug), encoding: .utf8) else { return nil }
        guard let out = text.withCString({ RustBridge.takeString(annote_story_decode($0)) }) else { return nil }
        return FFIJSON.decode(StoryDTO.self, from: out)?.toStory()
    }

    /// True when a file is there with a version this build does not know. It is left alone.
    public func isNewer(project: String, slug: String = StoryStore.slug) -> Bool {
        guard let text = try? String(contentsOf: url(project, slug: slug), encoding: .utf8) else { return false }
        return text.withCString { annote_story_is_newer($0) }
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
