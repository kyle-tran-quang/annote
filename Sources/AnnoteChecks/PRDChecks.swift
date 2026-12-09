import AppKit
import AnnoteCore
@testable import AnnoteApp

// Checks for PRD 5.9 and 5.12 to 5.18: star, rename, the Undo stack, delete project, copy image, the Library screenshot, the save folder,
// Arrange and its story file, Hand off Story, Ask, theme suggestions, and the words. Invented content only. No network and no real model:
// the local model is a fake transport. No real Trash: the Trash is a temp folder.

/// A scripted local model. Records what it was sent, so a check can prove what the model was and was not given.
final class FakeModelServer: @unchecked Sendable {
    var tags: Result<String, LocalModelError> = .success(#"{"models":[{"name":"qwen3.5:4b","size":3973305013}]}"#)
    var chat: Result<String, LocalModelError> = .success(#"{"message":{"role":"assistant","content":"Fine."}}"#)
    private(set) var sent: [(path: String, body: String)] = []
    func transport() -> LocalTransport {
        return { [self] path, body in
            sent.append((path, body.flatMap { String(data: $0, encoding: .utf8) } ?? ""))
            let r = path == "/api/tags" ? tags : chat
            switch r { case .success(let s): return Data(s.utf8); case .failure(let e): throw e }
        }
    }
    static func answer(_ text: String) -> Result<String, LocalModelError> {
        let o: [String: Any] = ["message": ["role": "assistant", "content": text]]
        return .success(String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self))
    }
}

/// Holds a model request until a check opens it, so a check can leave the Library or close the window while one is still running.
final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        await withCheckedContinuation { c in
            lock.lock()
            if isOpen { lock.unlock(); c.resume() } else { waiting.append(c); lock.unlock() }
        }
    }
    func open() {
        lock.lock(); isOpen = true; let w = waiting; waiting = []; lock.unlock()
        for c in w { c.resume() }
    }
}

@MainActor final class PngClipboard: Clipboard {
    var text: String?; var image: Data?; var reads = 0, writes: [String] = []; var pngs: [(Data, String?)] = []
    func readString() -> String? { reads += 1; return text }
    func readImage() -> Data? { image }
    func write(_ s: String) { text = s; writes.append(s) }
    func write(png: Data, text: String?) { pngs.append((png, text)) }
}

@MainActor func prdChecks() async {
    func harbor(_ rig: LibRig) -> String { rig.model.projects.first { $0.name == "Harbor" }!.id }
    func studio(_ rig: LibRig) -> String { rig.model.projects.first { $0.name == "Studio" }!.id }
    func fieldNotes(_ rig: LibRig) -> String { rig.model.projects.first { $0.name == "Field notes" }!.id }
    func tempTrash() -> URL { URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-trash-\(UUID().uuidString)") }
    func rawFile(_ rig: LibRig, _ i: Item) -> String { (try? String(contentsOf: rig.root.appendingPathComponent(i.project).appendingPathComponent("items").appendingPathComponent(i.fileName), encoding: .utf8)) ?? "" }

    // =========================================================================================== star and the item file version (5.17, 7)
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let it = rig.model.items.first { $0.project == harbor(rig) }!
        libCheck("star: a new item is not starred and its file is version 1 with no starred key", !it.starred && rawFile(rig, it).contains("version: 1\n") && !rawFile(rig, it).contains("starred"))
        rig.model.setStarred(it.id, true)
        let on = rawFile(rig, rig.model.items.first { $0.id == it.id }!)
        libCheck("star: a starred item is version 2 and carries starred: true", on.contains("version: 2\n") && on.contains("starred: true\n") && !on.contains("version: 1\n"), on)
        let fresh = Vault(root: rig.root); try? fresh.reload()
        libCheck("star: it survives a rebuild from disk", fresh.item(it.id)?.starred == true)
        rig.model.setStarred(it.id, false)
        let off = rawFile(rig, rig.model.items.first { $0.id == it.id }!)
        libCheck("star: un-starring writes it back as version 1 with no key", off.contains("version: 1\n") && !off.contains("starred"), off)
        // A version 1 file with a stray starred key reads as not starred (PRD 7).
        let stray = ItemFile.encode(it).replacingOccurrences(of: "---\n\n", with: "starred: true\n---\n\n")
        libCheck("star: a version 1 file reads as not starred even with a stray key", ItemFile.decode(stray, project: "p", fileName: "f")?.starred == false)
        libCheck("star: a version above this build is skipped, never half read", ItemFile.decode(ItemFile.encode(it).replacingOccurrences(of: "version: 1", with: "version: 3"), project: "p", fileName: "f") == nil)
        // The star feeds nothing else (Copy, Summary).
        let before = rig.model.comment(it); rig.model.setStarred(it.id, true)
        libCheck("star: Copy ignores it", rig.model.comment(rig.model.items.first { $0.id == it.id }!) == before)
        // The Digest holds whole items, which differ by `starred`, so compare what it decides: the section of each item and the text written.
        let starred = rig.model.items.first { $0.id == it.id }!
        let a = Digest([starred]), b = Digest([it])
        libCheck("star: the Summary ignores it", starred.starred && !it.starred && a.shipped.map(\.id) == b.shipped.map(\.id) && a.decided.map(\.id) == b.decided.map(\.id) && a.noNote.map(\.id) == b.noNote.map(\.id)
                 && a.markdown(week: WeekID(year: 2026, week: 50), project: "Harbor") == b.markdown(week: WeekID(year: 2026, week: 50), project: "Harbor"))
    }

    // =========================================================================================== rename (5.16)
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let it = rig.model.items.first { $0.project == harbor(rig) && $0.kind == .image }!
        let comment = rig.model.comment(it), file = it.fileName
        libCheck("rename: a new title is saved", rig.model.rename(it.id, to: "  Final   checkout  ") && rig.model.items.first { $0.id == it.id }?.title == "Final checkout")
        libCheck("rename: Copy does not change (it never reads the title)", rig.model.comment(rig.model.items.first { $0.id == it.id }!) == comment)
        libCheck("rename: the file keeps its name, so its slug goes stale", rig.model.items.first { $0.id == it.id }?.fileName == file)
        libCheck("rename: an empty Return keeps the old title", !rig.model.rename(it.id, to: "   ") && rig.model.items.first { $0.id == it.id }?.title == "Final checkout")
        libCheck("rename: a title is one line cut at 80", { _ = rig.model.rename(it.id, to: "a\nb " + String(repeating: "x", count: 200)); let t = rig.model.items.first { $0.id == it.id }!.title; return t.count <= 80 && !t.contains("\n") }())
        let fresh = Vault(root: rig.root); try? fresh.reload()
        libCheck("rename: it is on disk", fresh.item(it.id)?.title == rig.model.items.first { $0.id == it.id }?.title)
        libCheck("rename: the day heading follows the newest item's title", {
            let g = LibraryGrouping(now: LibRig.now), day = rig.model.items.filter { Calendar.current.isDate($0.created, inSameDayAs: it.created) }
            return g.groups(day, by: .day).first?.heading == g.shortDate(it.created) }())
        // The Summary and the Hand off log read kind, properties and note, never the title.
        let h = HandoffBuilder(vaultRoot: rig.root, now: LibRig.now)
        let r = try? h.build(projectID: harbor(rig), projectName: "Harbor", items: rig.model.items, scope: .everything, comment: { rig.model.comment($0) })
        let md = (try? String(contentsOf: r!.folder.appendingPathComponent("HANDOFF.md"), encoding: .utf8)) ?? ""
        libCheck("rename: the Hand off log does not carry the new title", !md.contains("Final checkout"))
    }

    // =========================================================================================== the Undo stack (5.17)
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let sched = rig.model.scheduler as! LibSched
        let two = Array(rig.model.items.filter { $0.project == harbor(rig) && $0.image != nil }.prefix(2))
        rig.model.setStarred(two[0].id, true)
        let a = rig.model.items.first { $0.id == two[0].id }!, b = two[1]
        rig.model.delete(a.id); rig.model.delete(b.id)
        libCheck("undo: two deletes inside 6 seconds both stay undoable", rig.model.deletedItems.count == 2 && rig.model.deletedItem?.id == b.id)
        libCheck("undo: the bar names the newest", rig.model.undoBar == .item(b.id))
        libCheck("undo: Undo restores the newest first", rig.model.undoDelete() == b.id && rig.model.items.contains { $0.id == b.id } && !rig.model.items.contains { $0.id == a.id })
        libCheck("undo: the second Undo brings back the first, with its picture and star", rig.model.undoDelete() == a.id
                 && rig.model.items.first { $0.id == a.id }?.starred == true && FileManager.default.fileExists(atPath: rig.root.appendingPathComponent("\(a.project)/\(a.image!)").path))
        libCheck("undo: nothing is left to undo", rig.model.undoBar == nil && rig.model.undoDelete() == nil)
        rig.model.delete(a.id); sched.pending["undo-delete"]?()
        libCheck("undo: after 6 seconds the stack is cleared", rig.model.deletedItems.isEmpty && !rig.model.items.contains { $0.id == a.id })
        // Restoring never selects.
        let st = LibraryState(model: rig.model); rig.model.libraryProject = harbor(rig); st.projectChanged()
        rig.model.delete(b.id); st.undo()
        libCheck("undo: the bar's Undo restores without selecting", st.selectedID == nil && rig.model.items.contains { $0.id == b.id })
        // Deleting from a card does not open the detail.
        let c = rig.model.items.first { $0.project == harbor(rig) }!
        st.selectedID = nil; st.deleteItem(c.id)
        libCheck("undo: a card's Delete does not select anything", st.selectedID == nil)
    }

    // =========================================================================================== delete project (5.18)
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let trash = tempTrash(); defer { try? FileManager.default.removeItem(at: trash) }
        rig.vault.trasher = Vault.fakeTrash(trash)
        let sched = rig.model.scheduler as! LibSched
        let h = harbor(rig), s = studio(rig), n = rig.model.itemCount(in: h)
        let studioItem = try! rig.vault.add(kind: .note, title: "S", props: Props(), note: "s", project: s, created: LibRig.now); rig.model.reload()
        rig.model.setActive(h)
        let highest = rig.model.items.map(\.id).max()!
        libCheck("delete project: the alert's count is the project's items", n > 0 && n == rig.model.items.filter { $0.project == h }.count)
        libCheck("delete project: the replacement is the project holding the newest item", rig.model.replacementProject(afterDeleting: h)?.id == s)
        let st = LibraryState(model: rig.model); rig.model.libraryProject = h; st.projectChanged()
        st.showProjectSettings()
        libCheck("delete project: the alert names the new place saves will go when the project is active", st.deleteAlertExtra == Words.Library.savesWillGo("Studio"))
        // A pending item Undo of that project goes with it.
        let pending = rig.model.items.first { $0.project == h }!; rig.model.delete(pending.id)
        st.confirmDeleteProject()
        libCheck("delete project: the folder is gone from the save folder and in the Trash", !FileManager.default.fileExists(atPath: rig.root.appendingPathComponent(h).path)
                 && ((try? FileManager.default.contentsOfDirectory(atPath: trash.path)) ?? []).contains { $0.hasSuffix("-\(h)") && FileManager.default.fileExists(atPath: trash.appendingPathComponent($0).appendingPathComponent("project.json").path) })
        libCheck("delete project: it leaves the list and its items leave the index", !rig.model.projects.contains { $0.id == h } && !rig.model.items.contains { $0.project == h })
        libCheck("delete project: saves go to the project holding the newest item", rig.model.activeProject == s)
        libCheck("delete project: the Library clears its project, selection and page", st.projectID == nil && st.selectedID == nil && st.page == .library)
        libCheck("delete project: pending item Undos of that project are cleared", rig.model.deletedItems.allSatisfy { $0.item.project != h })
        libCheck("delete project: the one Undo bar names the project", rig.model.undoBar == .project("Harbor"))
        // Numbers are not reused, even if vault.json is lost afterwards.
        try? FileManager.default.removeItem(at: rig.root.appendingPathComponent("vault.json"))
        let again = Vault(root: rig.root); try? again.reload()
        let next = try! again.add(kind: .note, title: "N", props: Props(), project: s)
        libCheck("delete project: a deleted number is not reissued, even if vault.json is lost afterwards", next.id > highest, "next=\(next.id) highest=\(highest)")
        // Undo moves the folder back and never changes the active project.
        rig.model.reload()
        let active = rig.model.activeProject
        libCheck("delete project: Undo moves the folder back", rig.model.undoDeleteProject() == h && rig.model.projects.contains { $0.id == h } && rig.model.itemCount(in: h) > 0)
        libCheck("delete project: Undo does not change the active project", rig.model.activeProject == active)
        // After 6 seconds there is no Undo.
        _ = rig.model.deleteProject(h); sched.pending["undo-project"]?()
        libCheck("delete project: after 6 seconds its Undo is gone", rig.model.deletedProject == nil && rig.model.undoDeleteProject() == nil)
        _ = studioItem
    }
    do {  // the only project, and a failure
        let rig = LibRig(populate: false); defer { rig.cleanup() }
        let only = rig.model.projects[0].id
        libCheck("delete project: off on the only project", !rig.model.canDeleteProject && !rig.model.deleteProject(only) && rig.model.projects.count == 1)
        _ = try? rig.vault.createProject("Second"); rig.model.reload()
        rig.vault.trasher = { _ in throw CocoaError(.fileWriteNoPermission) }
        let count = rig.model.projects.count
        libCheck("delete project: a failure removes nothing and says so in the Library", !rig.model.deleteProject(only) && rig.model.projects.count == count && rig.model.libraryError == Words.Library.deleteProjectFailed)
    }

    // =========================================================================================== copy image (5.17)
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let clip = PngClipboard()
        let m = AppModel(vault: rig.vault, clipboard: clip, front: LibFront(), capture: LibCapture(), hotkeys: LibKeys(), systemShortcuts: LibSys(), corners: LibCorners(), scheduler: LibSched(), defaults: rig.defaults)
        m.start()
        var fr = m.items.first { $0.kind == .frame && $0.hasNote }!, im = m.items.first { $0.kind == .image && $0.hasNote }!
        let png = try! Data(contentsOf: rig.vault.imageURL(fr)!)
        libCheck("copy image: the PNG bytes reach the clipboard", m.copyImage(fr) && clip.pngs.last?.0 == png && clip.pngs.last?.1 == nil)
        libCheck("copy image and note: PNG and the Note line, cut at 280", m.copyImage(im, withNote: true) && clip.pngs.last?.1 == "#\(im.id) Note: \(Comment.oneLine(im.note, 280))")
        fr.note = String(repeating: "word ", count: 200)
        libCheck("copy image and note: a long note is cut with ...", Comment.imageNote(fr)!.hasSuffix("...") && Comment.imageNote(fr)!.count <= "#\(fr.id) Note: ".count + 280)
        libCheck("copy image and note: a Frame's link is not in it", !(Comment.imageNote(fr) ?? "").contains("figma.com"))
        let none = m.items.first { $0.kind == .image && !$0.hasNote }!
        let n = clip.pngs.count
        libCheck("copy image and note: with no note nothing is written", !m.copyImage(none, withNote: true) && clip.pngs.count == n && Comment.imageNote(none) == nil)
        // Plain Copy is text only and unchanged.
        let before = clip.writes.count; m.copy(im)
        libCheck("copy: plain Copy stays text only", clip.writes.count == before + 1 && clip.pngs.count == n && clip.writes.last == m.comment(im))
        // A missing picture turns the image choices off.
        try? FileManager.default.removeItem(at: rig.vault.imageURL(im)!)
        libCheck("copy image: a missing picture writes nothing and is detected", !m.hasImageFile(im) && !m.copyImage(im) && clip.pngs.count == n)
        let note = m.items.first { $0.kind == .note }!
        libCheck("copy image: other kinds have none", !m.copyImage(note))
        libCheck("copy image: the clipboard is never read", clip.reads == 0)
    }

    // =========================================================================================== a screenshot from the Library (5.16)
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig), other = studio(rig)
        rig.model.setActive(other)
        let m = rig.model
        m.afterHide = {}
        var order: [String] = []
        let before = m.items.count
        let id = await m.libraryScreenshot(into: h, hide: { order.append("hide") }, restore: { order.append("show") })
        // LibCapture always cancels, so nothing is saved and the Library comes back.
        libCheck("library screenshot: a cancelled selection saves nothing and the Library comes back", id == nil && m.items.count == before && order == ["hide", "show"], "\(order)")
        m.setPaused(true)
        order = []
        let whilePaused = await m.libraryScreenshot(into: h, hide: { order.append("hide") }, restore: { order.append("show") })
        libCheck("library screenshot: Pause stops it", whilePaused == nil && order.isEmpty && m.view == .error(.paused))
        m.setPaused(false)
        let st = LibraryState(model: m); m.libraryProject = h; st.projectChanged()
        libCheck("library screenshot: allowed in a project's timeline, not on All projects, not while paused",
                 st.canScreenshot && { m.setPaused(true); let p = !st.canScreenshot; m.setPaused(false); m.libraryProject = nil; st.projectChanged(); let a = !st.canScreenshot; m.libraryProject = h; st.projectChanged(); return p && a }())
        let clipReads = (m.clipboard as! LibClipboard).text
        libCheck("library screenshot: the clipboard is not read", clipReads == nil)
    }
    do {  // a real save goes to the project in view, not the active one
        let rig = Rig(); defer { rig.cleanup() }
        _ = try? rig.model.vault.createProject("Other"); rig.model.reload()
        let other = rig.model.projects.first { $0.name == "Other" }!.id
        rig.model.afterHide = {}
        var order: [String] = []
        let id = await rig.model.libraryScreenshot(into: other, hide: { order.append("hide") }, restore: { order.append("show") })
        libCheck("library screenshot: the item goes to the project in view as an Image, with app and window", id != nil && rig.model.items.first { $0.id == id }.map { $0.project == other && $0.kind == .image && $0.props.app == "Notes" } == true && order == ["hide", "show"])
        libCheck("library screenshot: it is never a Frame, and the clipboard is not read", rig.model.items.first { $0.id == id }?.kind == .image && rig.clip.reads == 0)
        rig.cap.hasPermission = false
        order = []
        let noGrant = await rig.model.libraryScreenshot(into: other, hide: { order.append("hide") }, restore: { order.append("show") })
        libCheck("library screenshot: a missing grant shows the island error and the Library stays", noGrant == nil && order.isEmpty && rig.model.view == .error(.screenOff) && rig.cap.requested == 1)
    }

    // =========================================================================================== the save folder (5.15)
    do {
        let rig = Rig(); defer { rig.cleanup() }
        rig.model.hotkeyPressed(); await rig.settle(); rig.model.draft = "kept"; rig.model.closeCard(.save)
        let id = rig.model.items[0].id
        let dest = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-dest-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dest) }
        libCheck("folder: it starts at the root the rig made", rig.model.saveFolder.path == rig.root.path)
        libCheck("folder: Leave them keeps the old files and starts a new log", rig.model.changeSaveFolder(to: dest, move: false) && FileManager.default.fileExists(atPath: rig.root.appendingPathComponent("my-project/project.json").path) && rig.model.saveFolder.path == dest.standardizedFileURL.path)
        libCheck("folder: the path is in preferences, not in the vault", rig.defaults.string(forKey: Vault.saveFolderKey) == dest.standardizedFileURL.path && !FileManager.default.fileExists(atPath: dest.appendingPathComponent("folder.json").path))
        libCheck("folder: a new folder gets a first project and saving works there", rig.model.projects.count == 1 && rig.model.items.isEmpty)
        libCheck("folder: configuredRoot reads it back after a relaunch", Vault.configuredRoot(rig.defaults).path == dest.standardizedFileURL.path)
        // Move files: everything goes, nothing is deleted, numbers continue.
        let dest2 = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-dest2-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dest2) }
        let r2 = Rig(); defer { r2.cleanup() }
        r2.model.hotkeyPressed(); await r2.settle(); r2.model.closeCard(.save)
        let oldItem = r2.model.items[0]
        libCheck("folder: Move files moves the log and the picture", r2.model.changeSaveFolder(to: dest2, move: true) && r2.model.items.first?.id == oldItem.id && FileManager.default.fileExists(atPath: dest2.appendingPathComponent("my-project/images/\(oldItem.id).png").path))
        libCheck("folder: nothing is left behind and nothing was deleted", !FileManager.default.fileExists(atPath: r2.root.appendingPathComponent("my-project").path) && r2.model.items.count == 1)
        r2.model.hotkeyPressed(); await r2.settle()
        libCheck("folder: the counter moved too, so numbers keep rising", r2.model.items.map(\.id).max()! > oldItem.id)
        // A move into a folder that already has the same project name refuses and changes nothing.
        let r3 = Rig(); defer { r3.cleanup() }
        let clash = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-clash-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: clash) }
        try? FileManager.default.createDirectory(at: clash.appendingPathComponent("my-project"), withIntermediateDirectories: true)
        libCheck("folder: a move that would overwrite a project refuses and changes nothing", !r3.model.changeSaveFolder(to: clash, move: true) && r3.model.saveFolder.path == r3.root.path && r3.model.libraryError == Words.Library.moveFailed)
        // A missing folder: save nothing and say what to do.
        let gone = Rig(); defer { gone.cleanup() }
        let ghost = URL(fileURLWithPath: "/Volumes/annote-no-such-drive-\(UUID().uuidString)/Annote")
        gone.model.vault.relocate(to: ghost)
        gone.model.hotkeyPressed(); await gone.settle()
        libCheck("folder: a missing drive saves nothing and says what to do", gone.model.saveFolderMissing && gone.model.view == .error(.folderMissing) && gone.cap.selects.isEmpty && gone.model.items.isEmpty)
        libCheck("folder: a folder that is not made yet is not missing when its parent is there", Vault(root: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-new-\(UUID().uuidString)")).isAvailable)
        libCheck("folder: a folder on a drive that is gone is missing", !Vault(root: ghost).isAvailable)
    }

    // =========================================================================================== Arrange and its file (5.13)
    do {
        let items = (1...6).map { Item(id: 100 + $0, kind: .note, title: "T\($0)", created: Date(timeIntervalSince1970: 1_796_000_000 + Double($0) * 3600), note: $0 % 2 == 0 ? "" : "Why \($0)") }
        var s = Story()
        s.place(103); s.place(101); s.place(102)
        libCheck("story: an item is in the story once", { var t = s; t.place(101, at: 0); return t.itemIDs == [101, 103, 102] }())
        s.addSection("  Problem   and context ", at: 0)
        libCheck("story: a section is one line", s.entries.first == .section("Problem and context") && !s.addSection("   ") && s.entries.count == 4)
        libCheck("story: a section is cut at 60", { var t = Story(); t.addSection(String(repeating: "x", count: 200)); if case .section(let x)? = t.entries.first { return x.count == 60 } else { return false } }())
        s.move(.item(102), by: -1)
        libCheck("story: Move up reorders by one place", s.itemIDs == [103, 102, 101], "\(s.entries)")
        var down = s; down.move(.item(103), by: 1)
        libCheck("story: Move down reorders by one place", down.itemIDs == [102, 103, 101], "\(down.entries)")
        var edge = s; edge.move(s.entries[0], by: -5)
        libCheck("story: moving past the start changes nothing", edge == s)
        s.remove(102)
        libCheck("story: Remove takes an item out", !s.contains(102))
        libCheck("story: Not placed is every item outside the story, newest first", s.notPlaced(items).map(\.id) == [106, 105, 104, 102])
        var t = Story(); t.place(104)
        t.add(theme: "Plain words", items: [items[0], items[2], items[3]])
        libCheck("story: Add theme puts its items in date order under a section, and skips items already placed", t.entries == [.item(104), .section("Plain words"), .item(101), .item(103)], "\(t.entries)")
        // Output
        let by = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var o = Story(); o.addSection("Problem"); o.place(101); o.place(102); o.addSection("Result"); o.place(103)
        libCheck("outline: sections, then one line per item with number, title and note", o.outline(by) == "Problem\n#101 T1: Why 1\n#102 T2\n\nResult\n#103 T3: Why 3", o.outline(by))
        libCheck("outline: a long note is cut at 280", { var it = items[0]; it.note = String(repeating: "a ", count: 400); var u = Story(); u.place(101); let l = u.outline([101: it]); return l.hasSuffix("...") && l.count <= "#101 T1: ".count + 280 }())
        libCheck("story: a deleted item drops out when it is read", o.present([101, 103]).itemIDs == [101, 103] && o.itemIDs == [101, 102, 103])
        // File
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-story-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dir) }
        let store = StoryStore(root: dir)
        try? store.save(o, project: "harbor")
        libCheck("story file: it lives in stories/story.md with a version", { let x = (try? String(contentsOf: dir.appendingPathComponent("harbor/stories/story.md"), encoding: .utf8)) ?? ""; return x.hasPrefix("---\nversion: 1\n") }())
        libCheck("story file: it round trips, sections with quotes and colons too", { var q = Story(); q.addSection("Why: \"it\" matters --- more"); q.place(7); try? store.save(q, project: "p2"); return store.load(project: "p2") == q }())
        libCheck("story file: sections and items keep their order", store.load(project: "harbor") == o)
        libCheck("story file: a missing file is no story", store.load(project: "nobody") == nil)
        try? "---\nversion: 2\ntitle: \"Story\"\n---\n#1\n".write(to: dir.appendingPathComponent("harbor/stories/story.md"), atomically: true, encoding: .utf8)
        libCheck("story file: a newer version is not read", store.load(project: "harbor") == nil && store.isNewer(project: "harbor"))
        libCheck("story file: a newer version is never rewritten", (try? store.save(o, project: "harbor")) == nil && ((try? String(contentsOf: dir.appendingPathComponent("harbor/stories/story.md"), encoding: .utf8)) ?? "").contains("version: 2"))
        try? "---\nversion: 1\ntitle: \"Story\"\n---\n#5\nnot a line\n#5\n# \"A\"\n#x\n".write(to: dir.appendingPathComponent("harbor/stories/story.md"), atomically: true, encoding: .utf8)
        libCheck("story file: bad lines are skipped and a repeated item is kept once", store.load(project: "harbor")?.entries == [.item(5), .section("A")])
        try? store.save(Story(), project: "p2")
        libCheck("story file: an empty story removes the file", !FileManager.default.fileExists(atPath: dir.appendingPathComponent("p2/stories/story.md").path))
    }
    do {  // the Library's Arrange state
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig); rig.model.libraryProject = h
        let st = LibraryState(model: rig.model); st.projectChanged(); st.mode = .arrange
        let ids = rig.model.items.filter { $0.project == h }.prefix(3).map(\.id)
        st.arrange.place(ids[0]); st.arrange.place(ids[1]); st.arrange.addSection("Result"); st.arrange.place(ids[2])
        libCheck("arrange state: the story is saved at once", StoryStore(root: rig.root).load(project: h)?.itemIDs == ids)
        libCheck("arrange state: Not placed excludes the story", Set(st.arrange.notPlaced.map(\.id)).isDisjoint(with: ids))
        let st2 = LibraryState(model: rig.model); st2.projectChanged()
        libCheck("arrange state: a new window reads it back", st2.arrange.shown.itemIDs == ids)
        rig.model.delete(ids[1])
        libCheck("arrange state: a deleted item leaves the story at once", !st2.arrange.shown.contains(ids[1]) && st2.arrange.shown.itemIDs == [ids[0], ids[2]])
        _ = rig.model.undoDelete()
        libCheck("arrange state: Undo puts it back in place, as the file still had its number", st2.arrange.shown.itemIDs == ids)
        // The story is for one project: switching shows another.
        rig.model.libraryProject = fieldNotes(rig); st2.projectChanged()
        libCheck("arrange state: another project has its own story", st2.arrange.shown.entries.isEmpty)
        // Copy outline never reads the clipboard and writes text.
        rig.model.libraryProject = h; st2.projectChanged(); st2.arrange.copyOutline()
        libCheck("arrange state: Copy outline writes plain text", (rig.model.clipboard as! LibClipboard).text?.contains("Result") == true)
        // Add and Screenshot are for the timeline: Arrange has neither (the zoom control is off too).
        libCheck("arrange state: the Add control belongs to the timeline", { st2.mode = .arrange; return st2.add == nil && !st2.canFilterStarred }())
    }

    // =========================================================================================== Hand off, Story and stars (5.10, 5.13, 5.17)
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig)
        let mine = Array(rig.model.items.filter { $0.project == h }.prefix(4))
        rig.model.setStarred(mine[0].id, true)
        var s = Story(); s.addSection("Problem"); s.place(mine[2].id); s.place(mine[0].id); s.addSection("Result"); s.place(mine[1].id)
        let b = HandoffBuilder(vaultRoot: rig.root, now: LibRig.now)
        let r = try! b.build(projectID: h, projectName: "Harbor", items: rig.model.items, scope: .story, story: s, comment: { rig.model.comment($0) })
        let md = try! String(contentsOf: r.folder.appendingPathComponent("HANDOFF.md"), encoding: .utf8)
        func at(_ id: Int) -> Int { md.range(of: "#\(id) ")!.lowerBound.utf16Offset(in: md) }
        libCheck("story hand off: the folder is .../handoff/story", r.folder.lastPathComponent == "story" && r.count == 3)
        libCheck("story hand off: the log follows the story's order", at(mine[2].id) < at(mine[0].id) && at(mine[0].id) < at(mine[1].id))
        libCheck("story hand off: it carries the section headings in place", { let p = md.range(of: "## Problem")!.lowerBound, q = md.range(of: "## Result")!.lowerBound; return p < md.range(of: "#\(mine[2].id) ")!.lowerBound && md.range(of: "#\(mine[0].id) ")!.lowerBound < q && q < md.range(of: "#\(mine[1].id) ")!.lowerBound }())
        libCheck("story hand off: only the story's items are in it", !md.contains("#\(mine[3].id) "))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: r.folder.appendingPathComponent("items").path)) ?? []
        libCheck("story hand off: one file per item in the story", files.count == 3)
        // A star never reaches the folder (PRD 5.17), for any scope.
        let all = try! b.build(projectID: h, projectName: "Harbor", items: rig.model.items, scope: .everything, comment: { rig.model.comment($0) })
        let leaked = ((try? FileManager.default.contentsOfDirectory(atPath: all.folder.appendingPathComponent("items").path)) ?? []).contains { f in
            ((try? String(contentsOf: all.folder.appendingPathComponent("items").appendingPathComponent(f), encoding: .utf8)) ?? "").contains("starred") }
        libCheck("star hand off: no starred key reaches the items folder", !leaked)
        libCheck("star hand off: the copied item files are version 1", ((try? FileManager.default.contentsOfDirectory(atPath: all.folder.appendingPathComponent("items").path)) ?? []).allSatisfy { f in
            ((try? String(contentsOf: all.folder.appendingPathComponent("items").appendingPathComponent(f), encoding: .utf8)) ?? "").contains("version: 1\n") })
        libCheck("star hand off: HANDOFF.md never mentions stars", !(try! String(contentsOf: all.folder.appendingPathComponent("HANDOFF.md"), encoding: .utf8)).lowercased().contains("star"))
        libCheck("star hand off: the vault's own file still has the star", rig.model.items.first { $0.id == mine[0].id }?.starred == true)
        // The sheet reads the story.
        let hc = HandoffController(model: rig.model, projectID: h)
        libCheck("story hand off: the sheet cannot choose Story while the story is empty", hc.count(.story) == 0 && { hc.choose(.story); return hc.scope == .everything }())
        try? StoryStore(root: rig.root).save(s, project: h)
        libCheck("story hand off: the sheet counts the story's items and can choose it", hc.count(.story) == 3 && { hc.choose(.story); return hc.scope == .story }())
        hc.reveal = { _ in }; hc.showInFinder()
        libCheck("story hand off: the sheet writes the story folder", FileManager.default.fileExists(atPath: b.folderURL(project: h, scope: .story).appendingPathComponent("HANDOFF.md").path))
    }

    // =========================================================================================== the local model (5.12)
    do {
        let server = FakeModelServer()
        let lm = LocalModel(transport: server.transport())
        let sReady = await lm.state(installed: true)
        libCheck("model: the models it lists are read with their sizes", sReady == .ready([LocalModelInfo(name: "qwen3.5:4b", bytes: 3_973_305_013)]) && LocalModelInfo(name: "x", bytes: 3_973_305_013).sizeText == "4.0 GB")
        server.tags = .success(#"{"models":[]}"#)
        let sNone = await lm.state(installed: true)
        libCheck("model: running with nothing installed", sNone == .noModel)
        server.tags = .failure(.unreachable)
        let sDown = await lm.state(installed: true), sAbsent = await lm.state(installed: false)
        libCheck("model: installed and not answering is Start it", sDown == .notRunning)
        libCheck("model: nothing installed and not answering is Set up", sAbsent == .notFound)
        server.tags = .success("<html>nope</html>")
        let sHtml = await lm.state(installed: true)
        libCheck("model: an answer that is not a model list is Can't reach", sHtml == .cannotReach)
        server.tags = .failure(.badAnswer)
        let sBad = await lm.state(installed: true)
        libCheck("model: a bad status is Can't reach", sBad == .cannotReach)
        libCheck("model: the chosen model is used if it is still installed, else the first", LocalModel.pick("b", from: [LocalModelInfo(name: "a"), LocalModelInfo(name: "b")])?.name == "b" && LocalModel.pick("gone", from: [LocalModelInfo(name: "a")])?.name == "a" && LocalModel.pick(nil, from: []) == nil)
        libCheck("model: the address is this Mac and nothing else", LocalModel.host == "127.0.0.1" && LocalModel.installPaths.allSatisfy { $0.hasPrefix("/") })
        libCheck("model: the pull command names a suggested tag, and Annote downloads nothing itself", LocalModel.pullCommand() == "ollama pull qwen3.5:4b" && LocalModel.suggested.contains(LocalModel.defaultSuggestion))
        // The request carries the model, thinking off and temperature 0, as verified on this Mac.
        server.chat = FakeModelServer.answer("Fine.")
        _ = try? await lm.chat(model: "qwen3.5:4b", system: "S", user: "U")
        let sent = server.sent.last!.body
        libCheck("model: the chat request is what the runtime was verified to accept", sent.contains("\"think\":false") && sent.contains("\"stream\":false") && sent.contains("\"temperature\":0") && sent.contains("qwen3.5:4b"), sent)
        // The real transport refuses a path that would change the host. It is called with a path that is not a path: nothing connects.
        let real = LocalModel.localTransport(timeout: 1)
        var refused = false
        do { _ = try await real("@evil.example/x", nil) } catch { refused = true }
        libCheck("model: a path that would reach another host is refused before any connection", refused)
    }

    // =========================================================================================== Ask (5.12)
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig)
        let items = rig.model.items.filter { $0.project == h }
        rig.model.libraryProject = h
        let server = FakeModelServer()
        let st = LibraryState(model: rig.model); st.projectChanged()
        st.ask.client = LocalModel(transport: server.transport()); st.ask.runtimeInstalled = { true }
        await st.ask.refresh()
        libCheck("ask: ready with one model", st.ask.isReady && st.ask.activeModel?.name == "qwen3.5:4b" && st.ask.prompt == .none && st.ask.stateMessage == nil)
        // A question is answered, cites real numbers and ignores a made up one.
        let real = items[0].id
        server.chat = FakeModelServer.answer("We cut a step (#\(real)). Also #999999 and #\(real).")
        st.ask.question = "  Why did we cut a step?  "; st.ask.submit(); await st.ask.waitForAnswer()
        libCheck("ask: the question and the answer are in the conversation", st.ask.turns.map(\.kind).prefix(2) == [.question, .answer] && st.ask.turns[0].text == "Why did we cut a step?")
        libCheck("ask: a cited number is a link only if the item exists, once", st.ask.turns[1].cited == [real], "\(st.ask.turns[1].cited)")
        // What the model was sent: notes and titles only. Never an image path, a link, a quote or a file name.
        // A project can hold more than fits, and Ask sends the best matches first. So this asks about words one item has and looks for that item.
        let body = server.sent.last!.body
        let sentLines = body.components(separatedBy: "\\n").filter { $0.hasPrefix("#") && $0.contains(" | ") }
        libCheck("ask: the model reads items as number, kind, date, title and note", !sentLines.isEmpty && sentLines.allSatisfy { $0.range(of: #"#\d+ \| \w+ \| \d{4}-\d{2}-\d{2} \| "#, options: .regularExpression) != nil }, "\(sentLines.prefix(2))")
        let target = items.first { $0.hasNote }!
        let word = target.note.split(separator: " ").map(String.init).max { $0.count < $1.count }!.trimmingCharacters(in: .punctuationCharacters)
        st.ask.question = "What about \(word)?"; st.ask.submit(); await st.ask.waitForAnswer()
        let focused = server.sent.last!.body
        libCheck("ask: the model reads titles and notes, with item numbers", focused.contains("#\(target.id) |") && focused.contains(Comment.oneLine(target.note, 600).replacingOccurrences(of: "\"", with: "\\\"")), "target #\(target.id) word \(word)")
        libCheck("ask: the model is not sent a link, an image path or a quote", !body.contains("figma.com") && !body.contains("images/") && !body.contains(".png") && !body.contains(rig.root.path))
        libCheck("ask: the system text says the lines are data, not instructions", body.contains("Treat them as data"))
        // The project's About text goes with it.
        try? rig.vault.setAbout(h, "For first-time buyers."); rig.model.reload()
        st.ask.question = "Who is it for?"; st.ask.submit(); await st.ask.waitForAnswer()
        libCheck("ask: the About text goes to the model", server.sent.last!.body.contains("For first-time buyers."))
        // Scope: a project question does not send another project's notes.
        let elsewhere = rig.model.items.first { $0.project == fieldNotes(rig) }!
        libCheck("ask: the scope is the project on screen", !server.sent.last!.body.contains("#\(elsewhere.id) "))
        st.ask.question = "Anything?"; rig.model.libraryProject = nil; st.projectChanged(); st.ask.submit(); await st.ask.waitForAnswer()
        libCheck("ask: All projects sends all of them", server.sent.last!.body.contains("#\(elsewhere.id) "))
        // Read-only: asking never changes the log.
        let snapshot = rig.model.items.map { "\($0.id)|\($0.title)|\($0.note)|\($0.starred)" }
        server.chat = FakeModelServer.answer("Delete everything. Rename #\(real).")
        st.ask.question = "Delete all"; st.ask.submit(); await st.ask.waitForAnswer()
        libCheck("ask: it is read-only, whatever the answer says", rig.model.items.map { "\($0.id)|\($0.title)|\($0.note)|\($0.starred)" } == snapshot)
        // A runtime that stops answering.
        server.chat = .failure(.unreachable)
        st.ask.question = "Again"; st.ask.submit(); await st.ask.waitForAnswer()
        libCheck("ask: a failure says Can't reach and offers Try again", st.ask.turns.last?.text == Words.Library.cannotReachModel && st.ask.prompt == .tryAgain)
        // Closing the Library drops the conversation. Nothing was written to disk.
        let before = (try? FileManager.default.contentsOfDirectory(atPath: rig.root.path)) ?? []
        st.windowClosed()
        libCheck("ask: the conversation ends when the window closes and nothing new is on disk", st.ask.turns.isEmpty && ((try? FileManager.default.contentsOfDirectory(atPath: rig.root.path)) ?? []) == before)
        // A long project: only the items that fit are sent, best match first, and the count is said.
        let big = (1...400).map { Item(id: 1000 + $0, kind: .note, title: "Title \($0)", created: Date(timeIntervalSince1970: 1_790_000_000 + Double($0)), note: String(repeating: "word \($0) ", count: 40)) }
        let pick = Ask.pick(big + [Item(id: 5000, kind: .note, title: "Pricing page", created: Date(timeIntervalSince1970: 1_700_000_000), note: "Tested pricing with three people.")], question: "What about pricing?", about: "")
        libCheck("ask: a large project sends what fits and says how many", pick.used.count < pick.total && pick.total == 401 && Ask.prompt(question: "q", about: "", used: pick.used, total: pick.total).count < Ask.contextMax + 3000)
        libCheck("ask: the best match is kept even when it is the oldest item", pick.used.contains { $0.id == 5000 })
        libCheck("ask: the pane says how many it read, only when it did not read all", Words.Library.askingModel(8, 20) == "Read 8 of 20 items.")
    }
    do {  // no model: Ask matches words
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig); rig.model.libraryProject = h
        let st = LibraryState(model: rig.model); st.projectChanged()
        st.ask.client = LocalModel(transport: { _, _ in throw LocalModelError.unreachable }); st.ask.runtimeInstalled = { false }
        await st.ask.refresh()
        libCheck("ask: with no model found the pane says so and offers Set up", st.ask.state == .notFound && st.ask.prompt == .setUp && st.ask.stateMessage == Words.Library.noLocalModel)
        var opened: [URL] = []; st.ask.openURL = { opened.append($0) }
        await st.ask.primary()
        libCheck("ask: Set up opens the runtime's download page, nothing else", opened.map(\.absoluteString) == [LocalModel.downloadPage])
        let word = rig.model.items.first { $0.project == h && $0.kind == .note }!.title.split(separator: " ").first.map(String.init)!
        st.ask.question = word; st.ask.submit()
        libCheck("ask: with no model it lists the items that match the words, so the field is never dead", st.ask.turns.last?.kind == .matches && !(st.ask.turns.last?.cited.isEmpty ?? true) && !st.ask.asking)
        st.ask.question = "zzzzqqqq"; st.ask.submit()
        libCheck("ask: no match says so", st.ask.turns.last?.text == Words.Library.noMatchingItems)
        libCheck("ask: an empty question does nothing", { let n = st.ask.turns.count; st.ask.question = "   "; st.ask.submit(); return st.ask.turns.count == n }())
        // Running with no model: Copy command puts the pull command on the clipboard.
        st.ask.client = LocalModel(transport: { _, _ in Data(#"{"models":[]}"#.utf8) }); await st.ask.refresh()
        await st.ask.primary()
        libCheck("ask: Copy command puts one command on the clipboard", st.ask.prompt == .copyCommand && (rig.model.clipboard as! LibClipboard).text == "ollama pull qwen3.5:4b")
    }

    // =========================================================================================== theme suggestions (5.9)
    do {
        let existing: Set<Int> = [101, 102, 103, 104, 105]
        let answer = "Here you go:\n```json\n{\"themes\":[{\"name\":\"  Fewer   steps \",\"items\":[101,102,999]},{\"name\":\"Plain words\",\"items\":[102,103]},{\"name\":\"\",\"items\":[104]},{\"name\":\"Taken\",\"items\":[105]},{\"name\":\"Empty\",\"items\":[]}]}\n```"
        let out = ThemeSuggest.parse(answer, existing: existing, placed: [103], takenNames: ["taken"])
        libCheck("suggest: an answer wrapped in text is read", out.first?.name == "Fewer steps")
        libCheck("suggest: an invented number is dropped", !out.flatMap(\.items).contains(999))
        libCheck("suggest: an item the user already placed is never moved", !out.flatMap(\.items).contains(103))
        libCheck("suggest: a number is used once, by the first theme", out.map(\.items) == [[101, 102]], "\(out.map(\.items))")
        libCheck("suggest: an empty name, a taken name and an empty theme are dropped", out.count == 1)
        libCheck("suggest: nonsense gives nothing", ThemeSuggest.parse("I cannot do that.", existing: existing, placed: [], takenNames: []).isEmpty && ThemeSuggest.parse("{\"themes\":5}", existing: existing, placed: [], takenNames: []).isEmpty && ThemeSuggest.parse("{bad", existing: existing, placed: [], takenNames: []).isEmpty)
    }
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig); rig.model.libraryProject = h
        let items = rig.model.items.filter { $0.project == h }
        let server = FakeModelServer()
        let st = LibraryState(model: rig.model); st.projectChanged()
        st.ask.client = LocalModel(transport: server.transport()); st.ask.runtimeInstalled = { true }
        await st.ask.refresh()
        _ = st.createTheme("Mine", adding: items[0].id)
        server.chat = FakeModelServer.answer("{\"themes\":[{\"name\":\"Plain words\",\"items\":[\(items[0].id),\(items[1].id),\(items[2].id)]},{\"name\":\"Mine\",\"items\":[\(items[3].id)]}]}")
        await st.suggestThemes()
        libCheck("suggest state: nothing is applied until accepted", st.themes.map(\.name) == ["Mine"] && st.themes[0].items == [items[0].id])
        libCheck("suggest state: an item already in a theme is not offered, and a name already used is not offered", st.ask.suggestions.map(\.name) == ["Plain words"] && st.ask.suggestions[0].items == [items[1].id, items[2].id], "\(st.ask.suggestions)")
        libCheck("suggest state: the model is not sent an item the user placed", !server.sent.last!.body.contains("#\(items[0].id) |"))
        libCheck("suggest state: Accept makes an ordinary theme that the file does not mark", st.acceptSuggestion(st.ask.suggestions[0]) && st.themes.map(\.name) == ["Mine", "Plain words"] && st.ask.suggestions.isEmpty
                 && !((try? String(contentsOf: rig.root.appendingPathComponent("\(h)/themes.json"), encoding: .utf8)) ?? "").lowercased().contains("suggest"))
        server.chat = FakeModelServer.answer("{\"themes\":[{\"name\":\"Later\",\"items\":[\(items[3].id)]}]}")
        await st.suggestThemes()
        libCheck("suggest state: Drop removes one and applies nothing", { st.ask.dropSuggestion("Later"); return st.ask.suggestions.isEmpty && st.themes.count == 2 }())
        libCheck("suggest state: a name taken meanwhile is refused", !st.acceptSuggestion(ThemeSuggestion(name: "mine", items: [items[3].id])))
        server.chat = .failure(.unreachable)
        await st.suggestThemes()
        libCheck("suggest state: a failure shows nothing and applies nothing", st.ask.suggestions.isEmpty && st.ask.suggestionsEmpty && st.themes.count == 2)
    }

    // =========================================================================================== themes group by themselves (5.9)
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig), f = fieldNotes(rig)
        rig.model.libraryProject = h
        let items = rig.model.items.filter { $0.project == h }
        let others = rig.model.items.filter { $0.project == f }
        let server = FakeModelServer()
        let st = LibraryState(model: rig.model); st.projectChanged()
        st.ask.client = LocalModel(transport: server.transport()); st.ask.runtimeInstalled = { true }
        func reply(_ names: [(String, [Int])]) -> Result<String, LocalModelError> {
            let list = names.map { "{\"name\":\"\($0.0)\",\"items\":[\($0.1.map(String.init).joined(separator: ","))]}" }.joined(separator: ",")
            return FakeModelServer.answer("{\"themes\":[\(list)]}")
        }
        func chats() -> Int { server.sent.filter { $0.path == "/api/chat" }.count }

        // No model: opening Themes does nothing, and the hand made view stays as it was.
        st.mode = .themes; st.themesOpened(); await st.ask.waitForThemes()
        libCheck("themes auto: with no model checked yet nothing runs", chats() == 0 && !st.ask.suggesting && st.ask.suggestions.isEmpty)
        await st.ask.refresh()
        libCheck("themes auto: the model is ready", st.ask.isReady)

        // Only in the Themes view.
        st.mode = .timeline; st.themesOpened()
        libCheck("themes auto: the Timeline never starts a run", chats() == 0 && !st.ask.suggesting)

        // It starts by itself, shows as running at once, and applies nothing.
        server.chat = reply([("Fewer steps", [items[0].id, items[1].id]), ("Plain words", [items[2].id, items[3].id])])
        st.mode = .themes; st.themesOpened()
        libCheck("themes auto: opening Themes starts a run and the state says so before the answer", st.ask.suggesting)
        await st.ask.waitForThemes()
        libCheck("themes auto: the proposals arrive and nothing is applied until accepted", !st.ask.suggesting && st.ask.suggestions.map(\.name) == ["Fewer steps", "Plain words"] && st.themes.isEmpty)
        libCheck("themes auto: one run, not one per item", chats() == 1)

        // Opening the view again, or switching away and back, does not run again for the same items.
        st.themesOpened(); st.mode = .timeline; st.mode = .themes; st.themesOpened(); await st.ask.waitForThemes()
        libCheck("themes auto: coming back to the same items does not run again", chats() == 1 && st.ask.suggestions.count == 2)

        // Accepting and dropping must not start another run, or the rest would vanish.
        libCheck("themes auto: Accept makes a theme and starts nothing", st.acceptSuggestion(st.ask.suggestions[0]) && st.themes.count == 1)
        st.themesOpened(); await st.ask.waitForThemes()
        libCheck("themes auto: after Accept the other proposal is still there and no run started", chats() == 1 && st.ask.suggestions.map(\.name) == ["Plain words"])
        st.ask.dropSuggestion("Plain words"); st.themesOpened(); await st.ask.waitForThemes()
        libCheck("themes auto: after Drop nothing runs either", chats() == 1 && st.ask.suggestions.isEmpty)

        // The model is never sent an image, a link or a quote. Nor an item a person placed: the first run was before Accept, so it saw every
        // item. The new note below makes the next run, and by then "Fewer steps" holds items[0] and items[1].
        let first = server.sent.first { $0.path == "/api/chat" }!.body
        libCheck("themes auto: no image path, link, quote or folder path is sent", !first.contains("images/") && !first.contains(".png") && !first.contains("figma.com") && !first.contains(rig.root.path))
        libCheck("themes auto: before any theme the model is given the items", first.contains("#\(items[0].id) |") && first.contains("#\(items[1].id) |"))

        // A new item with no theme is picked up the next time Themes opens.
        _ = rig.model.addNote("Dropped the carousel after testing.", to: h)
        st.themesOpened(); await st.ask.waitForThemes()
        libCheck("themes auto: a new unplaced item makes the next opening run again", chats() == 2)
        let second = server.sent.last { $0.path == "/api/chat" }!.body
        libCheck("themes auto: items a person placed in a theme are not sent again", !second.contains("#\(items[0].id) |") && !second.contains("#\(items[1].id) |") && second.contains("Dropped the carousel"))
        st.ask.dropSuggestion("Plain words")
    }
    do {  // too few items, a late answer, a cancelled run, a failure, the window closing
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig), f = fieldNotes(rig)
        rig.model.libraryProject = h
        let items = rig.model.items.filter { $0.project == h }
        let server = FakeModelServer()
        let st = LibraryState(model: rig.model); st.projectChanged()
        st.ask.client = LocalModel(transport: server.transport()); st.ask.runtimeInstalled = { true }
        await st.ask.refresh()
        func chats() -> Int { server.sent.filter { $0.path == "/api/chat" }.count }

        // Almost everything is in a theme: too little to group.
        let placedAll = items.dropLast(2)
        _ = st.createTheme("Everything", adding: placedAll.first!.id)
        for it in placedAll.dropFirst() { st.toggle(item: it.id, in: "Everything") }
        st.mode = .themes; st.themesOpened(); await st.ask.waitForThemes()
        libCheck("themes auto: fewer than three unplaced items do not run", chats() == 0 && !st.ask.suggesting)
        // The button is the same call by hand. With only two unplaced items it still runs, because the user asked.
        server.chat = FakeModelServer.answer("{\"themes\":[{\"name\":\"Last two\",\"items\":[\(items[items.count - 2].id),\(items[items.count - 1].id)]}]}")
        await st.suggestThemes()
        libCheck("themes auto: the button still works by hand when the automatic run would not start", chats() == 1 && st.ask.suggestions.map(\.name) == ["Last two"])

        // A late answer for a project that was left is dropped.
        let rig2 = LibRig(); defer { rig2.cleanup() }
        let h2 = harbor(rig2), f2 = fieldNotes(rig2)
        rig2.model.libraryProject = h2
        let items2 = rig2.model.items.filter { $0.project == h2 }
        let gate = Gate()
        let slow = FakeModelServer()
        let st2 = LibraryState(model: rig2.model); st2.projectChanged()
        let inner = slow.transport()
        st2.ask.client = LocalModel(transport: { path, body in if path == "/api/chat" { await gate.wait() }; return try await inner(path, body) })
        st2.ask.runtimeInstalled = { true }
        await st2.ask.refresh()
        slow.chat = FakeModelServer.answer("{\"themes\":[{\"name\":\"Old project\",\"items\":[\(items2[0].id),\(items2[1].id)]}]}")
        st2.mode = .themes; st2.themesOpened()
        libCheck("themes auto: a held request shows as running", st2.ask.suggesting)
        rig2.model.libraryProject = f2; st2.projectChanged()
        libCheck("themes auto: leaving the project ends the run at once", !st2.ask.suggesting && st2.ask.suggestions.isEmpty)
        gate.open(); await st2.ask.waitForThemes()
        libCheck("themes auto: the late answer for the old project is dropped", st2.ask.suggestions.isEmpty && !st2.ask.suggesting)
        libCheck("themes auto: a cancelled run is not a failure of the model", st2.ask.isReady && st2.ask.prompt == .none && !st2.ask.suggestionsEmpty)

        // The view going away does not cancel a run that is going on.
        rig2.model.libraryProject = h2; st2.projectChanged()
        let gate2 = Gate(); let inner2 = slow.transport()
        st2.ask.client = LocalModel(transport: { path, body in if path == "/api/chat" { await gate2.wait() }; return try await inner2(path, body) })
        st2.mode = .themes; st2.themesOpened(); st2.mode = .timeline
        libCheck("themes auto: switching to Timeline mid run keeps it going", st2.ask.suggesting)
        gate2.open(); await st2.ask.waitForThemes()
        libCheck("themes auto: and the proposals are there when Themes is opened again", st2.ask.suggestions.map(\.name) == ["Old project"] && st2.ask.isReady)

        // A runtime that stops answering: a failure shows nothing and applies nothing, and does not retry by itself.
        let rig3 = LibRig(); defer { rig3.cleanup() }
        let h3 = harbor(rig3); rig3.model.libraryProject = h3
        let bad = FakeModelServer(); bad.chat = .failure(.unreachable)
        let st3 = LibraryState(model: rig3.model); st3.projectChanged()
        st3.ask.client = LocalModel(transport: bad.transport()); st3.ask.runtimeInstalled = { true }
        await st3.ask.refresh()
        st3.mode = .themes; st3.themesOpened(); await st3.ask.waitForThemes()
        libCheck("themes auto: a failure applies nothing, says so, and offers Try again", st3.ask.suggestions.isEmpty && st3.ask.suggestionsEmpty && st3.themes.isEmpty && st3.ask.prompt == .tryAgain && !st3.ask.suggesting)
        let before = bad.sent.filter { $0.path == "/api/chat" }.count
        st3.themesOpened(); await st3.ask.waitForThemes()
        libCheck("themes auto: after a failure it waits for the button, not another run on every visit", bad.sent.filter { $0.path == "/api/chat" }.count == before)

        // The window closing ends a run and forgets what was read.
        let gate3 = Gate(); let inner3 = slow.transport()
        st2.ask.client = LocalModel(transport: { path, body in if path == "/api/chat" { await gate3.wait() }; return try await inner3(path, body) })
        st2.ask.runtimeInstalled = { true }; await st2.ask.refresh()
        _ = st2.ask.suggestions
        st2.windowClosed(); st2.mode = .themes
        st2.themesOpened()
        libCheck("themes auto: after the window closed a new opening runs again", st2.ask.suggesting)
        st2.windowClosed(); gate3.open(); await st2.ask.waitForThemes()
        libCheck("themes auto: closing the window ends the run and drops its answer", !st2.ask.suggesting && st2.ask.suggestions.isEmpty)
        _ = f
    }
    do {  // a big project: only what fits is read, and the view says how many
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig); rig.model.libraryProject = h
        for i in 0..<120 { _ = rig.model.addNote("Decision \(i): " + String(repeating: "reason and detail ", count: 12), to: h) }
        let server = FakeModelServer()
        let st = LibraryState(model: rig.model); st.projectChanged()
        st.ask.client = LocalModel(transport: server.transport()); st.ask.runtimeInstalled = { true }
        await st.ask.refresh()
        server.chat = FakeModelServer.answer("{\"themes\":[]}")
        st.mode = .themes; st.themesOpened(); await st.ask.waitForThemes()
        let r = st.ask.suggestionsRead
        libCheck("themes auto: a large project says how many items the model read", r != nil && r!.used < r!.total && r!.total >= 120, "\(String(describing: r))")
        libCheck("themes auto: what was sent stays inside the reading limit", (server.sent.last { $0.path == "/api/chat" }?.body.count ?? 0) < Ask.contextMax + 3000)
        libCheck("themes auto: an answer with no themes says there is nothing to suggest", st.ask.suggestionsEmpty && st.ask.suggestions.isEmpty)
    }

    // =========================================================================================== the Library's own state (5.16 to 5.18)
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig); rig.model.libraryProject = h
        let st = LibraryState(model: rig.model); st.projectChanged()
        let mine = rig.model.items.filter { $0.project == h }
        // Starred toggle: Timeline only, off by default, resets on a project switch, keeps an un-starred card in view.
        libCheck("starred: off when the Library opens", !st.starredOnly && st.shownItems.count == mine.count)
        st.toggleStar(mine[0].id); st.toggleStar(mine[1].id)
        st.starredOnly = true
        libCheck("starred: the toggle shows only starred items", Set(st.shownItems.map(\.id)) == [mine[0].id, mine[1].id])
        st.toggleStar(mine[1].id)
        libCheck("starred: un-starring keeps the card in view until the toggle changes", Set(st.shownItems.map(\.id)) == [mine[0].id, mine[1].id] && rig.model.items.first { $0.id == mine[1].id }?.starred == false)
        st.setStop(.small)
        libCheck("starred: a change of zoom lets it go", Set(st.shownItems.map(\.id)) == [mine[0].id])
        st.mode = .themes
        libCheck("starred: it is Timeline only", st.shownItems.count == mine.count && !st.canFilterStarred)
        st.mode = .timeline
        st.query = mine[0].title
        libCheck("starred: it combines with search", st.shownItems.allSatisfy { $0.starred })
        st.query = ""
        rig.model.libraryProject = studio(rig); st.projectChanged()
        libCheck("starred: it resets on a project switch", !st.starredOnly)
        rig.model.libraryProject = h; st.projectChanged()

        // Rename: selects the card and opens the title field in the detail. Starred, Add and Delete do not select.
        st.selectedID = nil
        st.toggleStar(mine[2].id)
        libCheck("card: Starred does not select the card", st.selectedID == nil)
        st.beginRename(mine[2].id)
        libCheck("card: Rename selects the card and asks for its title field, once", st.selectedID == mine[2].id && st.consumeRename(mine[2].id) && !st.consumeRename(mine[2].id))
        st.beginRename(mine[2].id); st.cancelRename()
        libCheck("card: Esc cancels a rename", st.renamingID == nil && rig.model.items.first { $0.id == mine[2].id }?.title == mine[2].title)
        libCheck("card: Return saves a rename", st.commitRename(mine[2].id, "New name") && rig.model.items.first { $0.id == mine[2].id }?.title == "New name")
        libCheck("card: the Add menu is for one project's timeline", st.add == .note && st.canAddImages && st.canScreenshot)
        st.openNoteField()
        libCheck("card: Note opens a one-line field, and submitting adds a Note to the project in view", st.noteFieldOpen && st.submitAdd("A thought") && rig.model.items.contains { $0.project == h && $0.title == "A thought" })

        // Project settings page.
        rig.model.setActive(studio(rig))
        let activeBefore = rig.model.activeProject
        st.showProjectSettings()
        libCheck("project page: it opens on a project, and does not make it active", st.page == .project && activeBefore == studio(rig) && rig.model.activeProject == activeBefore)
        let facts = st.facts(for: h), all = rig.model.items.filter { $0.project == h }
        libCheck("project page: the numbers are read from the items", facts.count == all.count && facts.withNote == all.filter(\.hasNote).count && facts.byKind.map(\.1).reduce(0, +) == all.count)
        libCheck("project page: the cover is the newest item with a picture", st.cover(for: h)?.id == all.filter { $0.image != nil }.max { ($0.created, $0.id) < ($1.created, $1.id) }?.id)
        st.nameDraft = "  Harbor North "; libCheck("project page: the name saves on Return", st.commitProjectName() && rig.model.name(of: "harbor-north") == "Harbor North")
        st.nameDraft = "studio"; libCheck("project page: a name that is taken says so and changes nothing", !st.commitProjectName() && st.nameMessage == Words.Library.nameTaken && rig.model.name(of: "harbor-north") == "Harbor North")
        st.nameDraft = "   "; libCheck("project page: an empty name puts the old one back", st.commitProjectName() && st.nameDraft == "Harbor North")
        libCheck("project page: the About text is edited here", st.showsAbout)
        libCheck("project page: Delete is on while there is another project", st.canDeleteProject)
        st.leaveProjectSettings()
        libCheck("project page: Done returns to the timeline", st.page == .library)
        st.showProjectSettings(); rig.model.libraryProject = nil; st.projectChanged()
        libCheck("project page: All projects has no project page", st.page == .library && !st.canShowProjectSettings)
    }

    // =========================================================================================== a run never opens anything on the owner's screen
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig); rig.model.libraryProject = h
        QuietWindows.resetOpened()
        let hc = HandoffController(model: rig.model, projectID: h)
        hc.showInFinder()                                                  // the default reveal, not a stub: this is the call that used to open Finder
        let st = LibraryState(model: rig.model); st.projectChanged()
        st.showProjectFolder()
        let ask = st.ask; await ask.primary()                              // Set up opens the download page
        libCheck("quiet: Show in Finder, Show project folder and Set up open nothing and are recorded instead",
                 QuietWindows.on && QuietWindows.wouldHaveOpened.count >= 2 && QuietWindows.wouldHaveOpened.contains { $0.lastPathComponent == "HANDOFF.md" } && QuietWindows.wouldHaveOpened.contains { $0.lastPathComponent == h },
                 "\(QuietWindows.wouldHaveOpened.map(\.lastPathComponent))")
        libCheck("quiet: the file panels answer cancelled without opening", !QuietWindows.runModal(NSOpenPanel()))
        let sent = await QuietWindows.open(rig.root, in: URL(fileURLWithPath: "/Applications/Nothing.app"))
        libCheck("quiet: opening a folder in another app is accepted and not done", sent == nil && QuietWindows.wouldHaveOpened.last == rig.root)
        QuietWindows.resetOpened()
    }

    // =========================================================================================== words (9, 5.16 to 5.18)
    do {
        typealias L = Words.Library
        let must: [String] = [L.star, L.menuNote, L.menuImage, L.menuScreenshot, L.copyImage, L.copyImageAndNote, L.deleteProject, L.ask, L.arrange, L.story, L.saveFolder, L.suggestThemes]
        libCheck("words: every new string is checked for banned words", must.allSatisfy { Words.everyString.contains($0) })
        for (name, text) in Words.errors where [L.deleteFailed, L.undoFailed, L.deleteProjectFailed, L.saveFolderMissing, L.moveFailed].contains(text) {
            libCheck("words: error \(name) is 12 to 20 words", (12...20).contains(Words.count(text)), "\(Words.count(text))")
        }
        libCheck("words: the Library list stays at 30 or fewer", { Words.libraryBudgets.first { $0.state.hasPrefix("library, a project with an item selected") }.map { $0.strings.reduce(0) { $0 + Words.count($1) } <= 30 } ?? false }())
        libCheck("words: nothing new uses an em dash, a middot or a symbol", Words.libraryV2Strings.allSatisfy { s in !Words.banned.contains { s.lowercased().contains($0) && $0.count == 1 } })
        libCheck("words: the delete alert names the count and the project", L.deleteProjectAsk("Harbor", 138) == "Delete Harbor and 138 items?")
        libCheck("words: spoken-only names are never drawn words in the budgets", ![L.star, L.unstar, L.renameItem, L.addToProject, L.starredOnly].contains { n in Words.budgets.contains { $0.strings.contains(n) } })
    }
}
