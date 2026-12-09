import SwiftUI
import AnnoteCore

/// The Display row's demo (PRD 5.22). No words: the top edge of a small desktop, and the island the setting resolves to.
/// Notch: a black tab hangs from the edge, merged with the hardware notch when this Mac has one. Island: a black pill floats below the edge,
/// and below the hardware notch when there is one. Automatic is whichever this Mac has, so the picture shows the cutout (or not) as well.
/// Notch chosen on a Mac with no notch still draws a notch-sized tab, as `IslandStyle.make` does.
/// Replay (first view, a change, a click): the island does what the hover peek does. It grows from its resting shape to an open one and
/// settles back, so a person sees how each shape opens. It ends on the resting frame. No loop. Run 0 and Reduce Motion show that frame.
/// Keep this initializer: `SettingsView` calls it.
struct DisplayDemo: View {
    let style: DisplayStyle
    /// Whether this Mac's first screen has a hardware notch (`NSScreen.safeAreaInsets.top > 0`). Read by `SettingsView`.
    let screenHasNotch: Bool

    var body: some View {
        DemoFrame(replayOn: style) { play in
            DisplayDemoScene(look: DisplayDemoState.look(style: style, screenHasNotch: screenHasNotch), play: play)
        }
    }
}

// MARK: what to draw

/// What the demo draws, decided from the two inputs only. The views below draw what this returns and decide nothing.
/// Every number here is a GUESS drawn for a 112 x 70 stage and not yet looked at on a screen: the real notch (185 x 32 on a 1728 wide
/// screen) would be 12 x 2 here, so it is exaggerated to read. The hardware notch is as tall as the menu bar strip, as it is on a Mac.
/// Real island geometry for reference: the pill floats `IslandMetrics.islandTopGap` (12) below the edge, or 6 below the notch (`IslandStyle.topGap`).
enum DisplayDemoState {
    /// The hardware notch cutout, and the resting notch tab. Equal on purpose: a real notch tab is the size of the hardware notch, so they merge.
    static let hardwareNotch = CGSize(width: 24, height: DemoMetrics.menuBarHeight)
    /// The resting pill.
    static let pill = CGSize(width: 30, height: 7)
    /// What either shape grows to. The same size for both, so the only difference a person sees is the shape and where it hangs.
    static let openSize = CGSize(width: 62, height: 22)
    /// The pill's gap from the top edge when the Mac has no notch. It straddles the menu bar strip's lower edge, as the real pill does over the menu bar.
    static let pillGap: CGFloat = 3
    /// The pill's gap under the hardware notch (the real one is 6 of 32).
    static let notchClearance: CGFloat = 2
    /// Open content keeps below the notch band (`IslandStyle.topInset`), because nothing shows inside the hardware notch.
    static let contentInset: CGFloat = 2.5

    /// Seconds. The whole timeline is `rest` + the spring + `hold` + the spring, about 1.8, under the 2.5 the kit asks for.
    static let rest = 0.35
    static let hold = 0.9
    static var total: Double { rest + IslandMotion.duration + hold + IslandMotion.duration }

    struct Radii: Equatable { var top: CGFloat; var bottom: CGFloat }

    struct Look: Equatable {
        var presentation: IslandPresentation
        /// Draw the cutout in the menu bar strip.
        var hardwareNotch: Bool
        /// Distance from the top edge to the island's top edge. The notch hangs from the edge, so 0.
        var topGap: CGFloat
        /// Where the opened content starts, from the island's own top edge.
        var contentTop: CGFloat
        var rest: CGSize
        var open: CGSize
        var restRadii: Radii
        var openRadii: Radii
    }

    /// The presentation Settings resolves to on this screen. The same call the real island makes.
    static func presentation(style: DisplayStyle, screenHasNotch: Bool) -> IslandPresentation {
        IslandPresentation.resolve(display: style, screenHasNotch: screenHasNotch)
    }

    /// The cutout is drawn whenever the Mac has a notch, whatever the style.
    static func drawsHardwareNotch(screenHasNotch: Bool) -> Bool { screenHasNotch }

    /// The notch hangs from the edge. The pill floats: a little below the edge, or below the cutout when there is one.
    static func topGap(_ p: IslandPresentation, screenHasNotch: Bool) -> CGFloat {
        switch p {
        case .notch: return 0
        case .island: return screenHasNotch ? hardwareNotch.height + notchClearance : pillGap
        }
    }

    static func look(style: DisplayStyle, screenHasNotch: Bool) -> Look {
        let p = presentation(style: style, screenHasNotch: screenHasNotch)
        switch p {
        case .notch:
            return Look(presentation: p, hardwareNotch: drawsHardwareNotch(screenHasNotch: screenHasNotch),
                        topGap: topGap(p, screenHasNotch: screenHasNotch), contentTop: hardwareNotch.height + contentInset,
                        rest: hardwareNotch, open: openSize,
                        restRadii: Radii(top: 0, bottom: 2), openRadii: Radii(top: 0, bottom: 6))
        case .island:
            return Look(presentation: p, hardwareNotch: drawsHardwareNotch(screenHasNotch: screenHasNotch),
                        topGap: topGap(p, screenHasNotch: screenHasNotch), contentTop: 6,
                        rest: pill, open: openSize,
                        restRadii: Radii(top: pill.height / 2, bottom: pill.height / 2), openRadii: Radii(top: 6, bottom: 6))
        }
    }
}

// MARK: drawing

/// The stage, the cutout and the island, plus the timeline. `open` is the only thing that moves.
private struct DisplayDemoScene: View {
    let look: DisplayDemoState.Look
    let play: DemoPlay
    @State private var open = false

    var body: some View {
        DemoStage {
            ZStack(alignment: .top) {
                if look.hardwareNotch { DisplayDemoCutout() }
                DisplayDemoIsland(look: look, open: open) { DisplayDemoPeek(top: look.contentTop) }
            }
        }
        .task(id: play.run) { await playTimeline() }
    }

    private func setOpen(_ value: Bool, animated: Bool) {
        if animated { withAnimation(IslandMotion.spring) { open = value }; return }
        var t = Transaction(animation: nil)
        t.disablesAnimations = true
        withTransaction(t) { open = value }
    }

    /// Run 0 and a still show the final frame, the resting island, at once. A replay starts from it, waits a beat, opens, holds, closes.
    private func playTimeline() async {
        setOpen(false, animated: false)
        guard play.run > 0, !play.still else { return }
        guard await DemoClock.wait(DisplayDemoState.rest) else { return }
        setOpen(true, animated: true)
        guard await DemoClock.wait(IslandMotion.duration + DisplayDemoState.hold) else { return }
        setOpen(false, animated: true)
    }
}

/// The hardware notch: a black cutout in the menu bar strip, flush with the top edge. The stage's menu items end near x 37 and the cutout starts at x 44, so they do not touch.
struct DisplayDemoCutout: View {
    var body: some View {
        IslandShape(top: 0, bottom: 2).fill(Color.black)
            .frame(width: DisplayDemoState.hardwareNotch.width, height: DisplayDemoState.hardwareNotch.height)
            .frame(maxWidth: .infinity, alignment: .top)
    }
}

/// The island in the real island's way: one black box that animates its size from the top edge, with the fill, the hairline (pill only) and a
/// clip all following it. The content is laid out at its open size and does not move, so the edge reveals it top to bottom.
/// Shared with the empty project's picture (`EmptyProjectDemo`), which puts its own content in the same island.
struct DisplayDemoIsland<Content: View>: View {
    let look: DisplayDemoState.Look
    let open: Bool
    let content: Content
    init(look: DisplayDemoState.Look, open: Bool, @ViewBuilder content: () -> Content) { self.look = look; self.open = open; self.content = content() }

    var body: some View {
        let size = open ? look.open : look.rest
        let radii = open ? look.openRadii : look.restRadii
        let shape = IslandShape(top: radii.top, bottom: radii.bottom)
        let isNotch = look.presentation == .notch
        ZStack(alignment: .top) {
            content
                .frame(width: look.open.width, height: look.open.height, alignment: .top)
                .opacity(open ? 1 : 0)
                .animation(open ? IslandMotion.fadeIn : IslandMotion.fadeOut, value: open)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(shape.fill(Color.black))
        .overlay(shape.strokeBorder(isNotch ? Color.clear : Ink.hairline, lineWidth: 0.5))
        .clipShape(shape)
        .padding(.top, look.topGap)
        .frame(maxWidth: .infinity, alignment: .top)
    }
}

/// What the hover peek holds, as shapes: a title line, two key caps and a button. Four shapes, none under 2.5 pt.
private struct DisplayDemoPeek: View {
    let top: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Capsule().fill(Ink.primary).frame(width: 24, height: 2.5)
            HStack(spacing: 2) {
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 1, style: .continuous).fill(Ink.capStroke).frame(width: 5, height: 4)
                }
                Spacer(minLength: 0)
                RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(Ink.muted).frame(width: 14, height: 4)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
