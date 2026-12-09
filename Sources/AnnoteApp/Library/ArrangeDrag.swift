import Foundation

/// What a drag in Arrange carries, and what a drop does with it (PRD 5.13). Pure, so a check can reach it. The view only reads the
/// payload and the row it landed on, then calls `ArrangeState.drop`.
///
/// The payload is text, because that is what a native list drag carries. It is Arrange's own: an item dragged out of the timeline
/// (`LibraryItemDrag`, "annote-item:") is a different drag and is refused here.
enum ArrangeDrag: Equatable {
    case item(Int)
    /// A heading, by its row in the list the person sees.
    case section(Int)

    static func itemPayload(_ id: Int) -> String { "arrange-item:\(id)" }
    static func sectionPayload(_ row: Int) -> String { "arrange-section:\(row)" }

    static func parse(_ text: String) -> ArrangeDrag? {
        let parts = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let n = Int(parts[1]), n >= 0 else { return nil }
        switch parts[0] {
        case "arrange-item": return .item(n)
        case "arrange-section": return .section(n)
        default: return nil
        }
    }
}

/// Where a drop landed.
enum ArrangeTarget: Equatable {
    /// On a row of the story, by its position in the list the person sees. `after` is true for the lower half of the row.
    case storyRow(Int, after: Bool)
    /// On the empty story.
    case emptyStory
    /// On the divider, on "Not placed", on a row below it, or on blank space under the list. The item leaves the story.
    case notPlaced
}
