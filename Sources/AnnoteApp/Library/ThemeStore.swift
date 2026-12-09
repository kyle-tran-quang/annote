import Foundation

/// A theme is a name and a set of item numbers, made by hand (PRD 5.9, assumed).
/// PRD section 7 says themes have no place in the data format yet. This file is a proposal, not a decision:
/// `~/Annote/<project>/themes.json` as `{"version":1,"themes":[{"name":"...","items":[112,113]}]}`.
public struct LibraryTheme: Equatable, Identifiable, Sendable {
    public var name: String
    public var items: [Int]
    public var id: String { name }
    public init(name: String, items: [Int] = []) { self.name = name; self.items = items }
}

public struct ThemeStore {
    public static let version = 1
    public let root: URL
    private let fm: FileManager
    public init(root: URL, fileManager: FileManager = .default) { self.root = root; fm = fileManager }

    public func url(_ project: String) -> URL { root.appendingPathComponent(project, isDirectory: true).appendingPathComponent("themes.json") }

    /// A missing or unreadable file is "no themes", never a crash. A theme with no name is skipped, a non-number in a list is skipped,
    /// a repeated number is kept once, a repeated name is merged into the first. Numbers whose item is gone (`existing`) are dropped.
    public func load(project: String, existing: Set<Int>) -> [LibraryTheme] {
        guard let d = try? Data(contentsOf: url(project)),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let raw = o["themes"] as? [Any] else { return [] }
        var out: [LibraryTheme] = []
        for entry in raw {
            guard let e = entry as? [String: Any], let n = (e["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { continue }
            let nums = ((e["items"] as? [Any]) ?? []).compactMap { $0 as? Int }.filter { existing.contains($0) }
            if let k = out.firstIndex(where: { $0.name.caseInsensitiveCompare(n) == .orderedSame }) {
                out[k].items = Self.unique(out[k].items + nums)
            } else { out.append(LibraryTheme(name: n, items: Self.unique(nums))) }
        }
        return out
    }

    /// Atomic: a half written file never replaces a good one.
    public func save(_ themes: [LibraryTheme], project: String) throws {
        let obj: [String: Any] = ["version": Self.version, "themes": themes.map { ["name": $0.name, "items": Self.unique($0.items)] as [String: Any] }]
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try fm.createDirectory(at: url(project).deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url(project), options: .atomic)
    }

    static func unique(_ a: [Int]) -> [Int] { var seen = Set<Int>(); return a.filter { seen.insert($0).inserted } }
}
