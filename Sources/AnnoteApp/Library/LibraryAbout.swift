import SwiftUI
import AnnoteCore

/// The project's About text (PRD 5.14), above the timeline. One plain field that grows to four lines.
/// There is no Edit, Save or Cancel and no help line. It saves after a pause in typing, when it loses focus, on Return and on Esc
/// (see `LibraryState.commitAbout`). It never takes the keyboard by itself.
/// It is content and not a control layer, so it has no glass of its own and needs no `#available`: it looks native on every macOS.
struct LibraryAbout: View {
    let state: LibraryState
    @FocusState private var focused: Bool

    var body: some View {
        TextField(Words.Library.about, text: Binding(get: { state.aboutDraft }, set: { state.aboutDraft = $0; state.aboutEdited() }), axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .lineLimit(1...4)
            .focused($focused)
            .onSubmit { state.commitAbout(); focused = false }
            .onExitCommand { state.commitAbout(); focused = false }
            .onChange(of: focused) { _, now in if !now { state.commitAbout() } }
            // Aligned with the timeline's date column, and clear of the toolbar buttons above it.
            .padding(.leading, 24).padding(.trailing, 24).padding(.top, 10).padding(.bottom, 6)
            .accessibilityLabel(Words.Library.about)
    }
}
