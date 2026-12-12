import SwiftUI
import AnnoteCore

/// The note as the item's title, and the one input on the item page (owner, 2026-12-12). At rest it is the note in type a little larger
/// than the body, or "Add a note" in a quieter colour when there is none. Clicking it opens a text box (`LibraryNoteEditor`): Return
/// goes to the next line, the Save button and Command Return save, and so does the box losing the keyboard (a click on another control,
/// or another window). The window losing the keyboard writes what is typed and leaves the box open (`LibraryState.flushNote`). Esc drops
/// what was typed and keeps the stored note, so a picture just added by hand stays "No note" if the person backs out. An empty or blank
/// note changes nothing: a note cannot be cleared here. There is no Edit button for the note: the pencil beside it is the picture editor (PRD 5.24).
/// UNVERIFIED in a real window: that a click on a button is seen as the box losing the keyboard before the button's own action runs.
struct LibraryNoteTitle: View {
    let state: LibraryState
    let item: Item
    var fullPage = false
    @StateObject private var saved = LibraryLocal(false)

    /// Smaller than before (owner, 2026-12-12), still larger than the 12 and 13 point body.
    static func size(fullPage: Bool) -> CGFloat { fullPage ? 17 : 14 }
    private var size: CGFloat { Self.size(fullPage: fullPage) }
    private var editing: Bool { state.noteEditingID == item.id }
    private var trimmedEmpty: Bool { state.noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Group {
            if editing { field } else { rest }
        }
        // A picture added by hand opens its field by itself, empty, once.
        .onAppear { if state.consumeNoteFocus(item.id) { state.beginFreshNote(item.id) } }
        .onDisappear { state.mic.stop() }
    }

    private var rest: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(item.hasNote ? item.note : Words.placeholder)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(item.hasNote ? Color.primary : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if saved.value { Text(Words.saved).font(.system(size: 12)).foregroundStyle(.secondary) }
        }
        .contentShape(Rectangle())
        .onTapGesture { state.beginNote(item.id) }
        .help(Words.Library.editNote)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.hasNote ? item.note : Words.placeholder)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: Words.Library.editNote) { state.beginNote(item.id) }
    }

    @ViewBuilder private var field: some View {
        @Bindable var s = state
        VStack(alignment: .leading, spacing: 8) {
            LibraryNoteEditor(text: $s.noteDraft, fontSize: size,
                              onSave: { save() },
                              onCancel: { state.cancelNote() },
                              onEndEditing: { if state.noteEditingID == item.id { save() } })
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1))
            HStack(spacing: 8) {
                Button(Words.Library.save) { save() }.buttonStyle(.borderedProminent).controlSize(.small).disabled(trimmedEmpty)
                mic
                Spacer(minLength: 0)
            }
        }
    }

    private func save() {
        guard state.noteEditingID == item.id else { return }
        if state.commitNote() { flash() }
    }

    /// "Saved" in the Save button's place for two seconds, now that the button has gone.
    private func flash() {
        saved.value = true
        Task { @MainActor in try? await Task.sleep(nanoseconds: 2_000_000_000); saved.value = false }
    }

    /// Dictation for the note (owner, 2026-12-09). Same icons and words as the island's. Spoken words go after what is typed.
    private var mic: some View {
        let m = state.mic
        let name = m.state == .listening ? Words.islandMicListening : m.state == .denied ? Words.islandMicDenied : Words.islandMicIdle
        let symbol = m.state == .listening ? "mic.fill" : m.state == .denied ? "mic.slash" : "mic"
        return Button {
            m.toggle(current: state.noteDraft) { state.noteDraft = $0 }
        } label: { Image(systemName: symbol).frame(width: 22, height: 14).foregroundStyle(m.state == .listening ? Color.red : Color.primary) }
            .buttonStyle(.bordered).controlSize(.small).help(name).accessibilityLabel(name)
    }
}
