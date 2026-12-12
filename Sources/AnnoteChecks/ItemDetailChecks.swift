import AppKit
import SwiftUI
import AnnoteCore
@testable import AnnoteApp

/// The Library's item page and card actions (owner, 2026-12-12): Left and Right between items, the note as the title and the one input,
/// the "Copy as prompt for agents" accordion, the right-click copy of the picture, and the image card's hover pill. Pure state only: no
/// check here posts a key, opens a menu or shows a window. What none of them can say is whether the arrow monitor sees the key while a
/// real Library window is key, whether Return submits and Option Return adds a line in the vertical field, and whether a click on Save
/// is seen as the field losing focus. A person in a real window settles those.
@MainActor func itemDetailChecks() {
    func harbor(_ rig: LibRig) -> String { rig.model.projects.first { $0.name == "Harbor" }!.id }
    func other(_ rig: LibRig) -> String { rig.model.projects.first { $0.name == "Studio" }!.id }
    func item(_ rig: LibRig, _ id: Int) -> Item? { rig.model.items.first { $0.id == id } }

    // ---------- Left and Right ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig), st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let strip = rig.model.items.filter { $0.project == h }
        st.open(item: strip[3].id)
        libCheck("arrows: Right opens the next item in the strip, which is older", st.openNeighbour(1) && st.selectedID == strip[4].id)
        libCheck("arrows: Left opens the previous one, which is newer", st.openNeighbour(-1) && st.selectedID == strip[3].id)
        st.open(item: strip[0].id)
        libCheck("arrows: Left on the newest does nothing and does not wrap", !st.openNeighbour(-1) && st.selectedID == strip[0].id && st.neighbour(of: strip[0].id, -1) == nil)
        st.open(item: strip[strip.count - 1].id)
        libCheck("arrows: Right on the oldest does nothing and does not wrap", !st.openNeighbour(1) && st.selectedID == strip[strip.count - 1].id && st.neighbour(of: strip[strip.count - 1].id, 1) == nil)
        libCheck("arrows: with no item open there is nowhere to go", { st.closeItem(); return !st.openNeighbour(1) && !st.showsItemPage }())

        for z in ZoomStop.allCases {
            let g = LibraryGrouping(now: rig.model.now()).groups(strip, by: z.by, headings: [:]).flatMap(\.items).map(\.id)
            libCheck("arrows: the strip order is the timeline's reading order at \(z)", g == strip.map(\.id))
        }

        st.query = strip[1].note.isEmpty ? "zzzz" : String(strip[1].note.prefix(4)); st.mode = .timeline
        rig.model.libraryProject = nil; st.projectChanged()
        st.open(item: strip[2].id)
        libCheck("arrows: from All projects with a search, the neighbour is in the open item's own project", st.neighbour(of: strip[2].id, 1) == strip[3].id && rig.model.items.first { $0.id == st.neighbour(of: strip[2].id, 1)! }?.project == h)
        st.query = ""

        let victim = strip[5].id
        st.open(item: strip[4].id)
        rig.model.delete(victim)
        libCheck("arrows: a deleted neighbour is skipped", st.neighbour(of: strip[4].id, 1) == strip[6].id)

        libCheck("arrows: a plain Left and Right step", LibraryState.arrowStep(keyCode: 123, modifiers: [], editing: false) == -1 && LibraryState.arrowStep(keyCode: 124, modifiers: [], editing: false) == 1)
        libCheck("arrows: Up, Down, Return, Esc and letters do nothing", [126, 125, 36, 53, 0, 49].allSatisfy { LibraryState.arrowStep(keyCode: UInt16($0), modifiers: [], editing: false) == nil })
        libCheck("arrows: any modifier does nothing", [NSEvent.ModifierFlags.command, .option, .control, .shift].allSatisfy { LibraryState.arrowStep(keyCode: 124, modifiers: $0, editing: false) == nil })
        libCheck("arrows: while a note is being typed they move the caret", LibraryState.arrowStep(keyCode: 123, modifiers: [], editing: true) == nil && LibraryState.arrowStep(keyCode: 124, modifiers: [], editing: true) == nil)
        libCheck("arrows: Esc still closes the page", { st.open(item: strip[0].id); st.closeItem(); return !st.showsItemPage }())
    }

    // ---------- the note is the title and the one input ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig), st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let items = rig.model.items.filter { $0.project == h }
        let withNote = items.first { $0.hasNote }!, bare = items.first { !$0.hasNote }
        st.beginNote(withNote.id)
        libCheck("note: opening loads the stored note", st.noteEditingID == withNote.id && st.noteDraft == withNote.note && st.selectedID == withNote.id)
        if let bare {
            st.beginNote(bare.id)
            libCheck("note: an item with no note opens an empty draft", st.noteEditingID == bare.id && st.noteDraft.isEmpty)
            st.cancelNote()
            libCheck("note: Esc leaves an item with no note as it was", item(rig, bare.id)?.hasNote == false && st.noteEditingID == nil)
        }
        st.beginNote(withNote.id); st.noteDraft = "   Moved the button   "
        let title = withNote.title
        libCheck("note: Return trims and saves", st.commitNote() && item(rig, withNote.id)?.note == "Moved the button" && st.noteEditingID == nil && st.noteDraft.isEmpty)
        libCheck("note: the stored title does not change when the note does", item(rig, withNote.id)?.title == title)
        libCheck("note: it is on disk, a fresh Vault reads it", { let v = Vault(root: rig.root); try? v.reload(); return v.item(withNote.id)?.note == "Moved the button" }())
        libCheck("note: the copy comment shows it and still leads with the number", rig.model.comment(item(rig, withNote.id)!).hasPrefix("#\(withNote.id) ") && rig.model.comment(item(rig, withNote.id)!).contains("Note: Moved the button"))

        st.beginNote(withNote.id); st.noteDraft = "  \n  "
        libCheck("note: a blank note changes nothing and never clears the stored one", !st.commitNote() && item(rig, withNote.id)?.note == "Moved the button")
        st.beginNote(withNote.id)
        let before = rig.model.items.count
        libCheck("note: the same text is a save that writes nothing", st.commitNote() && rig.model.items.count == before && item(rig, withNote.id)?.note == "Moved the button")

        // leaving the item saves what was typed
        let a = items[0].id, b = items[1].id
        st.beginNote(a); st.noteDraft = "typed on a"
        st.open(item: b)
        libCheck("note: opening another item saves the typed note", item(rig, a)?.note == "typed on a" && st.noteEditingID == nil)
        st.beginNote(b); st.noteDraft = "typed on b"; st.closeItem()
        libCheck("note: closing the page saves the typed note", item(rig, b)?.note == "typed on b")
        st.open(item: a); st.beginNote(a); st.noteDraft = "second a"; st.select(project: other(rig))
        libCheck("note: switching project saves the typed note", item(rig, a)?.note == "second a" && st.noteEditingID == nil)
        rig.model.libraryProject = h; st.projectChanged()
        st.open(item: a); st.beginNote(a); st.noteDraft = "third a"; st.showSettings()
        libCheck("note: opening Settings saves the typed note", item(rig, a)?.note == "third a" && st.noteEditingID == nil)
        st.leaveSettings()
        st.open(item: a); st.beginNote(a); st.noteDraft = "fourth a"; st.windowClosed()
        libCheck("note: closing the window saves the typed note", item(rig, a)?.note == "fourth a" && st.noteEditingID == nil)

        // the window losing the keyboard saves and leaves the field open
        st.beginNote(a); st.noteDraft = "fifth a"; st.flushNote()
        libCheck("note: the window losing the keyboard writes the text and leaves the field open", item(rig, a)?.note == "fifth a" && st.noteEditingID == a && st.noteDraft == "fifth a")
        st.cancelNote()

        // deleting or moving the item being edited
        st.beginNote(b); st.noteDraft = "gone"; st.deleteItem(b)
        libCheck("note: deleting the item being edited drops the edit", st.noteEditingID == nil && item(rig, b) == nil)
        rig.model.undoLast()

        // a fresh import opens its field empty, once
        let fresh = items[2].id
        libCheck("note: a fresh item has its field opened once, empty", { st.beginFreshNote(fresh); return st.noteEditingID == fresh && st.noteDraft.isEmpty }())
        st.cancelNote()

        // the island row's half typed note is not touched by a Library save
        rig.model.startEdit(items[3].id); rig.model.editDraft = "half typed in the island"
        st.beginNote(a); st.noteDraft = "from the library"; st.commitNote()
        libCheck("note: a Library save does not wipe a note half typed in the island row", rig.model.editingID == items[3].id && rig.model.editDraft == "half typed in the island")
        rig.model.cancelEdit()

        // the microphone stops on commit and cancel
        let d = FakeDictation(); st.mic = LibraryMic(dictation: d)
        st.beginNote(a); st.mic.toggle(current: "") { st.noteDraft = $0 }
        libCheck("note: the microphone is listening while typing by voice", d.state == .listening)
        st.commitNote()
        libCheck("note: Save stops the microphone", d.state == .idle)
        st.beginNote(a); st.mic.toggle(current: "") { st.noteDraft = $0 }; st.cancelNote()
        libCheck("note: Esc stops the microphone", d.state == .idle)
    }

    // ---------- the accordion ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let st = LibraryState(model: rig.model)
        libCheck("prompt: closed on a new window", !st.promptOpen)
        st.promptOpen = true; st.windowClosed()
        libCheck("prompt: closed again after the window closes", !st.promptOpen)
        let it = rig.model.items.first { $0.hasNote }!
        libCheck("prompt: its text is the comment Copy writes, and leads with the number", rig.model.comment(it).hasPrefix("#\(it.id) "))
        rig.model.copy(it)
        libCheck("prompt: Copy writes exactly that text", rig.clip.text == rig.model.comment(it))
        libCheck("prompt: Copy as prompt for agents is five words and is checked for banned words", Words.count(Words.Library.copyAsPrompt) == 5 && Words.everyString.contains(Words.Library.copyAsPrompt))
    }

    // ---------- copy the picture: real bytes on a named pasteboard ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let name = NSPasteboard.Name("annote-check-\(UUID().uuidString)")
        let pb = NSPasteboard(name: name)
        let general = NSPasteboard.general.changeCount
        defer { pb.releaseGlobally() }
        // The same vault, with the real pasteboard clipboard over a named pasteboard, so the user's clipboard is never touched.
        let model = AppModel(vault: rig.vault, clipboard: PasteboardClipboard(pasteboard: pb), front: LibFront(), capture: LibCapture(), hotkeys: LibKeys(),
                             systemShortcuts: LibSys(), corners: LibCorners(), scheduler: LibSched(), defaults: rig.defaults)
        model.start(); model.reload()
        let im = model.items.first { $0.kind == .image && $0.hasNote }!
        let source = (try? Data(contentsOf: model.vault.imageURL(im)!))!
        libCheck("picture: Copy image puts the full size PNG on the pasteboard", model.copyImage(im, announce: false) && pb.data(forType: .png) == source)
        libCheck("picture: and AppKit reads it back as an image of the source's pixel size", { let n = NSBitmapImageRep(data: source)!; let r = NSImage(pasteboard: pb); return r != nil && Int(n.pixelsWide) > 0 && (r?.representations.first.map { $0.pixelsWide == n.pixelsWide && $0.pixelsHigh == n.pixelsHigh } ?? false) }())
        libCheck("picture: Copy image carries no text", pb.string(forType: .string) == nil)
        libCheck("picture: Copy image and note also carries the note line", model.copyImage(im, withNote: true, announce: false) && pb.data(forType: .png) == source && pb.string(forType: .string) == Comment.imageNote(im))
        libCheck("picture: the user's clipboard is untouched by these checks", NSPasteboard.general.changeCount == general)
        libCheck("picture: the note entry is only there when the item has a note", im.hasNote && model.items.first { $0.kind == .image && !$0.hasNote }.map { !$0.hasNote && Comment.imageNote($0) == nil } != false)
    }

    // ---------- the hover pill and the right-click menu of a card ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let image = rig.model.items.first { $0.kind == .image }!
        let note = rig.model.items.first { $0.kind == .note }
        libCheck("pill: an image with its picture on disk offers Copy image", LibraryCardActions.offersCopyImage(image, model: rig.model))
        if let note { libCheck("pill: a Note has no picture to copy", !LibraryCardActions.offersCopyImage(note, model: rig.model)) }
        try? FileManager.default.removeItem(at: rig.model.vault.imageURL(image)!)
        libCheck("pill: a missing picture turns Copy image off", !LibraryCardActions.offersCopyImage(image, model: rig.model))
        let st = LibraryState(model: rig.model)
        st.beginNote(image.id)
        libCheck("pill: Rename opens the note, not the title", st.noteEditingID == image.id && st.selectedID == image.id)
        st.cancelNote()
        let strings = [Words.Library.star, Words.Library.editNote, Words.Library.copyImage, Words.Library.moveTo, Words.Library.delete]
        libCheck("pill: every entry has a spoken name", strings.allSatisfy { !$0.isEmpty })
        libCheck("pill: the pill has no Add, so it is not a project card", !strings.contains(Words.Library.addToProject))
    }

    // ---------- words ----------
    do {
        typealias L = Words.Library
        libCheck("words: Comment and Cancel are gone from the Library list", !Words.libraryStrings.contains("Comment") && !Words.libraryStrings.contains("Cancel"))
        libCheck("words: No note is not drawn in the item-selected state", !(Words.libraryBudgets.first { $0.state.hasPrefix("library, a project with an item selected") }?.strings.contains(Words.noNote) ?? true))
        libCheck("words: the right-click menu has Copy image and Copy image and note and not Copy, within 8",
                 { let b = Words.libraryBudgets.first { $0.state.contains("right-click") }; return b != nil && b!.strings == [L.copyImage, L.copyImageAndNote] && b!.strings.reduce(0) { $0 + Words.count($1) } <= 8 }())
        libCheck("words: Edit note is spoken only", !Words.budgets.contains { $0.strings.contains(L.editNote) })
    }

    // ---------- the real key path: the controller's own handler, and real key events sent to the note's text box ----------
    // Nothing here makes a window key or posts to the system: key events are built by hand and handed to the view or the handler.
    func key(_ code: UInt16, chars: String = "", flags: NSEvent.ModifierFlags = [], window: NSWindow?) -> NSEvent? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window?.windowNumber ?? 0, context: nil,
                         characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)
    }
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig)
        rig.model.libraryProject = h
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary")
        let c = LibraryWindowController(model: rig.model)
        c.show(); c.window!.setContentSize(NSSize(width: 1180, height: 760)); libSpin(10)
        defer { c.window?.close(); UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary") }
        let st = c.state
        let strip = rig.model.items.filter { $0.project == h }
        libCheck("arrow monitor: it is installed as soon as the window is shown, with no become-key needed", c.arrowMonitorInstalled)
        st.open(item: strip[3].id)
        libCheck("arrow monitor: Right on an open item goes to the next one", c.handleArrow(keyCode: 124, flags: [], isKey: true) && st.selectedID == strip[4].id, "\(String(describing: st.selectedID))")
        libCheck("arrow monitor: Left goes back", c.handleArrow(keyCode: 123, flags: [], isKey: true) && st.selectedID == strip[3].id)
        libCheck("arrow monitor: not while another window is key", !c.handleArrow(keyCode: 124, flags: [], isKey: false) && st.selectedID == strip[3].id)
        libCheck("arrow monitor: not on the timeline, so the arrows stay free there", { st.closeItem(); let r = !c.handleArrow(keyCode: 124, flags: [], isKey: true); st.open(item: strip[3].id); return r }())
        libCheck("arrow monitor: the oldest item takes the key and stays put", { st.open(item: strip[strip.count - 1].id); let r = c.handleArrow(keyCode: 124, flags: [], isKey: true) && st.selectedID == strip[strip.count - 1].id; st.open(item: strip[3].id); return r }())

        // What counts as typing. A leftover or empty text view must not take the arrows from the page.
        let ghost = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
        libCheck("typing: a text view that is not on screen is not typing", !LibraryWindowController.isTyping(responder: ghost, noteOpen: false))
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 60)); let live = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 20)); host.addSubview(live)
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: [.borderless], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false; sheet.contentView = host
        libCheck("typing: an empty text field (the search field after a click) is not typing", !LibraryWindowController.isTyping(responder: live, noteOpen: false))
        live.string = "chec"
        libCheck("typing: a text field with text in it is typing", LibraryWindowController.isTyping(responder: live, noteOpen: false))
        live.isEditable = false
        libCheck("typing: selectable text that cannot be edited is not typing (the source rows)", !LibraryWindowController.isTyping(responder: live, noteOpen: false))
        libCheck("typing: the note box open is always typing", LibraryWindowController.isTyping(responder: nil, noteOpen: true))
        libCheck("typing: nothing focused is not typing", !LibraryWindowController.isTyping(responder: nil, noteOpen: false))
        // The same, through the controller: the note open stops the arrows, closed lets them through.
        st.beginNote(strip[3].id)
        libCheck("arrow monitor: with the note box open the arrows are left to the caret", !c.handleArrow(keyCode: 124, flags: [], isKey: true) && st.selectedID == strip[3].id)
        st.cancelNote()
        libCheck("arrow monitor: after Esc they move between notes again", c.handleArrow(keyCode: 124, flags: [], isKey: true) && st.selectedID == strip[4].id)
    }

    // ---------- the note's text box ----------
    do {
        var text = ""
        var saves = 0, cancels = 0, ended = 0
        let binding = Binding<String>(get: { text }, set: { text = $0 })
        let editor = LibraryNoteEditor(text: binding, fontSize: LibraryNoteTitle.size(fullPage: true), onSave: { saves += 1 }, onCancel: { cancels += 1 }, onEndEditing: { ended += 1 })
        let coordinator = editor.makeCoordinator()
        let view = NoteTextView(usingTextLayoutManager: false)
        view.frame = NSRect(x: 0, y: 0, width: 300, height: 40); view.delegate = coordinator
        view.onSave = { saves += 1 }; view.onCancel = { cancels += 1 }
        view.isRichText = false; view.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 120)); win.contentView!.addSubview(view)
        win.makeFirstResponder(view)
        func type(_ chars: String) { for ch in chars { if let e = key(0, chars: String(ch), window: win) { view.keyDown(with: e) } } }
        type("one")
        if let e = key(36, chars: "\r", window: win) { view.keyDown(with: e) }
        type("two")
        libCheck("text box: Return adds a line, so the note can be several lines", view.string == "one\ntwo" && saves == 0, "\(view.string.debugDescription) saves \(saves)")
        libCheck("text box: typing reaches the draft", text == "one\ntwo", "\(text.debugDescription)")
        let one = view.height(for: 300)
        view.string = "one\ntwo\nthree\nfour"
        libCheck("text box: it grows with the lines", view.height(for: 300) > one + 10, "\(one) -> \(view.height(for: 300))")
        libCheck("text box: it is at least one line tall when empty", { view.string = ""; return view.height(for: 300) >= 14 }())
        if let e = key(36, chars: "\r", flags: .command, window: win) { view.keyDown(with: e) }
        libCheck("text box: Command Return saves", saves == 1, "\(saves)")
        if let e = key(36, chars: "\r", flags: .command, window: win) { _ = view.performKeyEquivalent(with: e) }
        libCheck("text box: Command Return as a key equivalent saves too, once", saves == 2, "\(saves)")
        view.cancelOperation(nil)
        libCheck("text box: Esc cancels", cancels == 1, "\(cancels)")
        view.string = "kept"; view.setSelectedRange(NSRange(location: 4, length: 0))
        if let e = key(36, chars: "\r", flags: .shift, window: win) { view.keyDown(with: e) }
        libCheck("text box: Shift Return is a new line as well, not a save", saves == 2 && view.string.contains("\n"), "\(view.string.debugDescription) \(saves)")
        coordinator.textDidEndEditing(Notification(name: NSText.didEndEditingNotification, object: view))
        libCheck("text box: losing the keyboard reports it, so the page can save", ended == 1)
        // The size on the page: smaller than before, and still larger than the body type.
        libCheck("title size: smaller than before, larger than the body", LibraryNoteTitle.size(fullPage: true) < 20 && LibraryNoteTitle.size(fullPage: false) < 16 && LibraryNoteTitle.size(fullPage: false) > 13)
        // A real window with the real item page: opening the note puts the text box in it, and it takes the keyboard.
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harbor(rig); rig.model.libraryProject = h
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary")
        let c = LibraryWindowController(model: rig.model)
        c.show(); c.window!.setContentSize(NSSize(width: 1180, height: 760)); libSpin(10)
        defer { c.window?.close(); UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary") }
        let target = rig.model.items.first { $0.project == h && $0.hasNote }!
        c.state.open(item: target.id); libSpin(6)
        c.state.beginNote(target.id); libSpin(10)
        func find(_ v: NSView?) -> NoteTextView? { guard let v else { return nil }; if let t = v as? NoteTextView { return t }; for s in v.subviews { if let t = find(s) { return t } }; return nil }
        let box = find(c.window?.contentView)
        libCheck("text box: the real page draws it when the note is opened", box != nil)
        libCheck("text box: it shows the stored note to start with", box?.string == target.note, "\(String(describing: box?.string)) vs \(target.note)")
        if let box {
            box.string = "line one\nline two"; box.didChangeText(); libSpin(4)
            libCheck("text box: lines typed in the real page reach the draft", c.state.noteDraft == "line one\nline two", "\(c.state.noteDraft.debugDescription)")
            libCheck("text box: Command Return in the real page saves both lines", { box.onSave?(); return rig.model.items.first { $0.id == target.id }?.note == "line one\nline two" && c.state.noteEditingID == nil }())
            let v2 = Vault(root: rig.root); try? v2.reload()
            libCheck("text box: both lines are on disk and read back", v2.item(target.id)?.note == "line one\nline two", "\(String(describing: v2.item(target.id)?.note))")
        }
    }
}
