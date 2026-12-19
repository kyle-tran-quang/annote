import SwiftUI
import AnnoteCore

/// The Nudge demo (PRD 5.22). PLACEHOLDER: the stage and an island. The picture has no words.
/// To draw: the island opening to one line and the shortcut's key caps when on, and staying shut when off.
/// Keep this initializer: `SettingsView` calls it.
struct NudgeDemo: View {
    let isOn: Bool
    /// The live save shortcut, drawn as key caps in the nudge, as `NudgeView` does.
    let caps: [String]

    var body: some View {
        DemoFrame(replayOn: isOn) { _ in
            DemoStage { MiniIsland(.island, open: isOn) }
        }
    }
}
