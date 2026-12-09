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
        let t = s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return t.count > n ? t.prefix(n - 3).trimmingCharacters(in: .whitespaces) + "..." : t
    }
    private static func field(_ s: String) -> String { oneLine(s, fieldMax) }

    /// "Copy image and note" (PRD 5.17): the note line of a Note comment, `#112 Note: {note}`, cut at 280. nil when there is no note.
    /// A Frame's link is not in it. Use Copy for the link.
    public static func imageNote(_ i: Item) -> String? { i.hasNote ? "#\(i.id) Note: \(oneLine(i.note, noteMax))" : nil }

    /// `vault` is the Annote folder. The image line is an absolute path, so a coding agent can open it.
    public static func make(_ i: Item, vault: URL) -> String {
        let n = "#\(i.id)", p = i.props
        let note = oneLine(i.note, noteMax)
        if i.kind == .note { return "\(n) Note: \(note)" }

        var lines: [String]
        switch i.kind {
        case .frame:
            lines = ["\(n) Figma frame" + (p.file.map { " in \(field($0))" } ?? "")]
            if let l = p.link { lines.append("Link: \(l)") }
        case .text:
            lines = ["\(n) Text from \(p.site.map(field) ?? "a web page")"]
            if let q = p.quote { lines.append("Quote: \"\(oneLine(q, quoteMax))\"") }
        case .build:
            lines = ["\(n) Claude session" + (p.repo.map { " in \(field($0))" } ?? "") + (p.branch.map { " on \(field($0))" } ?? "")]
            if let f = p.files, !f.isEmpty {
                let shown = f.prefix(filesMax).map { oneLine($0, fileMax) }.joined(separator: ", ")
                lines.append("Changed: \(shown)" + (f.count > filesMax ? " and \(f.count - filesMax) more" : ""))
            }
        case .image:
            if let d = p.dropped { lines = ["\(n) Image file \"\(field(d))\""] }
            else {
                var h = "\(n) Screenshot of \(p.app.map(field) ?? "an app")"
                if let w = p.window, !w.isEmpty { h += ", window \"\(field(w))\"" }
                if let s = p.size { h += " (\(s))" }
                lines = [h]
            }
        case .note: lines = []
        }
        if i.kind == .frame || i.kind == .image, let img = i.image { lines.append("Image: \(vault.appendingPathComponent(i.project).appendingPathComponent(img).path)") }
        if !note.isEmpty { lines.append("Note: \(note)") }
        if i.kind == .frame { lines.append(frameLine) }
        return lines.joined(separator: "\n")
    }
}
