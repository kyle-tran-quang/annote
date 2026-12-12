import SwiftUI
import AnnoteCore

/// What the Autohide demo draws, as plain values, so a check can read it. The picture has no words (PRD 5.22).
/// On: the island is not drawn at rest. The pointer glides to the top edge in the middle and rests, the island fades in, the pointer
/// glides down onto it and holds, then glides away and the island fades out. Off: the island stays, and the pointer only passes over it.
enum AutoHideDemoState {
    /// Seconds. A lead-in, a glide to the edge, a rest (the dwell), the island in, a glide onto it, a hold, a glide away, the island out.
    static let lead = 0.2, glide = 0.25, rest = 0.3, hold = 0.35, fade = 0.2
    static var total: Double { lead + glide + rest + fade + glide + hold + glide + fade }

    /// The resting frame, which is also what a still picture (Reduce Motion, run 0) shows: no island when on, the pill when off.
    static func restingShowsIsland(isOn: Bool) -> Bool { !isOn }

    /// The pill's place under the edge, at demo scale, and where the pointer rests at the top middle.
    static let pill = CGSize(width: 30, height: 7), pillGap: CGFloat = 3
    static let edgePoint = CGPoint(x: DemoMetrics.width / 2 - 1, y: 1)
    static let onPillPoint = CGPoint(x: DemoMetrics.width / 2 - 1, y: pillGap + pill.height / 2)
    static let awayPoint = CGPoint(x: 92, y: 56)
}

/// The Autohide row's demo. Keep this initializer: `SettingsView` calls it.
struct AutoHideDemo: View {
    let isOn: Bool

    var body: some View {
        DemoFrame(replayOn: isOn) { play in
            AutoHideDemoScene(isOn: isOn, play: play)
        }
    }
}

private struct AutoHideDemoScene: View {
    let isOn: Bool
    let play: DemoPlay
    @State private var shown = false
    @State private var pointer = AutoHideDemoState.awayPoint

    var body: some View {
        DemoStage {
            ZStack(alignment: .top) {
                let shape = IslandShape(top: AutoHideDemoState.pill.height / 2, bottom: AutoHideDemoState.pill.height / 2)
                shape.fill(Color.black)
                    .overlay(shape.strokeBorder(Ink.hairline, lineWidth: 0.5))
                    .frame(width: AutoHideDemoState.pill.width, height: AutoHideDemoState.pill.height)
                    .padding(.top, AutoHideDemoState.pillGap)
                    .frame(maxWidth: .infinity, alignment: .top)
                    .opacity(shown ? 1 : 0)
                DemoPointer()
                    .offset(x: pointer.x, y: pointer.y)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .task(id: play.run) { await playTimeline() }
    }

    private func set(shown s: Bool, pointer p: CGPoint) {
        var t = Transaction(animation: nil)
        t.disablesAnimations = true
        withTransaction(t) { shown = s; pointer = p }
    }

    /// Run 0 and a still show the resting frame at once. A replay starts from it and ends on it.
    private func playTimeline() async {
        let t = AutoHideDemoState.self
        let rests = t.restingShowsIsland(isOn: isOn)
        set(shown: rests, pointer: rests ? t.onPillPoint : t.awayPoint)
        guard play.run > 0, !play.still else { return }
        set(shown: rests, pointer: t.awayPoint)
        guard await DemoClock.wait(t.lead) else { return }
        withAnimation(.easeOut(duration: t.glide)) { pointer = isOn ? t.edgePoint : t.onPillPoint }
        guard await DemoClock.wait(t.glide + t.rest) else { return }
        if isOn { withAnimation(IslandMotion.fadeIn) { shown = true } }
        guard await DemoClock.wait(t.fade) else { return }
        if isOn {
            withAnimation(.easeInOut(duration: t.glide)) { pointer = t.onPillPoint }
            guard await DemoClock.wait(t.glide + t.hold) else { return }
        } else {
            guard await DemoClock.wait(t.glide + t.hold) else { return }
        }
        withAnimation(.easeInOut(duration: t.glide)) { pointer = t.awayPoint }
        guard await DemoClock.wait(t.glide) else { return }
        if isOn { withAnimation(IslandMotion.fadeOut) { shown = false } }
        guard await DemoClock.wait(t.fade) else { return }
        set(shown: rests, pointer: rests ? t.onPillPoint : t.awayPoint)
    }
}
