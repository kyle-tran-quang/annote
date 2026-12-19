import Foundation
import CoreGraphics

// Which items are picked in the Library (owner, 2026-12-18: "multi select ... drag a selection box ... clicking and command/shift clicking
// another note card"). A pick is only a set of items to act on, and the one action today is to ask about them. It is not a save trigger, not a
// filter, and not remembered: it is gone when the Library closes.
//
// Pure, so every rule is checked with no window. The Library supplies the order the items are drawn in and the frames of the tiles on screen.

public struct ItemSelection: Equatable, Sendable {
    public private(set) var ids: Set<Int> = []
    /// Where a Shift range starts: the last item that was picked or put down by hand.
    public private(set) var anchor: Int?

    public init() {}
    public var isEmpty: Bool { ids.isEmpty }
    public var count: Int { ids.count }
    public func contains(_ id: Int) -> Bool { ids.contains(id) }

    /// Cmd-click, and the box on a tile: add the item, or take it away if it was there. It becomes the place a Shift range starts.
    public mutating func toggle(_ id: Int) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        anchor = id
    }

    /// Shift-click: everything from the anchor to this item in the order the items are drawn, added to what is picked. Nothing already picked is
    /// lost. With no anchor, or an anchor that is not on screen now, it is a plain pick of this one.
    public mutating func extend(to id: Int, order: [Int]) {
        guard let a = anchor, let i = order.firstIndex(of: a), let j = order.firstIndex(of: id) else { ids.insert(id); anchor = id; return }
        for k in min(i, j)...max(i, j) { ids.insert(order[k]) }
        // The anchor stays, so a second Shift-click re-ranges from the same place, as in a list.
    }

    /// The box drag: these items and no others, on top of what was picked before the drag began (`base`).
    public mutating func set(_ picked: Set<Int>, keeping base: Set<Int> = []) {
        ids = base.union(picked)
        if anchor == nil || !(ids.contains(anchor!)) { anchor = picked.first ?? base.first }
    }

    public mutating func remove(_ id: Int) { ids.remove(id); if anchor == id { anchor = nil } }
    public mutating func clear() { ids = []; anchor = nil }
    public mutating func selectAll(_ all: [Int]) { ids = Set(all); anchor = all.first }

    /// Items that no longer exist, or are no longer shown, leave the pick (a delete, a move, a search that hides them).
    public mutating func prune(to existing: Set<Int>) {
        ids.formIntersection(existing)
        if let a = anchor, !ids.contains(a), !existing.contains(a) { anchor = nil }
    }

    /// What a menu or a drag acts on for the item it was opened on: every pick when this one is among them, otherwise this one alone. The result
    /// is in the order the items are drawn, so a story told about them goes in the order a person sees.
    public func targets(for id: Int, order: [Int]) -> [Int] {
        guard ids.contains(id), ids.count > 1 else { return [id] }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.sorted { (rank[$0] ?? Int.max, $0) < (rank[$1] ?? Int.max, $1) }
    }

    /// The tiles a box touches. A tile counts when the box overlaps any part of it, as in Finder.
    public static func hits(rect: CGRect, tiles: [Int: CGRect]) -> Set<Int> {
        guard rect.width > 0 || rect.height > 0 else { return [] }
        return Set(tiles.compactMap { id, frame in frame.intersects(rect) ? id : nil })
    }

    /// The box from where a drag began to where it is now, in either direction.
    public static func box(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

/// What a drag of items to the Ask pane carries. A single item keeps the move payload (`annote-item:N`), which a project in the sidebar takes.
/// Several are one `annote-items:1,2,3`, which only the Ask pane takes, so a drop on a project can never move a whole pick by mistake.
public enum ItemsDrag {
    public static let one = "annote-item:", many = "annote-items:"
    public static func payload(_ ids: [Int]) -> String { ids.count == 1 ? one + String(ids[0]) : many + ids.map(String.init).joined(separator: ",") }
    /// The items in a payload of either kind, in the order written. Empty for anything else.
    public static func ids(from text: String) -> [Int] {
        if text.hasPrefix(many) { return text.dropFirst(many.count).split(separator: ",").compactMap { Int($0) } }
        if text.hasPrefix(one), let n = Int(text.dropFirst(one.count)) { return [n] }
        return []
    }
}
