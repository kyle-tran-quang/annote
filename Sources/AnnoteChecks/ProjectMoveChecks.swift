import AppKit
import SwiftUI
import AnnoteCore
@testable import AnnoteApp

// Moving an item between projects, the project thumbnail, the project right-click menu, and the full-window item page.
// Invented data only (LibRig). Windows are never shown: the state and the model are driven directly (see feedback-checks-stay-quiet).

@MainActor func projectMoveChecks() {
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    func id(_ rig: LibRig, _ name: String) -> String { rig.model.projects.first { $0.name == name }!.id }
    func projectJSON(_ rig: LibRig, _ p: String) -> [String: Any] {
        ((try? JSONSerialization.jsonObject(with: Data(contentsOf: rig.root.appendingPathComponent("\(p)/project.json")))) as? [String: Any]) ?? [:]
    }

    // ---- moving an item ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = id(rig, "Harbor"), f = id(rig, "Field notes"), s = id(rig, "Studio")
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let withPicture = rig.model.items.first { $0.project == h && $0.image != nil }!
        let imageFile = rig.root.appendingPathComponent("\(h)/\(withPicture.image!)")
        let active = rig.model.activeProject
        libCheck("move: setup, the item has a picture on disk", FileManager.default.fileExists(atPath: imageFile.path))
        st.open(item: withPicture.id)
        libCheck("move: an item opens as a page", st.showsItemPage && st.selectedID == withPicture.id)
        let nBefore = rig.model.items.count
        libCheck("move: the item goes to the other project", st.moveItem(withPicture.id, to: s))
        let moved = rig.model.items.first { $0.id == withPicture.id }
        libCheck("move: it is in the new project, keeps its number, and nothing was added or lost", moved?.project == s && moved?.id == withPicture.id && rig.model.items.count == nBefore)
        libCheck("move: the picture went with it", FileManager.default.fileExists(atPath: rig.root.appendingPathComponent("\(s)/\(withPicture.image!)").path) && !FileManager.default.fileExists(atPath: imageFile.path))
        libCheck("move: the page for an item that left the project in view closes", !st.showsItemPage && st.selectedID == nil)
        libCheck("move: it does not change the active project", rig.model.activeProject == active)
        let fresh = Vault(root: rig.root); try? fresh.reload()
        libCheck("move: a fresh read of the folder agrees", fresh.item(withPicture.id)?.project == s && fresh.item(withPicture.id)?.note == withPicture.note && fresh.item(withPicture.id)?.title == withPicture.title)
        libCheck("move: the same project again moves nothing", !st.moveItem(withPicture.id, to: s))
        libCheck("move: an unknown project moves nothing", !st.moveItem(withPicture.id, to: "nope") && rig.model.items.first { $0.id == withPicture.id }?.project == s)
        libCheck("move: an unknown item moves nothing", !st.moveItem(999_999, to: f))
        let comment = rig.model.comment(moved!)
        libCheck("move: Copy names the new project's picture path", comment.contains("/\(s)/images/") || moved!.kind == .note, comment)

        // All projects keeps the page open: the item is still in view there.
        rig.model.libraryProject = nil; st.projectChanged()
        let note = rig.model.items.first { $0.project == h && $0.kind == .note } ?? rig.model.items.first { $0.project == h }!
        st.open(item: note.id)
        libCheck("move: from All projects the page stays open on the same item", st.moveItem(note.id, to: f) && st.selectedID == note.id && st.showsItemPage)

        // A themes file never keeps a number the project no longer holds.
        rig.model.libraryProject = h; st.projectChanged()
        let other = rig.model.items.first { $0.project == h }!
        st.createTheme("Keep", adding: other.id)
        libCheck("move: setup, the theme holds the item", st.isIn(item: other.id, theme: "Keep"))
        st.moveItem(other.id, to: f)
        libCheck("move: the old project's theme no longer lists a moved item", !st.isIn(item: other.id, theme: "Keep") && st.items(of: st.themes.first { $0.name == "Keep" }!).isEmpty)
    }

    // ---- an item whose picture file is gone still moves, and a failed move leaves both halves where they were ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = id(rig, "Harbor"), s = id(rig, "Studio")
        let it = rig.model.items.first { $0.project == h && $0.image != nil }!
        try? FileManager.default.removeItem(at: rig.root.appendingPathComponent("\(h)/\(it.image!)"))
        libCheck("move: an item whose picture file is gone still moves", rig.model.move(it.id, to: s) && rig.model.items.first { $0.id == it.id }?.project == s)

        let other = rig.model.items.first { $0.project == h && $0.image != nil }!
        // The destination already holds a file of that name, so the item file cannot move. The picture must come back.
        let clash = rig.root.appendingPathComponent("\(s)/items/\(other.fileName)")
        try? "x".write(to: clash, atomically: true, encoding: .utf8)
        let pic = rig.root.appendingPathComponent("\(h)/\(other.image!)")
        let ok = rig.model.move(other.id, to: s)
        libCheck("move: a failed move reports false, keeps the item in its project and puts the picture back", !ok && rig.model.items.first { $0.id == other.id }?.project == h && FileManager.default.fileExists(atPath: pic.path)
                 && !FileManager.default.fileExists(atPath: rig.root.appendingPathComponent("\(s)/\(other.image!)").path))
        libCheck("move: the failure is told in the Library", rig.model.libraryError == Words.Library.moveItemFailed)
    }

    // ---- the drag payload ----
    do {
        libCheck("drag: the payload round-trips", LibraryItemDrag.id(from: LibraryItemDrag.payload(112)) == 112)
        libCheck("drag: Arrange's own payload is not an item move", LibraryItemDrag.id(from: "item:112") == nil && LibraryItemDrag.id(from: "section:2") == nil)
        libCheck("drag: text and a damaged payload are ignored", LibraryItemDrag.id(from: "112") == nil && LibraryItemDrag.id(from: "annote-item:abc") == nil && LibraryItemDrag.id(from: "") == nil)
    }

    // ---- the thumbnail ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        var h = id(rig, "Harbor"); let s = id(rig, "Studio")
        let st = LibraryState(model: rig.model)
        let pics = rig.model.images(in: h)
        libCheck("thumbnail: setup, Harbor has pictures", pics.count > 2)
        libCheck("thumbnail: automatic is the newest picture", rig.model.thumbnailURL(of: h) == rig.model.vault.imageURL(pics.first!) && !rig.model.hasChosenThumbnail(h))
        let pick = pics[2]
        libCheck("thumbnail: choosing one of the project's pictures", st.chooseThumbnail(pick, for: h) && rig.model.thumbnailURL(of: h) == rig.model.vault.imageURL(pick) && rig.model.hasChosenThumbnail(h))
        libCheck("thumbnail: it is written as a path in project.json beside name and About",
                 projectJSON(rig, h)["cover"] as? String == pick.image && projectJSON(rig, h)["name"] as? String == "Harbor" && projectJSON(rig, h)["version"] as? Int == 1)
        let again = Vault(root: rig.root); try? again.reload()
        libCheck("thumbnail: a fresh read of the folder agrees", again.projects.first { $0.id == h }?.cover == pick.image)
        h = rig.model.rename(project: h, to: "Harbor North") ?? h              // the folder is renamed too, so the id is new
        libCheck("thumbnail: a rename keeps it", h == "harbor-north" && rig.model.projects.first { $0.id == h }?.cover == pick.image && projectJSON(rig, h)["cover"] as? String == pick.image)
        libCheck("thumbnail: the picture's file went with the folder", rig.model.thumbnailURL(of: h).map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
        libCheck("thumbnail: setup, About saves", rig.model.setAbout("About text", in: h))
        libCheck("thumbnail: About keeps the thumbnail, and the thumbnail keeps About", projectJSON(rig, h)["cover"] as? String == pick.image && projectJSON(rig, h)["about"] as? String == "About text" && rig.model.projects.first { $0.id == h }?.cover == pick.image)
        let foreign = rig.model.images(in: h).last!
        rig.model.move(foreign.id, to: s)
        let foreignNow = rig.model.items.first { $0.id == foreign.id }!
        libCheck("thumbnail: a picture from another project is refused, and the choice is unchanged", foreignNow.project == s && !st.chooseThumbnail(foreignNow, for: h) && projectJSON(rig, h)["cover"] as? String == pick.image)
        libCheck("thumbnail: an item with no picture is refused", !st.chooseThumbnail(rig.model.items.first { $0.project == h && $0.image == nil }!, for: h))
        libCheck("thumbnail: Automatic removes the key", st.chooseThumbnail(nil, for: h) && projectJSON(rig, h)["cover"] == nil && !rig.model.hasChosenThumbnail(h))

        // The chosen picture is deleted: the thumbnail quietly goes back to automatic and nothing breaks.
        st.chooseThumbnail(pick, for: h)
        rig.model.delete(pick.id)
        libCheck("thumbnail: if the chosen picture is deleted the project falls back to automatic", !rig.model.hasChosenThumbnail(h) && rig.model.thumbnailURL(of: h) != nil)
        // The chosen picture moves to another project: the old project must not keep pointing at a file that left.
        let pick2 = rig.model.images(in: h)[1]
        st.chooseThumbnail(pick2, for: h)
        st.moveItem(pick2.id, to: s)
        libCheck("thumbnail: if the chosen picture moves away the project falls back to automatic", !rig.model.hasChosenThumbnail(h) && rig.model.thumbnailURL(of: h) != rig.model.vault.imageURL(rig.model.items.first { $0.id == pick2.id }!))

        // A hand-edited path never leaves the project folder.
        for bad in ["../x.png", "/etc/passwd", "images/../../x.png", "images/abc.png", "cover-/../x.png", "cover-1.jpg", "other/cover-1.png", ""] {
            libCheck("thumbnail: the path \"\(bad)\" is refused", !Vault.isCoverPath(bad) && (try? rig.vault.setCover(h, to: bad)) == nil)
        }
        libCheck("thumbnail: the two shapes are accepted", Vault.isCoverPath("images/112.png") && Vault.isCoverPath("cover-ab12cd34.png"))
        let url = rig.root.appendingPathComponent("\(h)/project.json")
        var o = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]
        o["cover"] = "../../etc/passwd"
        try? JSONSerialization.data(withJSONObject: o).write(to: url)
        rig.model.reload()
        libCheck("thumbnail: a path edited by hand to leave the folder is ignored", rig.model.vault.coverURL(rig.model.projects.first { $0.id == h }!) == nil && !rig.model.hasChosenThumbnail(h))
        o["cover"] = 7; try? JSONSerialization.data(withJSONObject: o).write(to: url); rig.model.reload()
        libCheck("thumbnail: a value that is not text is ignored", !rig.model.hasChosenThumbnail(h))
    }

    // ---- a custom thumbnail ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = id(rig, "Harbor")
        let st = LibraryState(model: rig.model)
        let src = rig.root.appendingPathComponent("picked.png")
        try? art(hue: 0.3, w: 400, h: 300).write(to: src)
        let before = try? Data(contentsOf: src)
        let itemsBefore = rig.model.items.filter { $0.project == h }.count
        st.pickOneImage = { src }
        let done = DispatchSemaphore(value: 0)
        var ok = false
        Task { @MainActor in ok = await st.chooseThumbnailImage(for: h); done.signal() }
        while done.wait(timeout: .now()) != .success { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        let name = projectJSON(rig, h)["cover"] as? String ?? ""
        libCheck("custom thumbnail: a picked image file is copied into the project and chosen", ok && name.hasPrefix("cover-") && rig.model.hasChosenThumbnail(h) && FileManager.default.fileExists(atPath: rig.root.appendingPathComponent("\(h)/\(name)").path))
        libCheck("custom thumbnail: the original is not moved or changed", FileManager.default.fileExists(atPath: src.path) && (try? Data(contentsOf: src)) == before)
        libCheck("custom thumbnail: it is a PNG", (try? Data(contentsOf: rig.root.appendingPathComponent("\(h)/\(name)")))?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)
        libCheck("custom thumbnail: it adds no item", rig.model.items.filter { $0.project == h }.count == itemsBefore)
        let first = name
        Task { @MainActor in ok = await st.chooseThumbnailImage(for: h); done.signal() }
        while done.wait(timeout: .now()) != .success { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        let second = projectJSON(rig, h)["cover"] as? String ?? ""
        libCheck("custom thumbnail: a second one has a new name and the first file is gone", second != first && !FileManager.default.fileExists(atPath: rig.root.appendingPathComponent("\(h)/\(first)").path) && FileManager.default.fileExists(atPath: rig.root.appendingPathComponent("\(h)/\(second)").path))
        let notImage = rig.root.appendingPathComponent("notes.png")
        try? "not a picture".write(to: notImage, atomically: true, encoding: .utf8)
        st.pickOneImage = { notImage }
        Task { @MainActor in ok = await st.chooseThumbnailImage(for: h); done.signal() }
        while done.wait(timeout: .now()) != .success { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        libCheck("custom thumbnail: a file that is not an image is refused, said so, and the thumbnail is unchanged", !ok && rig.model.libraryError == Words.Library.thumbnailRefused && projectJSON(rig, h)["cover"] as? String == second)
        st.pickOneImage = { nil }
        Task { @MainActor in ok = await st.chooseThumbnailImage(for: h); done.signal() }
        while done.wait(timeout: .now()) != .success { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        libCheck("custom thumbnail: cancelling the file panel changes nothing", !ok && projectJSON(rig, h)["cover"] as? String == second)
        st.chooseThumbnail(nil, for: h)
        libCheck("custom thumbnail: Automatic after a custom one clears the key", projectJSON(rig, h)["cover"] == nil)
        // Handing off and the project folder never see the custom file as an item.
        let fresh = Vault(root: rig.root); try? fresh.reload()
        libCheck("custom thumbnail: the file is not an item", fresh.items.filter { $0.project == h }.count == rig.model.items.filter { $0.project == h }.count)
    }

    // ---- the island's choice is kept, and the Library follows it ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = id(rig, "Harbor"), s = id(rig, "Studio")
        rig.model.setActive(h)
        rig.model.setActive(s)
        libCheck("island: a project chosen in the panel is remembered across a relaunch", UserDefaults(suiteName: rig.suite)!.string(forKey: "active") == s)
        let relaunched = AppModel(vault: Vault(root: rig.root), clipboard: rig.clip, front: LibFront(), capture: LibCapture(), hotkeys: LibKeys(), systemShortcuts: LibSys(), corners: LibCorners(), scheduler: LibSched(), defaults: rig.defaults)
        relaunched.start()
        libCheck("island: the next launch saves into the project that was chosen", relaunched.activeProject == s)
        let c = LibraryWindowController(model: rig.model)
        libCheck("island: the Library opens on the project chosen in the island", rig.model.libraryProject == s)
        rig.model.setActive(h)
        c.show()
        libCheck("island: a project chosen after that is shown the next time the Library comes forward", c.state.projectID == h)
        c.state.select(project: s)
        c.show()
        libCheck("island: bringing the Library forward again keeps the project the user looked at", c.state.projectID == s && rig.model.activeProject == h)
        c.window?.close()
    }

    // ---- the project's right-click menu ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = id(rig, "Harbor"), f = id(rig, "Field notes")
        let st = LibraryState(model: rig.model)
        let active = rig.model.activeProject
        st.beginProjectRename(f)
        libCheck("project menu: Rename shows that project's page and asks for the name field", st.projectID == f && st.page == .project && st.focusName && st.nameDraft == "Field notes")
        libCheck("project menu: Rename does not make it the active project", rig.model.activeProject == active)
        st.nameDraft = "Field work"
        libCheck("project menu: the name is saved by the page's own field", st.commitProjectName() && rig.model.name(of: "field-work") == "Field work")
        libCheck("project menu: the page stays on the project it renamed", st.projectID == "field-work" && st.nameDraft == "Field work")
        st.leaveProjectSettings()
        libCheck("project menu: leaving the page clears the pending requests", !st.focusName && !st.pickingThumbnail)
        st.beginThumbnailPick(h)
        libCheck("project menu: Thumbnail opens the page with the picker showing", st.projectID == h && st.page == .project && st.pickingThumbnail)
        st.select(project: f)
        libCheck("project menu: choosing another project closes the picker", !st.pickingThumbnail)
        st.askDeleteProject(h)
        libCheck("project menu: Delete opens the same alert as the page, and deletes nothing yet", st.confirmingDelete && st.projectID == h && rig.model.projects.contains { $0.id == h })
        st.confirmingDelete = false
        st.leaveProjectSettings()

        // The only project cannot be deleted from the menu either.
        let solo = LibRig(populate: false); defer { solo.cleanup() }
        let ss = LibraryState(model: solo.model)
        ss.askDeleteProject(solo.model.projects.first!.id)
        libCheck("project menu: Delete does nothing on the only project", !ss.confirmingDelete && solo.model.projects.count == 1)
    }

    // ---- the item page ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = id(rig, "Harbor"), f = id(rig, "Field notes")
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let items = rig.model.items.filter { $0.project == h }
        let it = items[3]
        libCheck("page: nothing selected, no page", !st.showsItemPage)
        st.open(item: it.id)
        libCheck("page: opening an item fills the window and does not open the side pane", st.showsItemPage && st.pane == .detail)
        libCheck("page: the carousel holds every item of the project, once, in timeline order", st.carousel(for: it).map(\.id) == items.map(\.id))
        libCheck("page: the carousel of an item in another project holds that project's items", st.carousel(for: rig.model.items.first { $0.project == f }!).allSatisfy { $0.project == f })
        let next = items[4]
        st.open(item: next.id)
        libCheck("page: a click in the carousel opens that item in the same page", st.showsItemPage && st.selectedID == next.id)
        st.closeItem()
        libCheck("page: Back closes the page and keeps the project and the scroll state", !st.showsItemPage && st.projectID == h && st.selectedID == nil)
        st.open(item: 999_999)
        libCheck("page: an unknown number opens nothing", !st.showsItemPage)
        st.open(item: it.id); st.openAsk()
        libCheck("page: Ask takes the side pane and closes the page", !st.showsItemPage && st.pane == .ask)
        st.pane = .detail
        st.open(item: it.id); st.showSettings()
        libCheck("page: Settings is not drawn under an item page", !st.showsItemPage)
        st.leaveSettings()
        st.open(item: it.id); rig.model.delete(it.id);
        libCheck("page: deleting the open item closes the page", !st.showsItemPage)
        rig.model.undoLast()
        st.open(item: items[0].id); st.select(project: f)
        libCheck("page: choosing another project closes it", !st.showsItemPage)
    }
}
