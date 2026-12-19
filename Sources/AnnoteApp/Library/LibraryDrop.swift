import SwiftUI
import UniformTypeIdentifiers
import AnnoteCore

/// Dropping image files or photos on the Library window (PRD 5.14). Takes files (from Finder) and raw image data (from Photos, browsers, Figma).
/// Original files are never moved or changed.
enum LibraryDrop {
    /// The file addresses in `providers`, in the order they were given. A provider that holds no file address is skipped.
    static func fileURLs(from providers: [NSItemProvider]) async -> [URL] {
        var urls: [URL] = []
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            let item: NSSecureCoding? = await withCheckedContinuation { c in
                p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in c.resume(returning: item) }
            }
            if let d = item as? Data, let u = URL(dataRepresentation: d, relativeTo: nil), u.isFileURL { urls.append(u) }
            else if let u = item as? URL, u.isFileURL { urls.append(u) }
        }
        return urls
    }

    /// Dropped payload: either a file URL or raw image data.
    public enum DroppedItem: Equatable {
        case file(URL)
        case image(Data, suggestedName: String?)
    }

    /// Reads all dropped file URLs and image data representations from `providers`.
    public static func droppedItems(from providers: [NSItemProvider]) async -> [DroppedItem] {
        var items: [DroppedItem] = []
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                let item: NSSecureCoding? = await withCheckedContinuation { c in
                    p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in c.resume(returning: item) }
                }
                if let d = item as? Data, let u = URL(dataRepresentation: d, relativeTo: nil), u.isFileURL {
                    items.append(.file(u))
                    continue
                } else if let u = item as? URL, u.isFileURL {
                    items.append(.file(u))
                    continue
                }
            }
            let imageTypes: [UTType] = [.png, .tiff, .jpeg, .heic, .gif, .bmp, .image]
            var loadedData: Data? = nil
            for type in imageTypes where p.hasItemConformingToTypeIdentifier(type.identifier) {
                let data: Data? = await withCheckedContinuation { c in
                    p.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                        c.resume(returning: data)
                    }
                }
                if let data, ImageImport.png(from: data) != nil {
                    loadedData = data
                    break
                }
            }
            if let loadedData {
                items.append(.image(loadedData, suggestedName: p.suggestedName))
            } else if p.canLoadObject(ofClass: NSImage.self) {
                let img: NSImage? = await withCheckedContinuation { c in
                    _ = p.loadObject(ofClass: NSImage.self) { obj, _ in c.resume(returning: obj as? NSImage) }
                }
                if let tiff = img?.tiffRepresentation, let png = ImageImport.png(from: tiff) {
                    items.append(.image(png, suggestedName: p.suggestedName))
                }
            }
        }
        return items
    }
}

/// Forwards a drop to the Library's state. Off wherever Add images is off, so All projects and Settings show the no-drop cursor.
struct LibraryDropDelegate: DropDelegate {
    let state: LibraryState

    func validateDrop(info: DropInfo) -> Bool {
        state.canAddImages && (info.hasItemsConforming(to: [.fileURL, .image, .png, .tiff]))
    }
    func dropEntered(info: DropInfo) { state.dropTargeted = true }
    func dropExited(info: DropInfo) { state.dropTargeted = false }
    /// Copy, because the original stays where it is.
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }
    func performDrop(info: DropInfo) -> Bool {
        state.dropTargeted = false
        let providers = info.itemProviders(for: [.fileURL, .image, .png, .tiff])
        guard !providers.isEmpty else { return false }
        Task { @MainActor in await state.addDroppedItems(from: providers) }
        return true
    }
}

/// Dragging one item onto a project (sidebar row or project card) moves it there. The payload is plain text with its own prefix, so it
/// can never be mistaken for the Arrange view's `item:<n>` drag, and a file dragged in from Finder is never read as an item.
/// UNVERIFIED: a real drag with a pointer. The payload and the move are what AnnoteChecks runs.
enum LibraryItemDrag {
    static let prefix = "annote-item:"
    static func payload(_ id: Int) -> String { prefix + String(id) }
    static func id(from text: String) -> Int? { text.hasPrefix(prefix) ? Int(text.dropFirst(prefix.count)) : nil }
    static func provider(_ id: Int) -> NSItemProvider { NSItemProvider(object: payload(id) as NSString) }

    /// The item number in the first provider that carries one.
    static func itemID(from providers: [NSItemProvider]) async -> Int? {
        for p in providers where p.canLoadObject(ofClass: NSString.self) {
            let s: String? = await withCheckedContinuation { c in
                _ = p.loadObject(ofClass: NSString.self) { obj, _ in c.resume(returning: obj as? String) }
            }
            if let s, let id = id(from: s) { return id }
        }
        return nil
    }
}

extension View {
    /// Makes the view a drop target for a dragged item: it moves the item into `project` and lights `state.dropProject` while over it.
    func takesItems(for project: String, state: LibraryState) -> some View {
        onDrop(of: [.plainText], isTargeted: Binding(get: { state.dropProject == project },
                                                     set: { over in if over { state.dropProject = project } else if state.dropProject == project { state.dropProject = nil } })) { providers in
            state.dropProject = nil
            Task { @MainActor in if let id = await LibraryItemDrag.itemID(from: providers) { state.moveItem(id, to: project) } }
            return true
        }
        .overlay { if state.dropProject == project { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false) } }
    }

    /// The right-click menu of a project: Rename, Thumbnail, Show project folder, Delete. Every entry also exists on the project's settings page.
    func projectMenu(_ id: String, state: LibraryState) -> some View { contextMenu { LibraryProjectMenuItems(state: state, project: id) } }
}

struct LibraryProjectMenuItems: View {
    let state: LibraryState
    let project: String
    private var model: AppModel { state.model }

    var body: some View {
        Button(Words.Library.renameProject) { state.beginProjectRename(project) }
        Menu(Words.Library.thumbnail) {
            Button(Words.Library.chooseFromProject) { state.beginThumbnailPick(project) }.disabled(model.images(in: project).isEmpty)
            Button(Words.Library.chooseImage) { Task { await state.chooseThumbnailImage(for: project) } }
            Button(Words.Library.useAutomatic) { state.chooseThumbnail(nil, for: project) }.disabled(!model.hasChosenThumbnail(project))
        }
        // Names every picture of this project that still has Annote's own title, newest 24 (owner, 2026-12-18). It runs from here and from nowhere else.
        Button(state.namer.isRunning ? Words.Library.stopNaming : Words.Library.nameFromPictures) {
            if state.namer.isRunning { state.namer.stop() } else { state.namer.start(model.items.filter { $0.project == project }) }
        }.disabled(!state.namer.isRunning && !state.namer.canName(model.items.filter { $0.project == project }))
        Divider()
        Button(Words.Library.showProjectFolder) { state.showFolder(of: project) }
        Divider()
        Button(Words.Library.deleteProject, role: .destructive) { state.askDeleteProject(project) }.disabled(!model.canDeleteProject)
    }
}
