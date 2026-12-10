import SwiftUI
import AnnoteCore

/// The picture on a project with nothing saved (owner, 2026-12-09): a small demo of how the project fills up. Same kit as the Settings demos,
/// drawn larger, and the same rule: no words, and monochrome (gray, black and white), so it never competes with the controls around it.
///
/// One story, about 2.5 s, played once when the page is drawn and again when it is clicked or the shortcut changes:
///   step 0: a window of the app you are in
///   step 1: the save shortcut's key caps appear
///   step 2: the caps press, the island opens (as a notch or a pill, whichever the Display setting gives) and a note types in beside a picture
///   step 3: the island closes and the project's window shows the first card on the timeline. This is the frame it rests on.
/// Reduce Motion and the first frame of a still show step 3 at once.
///
/// ASSUMED, nothing here has been seen on a real screen: the 2.4 scale, the sizes, and that the story reads without a word.
/// `EmptyProjectDemoState` is pure so a check can read it. `LibraryView.empty` calls this with the live shortcut and Display setting.
struct EmptyProjectDemo: View {
    /// The live save shortcut, as key caps (`Hotkey.caps`).
    let caps: [String]
    let style: DisplayStyle
    /// Whether this Mac's first screen has a hardware notch. Read by `LibraryView`, as `SettingsView` does for the Display demo.
    let screenHasNotch: Bool

    var body: some View {
        DemoFrame(replayOn: "\(caps.joined()) \(style)", scale: EmptyProjectDemoState.scale, playOnAppear: true) { play in
            EmptyProjectDemoScene(caps: caps, look: EmptyProjectDemoState.islandLook(style: style, screenHasNotch: screenHasNotch), play: play)
        }
    }
}

// MARK: what to draw (pure: no SwiftUI types)

enum EmptyProjectDemoState {
    /// How much larger than the 112 x 70 Settings demos. The empty page has all of its width to use.
    static let scale: CGFloat = 2.4
    static let lastStep = 3
    /// The open island is wider and taller than the Display demo's, because it holds a picture and a note.
    static let openSize = CGSize(width: 74, height: 28)

    /// What is on the stage at one step.
    struct Beat: Equatable {
        var appShown: Bool
        var keysShown: Bool
        var islandOpen: Bool
        var noteTyped: Bool
        var libraryShown: Bool
    }

    static func beat(step: Int) -> Beat {
        Beat(appShown: step <= 2, keysShown: step == 1, islandOpen: step == 2, noteTyped: step >= 2, libraryShown: step >= 3)
    }

    /// The island is the one the Display setting resolves to, only larger when open.
    static func islandLook(style: DisplayStyle, screenHasNotch: Bool) -> DisplayDemoState.Look {
        var look = DisplayDemoState.look(style: style, screenHasNotch: screenHasNotch)
        look.open = openSize
        return look
    }
}

// MARK: drawing

private struct EmptyProjectDemoScene: View {
    let caps: [String]
    let look: DisplayDemoState.Look
    let play: DemoPlay
    /// nil means at rest: the last step, or the first when a run is about to start (so a run does not flash the final frame).
    @State private var step: Int?
    @State private var pressed = false

    var body: some View {
        let resting = play.run == 0 || play.still
        let beat = EmptyProjectDemoState.beat(step: step ?? (resting ? EmptyProjectDemoState.lastStep : 0))
        DemoStage {
            ZStack(alignment: .top) {
                DemoWindow()
                    .frame(width: 62, height: 36)
                    .padding(.top, 17)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .opacity(beat.appShown ? 1 : 0)
                    .animation(.easeInOut(duration: 0.3), value: beat.appShown)

                DemoProjectWindow(landed: beat.libraryShown)
                    .padding(.top, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .opacity(beat.libraryShown ? 1 : 0)
                    .animation(.easeInOut(duration: 0.3), value: beat.libraryShown)

                DemoKeys(caps: caps, pressed: pressed)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 5)
                    .opacity(beat.keysShown ? 1 : 0)
                    .animation(.easeOut(duration: 0.12), value: beat.keysShown)

                if look.hardwareNotch { DisplayDemoCutout() }
                DisplayDemoIsland(look: look, open: beat.islandOpen) {
                    DemoSavedNote(top: look.contentTop, typed: beat.noteTyped)
                }
            }
        }
        .task(id: play.run) { await runTimeline() }
    }

    private func runTimeline() async {
        if play.run == 0 || play.still { step = nil; pressed = false; return }
        var reset = Transaction(animation: nil)
        reset.disablesAnimations = true
        withTransaction(reset) { step = 0; pressed = false }
        guard await DemoClock.wait(0.5) else { return }
        withAnimation(.easeOut(duration: 0.12)) { step = 1 }
        guard await DemoClock.wait(0.3) else { return }
        withAnimation(.spring(duration: 0.14, bounce: 0)) { pressed = true }
        guard await DemoClock.wait(0.45) else { return }
        withAnimation(IslandMotion.spring) { step = 2 }
        guard await DemoClock.wait(IslandMotion.duration + 1.0) else { return }
        withAnimation(IslandMotion.spring) { step = 3 }
    }
}

/// The save shortcut's key caps on a small dark bar, the way a keystroke overlay shows them. They light up when pressed.
/// Shared with the Display demo, which presses them to show that the shortcut still opens the island when hover is off.
struct DemoKeys: View {
    let caps: [String]
    let pressed: Bool

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(caps.enumerated()), id: \.offset) { _, cap in
                Text(cap)
                    .font(.system(size: 5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(pressed ? 0.95 : 0.55))
                    .padding(.horizontal, 2.5).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(Color.white.opacity(pressed ? 0.26 : 0.09)))
                    .overlay(RoundedRectangle(cornerRadius: 1.5, style: .continuous).strokeBorder(Color.white.opacity(0.30), lineWidth: 0.4))
                    .fixedSize()
            }
        }
        .padding(.horizontal, 3).padding(.vertical, 2.5)
        .background(Capsule().fill(Color.black.opacity(0.82)))
        .scaleEffect(pressed ? 0.94 : 1)
    }
}

/// What the open island holds: the saved picture, and the note field with the note typing into it.
private struct DemoSavedNote: View {
    let top: CGFloat
    let typed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Capsule().fill(Ink.secondary).frame(width: 22, height: 2.5)
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(Ink.capStroke).frame(width: 14, height: 9)
                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(Ink.well)
                    .frame(height: 9)
                    .overlay(alignment: .leading) {
                        HStack(spacing: 1) {
                            Capsule().fill(Ink.primary).frame(width: typed ? 24 : 0, height: 2)
                                .animation(.linear(duration: 0.5).delay(0.25), value: typed)
                            Rectangle().fill(Ink.primary).frame(width: 0.7, height: 5)
                        }
                        .padding(.leading, 3)
                    }
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The project's window: a sidebar strip, then the timeline with a dot on a line, a heading, and the first card. `landed` brings the card in.
private struct DemoProjectWindow: View {
    let landed: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        shape.fill(DemoTone.panel)
            .overlay(shape.strokeBorder(Color.black.opacity(0.12), lineWidth: 0.4))
            .overlay(alignment: .topLeading) { sidebar }
            .overlay(alignment: .topLeading) { timeline }
            .frame(width: 88, height: 50)
            .clipShape(shape)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 1.5) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(Color.black.opacity(0.22)).frame(width: 2.5, height: 2.5) }
            }
            .padding(.bottom, 3)
            ForEach(0..<3, id: \.self) { i in Capsule().fill(i == 0 ? DemoTone.lineStrong : DemoTone.lineSoft).frame(width: 9, height: 2) }
        }
        .padding(4)
        .frame(width: 16, height: 50, alignment: .topLeading)
        .background(Color.black.opacity(0.05))
    }

    private var timeline: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(DemoTone.lineSoft).frame(width: 0.8, height: 50).offset(x: 22, y: 0)
            Circle().fill(Color.black.opacity(0.4)).frame(width: 3.5, height: 3.5).offset(x: 20.4, y: 10)
            Capsule().fill(DemoTone.lineStrong).frame(width: 18, height: 2).offset(x: 29, y: 10.8)
            card.offset(x: 29, y: 17)
        }
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: 2, style: .continuous)
        return HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(Color.black.opacity(0.20)).frame(width: 18, height: 14)
            VStack(alignment: .leading, spacing: 2.5) {
                Capsule().fill(Color.black.opacity(0.32)).frame(width: 18, height: 2)
                Capsule().fill(DemoTone.lineStrong).frame(width: 11, height: 2)
            }
        }
        .padding(4)
        .frame(width: 52, alignment: .leading)
        .background(shape.fill(Color.white))
        .overlay(shape.strokeBorder(Color.black.opacity(0.12), lineWidth: 0.4))
        .shadow(color: Color.black.opacity(0.10), radius: 1.5, y: 0.8)
        .scaleEffect(landed ? 1 : 0.85, anchor: .top)
        .opacity(landed ? 1 : 0)
        .animation(.spring(duration: 0.3, bounce: 0).delay(0.2), value: landed)
    }
}
