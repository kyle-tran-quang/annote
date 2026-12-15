import Foundation

/// `~/Annote/<project>/` (PRD 7). Plain files are the source of truth. `items` is an index that `reload()` rebuilds from disk.
/// Item numbers are unique across projects and never reused, even after a delete: `vault.json` holds the next number
/// and, if it is missing or behind, the number is rebuilt from the highest id on disk.
public final class Vault {
    /// The save folder (PRD 5.15). It can change while the app runs (`relocate`), so the index is rebuilt after.
    public private(set) var root: URL
    private let fm = FileManager.default
    public private(set) var projects: [Project] = []
    public private(set) var items: [Item] = []

    /// Moves a file or folder to the macOS Trash and says where it went (nil when that is not known). Injectable so checks never touch
    /// the real Trash. A project delete needs the place, so Undo can move the folder back (PRD 5.18).
    public typealias Trasher = (URL) throws -> URL?
    public var trasher: Trasher = {
        var out: NSURL?
        try FileManager.default.trashItem(at: $0, resultingItemURL: &out)
        return out as URL?
    }
    /// For checks: deletes for good and reports no place.
    public static let removing: Trasher = { try FileManager.default.removeItem(at: $0); return nil }
    /// For checks: moves into `folder` under a fresh name, as the Trash would, and reports where.
    public static func fakeTrash(_ folder: URL) -> Trasher {
        return { url in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let dest = folder.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: dest)
            return dest
        }
    }

    public init(root: URL) { self.root = root }
    public static var defaultRoot: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Annote") }
    public static let saveFolderKey = "saveFolder"
    /// The folder the user chose, or `~/Annote`. The path is kept in macOS preferences, not in the vault, which cannot hold the path to itself.
    public static func configuredRoot(_ defaults: UserDefaults) -> URL {
        defaults.string(forKey: saveFolderKey).map { URL(fileURLWithPath: $0, isDirectory: true) } ?? defaultRoot
    }

    /// False when the folder is gone and so is the place it would be made in, such as an unplugged drive (PRD 5.15). The default folder
    /// is not "missing" on first run: its parent, the home folder, is there, so it is made on first use.
    public var isAvailable: Bool {
        var dir: ObjCBool = false
        if fm.fileExists(atPath: root.path, isDirectory: &dir) { return dir.boolValue }
        return fm.fileExists(atPath: root.deletingLastPathComponent().path)
    }

    /// Points the vault at another folder and forgets what was loaded. The caller reloads.
    public func relocate(to url: URL) { root = url; projects = []; items = [] }

    /// The names a move would take: every project folder, `vault.json` and the folder of added backgrounds (PRD 5.24), so a look that uses
    /// one still finds it in the new place. Nothing else in the folder is touched.
    public func movableEntries() -> [URL] {
        var out: [URL] = []
        for u in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            if u.lastPathComponent == "vault.json" || u.lastPathComponent == BackgroundLibrary.folderName || fm.fileExists(atPath: u.appendingPathComponent("project.json").path) { out.append(u) }
        }
        return out
    }

    /// Moves every project and the counter into `dest`. Refuses, and moves nothing, if a name is already there. If one move fails the ones
    /// done are moved back, so a failure never splits the log in two. Deletes nothing.
    public func moveEverything(to dest: URL) throws {
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let entries = movableEntries()
        for u in entries where fm.fileExists(atPath: dest.appendingPathComponent(u.lastPathComponent).path) { throw CocoaError(.fileWriteFileExists) }
        var done: [(from: URL, to: URL)] = []
        do {
            for u in entries {
                let to = dest.appendingPathComponent(u.lastPathComponent)
                try fm.moveItem(at: u, to: to); done.append((u, to))
            }
        } catch {
            for d in done.reversed() { try? fm.moveItem(at: d.to, to: d.from) }
            throw error
        }
    }

    // MARK: projects

    private func dir(_ p: String) -> URL { root.appendingPathComponent(p, isDirectory: true) }
    private func itemsDir(_ p: String) -> URL { dir(p).appendingPathComponent("items", isDirectory: true) }
    private func imagesDir(_ p: String) -> URL { dir(p).appendingPathComponent("images", isDirectory: true) }
    public func imageURL(_ i: Item) -> URL? { i.image.map { dir(i.project).appendingPathComponent($0) } }

    /// A folder name from a project name: letters, digits and dashes. Never a path.
    public static func folderName(_ name: String) -> String {
        let s = name.lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "-" }
        let t = String(s).split(separator: "-", omittingEmptySubsequences: true).joined(separator: "-")
        return t.isEmpty ? "project" : String(t.prefix(48))
    }

    @discardableResult
    public func createProject(_ name: String) throws -> Project {
        let display = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var id = Vault.folderName(display), n = 2
        while fm.fileExists(atPath: dir(id).path) { id = Vault.folderName(display) + "-\(n)"; n += 1 }
        try fm.createDirectory(at: itemsDir(id), withIntermediateDirectories: true)
        try fm.createDirectory(at: imagesDir(id), withIntermediateDirectories: true)
        let json = try JSONSerialization.data(withJSONObject: ["version": 1, "name": display.isEmpty ? "My project" : display], options: [.prettyPrinted, .sortedKeys])
        try json.write(to: dir(id).appendingPathComponent("project.json"), options: .atomic)
        try reload()
        return projects.first { $0.id == id }!
    }

    /// Renames a project and its folder together, so the name in the Library and the name in Finder agree (PRD 5.18).
    /// Returns the project's id afterwards. The id is the folder name, so it changes whenever the folder does and every caller must follow it.
    ///
    /// The folder is named from the new name by `folderName`. Edge cases, each held by a check:
    /// - Another folder already has that name (two names can give one folder: "Harbor!" and "Harbor"): `-2`, `-3` and so on is added, as for a
    ///   new project. A file or folder that is not a project counts too. Names in `reserved` are skipped, so a project just deleted keeps the
    ///   name Undo needs.
    /// - The new name gives the folder it already has: the folder stays, only the name is written, and the id does not change.
    /// - An empty name changes nothing.
    /// - The folder cannot be moved: nothing changes. project.json cannot be read or written: the folder is put back. The name and the
    ///   folder never end up disagreeing.
    @discardableResult
    public func renameProject(_ id: String, to name: String, avoiding reserved: Set<String> = []) throws -> String {
        let display = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !display.isEmpty else { return id }
        // Read first, so a project.json that cannot be read throws before anything is moved.
        guard (try JSONSerialization.jsonObject(with: Data(contentsOf: dir(id).appendingPathComponent("project.json"))) as? [String: Any]) != nil
        else { throw CocoaError(.fileReadCorruptFile) }

        let base = Vault.folderName(display)
        var target = base, n = 2
        while true {
            // Folder names are lower case and macOS compares them without case, so "Harbor" and "harbor" are one folder, not a clash.
            if target.caseInsensitiveCompare(id) == .orderedSame { target = id; break }
            if !fm.fileExists(atPath: dir(target).path) && !reserved.contains(target) { break }
            target = base + "-\(n)"; n += 1
        }

        guard target != id else {
            try updateProjectFile(id) { $0["name"] = display }
            try reload()
            return id
        }
        try fm.moveItem(at: dir(id), to: dir(target))
        do { try updateProjectFile(target) { $0["name"] = display } }
        catch { try? fm.moveItem(at: dir(target), to: dir(id)); throw error }
        try reload()
        return target
    }

    /// The About text of a project (PRD 5.14). Trimmed. An empty text removes the key, so the file is as it was before About existed.
    /// An unknown project, or a text that has not changed, writes nothing. It throws, and writes nothing, if project.json cannot be read.
    public func setAbout(_ id: String, _ text: String) throws {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let i = projects.firstIndex(where: { $0.id == id }), projects[i].about != t else { return }
        try updateProjectFile(id) { if t.isEmpty { $0.removeValue(forKey: "about") } else { $0["about"] = t } }
        projects[i].about = t
    }

    /// Sets or removes a custom timeline heading for a day/group key. Independent of item titles.
    public func setTimelineHeading(_ id: String, key: String, heading: String) throws {
        let t = heading.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let i = projects.firstIndex(where: { $0.id == id }) else { return }
        try updateProjectFile(id) {
            var headings = ($0["timelineHeadings"] as? [String: String]) ?? ($0["dayHeadings"] as? [String: String]) ?? [:]
            if t.isEmpty {
                headings.removeValue(forKey: key)
            } else {
                headings[key] = t
            }
            if headings.isEmpty {
                $0.removeValue(forKey: "timelineHeadings")
                $0.removeValue(forKey: "dayHeadings")
            } else {
                $0["timelineHeadings"] = headings
            }
        }
        if t.isEmpty {
            projects[i].timelineHeadings.removeValue(forKey: key)
        } else {
            projects[i].timelineHeadings[key] = t
        }
    }

    public func timelineHeading(_ id: String, key: String) -> String? {
        projects.first(where: { $0.id == id })?.timelineHeadings[key]
    }

    // MARK: thumbnail

    /// Only two shapes are ever written, so a hand-edited project.json can never point outside the project folder.
    public static func isCoverPath(_ s: String) -> Bool {
        if s.hasPrefix("images/") {
            let n = s.dropFirst("images/".count)
            return n.hasSuffix(".png") && n.count > 4 && n.dropLast(4).allSatisfy(\.isNumber)
        }
        return s.hasPrefix("cover-") && s.hasSuffix(".png") && !s.contains("/") && !s.contains("..")
    }

    /// The chosen thumbnail's file, or nil when none was chosen, the path is not one of the two shapes, or the file is gone.
    /// A chosen item picture is that item's picture as shown (PRD 5.24): the styled one when the person styled it, so the cover, the
    /// picker and the item's own page never disagree. The path in project.json stays `images/<id>.png`, so styling again, or going back
    /// to the original, needs no write there.
    public func coverURL(_ p: Project) -> URL? {
        guard let c = p.cover, Vault.isCoverPath(c) else { return nil }
        if c.hasPrefix("images/"), let it = items.first(where: { $0.project == p.id && $0.image == c }),
           let shown = shownImageURL(it), fm.fileExists(atPath: shown.path) { return shown }
        let u = dir(p.id).appendingPathComponent(c)
        return fm.fileExists(atPath: u.path) ? u : nil
    }

    /// Chooses the thumbnail: one of the project's own item pictures (`images/<id>.png`), or nil for automatic.
    /// Writes only `cover` in project.json, so About and every other key stay. Throws, and writes nothing, for a path of another shape.
    public func setCover(_ id: String, to path: String?) throws {
        guard let i = projects.firstIndex(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        if let path, !Vault.isCoverPath(path) { throw CocoaError(.fileReadInvalidFileName) }
        guard projects[i].cover != path else { return }
        try updateProjectFile(id) { if let path { $0["cover"] = path } else { $0.removeValue(forKey: "cover") } }
        projects[i].cover = path
    }

    /// A custom thumbnail. The file gets a new name each time, so a cached picture of the old one is never shown. The one it replaces
    /// goes to the Trash. If project.json cannot be written the new file is removed again.
    public func setCoverImage(_ id: String, png: Data) throws {
        guard let i = projects.firstIndex(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        let name = "cover-" + UUID().uuidString.prefix(8).lowercased() + ".png"
        let url = dir(id).appendingPathComponent(name)
        try png.write(to: url, options: .atomic)
        let old = projects[i].cover
        do { try setCover(id, to: name) } catch { try? fm.removeItem(at: url); throw error }
        if let old, old.hasPrefix("cover-"), old != name { _ = try? trasher(dir(id).appendingPathComponent(old)) }
    }

    /// Reads project.json, lets `change` edit it, and writes it back. Every key the change does not touch stays, so a rename keeps About
    /// and a file written by a newer build keeps its keys. `version` is written as 1 only when the file has none. It is not read anywhere else.
    /// Throws, and writes nothing, if the file is missing or is not a JSON object.
    private func updateProjectFile(_ id: String, _ change: (inout [String: Any]) -> Void) throws {
        let url = dir(id).appendingPathComponent("project.json")
        guard let o = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        var json = o
        if json["version"] == nil { json["version"] = 1 }
        change(&json)
        try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
    }

    /// The whole project folder to the Trash in one move (PRD 5.18): items, images, themes, stories and hand off folders.
    /// Returns where it went, so Undo can bring it back. Item numbers are not reused: `vault.json` is outside the project.
    /// Throws, and removes nothing, if the project is not there or the folder cannot be moved.
    @discardableResult
    public func deleteProject(_ id: String) throws -> URL? {
        guard projects.contains(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        // The counter is written first, so the highest number of the deleted project can never be handed out again, even if vault.json
        // was lost before this (PRD 5.18: the counter is rebuilt from the items on disk, and this project's items are about to leave disk).
        let top = max(storedNext(), (items.map(\.id).max() ?? 100) + 1, 101)
        try JSONSerialization.data(withJSONObject: ["version": 1, "nextID": top], options: [.sortedKeys]).write(to: counterURL, options: .atomic)
        let place = try trasher(dir(id))
        try reload()
        return place
    }

    /// Moves a deleted project folder back from where `deleteProject` said it went. Refuses if a folder of that name is there again.
    public func restoreProject(_ id: String, from trashed: URL) throws {
        guard !fm.fileExists(atPath: dir(id).path) else { throw CocoaError(.fileWriteFileExists) }
        try fm.moveItem(at: trashed, to: dir(id))
        try reload()
    }

    // MARK: index

    /// Rebuilds the whole index from disk. A file that cannot be read is skipped, never fatal.
    public func reload() throws {
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var ps: [Project] = [], all: [Item] = []
        for url in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? [] {
            let pj = url.appendingPathComponent("project.json")
            guard let d = try? Data(contentsOf: pj), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let name = o["name"] as? String else { continue }
            let pid = url.lastPathComponent
            let headings = (o["timelineHeadings"] as? [String: String]) ?? (o["dayHeadings"] as? [String: String]) ?? [:]
            ps.append(Project(id: pid, name: name, about: o["about"] as? String ?? "", cover: o["cover"] as? String, timelineHeadings: headings))      // a missing or non-text value is empty
            for f in (try? fm.contentsOfDirectory(at: itemsDir(pid), includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "md" {
                if let text = try? String(contentsOf: f, encoding: .utf8), let it = ItemFile.decode(text, project: pid, fileName: f.lastPathComponent) { all.append(it) }
            }
        }
        projects = ps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        items = all.sorted { ($0.created, $0.id) > ($1.created, $1.id) }
    }

    public func items(in project: String) -> [Item] { items.filter { $0.project == project } }
    public func item(_ id: Int) -> Item? { items.first { $0.id == id } }

    // MARK: numbers

    private var counterURL: URL { root.appendingPathComponent("vault.json") }
    private func storedNext() -> Int {
        guard let d = try? Data(contentsOf: counterURL), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let n = o["nextID"] as? Int else { return 0 }
        return n
    }
    /// First number is 101, to match the wireframe and the examples in the docs.
    func takeNextID() throws -> Int {
        let n = max(storedNext(), (items.map(\.id).max() ?? 100) + 1, 101)
        let json = try JSONSerialization.data(withJSONObject: ["version": 1, "nextID": n + 1], options: [.sortedKeys])
        try json.write(to: counterURL, options: .atomic)
        return n
    }

    // MARK: write

    private static func slug(_ s: String) -> String { String(Vault.folderName(s).prefix(40)) }

    /// Writes the item first. This is the "saved the instant it is triggered" rule: nothing the user does afterward can lose it.
    @discardableResult
    public func add(kind: Kind, title: String, props: Props, image: Data? = nil, note: String = "", project: String, created: Date = Date()) throws -> Item {
        guard projects.contains(where: { $0.id == project }) else { throw CocoaError(.fileNoSuchFile) }
        let id = try takeNextID()
        var imagePath: String?
        if let image {
            imagePath = "images/\(id).png"
            try image.write(to: dir(project).appendingPathComponent(imagePath!), options: .atomic)
        }
        let stamp = DateFormatter(); stamp.dateFormat = "yyyyMMdd-HHmmss"; stamp.locale = Locale(identifier: "en_US_POSIX")
        let name = "\(stamp.string(from: created))-\(id)-\(Vault.slug(title)).md"
        let it = Item(id: id, kind: kind, title: title, created: created, note: note, props: props, image: imagePath, project: project, fileName: name)
        try write(it)
        items.insert(it, at: 0)
        return it
    }

    private func write(_ i: Item) throws {
        try ItemFile.encode(i).write(to: itemsDir(i.project).appendingPathComponent(i.fileName), atomically: true, encoding: .utf8)
    }

    public func setNote(_ id: Int, _ note: String) throws {
        guard let k = items.firstIndex(where: { $0.id == id }) else { return }
        items[k].note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        try write(items[k])
    }

    /// Puts a picture on an existing Note that has none (PRD 5.16). The item keeps its number, date, title, note and star, and becomes an
    /// Image, so the card, Copy and Hand off treat it like any other Image. `dropped` is the file name the user chose.
    /// False, and nothing changed, for an item that is not a Note or already has a picture. The picture is written first, and removed
    /// again if the item file cannot be written, so the item is never left pointing at a missing file. No format change: `image` is
    /// already a field of every item file.
    @discardableResult
    public func attachImage(_ id: Int, png: Data, dropped: String) throws -> Bool {
        guard let k = items.firstIndex(where: { $0.id == id }), items[k].kind == .note, items[k].image == nil else { return false }
        var it = items[k]
        let path = "images/\(id).png", file = dir(it.project).appendingPathComponent(path)
        try fm.createDirectory(at: imagesDir(it.project), withIntermediateDirectories: true)
        try png.write(to: file, options: .atomic)
        it.kind = .image; it.image = path; it.props.dropped = dropped
        do { try write(it) } catch { try? fm.removeItem(at: file); throw error }
        items[k] = it
        return true
    }

    /// The one shape of name an edited picture has: `images/<id>-edit-<8 lower case hex>.png`. Anything else is not read, so a hand edited
    /// item file can never point outside the project folder (the same rule as `isCoverPath`).
    public static func isEditPath(_ s: String) -> Bool {
        guard s.hasPrefix("images/"), s.hasSuffix(".png") else { return false }
        let name = s.dropFirst("images/".count).dropLast(4)
        let parts = name.components(separatedBy: "-edit-")
        guard parts.count == 2, !parts[0].isEmpty, parts[0].allSatisfy(\.isNumber), parts[1].count == 8 else { return false }
        return parts[1].allSatisfy { $0.isASCII && ($0.isNumber || ("a"..."f").contains($0)) }
    }

    /// The picture as the person styled it (PRD 5.24). The saved picture is not touched: the styled one is a second file beside it, with a
    /// new name each time, so a thumbnail cached for the last one is never shown for this one. The file the item pointed at before goes to
    /// the Trash. The picture is written first and removed again if the item file cannot be written, so the item never points at a missing file.
    /// nil clears it: the item shows its own picture again and the styled file goes to the Trash.
    /// False, and nothing changed, for an unknown item or one with no picture of its own. Item files that carry an edit are version 3.
    @discardableResult
    public func setEdited(_ id: Int, png: Data?) throws -> Bool {
        guard let k = items.firstIndex(where: { $0.id == id }), items[k].image != nil else { return false }
        var it = items[k]
        let old = it.edited
        var newFile: URL?
        if let png {
            let rel = "images/\(id)-edit-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8).lowercased() + ".png"
            let file = dir(it.project).appendingPathComponent(rel)
            try fm.createDirectory(at: imagesDir(it.project), withIntermediateDirectories: true)
            try png.write(to: file, options: .atomic)
            newFile = file; it.edited = rel
        } else {
            guard old != nil else { return true }
            it.edited = nil
        }
        do { try write(it) } catch { if let f = newFile { try? fm.removeItem(at: f) }; throw error }
        items[k] = it
        if let old, old != it.edited { _ = try? trasher(dir(it.project).appendingPathComponent(old)) }
        return true
    }

    /// The picture to show for an item: the styled one when there is one, otherwise the saved one. The editor, Copy's image line, Hand off
    /// and Undo's copy of the picture use `imageURL`, which is always the saved picture.
    public func shownImageURL(_ i: Item) -> URL? {
        if let e = i.edited, Self.isEditPath(e) {
            let u = dir(i.project).appendingPathComponent(e)
            if fm.fileExists(atPath: u.path) { return u }
        }
        return imageURL(i)
    }

    /// The longest title a rename keeps (PRD 5.16, assumed).
    public static let titleMax = 80

    /// A title is one line. Runs of whitespace become one space and the text is cut at `titleMax`. nil means "keep the old one".
    public static func cleanTitle(_ raw: String) -> String? {
        let t = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return t.isEmpty ? nil : String(t.prefix(titleMax)).trimmingCharacters(in: .whitespaces)
    }

    /// Rename (PRD 5.16). Writes only `title`. The file keeps its name, so its slug goes stale (as with a project rename).
    /// An empty title keeps the old one. False when nothing was written.
    @discardableResult
    public func setTitle(_ id: Int, _ raw: String) throws -> Bool {
        guard let k = items.firstIndex(where: { $0.id == id }), let t = Vault.cleanTitle(raw), t != items[k].title else { return false }
        items[k].title = t
        try write(items[k])
        return true
    }

    /// Star (PRD 5.17). A starred file is version 2. Unstarring writes it back as version 1.
    public func setStarred(_ id: Int, _ on: Bool) throws {
        guard let k = items.firstIndex(where: { $0.id == id }), items[k].starred != on else { return }
        items[k].starred = on
        try write(items[k])
    }

    /// Moves one item to another project (PRD 5.2: "this item only"). The image goes with it.
    public func move(_ id: Int, to project: String) throws {
        guard let k = items.firstIndex(where: { $0.id == id }), items[k].project != project, projects.contains(where: { $0.id == project }) else { return }
        var it = items[k]
        let from = it.project
        try fm.createDirectory(at: itemsDir(project), withIntermediateDirectories: true)
        try fm.createDirectory(at: imagesDir(project), withIntermediateDirectories: true)
        // The picture goes first and the item file second. If the second move fails the first is put back, so an item is never split from
        // its picture. An item whose picture file is already gone still moves (the Library shows "No image" for it).
        var movedImages: [(from: URL, to: URL)] = []
        func undoImages() { for m in movedImages.reversed() { try? fm.moveItem(at: m.to, to: m.from) } }
        for img in [it.image, it.edited].compactMap({ $0 }) {
            let a = dir(from).appendingPathComponent(img), b = dir(project).appendingPathComponent(img)
            if fm.fileExists(atPath: a.path) {
                do { try fm.moveItem(at: a, to: b); movedImages.append((a, b)) } catch { undoImages(); throw error }
            }
        }
        do { try fm.moveItem(at: itemsDir(from).appendingPathComponent(it.fileName), to: itemsDir(project).appendingPathComponent(it.fileName)) }
        catch { undoImages(); throw error }
        it.project = project
        items[k] = it
    }

    /// Puts a just-deleted item back from memory (the Trash copy stays in the Trash). The image is lost to Undo unless `imageData` is given.
    public func restore(_ i: Item, from project: String, imageData: Data? = nil, editedData: Data? = nil) throws {
        try fm.createDirectory(at: itemsDir(project), withIntermediateDirectories: true)
        if let img = i.image, let d = imageData { try d.write(to: dir(project).appendingPathComponent(img), options: .atomic) }
        if let e = i.edited, let d = editedData { try d.write(to: dir(project).appendingPathComponent(e), options: .atomic) }
        try write(i)
        items.append(i); items.sort { ($0.created, $0.id) > ($1.created, $1.id) }
    }

    /// To the macOS Trash. The number is not reused (see `takeNextID`). Undo for 6 seconds is the caller's timer.
    public func trash(_ id: Int) throws {
        guard let it = item(id) else { return }
        _ = try trasher(itemsDir(it.project).appendingPathComponent(it.fileName))
        if let img = it.image { _ = try? trasher(dir(it.project).appendingPathComponent(img)) }
        if let e = it.edited { _ = try? trasher(dir(it.project).appendingPathComponent(e)) }
        items.removeAll { $0.id == id }
    }
}
