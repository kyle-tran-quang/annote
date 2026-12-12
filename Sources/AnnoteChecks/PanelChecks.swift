import AppKit
import Observation
import AnnoteCore
@testable import AnnoteApp

// ---------- the island panel (owner, 2026-12-10): a click on a row opens the item in the Library, and both note fields can dictate ----------
// The recognizer is a fake (no microphone can be used here). Library windows are quiet (`QuietWindows`), so a run shows nothing.

/// The panel's items, as the real panel lists them: this week, newest first. `Rig` saves one image with a note and one without.
@MainActor private func panelRig() async -> Rig {
    let r = Rig()
    r.model.hotkeyPressed(); await r.settle(); r.model.draft = "First decision"; r.model.closeCard(.save)
    r.model.hotkeyPressed(); await r.settle(); r.model.closeCard(.skip)          // saved, no note
    return r
}


/// Real Library windows, so these run in the synchronous stretch before the async checks (see main.swift). Quiet windows: nothing shows.
@MainActor func panelOpenChecks() {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { libCheck(name, ok(), detail()) }
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let c = LibraryWindowController(model: rig.model); defer { c.window?.close() }
        let st = c.state
        let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
        let studio = rig.model.projects.first { $0.name == "Studio" }!.id
        let fieldNotes = rig.model.projects.first { $0.name == "Field notes" }!.id
        let id = rig.model.items.first { $0.project == harbor }!.id
        let other = rig.model.items.first { $0.project == fieldNotes }!.id

        c.show(item: id)
        check("panel open: the Library shows that item's page", st.selectedID == id && st.showsItemPage && st.selectedItem?.id == id)
        check("panel open: the window is shown", c.window?.isVisible == true)

        st.closeItem(); st.showSettings()
        c.show(item: id)
        check("panel open: from Settings it leaves Settings and shows the item", st.page == .library && st.showsItemPage && st.selectedID == id, "\(st.page)")

        st.closeItem(); st.select(project: harbor); st.showProjectSettings()
        check("panel open: the project's settings page was up first", st.page == .project)
        c.show(item: id)
        check("panel open: from a project's settings page it shows the item", st.page == .library && st.showsItemPage, "\(st.page)")

        st.closeItem(); st.select(project: studio)
        c.show(item: other)
        check("panel open: an item of another project moves the Library to that project", st.projectID == fieldNotes && st.selectedID == other, "\(String(describing: st.projectID))")

        st.closeItem(); st.select(project: nil)
        c.show(item: id)
        check("panel open: from All projects the item opens and the Library stays on All projects", st.projectID == nil && st.selectedID == id)

        st.closeItem()
        c.show(item: 999_999)
        check("panel open: an item that does not exist opens nothing", st.selectedID == nil && !st.showsItemPage)

        // show() moves the Library to the project saves go to when another one was chosen in the island. That must not undo the selection.
        st.closeItem(); st.select(project: studio)
        rig.model.setActive(harbor)
        c.show(item: id)
        check("panel open: the Library moving to the active project does not drop the item", st.selectedID == id && st.showsItemPage, "\(String(describing: st.selectedID))")
    }
}

@MainActor func panelChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    func settle() async { for _ in 0..<30 { await Task.yield() } }

    // ----- a click closes the panel and keeps what was typed -----
    do {
        let r = await panelRig(); defer { r.cleanup() }
        let m = r.model
        let noNote = m.items.first { !$0.hasNote }!.id
        let count = m.items.count

        m.openPanel(); m.panelDraft = "typed in the top field"
        m.closePanel(keepText: true)
        check("panel click: the top field becomes a Note", m.items.count == count + 1 && m.items.contains { $0.kind == .note && $0.note == "typed in the top field" })
        check("panel click: the panel closes and the field is empty", m.view == .collapsed && m.panelDraft == "")

        m.openPanel(); m.startEdit(noNote); m.editDraft = "typed on the row"
        m.closePanel(keepText: true)
        check("panel click: a half-typed row note is kept, not dropped", m.items.first { $0.id == noNote }?.note == "typed on the row", "\(m.items.first { $0.id == noNote }?.note ?? "nil")")
        check("panel click: and the row is no longer being edited", m.editingID == nil && m.editDraft == "")

        m.openPanel(); m.startEdit(m.items.first { $0.id != noNote }!.id); m.editDraft = "never saved"
        let before = m.items.map { $0.note }
        m.closePanel(keepText: false)
        check("Close still drops what was typed on a row", m.items.map { $0.note } == before && m.editingID == nil)
        m.openPanel(); m.startEdit(noNote); m.editDraft = "   "
        m.closePanel(keepText: true)
        check("a row field with only spaces saves nothing", m.items.first { $0.id == noNote }?.note == "typed on the row")
    }

    // ----- the panel's microphone -----
    func panel() async -> (Rig, PanelMic, ObservableFakeDictation, Int) {
        let r = await panelRig(); let d = ObservableFakeDictation()
        r.model.openPanel()
        return (r, PanelMic(model: r.model, dictation: d), d, r.model.items.first { !$0.hasNote }!.id)
    }
    do {
        let (r, m, d, _) = await panel(); defer { r.cleanup() }
        m.toggle(.top)
        check("panel mic: the top button starts listening", d.starts == 1 && m.state(for: .top) == .listening)
        check("panel mic: and only that button shows listening", m.state(for: .edit(1)) == .idle)
        d.text = "keep the grey nav"; await settle()
        check("panel mic: heard words reach the top field as they arrive", r.model.panelDraft == "keep the grey nav", r.model.panelDraft)
        m.toggle(.top)
        check("panel mic: the button again stops it and keeps the words", d.state == .idle && r.model.panelDraft == "keep the grey nav" && d.stops >= 1)
    }
    do {
        let (r, m, d, _) = await panel(); defer { r.cleanup() }
        r.model.panelDraft = "Already typed"
        m.toggle(.top); d.text = "and spoken"; await settle()
        check("panel mic: speech goes after what was typed, never over it", r.model.panelDraft == "Already typed and spoken", r.model.panelDraft)
        d.text = "and spoken more"; await settle()
        check("panel mic: a later partial result replaces the spoken part only", r.model.panelDraft == "Already typed and spoken more", r.model.panelDraft)
    }
    do {
        let (r, m, d, row) = await panel(); defer { r.cleanup() }
        r.model.startEdit(row)
        m.toggle(.edit(row)); d.text = "competitors hide the price"; await settle()
        check("panel mic: a row's button dictates into the row's field", r.model.editDraft == "competitors hide the price" && r.model.panelDraft == "", "\(r.model.editDraft) | \(r.model.panelDraft)")
        m.submitEdit()
        check("panel mic: Return stops it, saves the words and ends the edit", d.state == .idle && r.model.items.first { $0.id == row }?.note == "competitors hide the price" && r.model.editingID == nil)
    }
    do {
        let (r, m, d, _) = await panel(); defer { r.cleanup() }
        m.toggle(.top); d.text = "a new note"; await settle()
        m.submitTop()
        check("panel mic: Return in the top field stops it and saves a Note with the words", d.state == .idle && r.model.items.contains { $0.kind == .note && $0.note == "a new note" })
        check("panel mic: the field is empty after", r.model.panelDraft == "")
    }
    do {
        // A late transcript must never put words back into a field that was just saved or cleared.
        let (r, m, d, _) = await panel(); defer { r.cleanup() }
        m.toggle(.top); d.text = "first words"; await settle()
        r.model.closePanel(keepText: false)                          // Esc or Close
        await settle()
        check("panel mic: Esc stops it", d.state == .idle && d.stops >= 1)
        d.text = "late words"; await settle(); m.changed()
        check("panel mic: and a late transcript writes nothing", r.model.panelDraft == "", r.model.panelDraft)
        let count = r.model.items.count
        r.model.openPanel()
        check("panel mic: the next time the panel opens the field is empty, with no ghost note", r.model.panelDraft == "" && r.model.items.count == count)
    }
    do {
        let (r, m, d, row) = await panel(); defer { r.cleanup() }
        r.model.startEdit(row); m.toggle(.edit(row)); d.text = "half a thought"; await settle()
        r.model.closePanel(keepText: true)                           // a click on a row, or clicking away
        await settle()
        check("panel mic: a click away stops it", d.state == .idle)
        check("panel mic: and the words dictated into a row are kept as its note", r.model.items.first { $0.id == row }?.note == "half a thought", "\(r.model.items.first { $0.id == row }?.note ?? "nil")")
    }
    do {
        let (r, m, d, _) = await panel(); defer { r.cleanup() }
        m.toggle(.top); d.text = "spoken at the top"; await settle()
        r.model.hotkeyPressed(); await r.settle(); await settle()      // the save shortcut flushes the field and leaves the panel
        check("panel mic: the save shortcut stops it", d.state == .idle)
        check("panel mic: the top field was saved once, as a Note", r.model.items.filter { $0.note == "spoken at the top" }.count == 1, "\(r.model.items.filter { $0.note == "spoken at the top" }.count)")
        d.text = "after the save"; await settle(); m.changed()
        check("panel mic: nothing dictated after the save comes back", r.model.panelDraft == "", r.model.panelDraft)
    }
    do {
        let (r, m, d, row) = await panel(); defer { r.cleanup() }
        r.model.startEdit(row); m.toggle(.edit(row)); d.text = "on the row"; await settle()
        r.model.cancelEdit()                                             // Esc in the row's field, and the Cancel button
        await settle()
        check("panel mic: Esc in a row stops it", d.state == .idle)
        d.text = "after esc"; await settle(); m.changed()
        check("panel mic: and nothing is written into the next row that is edited", r.model.editDraft == "", r.model.editDraft)
    }
    do {
        let (r, m, d, row) = await panel(); defer { r.cleanup() }
        let other = r.model.items.first { $0.id != row }!.id
        r.model.startEdit(row); m.toggle(.edit(row)); d.text = "for the first row"; await settle()
        r.model.startEdit(other)                                         // another row's Add note
        await settle()
        check("panel mic: another row taking over stops it", d.state == .idle)
        check("panel mic: and the first row's words do not land in the other row", r.model.editDraft == "", r.model.editDraft)
    }
    do {
        let (r, m, d, row) = await panel(); defer { r.cleanup() }
        r.model.startEdit(row); m.toggle(.top); d.text = "going to the top field"; await settle()
        check("panel mic: with a row open, the top button dictates into the top field", r.model.panelDraft == "going to the top field" && r.model.editDraft == "")
        m.toggle(.edit(row)); await settle()
        check("panel mic: pressing a row's button while the top one listens moves it there", m.state(for: .edit(row)) == .listening && m.state(for: .top) == .idle && d.starts == 2)
        check("panel mic: and the top field kept its words", r.model.panelDraft == "going to the top field")
    }
    do {
        let (r, m, d, row) = await panel(); defer { r.cleanup() }
        r.model.startEdit(row); m.toggle(.edit(row)); d.text = "on a row"; await settle()
        r.model.tab = .summary; await settle()
        check("panel mic: the Summary tab hides the row, so it stops", d.state == .idle)
        check("panel mic: and the row's words are not lost", r.model.editDraft == "on a row", r.model.editDraft)
    }
    do {
        // The top field was asked while a row's field was already open. A row opening its field after that changes who is editing,
        // which means the top field's words stay where they are and the microphone lets go.
        let (r, m, d, row) = await panel(); defer { r.cleanup() }
        r.model.startEdit(row); m.toggle(.top); d.text = "top words"; await settle()
        check("panel mic: dictating at the top while a row is open works", d.state == .listening && r.model.panelDraft == "top words")
        r.model.startEdit(r.model.items.first { $0.id != row }!.id); await settle()
        check("panel mic: a different row opening its field stops the top one", d.state == .idle)
        check("panel mic: and the top field keeps its words", r.model.panelDraft == "top words")
    }
    do {
        let (r, m, d, _) = await panel(); defer { r.cleanup() }
        d.refuse = true; m.toggle(.top)
        check("panel mic: a refused microphone shows the denied state on both buttons", m.state(for: .top) == .denied && m.state(for: .edit(7)) == .denied)
        await settle()
        check("panel mic: and leaves the field alone", r.model.panelDraft == "")
    }
    do {
        let r = await panelRig(); defer { r.cleanup() }
        let d = ObservableFakeDictation(); let m = PanelMic(model: r.model, dictation: d)
        m.toggle(.top)
        check("panel mic: nothing starts when the panel is not open", d.starts == 0)
        r.model.openPanel(); m.toggle(.edit(r.model.items[0].id))
        check("panel mic: nothing starts for a row that is not being edited", d.starts == 0)
        m.toggle(.top)
        check("panel mic: the top field starts once the panel is open", d.starts == 1)
    }
    do {
        let (r, m, d, _) = await panel(); defer { r.cleanup() }
        m.toggle(.top); d.text = "spoken"; await settle()
        r.model.openPanel(.summary); await settle()                      // the tab changes, the field stays: still listening is fine
        check("panel mic: the top field keeps listening through a tab change", d.state == .listening && r.model.panelDraft == "spoken")
        r.model.closePanel(keepText: true); await settle()
        check("panel mic: closing the panel saves the dictated note once", r.model.items.filter { $0.note == "spoken" }.count == 1)
    }
    do {
        // The same panel a person sees: the island's mic scene still shows the card's mic, and the panel's mic never touches the card's.
        let r = await panelRig(); defer { r.cleanup() }
        let d = ObservableFakeDictation(); let panelMic = PanelMic(model: r.model, dictation: d)
        r.model.hotkeyPressed(); await r.settle()
        panelMic.toggle(.top)
        check("panel mic: the panel's button does nothing while the note card is open", d.starts == 0 && r.model.view == .card)
        r.model.closeCard(.skip)
    }

    // ----- words -----
    check("panel words: the spoken hint is fixed text", Words.openItemHint == "Opens in Annote")
    check("panel words: the No note line is the same words in pieces", Words.noNoteList("#3, #5") == "\(Words.noNotePrefix) #3, #5" && Words.noNotePrefix == "No note:")
    check("panel words: the hint is under the banned-word check", Words.islandStrings.contains(Words.openItemHint))
    // PRD 5.7 word budget: the panel title, tabs and footer stay at 24 words or fewer. The hint is spoken, never drawn.
    let drawn = Words.islandBudgets.first { $0.state.hasPrefix("panel title") }!
    check("panel words: the drawn words are still inside the panel's budget", drawn.strings.joined(separator: " ").split(separator: " ").count <= drawn.max, "\(drawn.strings.joined(separator: " ").split(separator: " ").count) of \(drawn.max)")
}
