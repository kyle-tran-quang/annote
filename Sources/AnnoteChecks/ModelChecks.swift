import Foundation
import AnnoteCore
import AnnoteApp

let figmaURL = "https://www.figma.com/design/AbCdEfGhIjKl/Onboarding-flow?node-id=1-3&t=junk"

@MainActor func modelChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    // ---------- first run ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        check("first run makes My project and makes it active", r.model.projects.map(\.name) == ["My project"] && r.model.activeName == "My project", "\(r.model.projects)")
        check("hotkey registered at launch with the default", r.keys.current == .default)
        check("starts collapsed", r.model.view == .collapsed)
    }
    // ---------- save a screenshot ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle()
        check("a save opens the card with the keyboard", r.model.view == .card && r.model.cardHasKeyboard)
        check("the item is on disk before the user types anything", r.model.items.count == 1 && r.model.items[0].kind == .image && r.model.items[0].image == "images/101.png")
        check("the note card idle timer is armed", r.sched.pending["idle"]?.0 == NoteRules.idleSeconds)
        check("non-Figma app: clipboard never read", r.clip.reads == 0, "\(r.clip.reads)")
        r.model.draft = "Because the grey read better"; r.model.draftChanged()
        check("typing cancels the idle timer", r.sched.pending["idle"] == nil)
        r.model.closeCard(.save)
        check("return keeps the note", r.model.items[0].note == "Because the grey read better" && r.model.view == .confirm(Words.saved), "\(r.model.view)")
        check("saving says Saved, in one word", Words.count(Words.saved) == 1)
        r.sched.fire("toast")
        check("the Saved status clears itself", r.model.view == .collapsed)
    }
    // ---------- the screenshot waits for the area (PRD 5.3 point 4) ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.cap.hold = true
        r.model.hotkeyPressed(); await r.settle()
        check("while choosing an area nothing is saved and the island says so", r.model.view == .selecting && r.model.items.isEmpty)
        check("selection gets the frontmost app and window", r.cap.selects.first == SelectionRequest(frontApp: "Notes", frontWindow: "Untitled"))
        r.model.hotkeyPressed(); await r.settle()
        check("a second hotkey press while choosing is ignored", r.cap.selects.count == 1 && r.model.view == .selecting)
        r.cap.hold = false; r.cap.release(); await r.settle()
        check("the item exists once the area is chosen", r.model.items.count == 1 && r.model.view == .card)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.cap.outcome = .cancelled
        r.model.hotkeyPressed(); await r.settle()
        check("Esc or a click on nothing saves nothing", r.model.items.isEmpty && r.model.view == .collapsed)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.cap.hasPermission = false
        r.model.hotkeyPressed(); await r.settle()
        check("no permission: nothing saved, says why, asks once", r.model.items.isEmpty && r.model.view == .error(.screenOff) && r.cap.requested == 1 && r.cap.selects.isEmpty)
        check("the permission error offers the fix, which resets this app's entry and asks again", IslandError.screenOff.fix == Words.resetScreen)
        r.model.dismissError(); r.model.hotkeyPressed(); await r.settle()
        check("a second save with no permission shows the error and does not ask again", r.model.view == .error(.screenOff) && r.cap.requested == 1, "\(r.cap.requested)")
        r.cap.hasPermission = true; r.model.dismissError()
        r.model.hotkeyPressed(); await r.settle()
        check("saving works once permission is back", r.model.items.count == 1)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.cap.outcome = .failed; r.model.hotkeyPressed(); await r.settle()
        check("a capture failure is reported, not swallowed", r.model.view == .error(.captureFailed) && r.model.items.isEmpty)
        r.sched.fire("error")
        check("an error stays until it is dismissed (owner, 2026-12-12)", r.sched.pending["error"] == nil && r.model.view == .error(.captureFailed), "\(r.model.view)")
        r.model.dismissError()
        check("Dismiss clears it", r.model.view == .collapsed)
    }
    // ---------- Screenshot button (hover state and panel footer call hotkeyPressed) ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.cap.hold = true
        r.model.pointerEntered()
        check("hover state is the peek view", r.model.view == .peek)
        r.model.hotkeyPressed(); await r.settle()
        check("Screenshot from the hover state starts the selection", r.model.view == .selecting && r.cap.selects.count == 1)
        r.cap.release(); await r.settle()
        r.model.openPanel(.timeline); r.model.panelDraft = "half typed"
        r.model.hotkeyPressed(); await r.settle()
        check("Screenshot from the panel keeps the typed note and starts the selection", r.model.view == .selecting && r.model.items.contains { $0.note == "half typed" })
        r.cap.release(); await r.settle()
    }
    // ---------- Figma frame (PRD 5.4) ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.front.bundleID = "com.figma.Desktop"; r.front.name = "Figma"; r.clip.text = figmaURL
        check("hover names the Figma behaviour", r.model.doesNow == Words.doesFigma)
        r.model.hotkeyPressed(); await r.settle()
        let it = r.model.items.first
        check("Figma + a link with node-id saves a Frame", it?.kind == .frame && it?.props.link == "https://www.figma.com/design/AbCdEfGhIjKl/Onboarding-flow?node-id=1-3", "\(String(describing: it))")
        check("the link is cleaned of tracking", it?.props.link?.contains("&t=") == false)
        check("clipboard read once, on the hotkey", r.clip.reads == 1, "\(r.clip.reads)")
        r.model.draft = "Moved the button"; r.model.closeCard(.save, copy: true)
        let out = r.clip.writes.last ?? ""
        check("save and copy puts the Frame comment on the clipboard", out.hasPrefix("#101 Figma frame in Onboarding flow\nLink: ") && out.hasSuffix(Comment.frameLine) && out.contains("Note: Moved the button") && out.contains("Image: \(r.root.path)/"), out)
        check("save and copy confirms in 3 words", r.model.view == .confirm(Words.savedCopied) && Words.count(Words.savedCopied) <= 4)
        r.sched.fire("toast")
        check("the confirmation clears itself", r.model.view == .collapsed)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.front.bundleID = "com.figma.Desktop"; r.front.name = "Figma"; r.clip.text = "just some copied text"
        r.model.hotkeyPressed(); await r.settle()
        check("Figma with no link on the clipboard saves an Image, no fixed line", r.model.items.first?.kind == .image && !r.model.comment(r.model.items[0]).contains("Figma MCP"))
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.front.bundleID = "com.figma.Desktop"; r.clip.text = "https://www.figma.com/design/AbCdEfGhIjKl/Onboarding"
        r.model.hotkeyPressed(); await r.settle()
        check("a link with no node-id is not a Frame", r.model.items.first?.kind == .image)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.front.bundleID = "com.apple.Safari"; r.clip.text = figmaURL
        r.model.hotkeyPressed(); await r.settle()
        check("a Figma link in another app's clipboard is ignored and never read", r.model.items.first?.kind == .image && r.clip.reads == 0)
    }
    // ---------- keys on the card ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle(); r.model.draft = "typed"
        r.model.closeCard(.skip)
        check("esc keeps the item and drops the text, and says nothing", r.model.items.count == 1 && r.model.items[0].note == "" && r.model.view == .collapsed)
        check("an item with no note is listed as No note", r.model.digest.noNote.count == 1)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle(); r.model.draft = "kept by the hotkey"
        r.model.hotkeyPressed(); await r.settle()
        check("the hotkey again saves what is typed and closes", r.model.view == .confirm(Words.saved) && r.model.items.count == 1 && r.model.items[0].note == "kept by the hotkey", "\(r.model.view)")
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle()
        r.sched.fire("idle")
        check("an empty card hands the keyboard back by itself and stays (owner, 2026-12-12)", r.model.view == .card && !r.model.cardHasKeyboard && r.model.items.count == 1, "\(r.model.view)")
        check("a keyboardless card arms no idle timer, even when the pointer leaves it", { r.model.pointerLeft(); return r.sched.pending["idle"] == nil }())
        r.model.cardClicked()
        check("clicking the note takes the keyboard again", r.model.cardHasKeyboard)
        r.model.draft = "back"; r.model.draftChanged(); r.model.draft = ""; r.model.draftChanged()
        check("emptying the note re-arms it", r.sched.pending["idle"]?.0 == NoteRules.idleSeconds)
        r.sched.fire("idle"); r.model.closeCard(.save)
        check("a card without the keyboard still closes on Save", r.model.view == .confirm(Words.saved) && r.model.items.count == 1)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle(); r.model.draft = "mid sentence"; r.model.draftChanged()
        r.sched.fire("idle")
        check("a card with text never closes by itself", r.model.view == .card)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle(); r.model.pointerEntered()
        check("hovering the empty card holds it open", r.sched.pending["idle"] == nil && r.model.view == .card)
        r.model.pointerLeft()
        check("leaving it re-arms a shorter timer", r.sched.pending["idle"]?.0 == NoteRules.hoverRearmSeconds)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle(); r.model.draft = "oops"
        r.model.deleteCardItem()
        check("delete removes the item and its number is not reused", r.model.items.isEmpty && r.model.view == .undo(Words.deleted))
        check("the Library's Undo bar can bring it back", r.model.deletedItems.last?.item.id == 101)
        check("delete is not a save: the card's close hook does not fire", r.model.cardItemID == nil)
        r.sched.fire("toast"); r.model.hotkeyPressed(); await r.settle()
        check("the next item is #102, not #101", r.model.items.first?.id == 102, "\(String(describing: r.model.items.first?.id))")
    }
    // ---------- hot corner: never swallow a sentence ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.secondsSinceKey = { 0.5 }
        r.model.cornerFired(); await r.settle()
        check("a corner after typing opens the card WITHOUT the keyboard", r.model.view == .card && !r.model.cardHasKeyboard)
        r.model.cardClicked()
        check("clicking the note takes the keyboard", r.model.cardHasKeyboard)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.secondsSinceKey = { 3 }
        r.model.cornerFired(); await r.settle()
        check("a corner after a pause takes the keyboard", r.model.cardHasKeyboard)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.corners.values = [.br: 14]
        r.model.refreshSystem()
        check("only free corners can be picked", r.model.cornerStatuses.filter(\.isFree).count == 3)
        r.model.setCorner(.br)
        check("a corner macOS uses cannot be picked", r.model.corner == nil)
        r.model.setCorner(.bl)
        check("a free corner can", r.model.corner == .bl && r.defaults.string(forKey: "corner") == "bl")
        r.corners.values = [.br: 14, .bl: 2]
        r.model.refreshSystem()
        check("macOS takes our corner later: ours turns off and says so", r.model.corner == nil && r.model.view == .error(.cornerTaken(corner: .bl, action: "Mission Control")))
        check("the message is the one the spec gives", IslandError.cornerTaken(corner: .bl, action: "Mission Control").text == "Bottom left now runs Mission Control in macOS. Annote's corner is off.")
        check("and the setting is cleared", r.defaults.string(forKey: "corner") == nil)
    }
    // ---------- assignable hotkey ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let k = Hotkey(keyCode: 40, modifiers: Hotkey.control | Hotkey.option, key: "K")
        check("a free shortcut can be assigned", r.model.assignHotkey(k) == nil && r.model.hotkey == k && r.keys.current == k)
        check("it is remembered", (r.defaults.data(forKey: "hotkey").flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) }) == k)
        let r2 = Rig(root: r.root, suite: r.suite)
        check("and used again at the next launch", r2.keys.current == k && r2.model.hotkey == k)
        r.keys.handler?()
        check("the new shortcut saves", r.model.view == .selecting || r.model.view == .card)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.keys.refuse = .taken
        let p = r.model.assignHotkey(Hotkey(keyCode: 40, modifiers: Hotkey.control | Hotkey.option, key: "K"))
        check("another app holding it is reported", p == .taken)
        check("a failed attempt keeps the old shortcut", r.model.hotkey == .default && r.defaults.data(forKey: "hotkey") == nil)
        r.keys.refuse = nil
        check("a plain key is refused before registering", r.model.assignHotkey(Hotkey(keyCode: 40, modifiers: 0, key: "K")) == .needsModifier && r.keys.registered.count == 2, "\(r.keys.registered.count)")
        r.sys.list = [SystemShortcut(id: 64, keyCode: 40, flags: SystemShortcuts.controlFlag | SystemShortcuts.optionFlag, name: "Spotlight")]
        check("a shortcut macOS uses is refused and named", r.model.assignHotkey(Hotkey(keyCode: 40, modifiers: Hotkey.control | Hotkey.option, key: "K")) == .macOS("Spotlight"))
        check("reset goes back to the default", r.model.resetHotkey() == nil && r.model.hotkey == .default)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.sys.list = SystemShortcuts.parse(["61": ["enabled": true, "value": ["parameters": [32, 49, 786432], "type": "standard"]]])
        r.model.refreshSystem()
        check("macOS taking the saved shortcut later raises the notice window", r.model.hotkeyNotice == .macOS("the next input source") && r.model.hotkeyProblem == .macOS("the next input source"))
        check("it puts nothing in the island and sets no timer", r.model.view == .collapsed && r.sched.pending["error"] == nil, "\(r.model.view)")
        r.model.closeHotkeyNotice()
        check("closing the notice clears it", r.model.hotkeyNotice == nil && r.model.hotkeyProblem != nil)
        r.model.refreshSystem()
        check("a closed notice is not raised again for the same problem", r.model.hotkeyNotice == nil)
        r.sys.list = []; r.model.refreshSystem()
        check("the problem going away clears it", r.model.hotkeyProblem == nil && r.model.hotkeyNotice == nil)
        r.sys.list = SystemShortcuts.parse(["61": ["enabled": true, "value": ["parameters": [32, 49, 786432], "type": "standard"]]])
        r.model.refreshSystem()
        check("a problem that comes back is raised again", r.model.hotkeyNotice == .macOS("the next input source"))
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.keys.refuse = .taken
        let r2 = Rig(root: r.root, suite: r.suite); _ = r2
        let m = AppModel(vault: Vault(root: r.root), clipboard: r.clip, front: r.front, capture: r.cap, hotkeys: r.keys, systemShortcuts: r.sys, corners: r.corners, scheduler: r.sched, defaults: r.defaults)
        m.start()
        check("a shortcut that cannot register at launch raises the notice", m.hotkeyNotice == .taken && m.hotkeyProblem == .taken && m.view == .collapsed)
        check("assigning a working shortcut clears the notice", m.hotkeyProblem != nil && { r.keys.refuse = nil; _ = m.assignHotkey(Hotkey(keyCode: 40, modifiers: Hotkey.control | Hotkey.option, key: "K")); return m.hotkeyNotice == nil && m.hotkeyProblem == nil }())
    }
    // ---------- projects (PRD 5.6) ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.newProject("Harbor")
        check("a new project becomes active", r.model.activeName == "Harbor" && r.defaults.string(forKey: "active") == "harbor")
        r.model.hotkeyPressed(); await r.settle()
        check("the hotkey saves into the active project", r.model.items.first?.project == "harbor")
        r.model.moveCardItem(to: "my-project")
        check("the card menu moves the item and keeps that project for the next save", r.model.items.first?.project == "my-project" && r.model.activeProject == "my-project" && r.defaults.string(forKey: "active") == "my-project")
        r.model.closeCard(.save)
        r.model.setActive("harbor")
        r.model.libraryProject = "my-project"
        check("choosing a project in the Library does not change the active one", r.model.activeProject == "harbor")
        r.model.setActive("nope")
        check("an unknown project is ignored", r.model.activeProject == "harbor")
    }
    // ---------- the island's project menu: New project (owner, 2026-12-17) ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let first = r.model.activeProject, count = r.model.projects.count
        check("new project: the name field does not open while the island is collapsed", { r.model.beginNewProject(); return !r.model.namingProject }())
        r.model.openPanel()
        r.model.beginNewProject()
        check("new project, panel: the entry opens an empty name field", r.model.namingProject && r.model.projectDraft.isEmpty && r.model.view == .panel)
        check("new project, panel: Return on an empty name makes nothing and keeps the field", !r.model.submitNewProject() && r.model.namingProject && r.model.projects.count == count)
        r.model.projectDraft = "   "
        check("new project, panel: a name of spaces makes nothing", !r.model.submitNewProject() && r.model.projects.count == count)
        r.model.cancelNewProject()
        check("new project, panel: Esc closes the field and drops the name", !r.model.namingProject && r.model.projectDraft.isEmpty && r.model.view == .panel && r.model.projects.count == count)
        r.model.beginNewProject(); r.model.projectDraft = "  Atlas  "
        check("new project, panel: Return makes the project and it becomes the active one", r.model.submitNewProject() && r.model.projects.count == count + 1 && r.model.activeName == "Atlas" && r.model.activeProject != first)
        check("new project, panel: the field closes and the panel stays open", !r.model.namingProject && r.model.projectDraft.isEmpty && r.model.view == .panel)
        r.model.beginNewProject(); r.model.projectDraft = "half typed"
        r.model.closePanel(keepText: false)
        check("new project: leaving the panel drops the field and the name", !r.model.namingProject && r.model.projectDraft.isEmpty && r.model.projects.count == count + 1)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle()
        let from = r.model.items.first?.project, count = r.model.projects.count
        r.model.beginNewProject()
        check("new project, card: the entry opens the name field and the card keeps the keyboard", r.model.namingProject && r.model.view == .card && r.model.cardHasKeyboard)
        r.model.draft = "Why this"
        r.model.projectDraft = "Beacon"
        check("new project, card: Return makes the project", r.model.submitNewProject() && r.model.projects.count == count + 1)
        let beacon = r.model.projects.first { $0.name == "Beacon" }?.id
        check("new project, card: the saved item moves into it and it becomes the active one", beacon != nil && r.model.items.first?.project == beacon && r.model.activeProject == beacon && beacon != from)
        check("new project, card: the card stays open with its note", r.model.view == .card && r.model.draft == "Why this" && !r.model.namingProject)
        r.model.beginNewProject()
        r.model.hotkeyPressed(); await r.settle()
        check("new project, card: a new save closes the field", !r.model.namingProject)
    }
    do {
        // A card that has no keyboard (a corner save after typing): choosing the entry is the click that asks for it.
        let r = Rig(); defer { r.cleanup() }
        r.model.secondsSinceKey = { 0.5 }
        r.model.cornerFired(); await r.settle()
        check("new project, corner card: it opens without the keyboard", r.model.view == .card && !r.model.cardHasKeyboard)
        r.model.beginNewProject()
        check("new project, corner card: the entry takes the keyboard for the name field", r.model.namingProject && r.model.cardHasKeyboard)
    }
    do {
        // An open name field is somewhere a person is typing, so an empty note behind it must not hand the keyboard back.
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle()
        r.model.beginNewProject()
        r.sched.fire("idle")
        check("new project, card: an open name field is not handed back as idle", r.model.cardHasKeyboard && r.model.namingProject)
        r.model.cancelNewProject()
        r.sched.fire("idle")
        check("new project, card: once the field is closed the idle rule is back", !r.model.cardHasKeyboard)
    }
    // ---------- panel ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.openPanel()
        r.model.panelDraft = "Keep the grey nav"; r.model.submitPanelNote()
        check("a panel note is saved as a Note item", r.model.items.first?.kind == .note && r.model.items.first?.note == "Keep the grey nav")
        r.model.panelDraft = "half typed"; r.model.closePanel(keepText: true)
        check("closing the panel keeps typed text", r.model.items.count == 2 && r.model.view == .collapsed)
        r.model.openPanel(); r.model.panelDraft = "dropped"; r.model.closePanel(keepText: false)
        check("esc in the panel drops typed text", r.model.items.count == 2)
        r.model.hotkeyPressed(); await r.settle()
        r.model.closeCard(.skip)
        r.model.openPanel(); r.model.startEdit(r.model.items[0].id); r.model.editDraft = "added later"; r.model.submitEdit()
        check("Add note edits an item after saving", r.model.items.first { $0.note == "added later" } != nil)
        r.model.openPanel()
        let first = r.model.items[0]
        r.model.copy(first)
        check("Copy puts the same text on the clipboard that the template gives", r.clip.writes.last == Comment.make(first, vault: r.root))
        r.model.copySummary()
        check("Copy in Summary puts the week on the clipboard", r.clip.writes.last?.hasPrefix("Week \(WeekID(Date()).week), My project") == true, r.clip.writes.last ?? "")
        r.model.weekOffset = -1
        check("stepping back a week shows an empty Summary", r.model.digest.isEmpty)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle()
        r.model.openPanel()
        check("opening the panel while the card is open keeps the note and closes it", r.model.view == .panel && r.model.cardItem == nil && r.model.items.count == 1)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle(); r.model.draft = "keep me"; r.model.closeCard(.save)
        let id = r.model.items[0].id, imgPath = r.root.appendingPathComponent("my-project/images/\(id).png").path
        r.model.delete(id)
        check("delete removes the item and its image", r.model.items.isEmpty && !FileManager.default.fileExists(atPath: imgPath))
        check("Undo is offered for 6 seconds", r.model.deletedItem?.id == id && r.sched.pending["undo-delete"]?.0 == 6)
        r.model.undoDelete()
        check("Undo brings back the note and the picture", r.model.items.first?.note == "keep me" && FileManager.default.fileExists(atPath: imgPath))
        let r2 = Rig(root: r.root, suite: r.suite)
        check("and it is on disk, not only in memory", r2.model.items.first?.id == id)
        r.model.delete(id); r.sched.fire("undo-delete")
        check("after 6 seconds Undo is gone", r.model.deletedItem == nil && r.model.items.isEmpty)
    }
    // ---------- notch gestures ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        check("gestures: on by default", r.model.notchGestures)
        r.model.setNotchGestures(true); r.model.pointerEntered()
        check("gestures: on, hover shows the peek", r.model.view == .peek)
        r.model.setNotchGestures(false)
        check("gestures: turning them off while the peek is up closes it", r.model.view == .collapsed, "\(r.model.view)")
        r.model.pointerEntered()
        check("gestures: off, hover shows no peek", r.model.view == .collapsed && r.model.pointerInside, "\(r.model.view)")
        r.model.pointerLeft()
        let r2 = Rig(root: r.root, suite: r.suite)
        check("gestures: off is remembered", !r2.model.notchGestures)
        r.model.setNotchGestures(true); r.model.pointerEntered()
        check("gestures: enabled again, hover shows the peek", r.model.view == .peek, "\(r.model.view)")
        r.model.pointerLeft(); r.model.setNotchGestures(false)
        r.model.hotkeyPressed(); await r.settle()
        check("gestures: off, the hotkey still saves", r.model.items.count == 1, "\(r.model.items.count)")
    }
    // ---------- display Off: hover only ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.setDisplay(.off); r.model.pointerEntered()
        check("display Off: hover shows no peek", r.model.view == .collapsed && r.model.pointerInside && !r.model.hoverOpensPeek, "\(r.model.view)")
        r.model.pointerLeft()
        check("display Off: gestures stay on, so a click still opens the panel", r.model.notchGestures)
        r.model.openPanel(); check("display Off: the panel opens from a click", r.model.view == .panel); r.model.closePanel(keepText: false)
        r.model.hotkeyPressed(); await r.settle()
        check("display Off: the save shortcut saves and opens the note card", r.model.items.count == 1 && r.model.view == .card, "\(r.model.view)")
        r.model.closeCard(.save); r.sched.fire("toast")          // the "Saved" status ends first, then the island is collapsed
        r.model.setDisplay(.automatic); r.model.pointerEntered()
        check("display Off then Automatic: hover shows the peek again", r.model.view == .peek, "\(r.model.view)")
        r.model.setDisplay(.off)
        check("choosing Off while the peek is up closes it", r.model.view == .collapsed, "\(r.model.view)")
        r.model.pointerLeft(); r.model.setDisplay(.notch); r.model.setNotchGestures(false); r.model.pointerEntered()
        check("menu bar gestures off still turn hover off, whatever Display says", r.model.view == .collapsed && !r.model.hoverOpensPeek, "\(r.model.view)")
        r.model.pointerLeft(); r.model.setNotchGestures(true)
        for d in [DisplayStyle.automatic, .notch, .island] { r.model.setDisplay(d); check("hover is on for \(d)", r.model.hoverOpensPeek) }
    }
    // ---------- pause ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.setPaused(true); r.model.hotkeyPressed(); await r.settle()
        check("paused: nothing saved and it says Saving is paused, not a disk error", r.model.items.isEmpty && r.cap.selects.isEmpty && r.model.view == .error(.paused), "\(r.model.view)")
        check("paused: the shortcut is released", r.keys.current == nil)
        let r2 = Rig(root: r.root, suite: r.suite)
        check("pause is remembered by the model", r2.model.paused)
        check("a launch while paused does not register the shortcut", r2.keys.current == nil)
        r.model.dismissError(); r.model.setPaused(false)
        check("resumed: the shortcut is live again", r.keys.current == .default)
    }
    // ---------- a system message must never replace what the user is typing (review fix) ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.corners.values = [:]; r.model.setCorner(.bl)
        r.model.hotkeyPressed(); await r.settle(); r.model.draft = "half a sentence"; r.model.draftChanged()
        r.corners.values = [.bl: 2]
        r.model.refreshSystem()
        check("macOS taking the corner while a note is open leaves the card alone", r.model.view == .card && r.model.draft == "half a sentence")
        check("and the corner is still turned off", r.model.corner == nil)
        r.model.closeCard(.save)
        check("the typed note was saved", r.model.items.first?.note == "half a sentence")
        check("the Saved status comes first", r.model.view == .confirm(Words.saved), "\(r.model.view)")
        r.sched.fire("toast")
        check("the message then shows once the island is idle", r.model.view == .error(.cornerTaken(corner: .bl, action: "Mission Control")), "\(r.model.view)")
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.openPanel(); r.model.panelDraft = "typing in the panel"
        r.sys.list = SystemShortcuts.parse(["61": ["enabled": true, "value": ["parameters": [32, 49, 786432], "type": "standard"]]])
        r.model.refreshSystem()
        check("a shortcut conflict does not close the panel", r.model.view == .panel && r.model.panelDraft == "typing in the panel")
        r.model.closePanel(keepText: true)
        check("the notice is raised at once, because it is its own window", r.model.hotkeyNotice != nil)
        r.model.closePanel(keepText: true)
        check("the panel note is kept and the island shows no line for it", r.model.items.count == 1 && r.model.view == .collapsed, "\(r.model.view)")
        r.model.closeHotkeyNotice(); r.model.refreshSystem()
        check("the same problem is not announced again on every refresh", r.model.hotkeyNotice == nil, "\(String(describing: r.model.hotkeyNotice))")
    }
    // ---------- rebuild from disk ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.hotkeyPressed(); await r.settle(); r.model.draft = "survives"; r.model.closeCard(.save)
        let r2 = Rig(root: r.root, suite: r.suite)
        check("a new launch rebuilds the whole index from disk", r2.model.items.count == 1 && r2.model.items[0].note == "survives" && r2.model.activeName == "My project")
    }
}

// ---------- the assignable hotkey, against the real Carbon registrar and recorder (review fixes) ----------
@MainActor func hotkeyChecks(_ report: @escaping (String, Bool, String) -> Void) {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    let a = Hotkey(keyCode: 40, modifiers: Hotkey.control | Hotkey.option | Hotkey.shift, key: "K")   // chosen to be unlikely to clash
    let b = Hotkey(keyCode: 38, modifiers: Hotkey.control | Hotkey.option | Hotkey.shift, key: "J")
    let reg = CarbonHotkeyRegistrar(), other = CarbonHotkeyRegistrar()
    var pressed = 0
    check("a free combination registers", reg.register(a) { pressed += 1 } == nil)
    check("another registrar asking for it gets .taken", other.register(a) {} == .taken)
    check("the same keys again, with a new label, is not a conflict with ourselves", reg.register(Hotkey(keyCode: a.keyCode, modifiers: a.modifiers, key: "k")) { pressed += 1 } == nil)
    check("a refused change keeps the old shortcut", { _ = other.register(b) {}; return reg.register(b) {} == .taken }() && { CarbonHotkeyRegistrar.press(reg.id); return pressed == 1 }())
    other.unregister()
    check("moving to a free one releases the old one", reg.register(b) { pressed += 1 } == nil && other.register(a) {} == nil)
    other.unregister()

    // The stuck-flag bug: a recorder freed without stop() must not swallow the save hotkey for the rest of the session.
    var presses = 0
    _ = reg.register(b) { presses += 1 }
    do { let r = HotkeyRecorder(); r.start(onKey: { _ in }, onCancel: {}); check("recording is on while a recorder lives", HotkeyRecorder.isRecording) }
    check("a freed recorder does not leave recording on", !HotkeyRecorder.isRecording)
    CarbonHotkeyRegistrar.press(reg.id)
    check("the save hotkey still saves after a recorder is freed mid-recording", presses == 1, "\(presses)")
    // While a recorder is live, the current combination is the one being recorded and does not save.
    var got: Hotkey?
    let live = HotkeyRecorder(); live.start(onKey: { got = $0 }, onCancel: {})
    CarbonHotkeyRegistrar.press(reg.id)
    check("while recording, the current combination is taken by the recorder", got?.keyCode == b.keyCode && presses == 1, "\(String(describing: got)) \(presses)")
    check("and recording ends", !HotkeyRecorder.isRecording)
    live.stop(); reg.unregister()

    // Reader: Carbon list. It must see what the plist cannot.
    let r = SymbolicHotkeysReader()
    let list = r.read()
    check("the shortcut reader sees macOS's built-in shortcuts, not only changed ones", list.count > 20, "\(list.count)")
    check("Command Space (Spotlight or Finder search) is in the list", list.contains { $0.keyCode == 49 && $0.flags == SystemShortcuts.cmdFlag })
    check("a combination macOS uses is refused", HotkeyRule.validate(Hotkey(keyCode: 49, modifiers: Hotkey.cmd | Hotkey.option, key: "Space"), system: list) != nil || !list.contains { $0.keyCode == 49 && $0.flags == (SystemShortcuts.cmdFlag | SystemShortcuts.optionFlag) })
    check("Fn bit never leaks into the flags", list.allSatisfy { $0.flags & ~SystemShortcuts.mask == 0 })
    check("the plist reader's names survive when the key and modifiers match", SymbolicHotkeysReader.flags(fromCarbon: Hotkey.control | Hotkey.option) == SystemShortcuts.controlFlag | SystemShortcuts.optionFlag)
}

// ---------- the microphone button, against a fake recognizer (review fixes: it must stop with the card) ----------
@MainActor final class FakeDictation: Dictating {
    var state: Dictation.State = .idle; var text = ""; var starts = 0, stops = 0; var denyNext = false
    func start() { starts += 1; text = ""; state = denyNext ? .denied : .listening }
    @discardableResult func stop() -> String { stops += 1; if state == .listening { state = .idle }; return text }
}
@MainActor func micChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    func card() async -> (Rig, MicBridge, FakeDictation) {
        let r = Rig(); r.model.hotkeyPressed(); await r.settle()
        let d = FakeDictation(); return (r, MicBridge(model: r.model, dictation: d), d)
    }
    do {
        let (r, m, d) = await card(); defer { r.cleanup() }
        check("the mic does nothing when there is no card", { let r2 = Rig(); defer { r2.cleanup() }; let d2 = FakeDictation(); MicBridge(model: r2.model, dictation: d2).toggle(); return d2.starts == 0 }())
        m.toggle()
        check("the button starts listening", d.starts == 1 && m.state == .listening)
        check("an empty card does not hand the keyboard back while the mic is open", r.model.holdIdle)
        r.sched.fire("idle")
        check("so the idle timer cannot close it", r.model.view == .card)
        d.text = "move the button up"; m.apply(d.text)
        check("heard words reach the note field", r.model.draft == "move the button up")
        m.toggle()
        check("the button again stops it and keeps the words", d.stops >= 1 && r.model.draft == "move the button up" && !r.model.holdIdle)
    }
    do {
        let (r, m, d) = await card(); defer { r.cleanup() }
        r.model.draft = "Already typed"
        m.toggle(); d.text = "and spoken"; m.apply(d.text)
        check("speech is appended to what was typed, never overwriting it", r.model.draft == "Already typed and spoken", r.model.draft)
        d.text = "and spoken more"; m.apply(d.text)
        check("a later partial result replaces the spoken part only", r.model.draft == "Already typed and spoken more", r.model.draft)
    }
    do {
        let (r, m, d) = await card(); defer { r.cleanup() }
        m.toggle(); d.text = "heard"; m.apply("heard")
        r.model.closeCard(.save)
        for _ in 0..<20 { await Task.yield() }
        check("the mic stops when the card is saved", d.stops >= 1 && d.state == .idle && !r.model.holdIdle, "stops \(d.stops) state \(d.state)")
        check("and what was heard was saved with the item", r.model.items.first?.note == "heard")
    }
    do {
        let (r, m, d) = await card(); defer { r.cleanup() }
        m.toggle(); r.model.deleteCardItem()
        for _ in 0..<20 { await Task.yield() }
        check("the mic stops when the card is deleted", d.state == .idle && d.stops >= 1)
    }
    do {
        let (r, m, d) = await card(); defer { r.cleanup() }
        m.toggle(); r.model.openPanel()
        for _ in 0..<20 { await Task.yield() }
        check("the mic stops when the panel opens", d.state == .idle && d.stops >= 1)
    }
    do {
        let (r, m, d) = await card(); defer { r.cleanup() }
        d.denyNext = true; m.toggle()
        check("a denied microphone shows the denied state and does not hold the card open", m.state == .denied && !r.model.holdIdle)
        r.sched.fire("idle")
        check("so an empty card still hands the keyboard back", r.model.view == .card && !r.model.cardHasKeyboard)
    }
}
