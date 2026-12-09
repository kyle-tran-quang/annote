import SwiftUI
import AnnoteCore

/// The Save shortcut row's demo (PRD 5.22). PLACEHOLDER: the island open with the live key caps in it.
/// To draw: the key caps press in turn, then the island drops with the note field focused. `recording` is true while the row waits
/// for a new combination, so the demo can pulse instead of play. `caps` is the shortcut that is live now, never the one being tried.
/// Keep this initializer: `SettingsView` calls it.
struct ShortcutDemo: View {
    let caps: [String]
    let recording: Bool

    var body: some View {
        DemoFrame(replayOn: caps) { _ in
            DemoStage {
                MiniIsland(.island, open: true) {
                    HStack(spacing: 2) { ForEach(Array(caps.enumerated()), id: \.offset) { DemoKeyCap(text: $0.element) } }
                }
            }
        }
    }
}
