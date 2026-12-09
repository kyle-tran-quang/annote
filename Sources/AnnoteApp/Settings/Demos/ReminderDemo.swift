import SwiftUI
import AnnoteCore

/// The Reminder demo (PRD 5.22). PLACEHOLDER: the stage and an island. It sits beside the Reminder row AND its four rows (From, Until,
/// Weekends, Sample), so it is taller than the others (`flexibleHeight`) and reacts to all of them.
/// To draw: the nudge sliding into the island, and a day bar showing the From to Until band, with the weekend chips on or off.
/// When the reminder is off, it is the only row in its group and the demo is the usual 112 by 70.
/// Keep this initializer: `SettingsView` calls it.
struct ReminderDemo: View {
    let reminder: Reminder
    /// The live save shortcut, drawn as key caps in the nudge, as `ReminderView` does.
    let caps: [String]

    var body: some View {
        DemoFrame(replayOn: "\(reminder.minutes) \(reminder.startHour) \(reminder.endHour) \(reminder.weekends)", flexibleHeight: true) { _ in
            DemoStage { MiniIsland(.island) }
        }
    }
}
