import SwiftUI
import AppKit
import AnnoteCore

// The shared pieces of the Settings demos (PRD 5.22, owner 2026-12-09). Every demo is a small picture at the right of its row.
// A demo carries no words: shapes, key caps and the island's own tokens (`IslandShape`, `Ink`) on one shared stage.
// Pure SwiftUI shapes only, because ImageRenderer cannot draw AppKit-backed controls (see `DemoRender`).
// ASSUMED, not looked at on a real screen yet: the sizes below, and that they read at this scale.

enum DemoMetrics {
    static let width: CGFloat = 112
    static let height: CGFloat = 70
    static let radius: CGFloat = 8
    static let menuBarHeight: CGFloat = 6
    /// The island at demo scale. Exaggerated on purpose: the real notch is 185 x 32 on a screen 1728 wide, which would be 12 x 2 here.
    static let notch = CGSize(width: 24, height: 5)
    static let pill = CGSize(width: 30, height: 6)
    static let openSize = CGSize(width: 62, height: 22)
    static func islandSize(_ p: IslandPresentation, open: Bool) -> CGSize { open ? openSize : (p == .notch ? notch : pill) }
    /// How far the island sits below the top edge. The notch hangs from it, the pill floats.
    static func topGap(_ p: IslandPresentation) -> CGFloat { p == .notch ? 0 : 2 }
}

// MARK: playing

private struct DemoStillKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True when a still picture of the page is being drawn: every demo shows its final frame.
    var demoStill: Bool { get { self[DemoStillKey.self] } set { self[DemoStillKey.self] = newValue } }
}

/// What a demo is told by its frame. `run` is 0 until the demo has been seen, and each replay adds one.
struct DemoPlay: Equatable {
    /// Start a timeline with `.task(id: play.run)`. SwiftUI cancels the old task when a replay starts, so a replay never overlaps.
    var run: Int
    /// Draw the final frame and do not move: Reduce Motion is on, or a still is being rendered. Also true at run 0 when still.
    var still: Bool
}

enum DemoClock {
    /// Waits `seconds`. Returns false when the task was cancelled (a replay began), so the timeline should stop.
    static func wait(_ seconds: Double) async -> Bool {
        do { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) } catch { return false }
        return !Task.isCancelled
    }
}

/// The frame every demo sits in: fixed size, clipped, hidden from VoiceOver (the row already says its label and value).
/// It plays (1) once when it first scrolls into view, (2) each time `replayOn` changes, which is the setting's value, and (3) when clicked.
/// Not on hover, which would replay as the pointer crossed the page. No endless loop.
struct DemoFrame<Content: View>: View {
    let replayOn: AnyHashable
    var flexibleHeight: Bool
    let content: (DemoPlay) -> Content
    @State private var run = 0
    @State private var seen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.demoStill) private var still

    /// `flexibleHeight` is for the Reminder demo, which spans the Reminder row and the rows under it. It is never shorter than `DemoMetrics.height`.
    init<Value: Hashable>(replayOn: Value, flexibleHeight: Bool = false, @ViewBuilder content: @escaping (DemoPlay) -> Content) {
        self.replayOn = AnyHashable(replayOn); self.flexibleHeight = flexibleHeight; self.content = content
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DemoMetrics.radius, style: .continuous)
        content(DemoPlay(run: run, still: still || reduceMotion))
            .frame(width: DemoMetrics.width)
            .frame(minHeight: DemoMetrics.height, maxHeight: flexibleHeight ? .infinity : DemoMetrics.height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.black.opacity(0.15), lineWidth: 0.5))
            .contentShape(shape)
            .onTapGesture { run += 1 }
            .onChange(of: replayOn) { _, _ in run += 1 }
            .modifier(PlayWhenSeen { if !seen { seen = true; run += 1 } })
            .accessibilityHidden(true)
    }
}

/// `onScrollVisibilityChange` needs macOS 15. On macOS 14 the demo plays when the page opens.
private struct PlayWhenSeen: ViewModifier {
    let fire: () -> Void
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.onScrollVisibilityChange(threshold: 0.5) { if $0 { fire() } }
        } else {
            content.onAppear(perform: fire)
        }
    }
}

// MARK: the stage

/// A small desktop: a wallpaper, a menu bar strip and a top edge. The wallpaper is a fixed picture, so it looks the same in light and dark.
/// `content` is drawn over the whole stage, top-aligned, in stage points (112 x 70, or taller for the Reminder demo).
struct DemoStage<Content: View>: View {
    var menuBar: Bool
    @ViewBuilder var content: Content
    init(menuBar: Bool = true, @ViewBuilder content: () -> Content) { self.menuBar = menuBar; self.content = content() }

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.33, green: 0.45, blue: 0.82), Color(red: 0.52, green: 0.38, blue: 0.78), Color(red: 0.86, green: 0.55, blue: 0.62)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if menuBar { DemoMenuBar() }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

/// The menu bar strip: the Apple menu, a few menus, and a few status items at the right. `trailing` adds an item before those.
struct DemoMenuBar<Trailing: View>: View {
    @ViewBuilder var trailing: Trailing
    init(@ViewBuilder trailing: () -> Trailing) { self.trailing = trailing() }

    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(Color.white.opacity(0.85)).frame(width: 2.5, height: 2.5)
            ForEach(0..<3, id: \.self) { _ in Capsule().fill(Color.white.opacity(0.55)).frame(width: 7, height: 1.5) }
            Spacer(minLength: 0)
            trailing
            ForEach(0..<2, id: \.self) { _ in Circle().fill(Color.white.opacity(0.6)).frame(width: 2.5, height: 2.5) }
        }
        .padding(.horizontal, 4)
        .frame(height: DemoMetrics.menuBarHeight)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.28))
    }
}
extension DemoMenuBar where Trailing == EmptyView {
    init() { self.init(trailing: { EmptyView() }) }
}

// MARK: pieces

/// The island at demo scale, in the real island's shape and colour. Centred at the top of the stage, placed the way the real one is:
/// the notch hangs from the edge, the pill floats just below it. Change `open` inside `withAnimation` to open it: the shape animates.
struct MiniIsland<Content: View>: View {
    let presentation: IslandPresentation
    var open: Bool
    var size: CGSize?
    @ViewBuilder var content: Content
    init(_ presentation: IslandPresentation, open: Bool = false, size: CGSize? = nil, @ViewBuilder content: () -> Content) {
        self.presentation = presentation; self.open = open; self.size = size; self.content = content()
    }

    var body: some View {
        let s = size ?? DemoMetrics.islandSize(presentation, open: open)
        let notch = presentation == .notch
        let shape = notch ? IslandShape(top: 0, bottom: open ? 6 : 2.5)
                          : IslandShape(top: open ? 6 : s.height / 2, bottom: open ? 6 : s.height / 2)
        content
            .frame(width: s.width, height: s.height)
            .background(shape.fill(Color.black))
            .overlay(shape.strokeBorder(notch ? Color.clear : Ink.hairline, lineWidth: 0.5))
            .clipShape(shape)
            .padding(.top, DemoMetrics.topGap(presentation))
            .frame(maxWidth: .infinity, alignment: .top)
    }
}
extension MiniIsland where Content == EmptyView {
    init(_ presentation: IslandPresentation, open: Bool = false, size: CGSize? = nil) {
        self.init(presentation, open: open, size: size) { EmptyView() }
    }
}

/// The mouse pointer, about 7 x 10. Its tip is the top left corner of the frame, so `.position` and `.offset` place the tip.
struct DemoPointer: View {
    var body: some View {
        PointerShape().fill(Color.white)
            .overlay(PointerShape().stroke(Color.black.opacity(0.85), lineWidth: 0.7))
            .frame(width: 7, height: 10)
    }
}
struct PointerShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: 0, y: h * 0.80))
        p.addLine(to: CGPoint(x: w * 0.22, y: h * 0.62))
        p.addLine(to: CGPoint(x: w * 0.40, y: h))
        p.addLine(to: CGPoint(x: w * 0.58, y: h * 0.92))
        p.addLine(to: CGPoint(x: w * 0.40, y: h * 0.55))
        p.addLine(to: CGPoint(x: w * 0.72, y: h * 0.55))
        p.closeSubpath()
        return p
    }
}

/// One key cap at demo scale, in the island's colours. For the shortcut and the Reminder nudge.
struct DemoKeyCap: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 5, weight: .medium, design: .monospaced))
            .foregroundStyle(Ink.secondary)
            .padding(.horizontal, 2.5).padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(Ink.well))
            .overlay(RoundedRectangle(cornerRadius: 1.5, style: .continuous).strokeBorder(Ink.capStroke, lineWidth: 0.4))
            .fixedSize()
    }
}

/// A pretend app window: a light panel with three traffic lights and two lines. It fills the frame it is given.
struct DemoWindow: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        shape.fill(Color(white: 0.96))
            .overlay(shape.strokeBorder(Color.black.opacity(0.12), lineWidth: 0.4))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 1.5) {
                        ForEach(0..<3, id: \.self) { i in
                            Circle().fill([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.79, blue: 0.25)][i])
                                .frame(width: 2.5, height: 2.5)
                        }
                    }
                    Capsule().fill(Color.black.opacity(0.16)).frame(width: 26, height: 2)
                    Capsule().fill(Color.black.opacity(0.10)).frame(width: 36, height: 2)
                }
                .padding(4)
            }
    }
}
