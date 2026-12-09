import AppKit
import AnnoteCore
@testable import AnnoteApp

// Renaming a project renames its folder in Finder (PRD 5.18). A project's id is its folder name, so a rename gives it a new id and
// everything that held the old one has to follow. Each check is meant to be able to fail on the obvious wrong version:
// rename only project.json, forget the id, or let two projects meet in one folder. Invented data only (LibRig, a temp folder).

@MainActor func projectFolderChecks() {
    let fm = FileManager.default
    func folders(_ rig: LibRig) -> Set<String> {
        Set(((try? fm.contentsOfDirectory(atPath: rig.root.path)) ?? []).filter { fm.fileExists(atPath: rig.root.appendingPathComponent($0).appendingPathComponent("project.json").path) })
    }
    func name(_ rig: LibRig, _ id: String) -> String? {
        (try? JSONSerialization.jsonObject(with: Data(contentsOf: rig.root.appendingPathComponent(id).appendingPathComponent("project.json"))) as? [String: Any])?["name"] as? String
    }
    func pid(_ rig: LibRig, _ n: String) -> String { rig.model.projects.first { $0.name == n }!.id }

    // ---- the folder follows the name ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = pid(rig, "Harbor"), n = rig.model.itemCount(in: h)
        let imageFile = rig.model.items.first { $0.project == h && $0.image != nil }!
        let new = rig.model.rename(project: h, to: "  Harbor North ")
        libCheck("folder: the new id is the new folder name", new == "harbor-north", new ?? "nil")
        libCheck("folder: the old folder is gone and the new one is there", !fm.fileExists(atPath: rig.root.appendingPathComponent(h).path) && folders(rig).contains("harbor-north"))
        libCheck("folder: project.json says the new name", name(rig, "harbor-north") == "Harbor North")
        libCheck("folder: every item and picture came along", rig.model.itemCount(in: "harbor-north") == n && rig.model.itemCount(in: h) == 0)
        libCheck("folder: the picture is on disk under the new folder", rig.model.vault.imageURL(rig.model.items.first { $0.id == imageFile.id }!).map { fm.fileExists(atPath: $0.path) } ?? false)
        let fresh = Vault(root: rig.root); try? fresh.reload()
        libCheck("folder: a fresh read of the save folder agrees", fresh.projects.contains { $0.id == "harbor-north" && $0.name == "Harbor North" } && !fresh.projects.contains { $0.id == h } && fresh.items.filter { $0.project == "harbor-north" }.count == n)
        libCheck("folder: Copy points at the new folder", rig.model.comment(rig.model.items.first { $0.id == imageFile.id }!).contains("/harbor-north/images/") || imageFile.kind == .note)
        libCheck("folder: a name that gives the same folder renames nothing on disk and keeps the id", rig.model.rename(project: "harbor-north", to: "Harbor  North!") == "harbor-north" && folders(rig).contains("harbor-north") && name(rig, "harbor-north") == "Harbor  North!")
    }

    // ---- two names that make one folder ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let f = pid(rig, "Field notes"), harborCount = rig.model.itemCount(in: "harbor"), fieldCount = rig.model.itemCount(in: f), projectCount = rig.model.projects.count
        // "Harbor!" is a different name from "Harbor" (so it is allowed) but it makes the same folder name as the project that is there.
        let id = rig.model.rename(project: f, to: "Harbor!")
        libCheck("clash: a different name that makes an existing folder name gets -2, and no project is overwritten", id == "harbor-2" && folders(rig).contains("harbor") && name(rig, "harbor") == "Harbor", id ?? "nil")
        libCheck("clash: both projects keep every item, and no project was added or lost", rig.model.projects.count == projectCount && rig.model.itemCount(in: "harbor") == harborCount && rig.model.itemCount(in: "harbor-2") == fieldCount && fieldCount > 0, "now \(rig.model.itemCount(in: "harbor")) and \(rig.model.itemCount(in: "harbor-2")), before \(harborCount) and \(fieldCount)")
        let again = rig.model.rename(project: "harbor-2", to: "Harbor?")
        libCheck("clash: a project that already holds -2 keeps it when its name changes again", again == "harbor-2", again ?? "nil")
        let third = pid(rig, "Studio")
        libCheck("clash: a third project takes -3", rig.model.rename(project: third, to: "Harbor.") == "harbor-3")
    }

    // ---- the same name in other letters is a clash in the app, and nothing moves ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let f = pid(rig, "Field notes"), before = folders(rig)
        libCheck("clash: another project's name in other letters is refused", rig.model.rename(project: f, to: "  HARBOR ") == nil)
        libCheck("clash: and no folder moved", folders(rig) == before)
        libCheck("clash: an empty name is refused", rig.model.rename(project: f, to: "   ") == nil && folders(rig) == before)
        libCheck("clash: an unknown project is refused", rig.model.rename(project: "nope", to: "Whatever") == nil && folders(rig) == before)
        libCheck("clash: a refusal says nothing in the Library", rig.model.libraryError == nil)
        // Case alone: the same project written another way. Folder names are lower case, so this must not trip over itself.
        libCheck("clash: a project can change only the case of its name", rig.model.rename(project: f, to: "FIELD NOTES") == f && name(rig, f) == "FIELD NOTES")
    }

    // ---- something that is not a project is in the way ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let f = pid(rig, "Field notes")
        try? fm.createDirectory(at: rig.root.appendingPathComponent("brand-new"), withIntermediateDirectories: true)
        try? "x".write(to: rig.root.appendingPathComponent("brand-new/keep.txt"), atomically: true, encoding: .utf8)
        let id = rig.model.rename(project: f, to: "Brand new")
        libCheck("in the way: a folder that is not a project is never merged into or replaced", id == "brand-new-2" && (try? String(contentsOf: rig.root.appendingPathComponent("brand-new/keep.txt"), encoding: .utf8)) == "x", id ?? "nil")
        try? "x".write(to: rig.root.appendingPathComponent("plain"), atomically: true, encoding: .utf8)
        libCheck("in the way: a plain file with the name is not replaced either", rig.model.rename(project: "brand-new-2", to: "Plain") == "plain-2" && (try? String(contentsOf: rig.root.appendingPathComponent("plain"), encoding: .utf8)) == "x")
    }

    // ---- what the model holds by id follows ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = pid(rig, "Harbor"), s = pid(rig, "Studio")
        rig.model.setActive(h); rig.model.libraryProject = h
        let new = rig.model.rename(project: h, to: "Harbor North")!
        libCheck("follow: the active project is the renamed one", rig.model.activeProject == new && rig.model.activeName == "Harbor North")
        libCheck("follow: the Library's project is the renamed one", rig.model.libraryProject == new)
        libCheck("follow: the active project is remembered under the new id, so the next launch finds it", rig.defaults.string(forKey: "active") == new)
        let relaunched = AppModel(vault: Vault(root: rig.root), clipboard: rig.clip, front: LibFront(), capture: LibCapture(), hotkeys: LibKeys(), systemShortcuts: LibSys(), corners: LibCorners(), scheduler: LibSched(), defaults: rig.defaults)
        relaunched.start()
        libCheck("follow: a relaunch saves into the renamed project", relaunched.activeProject == new)
        libCheck("follow: a project that was not active stays not active", rig.model.rename(project: s, to: "Studio 2") != nil && rig.model.activeProject == new && rig.model.libraryProject == new)
        let item = try? rig.model.vault.add(kind: .note, title: "t", props: Props(), note: "saved after", project: new, created: LibRig.now); rig.model.reload()
        libCheck("follow: a save after a rename lands in the new folder", item.map { FileManager.default.fileExists(atPath: rig.root.appendingPathComponent("\(new)/items/\($0.fileName)").path) } ?? false)
    }

    // ---- About typed before a rename is not lost ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = pid(rig, "Harbor")
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged(); st.showProjectSettings()
        st.aboutDraft = "Typed, not yet saved"
        st.nameDraft = "Harbor North"
        libCheck("about: the name saves", st.commitProjectName() && st.projectID == "harbor-north")
        libCheck("about: the field still belongs to the project", st.aboutProject == "harbor-north")
        libCheck("about: the text typed before the rename is saved in the new folder", st.commitAbout() && rig.model.about(of: "harbor-north") == "Typed, not yet saved")
        let fresh = Vault(root: rig.root); try? fresh.reload()
        libCheck("about: and it is on disk, in one place", fresh.projects.first { $0.id == "harbor-north" }?.about == "Typed, not yet saved" && !FileManager.default.fileExists(atPath: rig.root.appendingPathComponent(h).path))
        st.aboutDraft = "Typed after"; st.aboutEdited()
        libCheck("about: text typed after the rename saves too", st.commitAbout() && rig.model.about(of: "harbor-north") == "Typed after")
    }

    // ---- Arrange, Ask and the name field follow ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = pid(rig, "Harbor")
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let it = rig.model.items.first { $0.project == h }!
        st.arrange.place(it.id)
        libCheck("arrange: setup, an item is in the story", st.arrange.inStory(it.id))
        st.nameDraft = "Harbor North"; _ = st.commitProjectName()
        libCheck("arrange: the story went with the folder", st.arrange.inStory(it.id) && FileManager.default.fileExists(atPath: rig.root.appendingPathComponent("harbor-north/stories/story.md").path))
        let other = rig.model.items.first { $0.project == "harbor-north" && $0.id != it.id }!
        st.arrange.place(other.id)
        libCheck("arrange: an edit after a rename is saved, not refused", st.arrange.inStory(other.id) && (try? String(contentsOf: rig.root.appendingPathComponent("harbor-north/stories/story.md"), encoding: .utf8))?.contains("#\(other.id)") == true)
        libCheck("name field: shows the new name, not a folder name", st.nameDraft == "Harbor North")
        // Themes live in the folder too.
        st.createTheme("Keep", adding: it.id)
        libCheck("themes: setup, the theme is saved", st.isIn(item: it.id, theme: "Keep"))
        st.nameDraft = "Harbor East"; _ = st.commitProjectName()
        st.reloadThemes()
        libCheck("themes: a theme comes along with the folder", st.isIn(item: it.id, theme: "Keep") && FileManager.default.fileExists(atPath: rig.root.appendingPathComponent("harbor-east/themes.json").path))
    }

    // ---- Handoff is for the new folder ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = pid(rig, "Harbor")
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged(); st.showProjectSettings()
        st.handoff?.choose(.thisWeek)
        let oldFolder = rig.root.appendingPathComponent(h).appendingPathComponent("handoff")
        st.handoff?.copyPrompt()
        libCheck("handoff: setup, a folder is written under the old name", fm.fileExists(atPath: oldFolder.path))
        st.nameDraft = "Harbor North"; _ = st.commitProjectName()
        libCheck("handoff: the controller is for the renamed project", st.handoff?.projectID == "harbor-north" && st.handoff?.projectName == "Harbor North")
        libCheck("handoff: the scope the user chose is kept", st.handoff?.scope == .thisWeek)
        libCheck("handoff: the folder shown is under the new name", st.handoff?.folderPath.contains("harbor-north") == true && st.handoff?.folderPath.contains("/\(h)/") == false, st.handoff?.folderPath ?? "nil")
        libCheck("handoff: the old handoff folder moved with the project", !fm.fileExists(atPath: oldFolder.path) && fm.fileExists(atPath: rig.root.appendingPathComponent("harbor-north/handoff").path))
        st.handoff?.copyPrompt()
        let said = rig.clip.text ?? ""
        libCheck("handoff: the prompt names the new project and the new path", said.contains("Harbor North") && said.contains("harbor-north") && !said.contains("/\(h)/"), said)
        libCheck("handoff: nothing is written under the old name", !fm.fileExists(atPath: rig.root.appendingPathComponent(h).path))
    }

    // ---- a delete with Undo pending, then a rename ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let trash = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-trash-\(UUID().uuidString)"); defer { try? fm.removeItem(at: trash) }
        rig.vault.trasher = Vault.fakeTrash(trash)
        let h = pid(rig, "Harbor")
        let victim = rig.model.items.first { $0.project == h }!
        rig.model.delete(victim.id)
        let new = rig.model.rename(project: h, to: "Harbor North")!
        libCheck("undo: the deleted item is told about the new folder", rig.model.deletedItems.first?.item.project == new)
        libCheck("undo: Undo puts it in the renamed folder, and the old folder is not made again", rig.model.undoDelete() == victim.id && fm.fileExists(atPath: rig.root.appendingPathComponent("\(new)/items/\(victim.fileName)").path) && !fm.fileExists(atPath: rig.root.appendingPathComponent(h).path))
    }

    // ---- a project deleted a moment ago keeps its folder name for Undo ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let trash = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-trash-\(UUID().uuidString)"); defer { try? fm.removeItem(at: trash) }
        rig.vault.trasher = Vault.fakeTrash(trash)
        let f = pid(rig, "Field notes"), s = pid(rig, "Studio")
        libCheck("deleted: setup, the project is deleted", rig.model.deleteProject(s))
        let id = rig.model.rename(project: f, to: "Studio")
        libCheck("deleted: a new name that matches the deleted folder takes -2, so Undo has its place", id == "studio-2", id ?? "nil")
        libCheck("deleted: Undo brings the deleted project back whole", rig.model.undoDeleteProject() == s && fm.fileExists(atPath: rig.root.appendingPathComponent(s).appendingPathComponent("project.json").path) && rig.model.projects.contains { $0.id == s } && rig.model.projects.contains { $0.id == "studio-2" })
    }

    // ---- failures leave the name and the folder agreeing ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = pid(rig, "Harbor"), before = folders(rig)
        let pj = rig.root.appendingPathComponent(h).appendingPathComponent("project.json")
        let good = try? Data(contentsOf: pj)
        try? "{ not json".data(using: .utf8)!.write(to: pj)
        rig.model.reload()
        var threw = false
        do { _ = try rig.vault.renameProject(h, to: "Harbor North") } catch { threw = true }
        libCheck("failure: an unreadable project.json throws before anything is moved", threw && fm.fileExists(atPath: rig.root.appendingPathComponent(h).path) && !fm.fileExists(atPath: rig.root.appendingPathComponent("harbor-north").path))
        if let good { try? good.write(to: pj) }
        rig.model.reload()

        // The parent folder cannot be written: the move fails, nothing changes, and the Library says so.
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: rig.root.path)
        let r = rig.model.rename(project: h, to: "Harbor North")
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: rig.root.path)
        libCheck("failure: a save folder that cannot be written changes nothing", r == nil && folders(rig) == before && rig.model.name(of: h) == "Harbor" && rig.model.activeProject != "harbor-north")
        libCheck("failure: and the Library says what to do", rig.model.libraryError == Words.Library.renameFailed, rig.model.libraryError ?? "nil")
        libCheck("failure: the id the app holds still points at a folder that is there", fm.fileExists(atPath: rig.root.appendingPathComponent(rig.model.activeProject).path))
    }

    // ---- a name that is only symbols or a very long name still gives a safe folder ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let f = pid(rig, "Field notes")
        let a = rig.model.rename(project: f, to: "../../etc/passwd")!
        libCheck("safe: a name with slashes and dots never leaves the save folder", a == "etc-passwd" && folders(rig).contains("etc-passwd") && !fm.fileExists(atPath: rig.root.deletingLastPathComponent().appendingPathComponent("etc").path), a)
        let b = rig.model.rename(project: a, to: "!!!")!
        libCheck("safe: a name with no letters or digits gets the plain word project", b == "project", b)
        let long = String(repeating: "Harbor ", count: 20)
        let c = rig.model.rename(project: b, to: long)!
        libCheck("safe: a very long name is cut to a folder name that the disk accepts", c.count <= 48 && folders(rig).contains(c), "\(c.count)")
        libCheck("safe: the full name is still the project's name", rig.model.name(of: c) == long.trimmingCharacters(in: .whitespaces))
    }

    // ---- First run and Settings go through the same rename ----
    do {
        let rig = LibRig(populate: false); defer { rig.cleanup() }
        let first = rig.model.activeProject
        rig.model.renameActive("Harbor")
        libCheck("first run: naming the first project renames its folder and keeps it active", rig.model.activeProject == "harbor" && folders(rig) == ["harbor"] && !fm.fileExists(atPath: rig.root.appendingPathComponent(first).path), "\(rig.model.activeProject)")
        let second = try! rig.vault.createProject("Studio"); rig.model.reload()
        rig.model.renameActive("studio")
        libCheck("settings: a name that another project has is refused here as well", rig.model.activeName == "Harbor" && folders(rig) == ["harbor", second.id])
    }
}
