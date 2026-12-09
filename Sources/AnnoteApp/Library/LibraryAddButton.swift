import SwiftUI
import AnnoteCore

/// The one Add menu (PRD 5.16): Note, Image, Screenshot. The hover strip's Add and the bottom-right button open the same menu, so
/// there is one door. Everything it makes goes to the project on screen, dated now (reading a of open #21).
/// Tooltip "Add to project", so it is never read as "Add note".
///
/// Note opens a one-line field in place (`LibraryAddButton`). Image opens the system's file panel. Screenshot hides the Library and
/// runs the area selection (PRD 5.3), then shows the Library again and opens the new item's detail with the note field focused.
struct LibraryAddMenu: View {
    let state: LibraryState
    var symbol = "plus"
    var size: CGFloat = 36
    var name = Words.Library.addToProject
    /// The card this menu sits on, when it is the hover strip's. Image then goes onto that card if it is a Note with no picture.
    var card: Int? = nil

    /// The bottom-right button is big and glass (owner, 2026-12-09). The hover strip's is a small icon on a card, so it stays as it was.
    var big = false

    @ViewBuilder private var entries: some View {
        Button(Words.Library.menuNote) { state.openNoteField() }.disabled(state.add != .note)
        Button(Words.Library.menuImage) { Task { await state.addImageFromMenu(card: card) } }.disabled(!state.canAddImages)
        Button(Words.Library.menuScreenshot) { Task { await state.addScreenshot() } }.disabled(!state.canScreenshot)
        Button(Words.Library.menuPasteScreenshot) { Task { await state.pasteImageFromClipboard(card: card) } }.disabled(!state.canPasteImage)
    }

    var body: some View {
        if big {
            LibraryBigGlassMenu(role: "add", name: name) { entries }
        } else {
            Menu { entries } label: {
                Image(systemName: symbol).font(.system(size: size * 0.45, weight: .medium)).frame(width: size, height: size).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .hoverFill(radius: size / 2)
            .help(name).accessibilityLabel(name)
        }
    }
}

/// The Add button at the bottom right of the content (the reference's "+" on All projects).
/// On All projects it makes a project, in a one-line field in place. Inside a project it opens the Add menu (`LibraryAddMenu`);
/// choosing Note there opens the same one-line field and Return adds a Note item. Esc or a click on the plus again closes it.
/// The plus is the system's glass button on macOS 26 and later. The field sits on the same floating surface as the zoom control
/// (see `libraryGlass`). Before macOS 26 both draw as they did before glass.
///
/// NOTE FOR THE OWNER: the Note case is a note field in the Library. AGENTS.md says the Library has none (a fourth trigger).
/// It was added because the feedback asked for an "add" button here. To take it back, make `LibraryState.add` return nil for `.note`.
struct LibraryAddButton: View {
    let state: LibraryState
    @StateObject private var open = LibraryLocal(false)
    @StateObject private var text = LibraryLocal("")
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fieldOpen: Bool { open.value || (state.add == .note && state.noteFieldOpen) }

    var body: some View {
        if state.add != nil || state.canAddImages {
            HStack(spacing: 8) {
                if fieldOpen {
                    TextField(state.addPlaceholder, text: $text.value)
                        .textFieldStyle(.plain).font(.system(size: 14))
                        .focused($focused)
                        .padding(.horizontal, 18).frame(width: 260, height: LibraryBigAdd.size)
                        .libraryGlass("add", radius: LibraryBigAdd.size / 2)
                        .onSubmit { if state.submitAdd(text.value) { close() } }
                        .onExitCommand { close() }
                        .onAppear { focused = true }
                        .transition(.opacity)
                }
                plus
                    .help(state.add == .project ? state.addPlaceholder : Words.Library.addToProject)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: fieldOpen)
            // Moving to another project or to Themes closes the field, so a half-typed note never lands in the wrong place.
            .onChange(of: state.projectID) { _, _ in close() }
            .onChange(of: state.add) { _, _ in close() }
        }
    }

    /// What the plus does. A menu only inside a project with the field closed. On All projects it opens the field for a new project.
    @ViewBuilder private var plus: some View {
        let glyph = Image(systemName: "plus").font(.system(size: LibraryBigAdd.glyph, weight: .regular))
        if state.add == .note && !fieldOpen {
            LibraryAddMenu(state: state, name: Words.Library.addToProject, big: true)
        } else if state.add == nil {
            LibraryAddMenu(state: state, name: Words.Library.addToProject, big: true)
        } else {
            // On All projects, and while the note field is open: the same big glass circle, as a plain button that opens or closes the field.
            Button { fieldOpen ? close() : show() } label: { glyph.rotationEffect(.degrees(fieldOpen ? 45 : 0)).contentShape(Circle()) }
                .libraryBigGlassButton("add")
                .accessibilityLabel(state.addPlaceholder)
        }
    }

    private func show() { text.value = ""; open.value = true }
    private func close() { open.value = false; text.value = ""; state.noteFieldOpen = false }
}
