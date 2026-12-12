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

extension Story {
    /// One identity per entry, in the same order as `entries`.
    public var rowIDs: [StoryRowID] {
        var seen: [String: Int] = [:]
        var ids: [StoryRowID] = []
        ids.reserveCapacity(entries.count)
        for entry in entries {
            switch entry {
            case .item(let n):
                ids.append(.item(n))
            case .section(let t):
                let k = seen[t, default: 0]
                seen[t] = k + 1
                ids.append(.section(t, k))
            }
        }
        return ids
    }
}
