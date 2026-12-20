import CAnnoteCore
import Foundation

/// The Copy comment (PRD 6). Built by template from where an item lives and what it is. No model.
/// The same item always gives the same text.
public enum Comment {
    public static let noteMax = 280, quoteMax = 140, fieldMax = 60, fileMax = 40, filesMax = 4
    public static let frameLine = "Read this frame with the Figma MCP."
    /// PRD 6 says the 560 character cap is wrong for Frame now (it adds a fixed line) and asks for a new one.
    /// 640 is measured from the worst case in AnnoteChecks, not guessed.
    public static let worstCaseMax = 640

    public static func oneLine(_ s: String, _ n: Int) -> String {
        s.withCString { RustBridge.takeStringOrEmpty(annote_comment_one_line($0, max(0, n))) }
    }

    /// "Copy image and note" (PRD 5.17): the note line of a Note comment, `#112 Note: {note}`, cut at 280. nil when there is no note.
    /// A Frame's link is not in it. Use Copy for the link.
    public static func imageNote(_ i: Item) -> String? {
        let itemJson = FFIJSON.encode(ItemDTO(i))
        return itemJson.withCString { RustBridge.takeString(annote_comment_image_note($0)) }
    }

    /// `vault` is the Annote folder. The image line is an absolute path, so a coding agent can open it.
    public static func make(_ i: Item, vault: URL) -> String {
        let itemJson = FFIJSON.encode(ItemDTO(i))
        return itemJson.withCString { ij in
            vault.path.withCString { vp in
                RustBridge.takeStringOrEmpty(annote_comment_make(ij, vp))
            }
        }
    }
}
