import SwiftUI
import AppKit
import AnnoteCore

/// The Open at login row's demo (PRD 5.22): a desktop starting up. A dark screen with a small glow, then the wallpaper and the menu bar
/// come up. With the setting on, Annote's mark appears in the menu bar by itself and the island appears at the top, a beat later.
/// With it off, the same desktop comes up with no mark and no island. It ends resting on that frame. No words, no loop.
/// Keep this initializer: `SettingsView` calls it.
///
/// Choices, and what is only a guess (nothing here has been seen drawn):
/// - The kit's menu bar strip is 6 pt tall, which is too small for the mark, so this demo draws its own strip, 11 pt tall, with the kit's
///   colours and the same items. The mark is 9 pt square (its glyph about 7.7 pt wide). The real mark on a real screen would be about 1 pt.
///   GUESSED: that this size reads. The numbers in `LoginLayout` and the seconds in `LoginDemoState` are guesses.
/// - The island is the floating pill, placed by the kit (`MiniIsland`: 2 pt from the top edge, so it sits in the middle of the strip, x 41 to 71,
///   clear of the left items, which end near x 37, and of the mark's place, x 88 to 97, with the two status items after it). The demo is not told which presentation
///   this Mac uses, and the pill is the one that visibly "appears" (a notch is hardware and is always there).
struct LoginDemo: View {
    let isOn: Bool

    var body: some View {
        DemoFrame(replayOn: isOn) { play in
            LoginDemoScene(isOn: isOn, play: play)
        }
    }
}

// MARK: what to draw (pure: no SwiftUI types)

/// Decides what the demo shows. The view only draws what this returns.
/// First comes a dark frame with a glow. Then the pieces appear one after another, in `order(isOn:)`.
enum LoginDemoState {
    enum Piece: Equatable { case desktop, mark, island }

    /// What is on screen at one moment.
    struct Shown: Equatable {
        /// The dark screen with the start glow over everything. False once the desktop is up.
        var glow: Bool
        /// The wallpaper and the menu bar. When false the dark screen covers them.
        var desktop: Bool
        var mark: Bool
        var island: Bool
    }

    /// The order the pieces appear in, after the dark first frame. Off: the desktop only. On: the desktop, then the mark, then the island.
    static func order(isOn: Bool) -> [Piece] { isOn ? [.desktop, .mark, .island] : [.desktop] }

    static func showsMark(isOn: Bool) -> Bool { order(isOn: isOn).contains(.mark) }
    static func showsIsland(isOn: Bool) -> Bool { order(isOn: isOn).contains(.island) }

    /// How long the dark first frame stays. GUESS.
    static let darkSeconds = 0.35

    /// How long to wait after a piece appears before the next one (or the end). Each is at least as long as that piece's motion,
    /// so nothing is cut short when the timeline ends. GUESSES.
    static func holdSeconds(after piece: Piece) -> Double {
        switch piece {
        case .desktop: return 0.55
        case .mark: return 0.35
        case .island: return 0.45
        }
    }

    /// What is shown once the first `count` pieces have appeared. 0 is the dark first frame. Out of range counts are clamped.
    static func shown(isOn: Bool, appeared count: Int) -> Shown {
        let o = order(isOn: isOn)
        let n = max(0, min(count, o.count))
        let up = o.prefix(n)
        return Shown(glow: n == 0, desktop: up.contains(.desktop), mark: up.contains(.mark), island: up.contains(.island))
    }

    /// The last frame, which the demo rests on.
    static func resting(isOn: Bool) -> Shown { shown(isOn: isOn, appeared: order(isOn: isOn).count) }

    /// The length of the whole timeline. Under about 2.5 s.
    static func totalSeconds(isOn: Bool) -> Double {
        darkSeconds + order(isOn: isOn).reduce(0) { $0 + holdSeconds(after: $1) }
    }
}

// MARK: drawing

private enum LoginLayout {
    /// The strip is taller than the kit's 6 pt (`DemoMetrics.menuBarHeight`), so the mark can be read. GUESS.
    static let strip: CGFloat = 11
    static let mark: CGFloat = 9
    static let glow: CGFloat = 30
    static let core: CGFloat = 4
}

private struct LoginStep: Equatable { var run: Int; var count: Int }

private struct LoginDemoScene: View {
    let isOn: Bool
    let play: DemoPlay
    /// How many pieces have appeared, and in which run. A count that belongs to another run reads as 0 (the dark first frame), so a replay
    /// never shows one frame of the old ending before its task starts.
    @State private var step = LoginStep(run: 0, count: 0)

    /// Run 0 (not seen yet) and a still rest on the final frame.
    private var shown: LoginDemoState.Shown {
        if play.run == 0 || play.still { return LoginDemoState.resting(isOn: isOn) }
        return LoginDemoState.shown(isOn: isOn, appeared: step.run == play.run ? step.count : 0)
    }

    var body: some View {
        let s = shown
        DemoStage(menuBar: false) {
            ZStack(alignment: .top) {
                LoginMenuBar(showMark: s.mark)
                MiniIsland(.island)
                    .scaleEffect(s.island ? 1 : 0.4, anchor: .top)
                    .opacity(s.island ? 1 : 0)
                // The dark screen. It goes first, and the glow with it.
                Color.black
                    .opacity(s.desktop ? 0 : 1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                LoginGlow()
                    .scaleEffect(s.glow ? 1 : 1.8)
                    .opacity(s.glow ? 1 : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: play.run) { await perform() }
    }

    private func perform() async {
        guard play.run > 0, !play.still else { return }
        let run = play.run
        step = LoginStep(run: run, count: 0)
        guard await DemoClock.wait(LoginDemoState.darkSeconds) else { return }
        for (i, piece) in LoginDemoState.order(isOn: isOn).enumerated() {
            withAnimation(Self.animation(for: piece)) { step = LoginStep(run: run, count: i + 1) }
            guard await DemoClock.wait(LoginDemoState.holdSeconds(after: piece)) else { return }
        }
    }

    private static func animation(for piece: LoginDemoState.Piece) -> Animation {
        switch piece {
        case .desktop: return .easeOut(duration: 0.5)
        case .mark: return .spring(response: 0.3, dampingFraction: 0.7)
        case .island: return .spring(response: 0.35, dampingFraction: 0.8)
        }
    }
}

/// The start glow: a soft round light with a small bright dot in it, at the middle of the screen. Shapes only.
private struct LoginGlow: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color.white.opacity(0.5), Color.white.opacity(0)], center: .center, startRadius: 0, endRadius: LoginLayout.glow / 2))
                .frame(width: LoginLayout.glow, height: LoginLayout.glow)
            Circle().fill(Color.white.opacity(0.9)).frame(width: LoginLayout.core, height: LoginLayout.core)
        }
    }
}

/// The kit's menu bar strip, taller. The same items and colours as `DemoMenuBar`, and room for the mark. The mark's place is always
/// there, so it appearing moves nothing. It sits left of the two status items, as a new status item does in macOS.
private struct LoginMenuBar: View {
    let showMark: Bool

    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(Color.white.opacity(0.85)).frame(width: 2.5, height: 2.5)
            ForEach(0..<3, id: \.self) { _ in Capsule().fill(Color.white.opacity(0.55)).frame(width: 7, height: 2) }
            Spacer(minLength: 0)
            Image(nsImage: DockIcon.menuBarImage(size: LoginLayout.mark))
                .renderingMode(.template)
                .foregroundStyle(Color.white.opacity(0.95))
                .frame(width: LoginLayout.mark, height: LoginLayout.mark)
                .scaleEffect(showMark ? 1 : 0.4)
                .opacity(showMark ? 1 : 0)
            ForEach(0..<2, id: \.self) { _ in Circle().fill(Color.white.opacity(0.6)).frame(width: 2.5, height: 2.5) }
        }
        .padding(.horizontal, 4)
        .frame(height: LoginLayout.strip)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.28))
    }
}
