import SwiftUI

/// What the Show in Dock demo draws, as plain values (no SwiftUI types), so a check can read it.
/// The picture has three steps. Step 0: a desktop with a Dock and nothing open. Step 1: the Library window opens. Step 2: the Dock
/// follows a beat later, and Annote's icon joins it, but only when the switch is on. Same rule as `DockIcon.policy`:
/// the icon shows only while the window is open and the switch is on. A check can compare the two for all four combinations.
enum DockDemoState {
    /// The other apps in the Dock. Plain squares, because their look does not matter.
    static let plainIcons = 4

    /// What to draw: whether the window is open, how many icons the Dock holds, and which one (counted from the left) is Annote's.
    struct Look: Equatable {
        var windowOpen: Bool
        var iconCount: Int
        var annoteSlot: Int?
    }

    /// The step the demo rests on, and so the one a still picture shows: the window open, and the icon in the Dock when the switch is on.
    /// With the switch off there is no step 2, because the Dock never changes.
    static func lastStep(isOn: Bool) -> Int { isOn ? 2 : 1 }

    /// The rule: Annote is in the Dock only while the Library window is open and "Show in Dock" is on.
    static func annoteInDock(isOn: Bool, windowOpen: Bool) -> Bool { isOn && windowOpen }

    /// Annote sits last, to the right of the other apps, as a newly opened app does in the real Dock (ASSUMED, not checked on a Dock).
    static func look(isOn: Bool, step: Int) -> Look {
        let open = step >= 1
        let inDock = annoteInDock(isOn: isOn, windowOpen: open) && step >= 2
        return Look(windowOpen: open, iconCount: plainIcons + (inDock ? 1 : 0), annoteSlot: inDock ? plainIcons : nil)
    }
}

/// The Show in Dock row's demo (PRD 5.22). A desktop with a Dock along the bottom. The Library window opens. With the switch on,
/// Annote's real icon pops into the Dock and the other icons make room. With it off, the Dock stays as it was.
/// It ends open, on the icon (or not), and does not close the window again: closing would end on the same picture for on and off.
/// Geometry, on the 112 x 70 stage: menu bar 0 to 6. Window 64 x 34 at y 11 to 45. Dock 17 tall at y 50 to 67 (3 above the bottom),
/// 57 wide with four icons and 70 wide with five, centred. GUESSES, never seen drawn: every number here, the window and Dock sizes,
/// the tile and icon opacities, and the 12.5 pt icon (the tile fills 80 percent of the icon's square, so it draws a 10 pt tile).
/// Keep this initializer: `SettingsView` calls it.
struct DockDemo: View {
    let isOn: Bool

    var body: some View {
        DemoFrame(replayOn: isOn) { play in
            DemoStage {
                DockDemoTimeline(isOn: isOn, play: play)
            }
        }
    }
}

private struct DockDemoTimeline: View {
    let isOn: Bool
    let play: DemoPlay
    /// nil means at rest: the final frame for the current switch. A number is a step of a run in progress.
    @State private var step: Int?

    private static let move = Animation.spring(duration: 0.26, bounce: 0)

    var body: some View {
        let look = DockDemoState.look(isOn: isOn, step: step ?? DockDemoState.lastStep(isOn: isOn))
        ZStack(alignment: .bottom) {
            DemoWindow()
                .frame(width: 64, height: 34)
                .shadow(color: Color.black.opacity(0.22), radius: 2, y: 1)
                .scaleEffect(look.windowOpen ? 1 : 0.9)
                .opacity(look.windowOpen ? 1 : 0)
                .padding(.top, 11)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            DockBar(look: look).padding(.bottom, 3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: play.run) { await runTimeline() }
    }

    /// About 1 s: a beat on the empty desktop, the window opens, then the icon pops in (switch on only). Rests where it ends.
    private func runTimeline() async {
        if play.run == 0 || play.still { step = nil; return }
        withAnimation(nil) { step = 0 }
        guard await DemoClock.wait(0.35) else { return }
        withAnimation(Self.move) { step = 1 }
        guard isOn else { return }
        guard await DemoClock.wait(0.55) else { return }
        withAnimation(Self.move) { step = 2 }
    }
}

/// The Dock: a rounded translucent bar with its icons in a row. Icons are added and taken out through the count, so the bar
/// and its icons slide to make room when the count changes inside an animation.
private struct DockBar: View {
    let look: DockDemoState.Look

    var body: some View {
        HStack(alignment: .top, spacing: 3) {
            ForEach(0..<look.iconCount, id: \.self) { i in
                if i == look.annoteSlot {
                    DockAnnoteIcon().transition(.scale(scale: 0.3).combined(with: .opacity))
                } else {
                    RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                        .fill(Color.white.opacity(0.38))
                        .frame(width: 10, height: 10)
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 2.5)
        .frame(height: 17, alignment: .top)
        .background {
            let bar = RoundedRectangle(cornerRadius: 5, style: .continuous)
            bar.fill(Color.white.opacity(0.22))
                .overlay(bar.strokeBorder(Color.white.opacity(0.3), lineWidth: 0.5))
        }
    }
}

/// Annote's real icon, with the small dot a Dock draws under a running app. The icon is asked for at 25 pt and drawn at 12.5, so it
/// stays sharp. Its square is laid out as 10 x 10 like the plain icons, and the extra 1.25 on each side is the icon's own margin.
private struct DockAnnoteIcon: View {
    var body: some View {
        Image(nsImage: DockIcon.image(size: 25))
            .resizable()
            .interpolation(.high)
            .frame(width: 12.5, height: 12.5)
            .frame(width: 10, height: 10)
            .overlay(alignment: .bottom) {
                Circle().fill(Color.white.opacity(0.9)).frame(width: 2, height: 2).offset(y: 3)
            }
    }
}
