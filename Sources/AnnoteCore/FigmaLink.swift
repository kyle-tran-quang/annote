import Foundation

/// A Figma link that points at one frame. Read from the clipboard once, in response to the hotkey (PRD 5.4).
/// The clipboard is untrusted: only a single-line https link on figma.com with a node-id is accepted.
public struct FigmaLink: Equatable, Sendable {
    public var fileKey: String
    public var fileName: String      // from the link slug. UNVERIFIED how much of the real name the link carries.
    public var nodeID: String        // "1:3". The link writes "1-3".
    public var url: String           // rebuilt, so the same frame always gives the same text

    public static func parse(_ raw: String) -> FigmaLink? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count < 2048, t.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let c = URLComponents(string: t), c.scheme == "https", let host = c.host?.lowercased(),
              host == "figma.com" || host == "www.figma.com" else { return nil }
        var parts = c.path.split(separator: "/").map(String.init)
        guard parts.count >= 2, ["design", "file", "proto"].contains(parts[0]) else { return nil }   // not FigJam boards or Make
        var kind = parts.removeFirst()
        if kind == "file" { kind = "design" }
        // /design/:fileKey/branch/:branchKey/:name. The branch key names the frame's file, so it replaces the file key.
        if parts.count >= 3, parts[1] == "branch" { parts.removeSubrange(0...1) }
        guard let key = parts.first, key.range(of: "^[A-Za-z0-9]{10,40}$", options: .regularExpression) != nil else { return nil }
        let slug = parts.count > 1 ? parts[1] : ""
        guard let raw = c.queryItems?.first(where: { $0.name == "node-id" })?.value,
              raw.range(of: "^[0-9]+[-:][0-9]+$", options: .regularExpression) != nil else { return nil }
        let node = raw.replacingOccurrences(of: "-", with: ":")
        let name = (slug.removingPercentEncoding ?? slug).replacingOccurrences(of: "-", with: " ").trimmingCharacters(in: .whitespaces)
        let url = "https://www.figma.com/\(kind)/\(key)\(slug.isEmpty ? "" : "/" + slug)?node-id=\(node.replacingOccurrences(of: ":", with: "-"))"
        return FigmaLink(fileKey: key, fileName: name, nodeID: node, url: url)
    }
}
