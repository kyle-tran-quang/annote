import SwiftUI
import AnnoteCore

/// The bar that shows while items are picked (owner, 2026-12-18): how many, the one thing to do with them, and a way to let go. A glass capsule
/// above the bottom row, like the rest of what floats over the Timeline. There is no bulk delete: the Library's one Undo bar holds one item.
struct LibrarySelectionBar: View {
    let state: LibraryState

    var body: some View {
        HStack(spacing: 12) {
            Text(Words.Library.selected(state.picks.count)).font(.system(size: 13, weight: .medium)).monospacedDigit()
                .accessibilityAddTraits(.updatesFrequently)
            Button { state.askAboutPicks() } label: {
                Label(Words.Library.askAbout(state.picks.count), systemImage: "sparkles").labelStyle(.titleAndIcon).font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(.borderedProminent).controlSize(.regular)
            Button(Words.Library.clear) { state.clearPicks() }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .libraryGlass("picks", radius: 20)        // the system's glass on macOS 26 and later, the material before it, as the zoom and mode controls
        .accessibilityElement(children: .contain)
    }
}

/// "Ask about this" and "Add to chat" for an item that has no other right-click menu: a Themes tile and an Arrange row (owner, 2026-12-18). The
/// Timeline's tile has its own, which carries these first and the rest of its actions. Picks are made on the Timeline only, so these two views
/// act on the item they are opened on.
struct LibraryAskMenu: ViewModifier {
    let state: LibraryState
    let id: Int
    func body(content: Content) -> some View {
        content.contextMenu {
            Button(Words.Library.askAbout(1)) { state.askAbout([id]) }
            Button(Words.Library.addToChat) { state.addToChat([id]) }
        }
        .accessibilityAction(named: Words.Library.askAbout(1)) { state.askAbout([id]) }
    }
}
