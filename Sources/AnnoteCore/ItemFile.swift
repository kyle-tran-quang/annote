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
    public static func version(of i: Item) -> Int { i.edited != nil ? editedVersion : (i.starred ? starredVersion : version) }

    private static func js(_ s: String) -> String {
        let d = try! JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: d, as: UTF8.self)
    }
    private static func stamp(_ d: Date) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f.string(from: d)
    }

    public static func encode(_ i: Item) -> String {
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let props = String(decoding: try! enc.encode(i.props), as: UTF8.self)
        var lines = ["---", "version: \(version(of: i))", "id: \(i.id)", "kind: \(js(i.kind.rawValue))",
                     "title: \(js(i.title))", "created: \(js(stamp(i.created)))", "note: \(js(i.note))", "props: \(props)"]
        if let img = i.image { lines.append("image: \(js(img))") }
        if let e = i.edited { lines.append("edited: \(js(e))") }
        if i.starred { lines.append("starred: true") }
        lines += ["---", ""]
        return lines.joined(separator: "\n")
    }

    public static func decode(_ text: String, project: String, fileName: String) -> Item? {
        let lines = text.components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return nil }
        var f: [String: Any] = [:]
        for line in lines[1..<end] {
            guard let c = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<c])
            let val = line[line.index(after: c)...].trimmingCharacters(in: .whitespaces)
            if let d = val.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed]) { f[key] = o }
        }
        guard let v = f["version"] as? Int, v <= newest,          // a newer file is skipped, never half read
              let id = f["id"] as? Int, let kindRaw = f["kind"] as? String, let kind = Kind(rawValue: kindRaw),
              let createdRaw = f["created"] as? String, let created = ISO8601DateFormatter().date(from: createdRaw)
        else { return nil }
        var props = Props()
        if let po = f["props"], let d = try? JSONSerialization.data(withJSONObject: po),
           let p = try? JSONDecoder().decode(Props.self, from: d) { props = p }
        // A version 1 file reads as not starred, even if a stray `starred` key is in it (PRD 7).
        let starred = v >= ItemFile.starredVersion && (f["starred"] as? Bool) == true
        // Likewise `edited` is read only from a version 3 file, and only if it is the shape this build writes, so a hand edit cannot point outside the project.
        let edited = v >= ItemFile.editedVersion ? (f["edited"] as? String).flatMap { Vault.isEditPath($0) ? $0 : nil } : nil
        return Item(id: id, kind: kind, title: f["title"] as? String ?? "", created: created, note: f["note"] as? String ?? "",
                    props: props, image: f["image"] as? String, project: project, fileName: fileName, starred: starred, edited: edited)
    }
}
