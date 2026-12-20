import CAnnoteCore
import Foundation

/// One item as a markdown file with frontmatter. Every value after the colon is JSON, so strings with
/// quotes, colons, newlines or "---" in them round trip without a YAML parser. The body is unused.
/// Changing this needs a new `version` and a migration (AGENTS.md).
public enum ItemFile {
    /// What an item without a star says. A starred item is version 2 (PRD 7). Unstarring writes it back as version 1.
    public static let version = 1
    public static let starredVersion = 2
    /// An item whose picture was styled in the editor carries `edited` (PRD 5.24, 7). It is version 3 whether or not it is starred. Removing the
    /// edit writes it back as 2 or 1. A build that does not know `edited` skips a version 3 file instead of rewriting it, so it can never drop the key
    /// and leave the styled picture behind with nothing pointing at it.
    public static let editedVersion = 3
    /// The highest version this build reads. A file above it is skipped and never rewritten.
    public static let newest = 3

    public static func version(of i: Item) -> Int {
        let itemJson = FFIJSON.encode(ItemDTO(i))
        return Int(itemJson.withCString { annote_item_file_version($0) })
    }

    public static func encode(_ i: Item) -> String {
        let itemJson = FFIJSON.encode(ItemDTO(i))
        return itemJson.withCString { RustBridge.takeStringOrEmpty(annote_item_file_encode($0)) }
    }

    public static func decode(_ text: String, project: String, fileName: String) -> Item? {
        let json = text.withCString { t in
            project.withCString { p in
                fileName.withCString { fn in
                    RustBridge.takeString(annote_item_file_decode(t, p, fn))
                }
            }
        }
        guard let json, let dto = FFIJSON.decode(ItemDTO.self, from: json) else { return nil }
        return dto.toItem()
    }
}
