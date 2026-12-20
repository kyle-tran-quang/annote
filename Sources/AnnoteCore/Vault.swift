import CAnnoteCore
import Foundation

private func vaultTrasherTrampoline(
    ctx: UnsafeMutableRawPointer?,
    path: UnsafePointer<CChar>?,
    outTrashed: UnsafeMutablePointer<AnnoteStr>?,
    outErr: UnsafeMutablePointer<AnnoteStr>?
) -> Bool {
    guard let ctx, let path else { return false }
    let vault = Unmanaged<Vault>.fromOpaque(ctx).takeUnretainedValue()
    let url = URL(fileURLWithPath: String(cString: path))
    do {
        if let trashed = try vault.trasher(url) {
            outTrashed?.pointee = trashed.path.withCString { annote_vault_str_from_c($0) }
        } else {
            outTrashed?.pointee = AnnoteStr(ptr: nil)
        }
        return true
    } catch {
        outErr?.pointee = error.localizedDescription.withCString { annote_vault_str_from_c($0) }
        return false
    }
}

/// `~/Annote/<project>/` (PRD 7). Plain files are the source of truth. `items` is an index that `reload()` rebuilds from disk.
/// Item numbers are unique across projects and never reused, even after a delete: `vault.json` holds the next number
/// and, if it is missing or behind, the number is rebuilt from the highest id on disk.
public final class Vault {
    /// The save folder (PRD 5.15). It can change while the app runs (`relocate`), so the index is rebuilt after.
    public private(set) var root: URL
    private var ptr: OpaquePointer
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

    public init(root: URL) {
        self.root = root
        self.ptr = root.path.withCString { annote_vault_new($0) }
        annote_vault_set_trasher(self.ptr, vaultTrasherTrampoline, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit {
        annote_vault_set_trasher(ptr, nil, nil)
        annote_vault_free(ptr)
    }

    public static var defaultRoot: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Annote") }
    public static let saveFolderKey = "saveFolder"
    /// The folder the user chose, or `~/Annote`. The path is kept in macOS preferences, not in the vault, which cannot hold the path to itself.
    public static func configuredRoot(_ defaults: UserDefaults) -> URL {
        defaults.string(forKey: saveFolderKey).map { URL(fileURLWithPath: $0, isDirectory: true) } ?? defaultRoot
    }

    private func throwVaultError(_ code: Int32, _ err: AnnoteStr) throws -> Never {
        let msg = RustBridge.takeString(err) ?? "Vault error"
        switch code {
        case 1: throw CocoaError(.fileWriteFileExists, userInfo: [NSLocalizedDescriptionKey: msg])
        case 2: throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: msg])
        case 3: throw CocoaError(.fileReadInvalidFileName, userInfo: [NSLocalizedDescriptionKey: msg])
        case 4: throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: msg])
        default: throw NSError(domain: "AnnoteCore.Vault", code: Int(code), userInfo: [NSLocalizedDescriptionKey: msg])
        }
    }

    private func syncFromRust() {
        if let pJson = RustBridge.takeString(annote_vault_projects_json(ptr)),
           let dtos = FFIJSON.decode([ProjectDTO].self, from: pJson) {
            projects = dtos.map { $0.toProject() }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        if let iJson = RustBridge.takeString(annote_vault_items_json(ptr)),
           let dtos = FFIJSON.decode([ItemDTO].self, from: iJson) {
            items = dtos.map { $0.toItem() }
        }
    }

    /// False when the folder is gone and so is the place it would be made in, such as an unplugged drive (PRD 5.15). The default folder
    /// is not "missing" on first run: its parent, the home folder, is there, so it is made on first use.
    public var isAvailable: Bool {
        annote_vault_is_available(ptr)
    }

    /// Points the vault at another folder and forgets what was loaded. The caller reloads.
    public func relocate(to url: URL) {
        root = url
        url.path.withCString { annote_vault_relocate(ptr, $0) }
        projects = []
        items = []
    }

    /// The names a move would take: every project folder, `vault.json` and the folder of added backgrounds (PRD 5.24), so a look that uses
    /// one still finds it in the new place. Nothing else in the folder is touched.
    public func movableEntries() -> [URL] {
        let json = RustBridge.takeStringOrEmpty(annote_vault_movable_entries_json(ptr))
        let paths = FFIJSON.decode([String].self, from: json) ?? []
        return paths.map { URL(fileURLWithPath: $0) }
    }

    /// Moves every project and the counter into `dest`. Refuses, and moves nothing, if a name is already there. If one move fails the ones
    /// done are moved back, so a failure never splits the log in two. Deletes nothing.
    public func moveEverything(to dest: URL) throws {
        var err = AnnoteStr(ptr: nil)
        let code = dest.path.withCString { annote_vault_move_everything(ptr, $0, &err) }
        if code != 0 { try throwVaultError(code, err) }
    }

    // MARK: projects

    public func imageURL(_ i: Item) -> URL? {
        let itemJson = FFIJSON.encode(ItemDTO(i))
        let path = itemJson.withCString { RustBridge.takeString(annote_vault_image_path(ptr, $0)) }
        return path.map { URL(fileURLWithPath: $0) }
    }

    /// A folder name from a project name: letters, digits and dashes. Never a path.
    public static func folderName(_ name: String) -> String {
        name.withCString { RustBridge.takeStringOrEmpty(annote_vault_folder_name($0)) }
    }

    @discardableResult
    public func createProject(_ name: String) throws -> Project {
        var outProj = AnnoteStr(ptr: nil)
        var err = AnnoteStr(ptr: nil)
        let code = name.withCString { annote_vault_create_project(ptr, $0, &outProj, &err) }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
        let json = RustBridge.takeStringOrEmpty(outProj)
        return FFIJSON.decode(ProjectDTO.self, from: json)!.toProject()
    }

    /// Renames a project and its folder together, so the name in the Library and the name in Finder agree (PRD 5.18).
    /// Returns the project's id afterwards. The id is the folder name, so it changes whenever the folder does and every caller must follow it.
    @discardableResult
    public func renameProject(_ id: String, to name: String, avoiding reserved: Set<String> = []) throws -> String {
        let reservedJson = FFIJSON.encode(Array(reserved))
        var outId = AnnoteStr(ptr: nil)
        var err = AnnoteStr(ptr: nil)
        let code = id.withCString { idC in
            name.withCString { nameC in
                reservedJson.withCString { resC in
                    annote_vault_rename_project(ptr, idC, nameC, resC, &outId, &err)
                }
            }
        }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
        return RustBridge.takeStringOrEmpty(outId)
    }

    /// The About text of a project (PRD 5.14). Trimmed. An empty text removes the key, so the file is as it was before About existed.
    /// An unknown project, or a text that has not changed, writes nothing. It throws, and writes nothing, if project.json cannot be read.
    public func setAbout(_ id: String, _ text: String) throws {
        var err = AnnoteStr(ptr: nil)
        let code = id.withCString { idC in
            text.withCString { textC in
                annote_vault_set_about(ptr, idC, textC, &err)
            }
        }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
    }

    /// Sets or removes a custom timeline heading for a day/group key. Independent of item titles.
    public func setTimelineHeading(_ id: String, key: String, heading: String) throws {
        var err = AnnoteStr(ptr: nil)
        let code = id.withCString { idC in
            key.withCString { keyC in
                heading.withCString { hC in
                    annote_vault_set_timeline_heading(ptr, idC, keyC, hC, &err)
                }
            }
        }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
    }

    public func timelineHeading(_ id: String, key: String) -> String? {
        id.withCString { idC in
            key.withCString { keyC in
                RustBridge.takeString(annote_vault_timeline_heading(ptr, idC, keyC))
            }
        }
    }

    // MARK: thumbnail

    /// Only two shapes are ever written, so a hand-edited project.json can never point outside the project folder.
    public static func isCoverPath(_ s: String) -> Bool {
        s.withCString { annote_vault_is_cover_path($0) }
    }

    /// The chosen thumbnail's file, or nil when none was chosen, the path is not one of the two shapes, or the file is gone.
    /// A chosen item picture is that item's picture as shown (PRD 5.24): the styled one when the person styled it, so the cover, the
    /// picker and the item's own page never disagree. The path in project.json stays `images/<id>.png`, so styling again, or going back
    /// to the original, needs no write there.
    public func coverURL(_ p: Project) -> URL? {
        let projJson = FFIJSON.encode(ProjectDTO(p))
        let path = projJson.withCString { RustBridge.takeString(annote_vault_cover_path(ptr, $0)) }
        return path.map { URL(fileURLWithPath: $0) }
    }

    /// Chooses the thumbnail: one of the project's own item pictures (`images/<id>.png`), or nil for automatic.
    /// Writes only `cover` in project.json, so About and every other key stay. Throws, and writes nothing, for a path of another shape.
    public func setCover(_ id: String, to path: String?) throws {
        var err = AnnoteStr(ptr: nil)
        let code: Int32 = id.withCString { idC in
            if let path {
                return path.withCString { annote_vault_set_cover(ptr, idC, $0, &err) }
            } else {
                return annote_vault_set_cover(ptr, idC, nil, &err)
            }
        }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
    }

    /// A custom thumbnail. The file gets a new name each time, so a cached picture of the old one is never shown. The one it replaces
    /// goes to the Trash. If project.json cannot be written the new file is removed again.
    public func setCoverImage(_ id: String, png: Data) throws {
        var err = AnnoteStr(ptr: nil)
        let code = id.withCString { idC in
            png.withUnsafeBytes { buf in
                annote_vault_set_cover_image(ptr, idC, buf.bindMemory(to: UInt8.self).baseAddress, buf.count, &err)
            }
        }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
    }

    /// The whole project folder to the Trash in one move (PRD 5.18): items, images, themes, stories and hand off folders.
    /// Returns where it went, so Undo can bring it back. Item numbers are not reused: `vault.json` is outside the project.
    /// Throws, and removes nothing, if the project is not there or the folder cannot be moved.
    @discardableResult
    public func deleteProject(_ id: String) throws -> URL? {
        var outTrashed = AnnoteStr(ptr: nil)
        var err = AnnoteStr(ptr: nil)
        let code = id.withCString { annote_vault_delete_project(ptr, $0, &outTrashed, &err) }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
        return RustBridge.takeString(outTrashed).map { URL(fileURLWithPath: $0) }
    }

    /// Moves a deleted project folder back from where `deleteProject` said it went. Refuses if a folder of that name is there again.
    public func restoreProject(_ id: String, from trashed: URL) throws {
        var err = AnnoteStr(ptr: nil)
        let code = id.withCString { idC in
            trashed.path.withCString { tC in
                annote_vault_restore_project(ptr, idC, tC, &err)
            }
        }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
    }

    // MARK: index

    /// Rebuilds the whole index from disk. A file that cannot be read is skipped, never fatal.
    public func reload() throws {
        var err = AnnoteStr(ptr: nil)
        let code = annote_vault_reload(ptr, &err)
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
    }

    public func items(in project: String) -> [Item] { items.filter { $0.project == project } }
    public func item(_ id: Int) -> Item? { items.first { $0.id == id } }

    // MARK: numbers

    /// First number is 101, to match the wireframe and the examples in the docs.
    func takeNextID() throws -> Int {
        var nextID: Int64 = 0
        var err = AnnoteStr(ptr: nil)
        let code = annote_vault_take_next_id(ptr, &nextID, &err)
        if code != 0 { try throwVaultError(code, err) }
        return Int(nextID)
    }

    // MARK: write

    /// Writes the item first. This is the "saved the instant it is triggered" rule: nothing the user does afterward can lose it.
    @discardableResult
    public func add(kind: Kind, title: String, props: Props, image: Data? = nil, note: String = "", project: String, created: Date = Date()) throws -> Item {
        annote_vault_set_utc_offset(ptr, Int64(TimeZone.current.secondsFromGMT(for: created)))
        let propsJson = FFIJSON.encode(props)
        var outItemJson = AnnoteStr(ptr: nil)
        var err = AnnoteStr(ptr: nil)
        let code: Int32 = kind.rawValue.withCString { kC in
            title.withCString { tC in
                propsJson.withCString { pC in
                    note.withCString { nC in
                        project.withCString { prC in
                            if let image {
                                return image.withUnsafeBytes { buf in
                                    annote_vault_add(
                                        ptr, kC, tC, pC,
                                        buf.bindMemory(to: UInt8.self).baseAddress, buf.count, true,
                                        nC, prC, Int64(created.timeIntervalSince1970),
                                        &outItemJson, &err
                                    )
                                }
                            } else {
                                return annote_vault_add(
                                    ptr, kC, tC, pC,
                                    nil, 0, false,
                                    nC, prC, Int64(created.timeIntervalSince1970),
                                    &outItemJson, &err
                                )
                            }
                        }
                    }
                }
            }
        }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
        let json = RustBridge.takeStringOrEmpty(outItemJson)
        return FFIJSON.decode(ItemDTO.self, from: json)!.toItem()
    }

    public func setNote(_ id: Int, _ note: String) throws {
        var err = AnnoteStr(ptr: nil)
        let code = note.withCString { annote_vault_set_note(ptr, Int64(id), $0, &err) }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
    }

    /// Puts a picture on an existing Note that has none (PRD 5.16). The item keeps its number, date, title, note and star, and becomes an
    /// Image, so the card, Copy and Hand off treat it like any other Image. `dropped` is the file name the user chose.
    @discardableResult
    public func attachImage(_ id: Int, png: Data, dropped: String) throws -> Bool {
        var changed = false
        var err = AnnoteStr(ptr: nil)
        let code = dropped.withCString { dC in
            png.withUnsafeBytes { buf in
                annote_vault_attach_image(ptr, Int64(id), buf.bindMemory(to: UInt8.self).baseAddress, buf.count, dC, &changed, &err)
            }
        }
        if code != 0 { try throwVaultError(code, err) }
        if changed { syncFromRust() }
        return changed
    }

    /// The one shape of name an edited picture has: `images/<id>-edit-<8 lower case hex>.png`. Anything else is not read, so a hand edited
    /// item file can never point outside the project folder (the same rule as `isCoverPath`).
    public static func isEditPath(_ s: String) -> Bool {
        s.withCString { annote_vault_is_edit_path($0) }
    }

    /// The picture as the person styled it (PRD 5.24).
    @discardableResult
    public func setEdited(_ id: Int, png: Data?) throws -> Bool {
        var changed = false
        var err = AnnoteStr(ptr: nil)
        let code: Int32
        if let png {
            code = png.withUnsafeBytes { buf in
                annote_vault_set_edited(ptr, Int64(id), buf.bindMemory(to: UInt8.self).baseAddress, buf.count, true, &changed, &err)
            }
        } else {
            code = annote_vault_set_edited(ptr, Int64(id), nil, 0, false, &changed, &err)
        }
        if code != 0 { try throwVaultError(code, err) }
        if changed { syncFromRust() }
        return changed
    }

    /// The picture to show for an item: the styled one when there is one, otherwise the saved one. The editor, Copy's image line, Hand off
    /// and Undo's copy of the picture use `imageURL`, which is always the saved picture.
    public func shownImageURL(_ i: Item) -> URL? {
        let itemJson = FFIJSON.encode(ItemDTO(i))
        let path = itemJson.withCString { RustBridge.takeString(annote_vault_shown_image_path(ptr, $0)) }
        return path.map { URL(fileURLWithPath: $0) }
    }

    /// The longest title a rename keeps (PRD 5.16, assumed).
    public static let titleMax = 80

    /// A title is one line. Runs of whitespace become one space and the text is cut at `titleMax`. nil means "keep the old one".
    public static func cleanTitle(_ raw: String) -> String? {
        raw.withCString { RustBridge.takeString(annote_vault_clean_title($0)) }
    }

    /// Rename (PRD 5.16). Writes only `title`. The file keeps its name, so its slug goes stale (as with a project rename).
    /// An empty title keeps the old one. False when nothing was written.
    @discardableResult
    public func setTitle(_ id: Int, _ raw: String) throws -> Bool {
        var changed = false
        var err = AnnoteStr(ptr: nil)
        let code = raw.withCString { annote_vault_set_title(ptr, Int64(id), $0, &changed, &err) }
        if code != 0 { try throwVaultError(code, err) }
        if changed { syncFromRust() }
        return changed
    }

    /// Star (PRD 5.17). A starred file is version 2. Unstarring writes it back as version 1.
    public func setStarred(_ id: Int, _ on: Bool) throws {
        var err = AnnoteStr(ptr: nil)
        let code = annote_vault_set_starred(ptr, Int64(id), on, &err)
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
    }

    /// Moves one item to another project (PRD 5.2: "this item only"). The image goes with it.
    public func move(_ id: Int, to project: String) throws {
        var err = AnnoteStr(ptr: nil)
        let code = project.withCString { annote_vault_move_item(ptr, Int64(id), $0, &err) }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
    }

    /// Puts a just-deleted item back from memory (the Trash copy stays in the Trash). The image is lost to Undo unless `imageData` is given.
    public func restore(_ i: Item, from project: String, imageData: Data? = nil, editedData: Data? = nil) throws {
        let itemJson = FFIJSON.encode(ItemDTO(i))
        var err = AnnoteStr(ptr: nil)
        let code: Int32 = itemJson.withCString { ij in
            project.withCString { prC in
                let call = { (imgPtr: UnsafePointer<UInt8>?, imgLen: Int, hasImg: Bool, edPtr: UnsafePointer<UInt8>?, edLen: Int, hasEd: Bool) in
                    annote_vault_restore_item(self.ptr, ij, prC, imgPtr, imgLen, hasImg, edPtr, edLen, hasEd, &err)
                }
                switch (imageData, editedData) {
                case let (.some(img), .some(ed)):
                    return img.withUnsafeBytes { ib in
                        ed.withUnsafeBytes { eb in
                            call(ib.bindMemory(to: UInt8.self).baseAddress, ib.count, true, eb.bindMemory(to: UInt8.self).baseAddress, eb.count, true)
                        }
                    }
                case let (.some(img), .none):
                    return img.withUnsafeBytes { ib in
                        call(ib.bindMemory(to: UInt8.self).baseAddress, ib.count, true, nil, 0, false)
                    }
                case let (.none, .some(ed)):
                    return ed.withUnsafeBytes { eb in
                        call(nil, 0, false, eb.bindMemory(to: UInt8.self).baseAddress, eb.count, true)
                    }
                case (.none, .none):
                    return call(nil, 0, false, nil, 0, false)
                }
            }
        }
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
    }

    /// To the macOS Trash. The number is not reused (see `takeNextID`). Undo for 6 seconds is the caller's timer.
    public func trash(_ id: Int) throws {
        var err = AnnoteStr(ptr: nil)
        let code = annote_vault_trash_item(ptr, Int64(id), &err)
        if code != 0 { try throwVaultError(code, err) }
        syncFromRust()
    }
}
