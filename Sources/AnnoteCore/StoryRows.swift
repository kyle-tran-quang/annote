import CAnnoteCore
import Foundation

/// A stable identity for one row of the story, so the Arrange list can slide a row to its new place and not redraw every row in place
/// (owner, 2026-12-12: the builder felt rough). An item is its number. A heading has no number, so it is its words plus how many headings
/// with the same words sit above it, because two headings can read the same.
///
/// A rename changes a heading's identity. The list then fades the old line out and the new one in, which reads as a rename.
public enum StoryRowID: Hashable, Sendable {
    case item(Int)
    case section(String, Int)
}

private struct StoryRowIDDTO: Codable {
    var item: Int?
    var section: String?
    var occurrence: Int?

    func toRowID() -> StoryRowID? {
        if let item { return .item(item) }
        if let section, let occurrence { return .section(section, occurrence) }
        return nil
    }
}

extension Story {
    /// One identity per entry, in the same order as `entries`.
    public var rowIDs: [StoryRowID] {
        let sJson = FFIJSON.encode(StoryDTO(self))
        let out = sJson.withCString { RustBridge.takeStringOrEmpty(annote_story_row_ids_json($0)) }
        return (FFIJSON.decode([StoryRowIDDTO].self, from: out) ?? []).compactMap { $0.toRowID() }
    }
}
