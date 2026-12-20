import CAnnoteCore
import Foundation

/// A Figma link that points at one frame. Read from the clipboard once, in response to the hotkey (PRD 5.4).
/// The clipboard is untrusted: only a single-line https link on figma.com with a node-id is accepted. The rules live in `annote_core::figma_link`.
public struct FigmaLink: Equatable, Sendable {
    public var fileKey: String
    public var fileName: String      // from the link slug. UNVERIFIED how much of the real name the link carries.
    public var nodeID: String        // "1:3". The link writes "1-3".
    public var url: String           // rebuilt, so the same frame always gives the same text

    public static func parse(_ raw: String) -> FigmaLink? {
        guard let json = RustBridge.takeString(annote_figma_link_parse(raw)),
              let o = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let key = o["fileKey"] as? String, let name = o["fileName"] as? String,
              let node = o["nodeID"] as? String, let url = o["url"] as? String else { return nil }
        return FigmaLink(fileKey: key, fileName: name, nodeID: node, url: url)
    }
}
