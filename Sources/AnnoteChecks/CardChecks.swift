import AppKit
import Foundation
import AnnoteCore
@testable import AnnoteApp

// ---------- the note card and the island panel (owner, 2026-12-12) ----------
// Save, Delete, "Copy only", a click on the picture, the Saved status, persistent notices, the row's Save and Cancel, and the Esc fix.
// The controller needs a window server, so what it does is checked through the pure rules it calls (`ClickAwayRule`, `KeyRouter`).

@MainActor func cardChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report("card: " + name, ok(), detail()) }
    func open(_ r: Rig) async { r.model.hotkeyPressed(); await r.settle() }

    // ---- Save: the same path as Return ----
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r); r.model.draft = "kept"
        r.model.closeCard(.save)
        check("Save keeps the typed note and closes", r.model.items.first?.note == "kept" && r.model.cardItemID == nil)
        check("Save says Saved", r.model.view == .confirm(Words.saved), "\(r.model.view)")
        check("Save does not create a second item", r.model.items.count == 1)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r)
        r.model.closeCard(.save)
        check("Save with an empty note keeps the item as No note", r.model.items.count == 1 && r.model.items[0].note.isEmpty && r.model.view == .confirm(Words.saved))
    }
    do {
        // Esc is a dismissal, and the app closing the card on its way somewhere else says nothing.
        let r = Rig(); defer { r.cleanup() }
        await open(r); r.model.closeCard(.skip)
        check("Esc says nothing", r.model.view == .collapsed)
        await open(r); r.model.closeCard(.save, announce: false)
        check("a close the app makes says nothing", r.model.view == .collapsed)
        await open(r); r.model.openPanel()
        check("opening the panel from a card says nothing and shows the panel", r.model.view == .panel, "\(r.model.view)")
        r.model.closePanel(keepText: false)
        await open(r); let id = r.model.cardItemID!
        _ = _ignore(try? r.model.vault.createProject("Other")); r.model.reload()
        let other = r.model.projects.first { $0.name == "Other" }!.id
        r.model.move(id, to: other)
        check("moving the card's item says nothing", r.model.view == .collapsed && r.model.cardItemID == nil, "\(r.model.view)")
    }
    do {
        // A message that arrived while the card was open waits for the Saved status to end, and then shows.
        let r = Rig(); defer { r.cleanup() }
        await open(r)
        r.model.tell(.paused)
        r.model.closeCard(.save)
        check("a queued message waits behind the Saved status", r.model.view == .confirm(Words.saved), "\(r.model.view)")
        r.sched.fire("toast")
        check("and then shows, because the toast ends through show()", r.model.view == .error(.paused), "\(r.model.view)")
        check("and stays until it is dismissed", r.sched.pending["error"] == nil)
    }

    // ---- Save and copy, and Copy only ----
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r); r.model.draft = "Because"
        r.model.saveAndCopyCard()
        check("Save and copy saves, copies the comment and says so", r.model.items.first?.note == "Because" && r.clip.writes.last?.contains("Note: Because") == true && r.model.view == .confirm(Words.savedCopied))
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r); r.model.draft = "  typed but not saved  "
        r.model.copyCardOnly()
        let out = r.clip.writes.last ?? ""
        check("Copy only writes the comment with the typed note", out.contains("Note: typed but not saved"), out)
        check("Copy only keeps the card open and the keyboard", r.model.view == .card && r.model.cardHasKeyboard)
        check("Copy only saves nothing", r.model.items.first?.note == "" && r.model.draft == "  typed but not saved  ")
        check("Copy only says Copied", r.model.cardStatus == Words.copied)
        check("Copy only reads nothing", r.clip.reads == 0)
        r.sched.fire("cardStatus")
        check("the status clears itself", r.model.cardStatus == nil)
        r.model.closeCard(.skip)
        check("Esc after Copy only still leaves the note empty", r.model.items.first?.note == "")
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r)
        r.model.copyCardOnly()
        check("Copy only with no note has no Note line", r.clip.writes.last?.contains("Note:") == false, r.clip.writes.last ?? "")
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.copyCardOnly(); r.model.copyCardImage(); r.model.deleteCardItem()
        check("with no card open, the card's actions do nothing", r.clip.writes.isEmpty && r.clip.pngs.isEmpty && r.model.view == .collapsed)
    }

    // ---- a click on the picture ----
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r)
        let kb = r.model.cardHasKeyboard
        let done = r.model.copyCardImage()
        check("a click on the picture copies it and leaves the island open", done && r.model.view == .card && r.model.cardItemID != nil)
        check("it writes the picture's bytes", r.clip.pngs.count == 1 && !(r.clip.pngs.last?.png.isEmpty ?? true))
        check("it is a write, never a read", r.clip.reads == 0)
        check("it does not take or give the keyboard", r.model.cardHasKeyboard == kb)
        check("it says Image copied in the header's place", r.model.cardStatus == Words.imageCopied)
        check("it does not end the card or call the close hook", r.model.items.count == 1 && r.model.cardItemID != nil)
        r.sched.fire("cardStatus")
        check("the status clears itself after the toast time", r.model.cardStatus == nil)
        check("the clipboard write carries no text", r.clip.pngs.last?.text == nil)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r)
        r.model.copyCardImage()
        r.model.closeCard(.save)
        check("closing the card clears a status", r.model.cardStatus == nil)
    }
    do {
        // A Note has no picture, so a click on nothing writes nothing.
        let r = Rig(); defer { r.cleanup() }
        _ = r.model.addNote("just text", to: r.model.activeProject)
        check("an item with no picture writes nothing", r.model.copyImage(r.model.items[0]) == false && r.clip.pngs.isEmpty)
    }
    do {
        // The Library's Copy image still announces. The card's click does not.
        let r = Rig(); defer { r.cleanup() }
        await open(r); r.model.closeCard(.skip); r.sched.fire("toast")
        r.model.copyImage(r.model.items[0])
        check("the Library's copy still shows Copied in the island", r.model.view == .confirm(Words.copied), "\(r.model.view)")
    }

    // ---- Delete ----
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r); r.model.draft = "oops"
        r.model.deleteCardItem()
        check("Delete removes the item and says Deleted, with Undo", r.model.items.isEmpty && r.model.view == .undo(Words.deleted), "\(r.model.view)")
        check("Delete leaves the Library's Undo bar able to restore it", r.model.undoBar == .item(101), "\(String(describing: r.model.undoBar))")
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r)
        var called = false; r.model.onCardClosed = { _, _ in called = true }
        r.model.deleteCardItem()
        check("Delete does not call onCardClosed", !called)
    }
    do {
        // A failed Trash keeps the card, keeps the item and says so once the card closes.
        let r = Rig(); defer { r.cleanup() }
        await open(r)
        struct Boom: Error {}
        r.model.vault.trasher = { _ in throw Boom() }
        r.model.deleteCardItem()
        check("a failed Delete keeps the card and the item", r.model.view == .card && r.model.items.count == 1 && r.model.cardItemID != nil, "\(r.model.view)")
        check("and says so after the card closes", { r.model.closeCard(.save); r.sched.fire("toast"); return r.model.view == .error(.deleteFailed) }(), "\(r.model.view)")
        check("the error is the Library's own words", IslandError.deleteFailed.text == Words.Library.deleteFailed && (12...20).contains(Words.count(IslandError.deleteFailed.text)))
    }

    // ---- Delete of a plain Note: "Note deleted" with an Undo button (owner, 2026-12-18) ----
    func noteCard(_ r: Rig, _ text: String) -> Int? {
        let project = r.model.activeProject
        guard r.model.addNote(text, to: project), let made = r.model.items.first(where: { $0.kind == .note && $0.note == text }) else { return nil }
        r.model.openCard(made.id, keyboard: true)
        return made.id
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r); r.model.closeCard(.save); r.sched.fire("toast")
        guard let id = noteCard(r, "Cut the tour.") else { check("a Note could be made for the delete checks", false); return }
        r.model.deleteCardItem()
        check("deleting a Note says Note deleted, with Undo, and not the old one word toast", r.model.view == .undo(Words.noteDeleted) && r.model.items.first(where: { $0.id == id }) == nil, "\(r.model.view)")
        check("the message stays for as long as the delete can be undone", r.sched.pending["toast"]?.0 == NoteRules.undoSeconds && r.sched.pending["undo-delete"]?.0 == NoteRules.undoSeconds, "\(String(describing: r.sched.pending["toast"]?.0)) \(String(describing: r.sched.pending["undo-delete"]?.0))")
        check("the word budget holds: Note deleted and Undo are three words", Words.count(Words.noteDeleted) + Words.count(Words.undo) == 3)
        r.model.undoFromIsland()
        check("Undo brings the Note back with its number and its note, and the island goes quiet", r.model.items.contains { $0.id == id && $0.note == "Cut the tour." } && r.model.view == .collapsed && r.model.deletedItems.isEmpty, "\(r.model.view)")
        let fresh = Vault(root: r.root); try? fresh.reload()
        check("and it is on disk again", fresh.item(id)?.note == "Cut the tour.")
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        guard let id = noteCard(r, "Keep this one.") else { check("a Note could be made for the delete checks", false); return }
        r.model.deleteCardItem()
        r.sched.fire("toast")
        check("when the time is up the message goes and the island is quiet", r.model.view == .collapsed)
        r.sched.fire("undo-delete")
        check("and the delete can no longer be undone", r.model.deletedItems.isEmpty && r.model.items.first(where: { $0.id == id }) == nil)
    }
    do {
        // The Library's bar brought it back first: the island's Undo has nothing to restore, and must not bring back anything else.
        let r = Rig(); defer { r.cleanup() }
        guard let id = noteCard(r, "Back already.") else { check("a Note could be made for the delete checks", false); return }
        r.model.deleteCardItem()
        r.model.undoLast()
        let count = r.model.items.count
        r.model.undoFromIsland()
        check("an Undo already done in the Library leaves the island's message closing quietly", r.model.view == .collapsed && r.model.items.count == count && r.model.items.contains { $0.id == id }, "\(r.model.view)")
    }
    do {
        // The restore fails (the folder cannot be written): the person is told, with the Library's own words, and the item stays deleted.
        let r = Rig(); defer { r.cleanup() }
        guard let id = noteCard(r, "Cannot return.") else { check("a Note could be made for the delete checks", false); return }
        r.model.deleteCardItem()
        try? FileManager.default.removeItem(at: r.root.appendingPathComponent(r.model.activeProject).appendingPathComponent("items"))
        try? "block".write(to: r.root.appendingPathComponent(r.model.activeProject).appendingPathComponent("items"), atomically: true, encoding: .utf8)
        r.model.undoFromIsland()
        check("a restore that fails says so in the Library's words", r.model.view == .error(.undoFailed) && r.model.items.first(where: { $0.id == id }) == nil, "\(r.model.view)")
        check("the error text is the Library's and within its limit", IslandError.undoFailed.text == Words.Library.undoFailed && (12...20).contains(Words.count(IslandError.undoFailed.text)), "\(Words.count(IslandError.undoFailed.text))")
    }
    do {
        // Only a Note gets the new words. An Image keeps the one word toast it had, and the Undo bar keeps its number.
        let r = Rig(); defer { r.cleanup() }
        await open(r); r.model.deleteCardItem()
        check("an Image still says Deleted, with Undo", r.model.view == .undo(Words.deleted), "\(r.model.view)")
        let gone = r.model.deletedItem!
        check("the Library's bar names a Note as Note deleted and any other kind by its number", Words.Library.deleted(gone) == Words.Library.deletedNumber(gone.id) && { var n = gone; n.kind = .note; return Words.Library.deleted(n) == Words.noteDeleted }())
    }
    do {
        // A key on this state does nothing: it takes no keys (the island is non-activating), so a stray Return cannot undo or save.
        check("the Undo state takes no keys", KeyRouter.action(keyCode: KeyRouter.returnKey, flags: [], view: .undo(Words.noteDeleted), editing: false, composing: false) == .passThrough
              && KeyRouter.action(keyCode: KeyRouter.escape, flags: [], view: .undo(Words.noteDeleted), editing: false, composing: false) == .passThrough
              && !KeyRule.allowsKey(view: .undo(Words.noteDeleted), cardHasKeyboard: true, userClicked: true))
    }

    // ---- first run is not ended by anything but a save ----
    do {
        let r = Rig(); defer { r.cleanup() }
        let f = FirstRunFlow(model: r.model, step: .tryIt)
        await open(r); r.model.copyCardOnly(); r.model.copyCardImage()
        check("Copy only and the picture click do not end first run", !f.finished)
        r.model.deleteCardItem()
        check("Delete does not end it either", !f.finished)
        await open(r); r.model.draft = "x"; r.model.closeCard(.save)
        check("Save does, and the Timeline replaces the Saved status", f.finished && r.model.view == .panel, "\(r.model.view)")
    }

    // ---- notices stay until the person acts ----
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.tell(.captureFailed)
        check("an error sets no timer", r.sched.pending["error"] == nil && r.sched.pending["toast"] == nil)
        r.model.tell(.screenOff)
        check("a second error replaces the first and still sets none", r.model.view == .error(.screenOff) && r.sched.pending["error"] == nil)
        r.model.hotkeyPressed(); await r.settle()
        check("the next save replaces it", r.model.view == .card, "\(r.model.view)")
    }
    do {
        // The two timed things stay timed: the Saved status, and the nudge.
        let r = Rig(); defer { r.cleanup() }
        await open(r); r.model.closeCard(.save)
        check("the Saved status is timed at the toast time", r.sched.pending["toast"]?.0 == NoteRules.toastSeconds)
        r.model.show(.nudge(45))
        check("the nudge is still timed", r.sched.pending["error"]?.0 == NoteRules.errorSeconds)
    }

    // ---- the panel's row: Save, Cancel, and Esc are one path ----
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r); r.model.closeCard(.skip); r.sched.fire("toast")
        let id = r.model.items[0].id
        r.model.startEdit(id)
        check("a row being edited has nothing to save yet", r.model.editingID == id && !r.model.canSaveEdit)
        r.model.editDraft = "   "
        check("spaces alone are not a note", !r.model.canSaveEdit)
        r.model.editDraft = "Competitors hide the price"
        check("text can be saved", r.model.canSaveEdit)
        r.model.cancelEdit()
        check("Cancel drops the text and ends the edit", r.model.editingID == nil && r.model.editDraft.isEmpty && r.model.items[0].note.isEmpty)
        r.model.startEdit(id); r.model.editDraft = "Competitors hide the price"
        r.model.submitEdit()
        check("Save stores the note and ends the edit", r.model.items[0].note == "Competitors hide the price" && r.model.editingID == nil)
    }
    do {
        let r = Rig(); defer { r.cleanup() }
        await open(r); r.model.closeCard(.skip); r.sched.fire("toast")
        r.model.openPanel(); r.model.startEdit(r.model.items[0].id); r.model.editDraft = "half"
        r.model.closePanel(keepText: true)
        check("clicking away from a row being edited still saves what was typed", r.model.items[0].note == "half")
    }

    // ---- the Esc fix: another window of Annote's taking over closes the card or the panel ----
    do {
        let views: [IslandView] = [.collapsed, .peek, .selecting, .card, .panel, .error(.paused), .confirm(Words.saved), .nudge(30)]
        for v in views {
            let opens = v == .card || v == .panel
            check("click away rule, a titled window of Annote's, \(v): \(opens)", ClickAwayRule.closes(view: v, isIsland: false, isTitled: true) == opens)
        }
        check("click away rule: the island itself never closes it", !ClickAwayRule.closes(view: .panel, isIsland: true, isTitled: true) && !ClickAwayRule.closes(view: .card, isIsland: true, isTitled: false))
        check("click away rule: an untitled window (an overlay, a pop-up menu) never closes it", !ClickAwayRule.closes(view: .panel, isIsland: false, isTitled: false) && !ClickAwayRule.closes(view: .card, isIsland: false, isTitled: false))
    }
    // The keys do not change: Esc is live only while the island has the keyboard, and only these.
    do {
        func act(_ k: UInt16, _ f: NSEvent.ModifierFlags = [], _ v: IslandView = .card, editing: Bool = false, composing: Bool = false) -> KeyAction {
            KeyRouter.action(keyCode: k, flags: f, view: v, editing: editing, composing: composing)
        }
        let esc = KeyRouter.escape, ret = KeyRouter.returnKey, enter = KeyRouter.keypadEnter
        check("keys: Esc skips the card", act(esc) == .skipCard)
        check("keys: Return passes through to the field", act(ret) == .passThrough)
        check("keys: Command-Return saves and copies", act(ret, .command) == .saveAndCopyCard && act(enter, .command) == .saveAndCopyCard)
        check("keys: Option-, Shift- and Command-Shift-Return pass through", act(ret, .option) == .passThrough && act(ret, .shift) == .passThrough && act(ret, [.command, .shift]) == .passThrough)
        check("keys: Delete and Command-Delete are not routed", act(51) == .passThrough && act(51, .command) == .passThrough)
        check("keys: Esc while composing passes through", act(esc, composing: true) == .passThrough)
        check("keys: Esc with a modifier passes through", act(esc, .command) == .passThrough)
        func naming(_ k: UInt16, _ f: NSEvent.ModifierFlags = [], _ v: IslandView, composing: Bool = false) -> KeyAction {
            KeyRouter.action(keyCode: k, flags: f, view: v, editing: false, composing: composing, naming: true)
        }
        check("keys: Esc with the project name field open closes only the field, on the card and on the panel", naming(esc, [], .card) == .cancelNaming && naming(esc, [], .panel) == .cancelNaming)
        check("keys: with the name field open Return and Command-Return are not ours", naming(ret, [], .card) == .passThrough && naming(ret, .command, .card) == .saveAndCopyCard && naming(ret, [], .panel) == .passThrough)
        check("keys: Esc with the name field open still passes through while composing or with a modifier", naming(esc, [], .card, composing: true) == .passThrough && naming(esc, .command, .panel) == .passThrough)
        check("keys: the name field adds no key to any other view", [IslandView.collapsed, .selecting, .peek, .confirm(Words.saved), .error(.paused)].allSatisfy { naming(esc, [], $0) == .passThrough })
        check("keys: Esc closes the panel, or cancels a row edit", act(esc, [], .panel) == .closePanel && act(esc, [], .panel, editing: true) == .cancelEdit)
        for v in [IslandView.collapsed, .selecting, .peek, .confirm(Words.saved), .error(.paused)] {
            check("keys: nothing is routed on \(v)", act(esc, [], v) == .passThrough && act(ret, .command, v) == .passThrough)
        }
    }

    // ---- the words ----
    do {
        let drawn = [Words.save, Words.delete, Words.saveAndCopy, Words.copyOnly, Words.imageCopied, Words.copyImageLabel, Words.placeholder, Words.saved]
        check("words: every card string passes the banned-word list", drawn.allSatisfy { Words.everyString.contains($0) })
        check("words: the spoken Save options name is held to the list too", Words.everyString.contains(Words.saveOptions))
        check("words: none of them is the banned filler word", !drawn.contains { $0.lowercased().contains("just") })
        check("words: the card's budgets no longer count Copy or Undo", Words.budgets.filter { $0.state.hasPrefix("note card") }.allSatisfy { !$0.strings.contains(Words.copy) && !$0.strings.contains(Words.undo) })
        let worst = Words.budgets.filter { $0.state.hasPrefix("note card") && !$0.state.contains("menu") }.map { $0.strings.map(Words.count).reduce(0, +) }.max() ?? 99
        check("words: the busiest card is inside 16", worst <= 16, "\(worst)")
        check("words: the Save menu has two entries", Words.budgets.first { $0.state.hasPrefix("note card, the Save menu") }?.strings == [Words.saveAndCopy, Words.copyOnly])
    }
}

/// `try?` on a `throws -> T` that is not used would warn. This keeps the check bodies short.
private func _ignore<T>(_ v: T?) -> T? { v }
