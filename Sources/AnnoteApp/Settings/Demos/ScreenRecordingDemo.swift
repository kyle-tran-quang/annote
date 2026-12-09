import SwiftUI
import AnnoteCore

/// The Screen Recording row's demo (PRD 5.22). PLACEHOLDER: a pretend window, dimmed when the permission is off.
/// To draw: a selection box drawn over a window and the picture it saves, and what changes when Screen Recording is off.
/// Keep this initializer: `SettingsView` calls it.
struct ScreenRecordingDemo: View {
    let allowed: Bool

    var body: some View {
        DemoFrame(replayOn: allowed) { _ in
            DemoStage {
                DemoWindow().frame(width: 60, height: 36).padding(.top, 14).opacity(allowed ? 1 : 0.4)
            }
        }
    }
}
