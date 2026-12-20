import CAnnoteCore
import Foundation

/// How items relate, for the lines on the Themes canvas (owner, 2026-12-12: lines that "make sense", and only on hover). Item kind does not
/// say what an item is about, so it is not used. Two items are related when they share what the grouping reads (`ThemeGrouper.texts` and
/// `source`): the same distinctive words, and the same source (a site, file, repo or app).
///
/// Deterministic: the same items and themes give the same lines, in any input order. No model, no network, nothing stored.
public struct ItemRelations: Sendable {
    public static let limit = 4
    public static let minScore = 0.6
    public static let sourceWeight = 0.5
    public static let minShared = 2
    public static let keepFraction = 0.55

    private final class Handle: @unchecked Sendable {
        let ptr: OpaquePointer
        init(ptr: OpaquePointer) { self.ptr = ptr }
        deinit { annote_relations_free(ptr) }
    }

    private let handle: Handle

    public init(items: [Item], themes: [LibraryTheme]) {
        let itemsJson = FFIJSON.encode(items.map(ItemDTO.init))
        let themesJson = FFIJSON.encode(themes.map(LibraryThemeDTO.init))
        let ptr = itemsJson.withCString { iC in
            themesJson.withCString { tC in
                annote_relations_new(iC, tC)
            }
        }!
        self.handle = Handle(ptr: ptr)
    }

    /// What ties two items, strongest first, as the words and the source that `related` counts, each with its weight. For a person judging
    /// the lines (the shots tool prints it). Empty for items that share nothing it counts.
    public func why(_ id: Int, _ other: Int) -> [String] {
        let json = RustBridge.takeStringOrEmpty(annote_relations_why_json(handle.ptr, Int64(id), Int64(other)))
        return FFIJSON.decode([String].self, from: json) ?? []
    }

    /// The items most related to `id`, strongest first. Empty for an item that is not here, or that shares nothing worth a line.
    public func related(to id: Int) -> [Int] {
        let json = RustBridge.takeStringOrEmpty(annote_relations_related_json(handle.ptr, Int64(id)))
        return FFIJSON.decode([Int].self, from: json) ?? []
    }
}
