import SwiftUI
import AnnoteCore

/// The Hot corner row's demo (PRD 5.22). PLACEHOLDER: the stage and an island, so the row layout can be looked at.
/// To draw: the pointer resting in the chosen corner and the island opening; corners macOS has taken dimmed (`statuses`).
/// Keep this initializer: `SettingsView` calls it.
struct HotCornerDemo: View {
    let corner: Corner?
    let statuses: [CornerStatus]

    var body: some View {
        DemoFrame(replayOn: corner?.rawValue ?? "off") { _ in
            DemoStage { MiniIsland(.island) }
        }
    }
}
