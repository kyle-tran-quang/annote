import CAnnoteCore
import Foundation

/// A theme: a name and the numbers of the items in it. Made by `ThemeGrouper` from the items themselves (owner, 2026-12-12), never
/// stored. `id` is a stable key for a view, so a redraw keeps the same cluster when its name does not change.
public struct LibraryTheme: Equatable, Identifiable, Sendable {
    public var name: String
    public var items: [Int]
    /// The last group, which holds what fits no theme. Never named by a word of the person's.
    public var isOther = false
    public var id: String {
        name.withCString { RustBridge.takeStringOrEmpty(annote_themes_library_theme_id($0, isOther)) }
    }
    public init(name: String, items: [Int] = [], isOther: Bool = false) { self.name = name; self.items = items; self.isOther = isOther }
}

struct LibraryThemeDTO: Codable {
    var name: String
    var items: [Int]
    var isOther: Bool

    init(_ t: LibraryTheme) {
        name = t.name
        items = t.items
        isOther = t.isOther
    }

    func toTheme() -> LibraryTheme {
        LibraryTheme(name: name, items: items, isOther: isOther)
    }
}

/// Groups a project's items into themes with fixed rules (owner, 2026-12-12: "hardcoded", works with no local model, updates by itself as
/// screenshots are added). The same items always give the same themes, in any input order. No network, no model, no OS language framework,
/// so the result does not vary by machine or macOS version.
public enum ThemeGrouper {
    public static let minGroup = 3
    public static let maxThemes = 12
    public static let ubiquity = 0.6

    public static func group(_ input: [Item]) -> [LibraryTheme] {
        let itemsJson = FFIJSON.encode(input.map(ItemDTO.init))
        let out = itemsJson.withCString { RustBridge.takeStringOrEmpty(annote_themes_group_json($0)) }
        return (FFIJSON.decode([LibraryThemeDTO].self, from: out) ?? []).map { $0.toTheme() }
    }

    /// A number that changes when anything the grouping, or the relations (`ItemRelations`), read about these items changes. A star, a new
    /// date or a picture's file changes none of it. Stable within one run only.
    public static func signature(of items: [Item]) -> Int {
        var h = Hasher()
        for i in items {
            h.combine(i.id); h.combine(i.title); h.combine(i.note)
            let p = i.props
            h.combine(p.quote); h.combine(p.window); h.combine(p.file); h.combine(p.branch); h.combine(p.site); h.combine(p.repo); h.combine(p.app)
        }
        return h.finalize()
    }

    // MARK: reading an item

    /// Annote's own titles ("Screenshot of Safari", "Figma frame") say where an item came from, not what it is about.
    public static func isTemplateTitle(_ t: String) -> Bool {
        t.withCString { annote_themes_is_template_title($0) }
    }

    static func texts(of it: Item) -> [String] {
        let itemJson = FFIJSON.encode(ItemDTO(it))
        let out = itemJson.withCString { RustBridge.takeStringOrEmpty(annote_themes_texts_json($0)) }
        return FFIJSON.decode([String].self, from: out) ?? []
    }

    /// A source worth a theme: a site, a file, a repo or an app. The clipboard is not one.
    static func source(of it: Item) -> String? {
        let itemJson = FFIJSON.encode(ItemDTO(it))
        return itemJson.withCString { RustBridge.takeString(annote_themes_source($0)) }
    }

    // MARK: words

    static func tokens(_ s: String) -> [String] {
        let out = s.withCString { RustBridge.takeStringOrEmpty(annote_themes_tokens_json($0)) }
        return FFIJSON.decode([String].self, from: out) ?? []
    }

    /// A light stem so plural and -ing forms meet.
    public static func stem(_ w: String) -> String {
        w.withCString { RustBridge.takeStringOrEmpty(annote_themes_stem($0)) }
    }
}
