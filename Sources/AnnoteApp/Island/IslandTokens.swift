import SwiftUI
import AppKit
import AnnoteCore

// Shared look for the island. Always dark, explicit colours, system font. No icons except the microphone and the project chevron.

/// What the microphone button shows. Voice is built elsewhere: the island only draws the state it is given.
public enum MicState: Equatable, Sendable { case idle, listening, denied }

public enum IslandPresentation: Equatable, Sendable {
    case notch, island
    /// `display` is the user's choice (Settings). Automatic follows the screen. So does Off, which only changes what hovering does.
    public static func resolve(display: DisplayStyle, screenHasNotch: Bool) -> IslandPresentation {
        switch display {
        case .automatic, .off: return screenHasNotch ? .notch : .island
        case .notch: return .notch
        case .island: return .island
        }
    }
}

/// How the island is drawn on one screen.
struct IslandStyle: Equatable {
    var presentation: IslandPresentation
    var notchSize: CGSize
    /// The screen has a hardware notch. The floating pill then sits below it, so it never overlaps the notch.
    var screenHasNotch = false
    var isNotch: Bool { presentation == .notch }
    /// How far the panel sits below the top edge. The notch hangs from the edge. The pill floats.
    var topGap: CGFloat { isNotch ? 0 : (screenHasNotch ? notchSize.height + 6 : IslandMetrics.islandTopGap) }
    /// Open states keep their content below the notch band, because nothing can be drawn inside the hardware notch.
    var topInset: CGFloat { isNotch ? notchSize.height : 0 }

    static let fallback = IslandStyle(presentation: .island, notchSize: IslandMetrics.fallbackNotch)

    /// `safeTop`, `auxLeft` and `auxRight` come from `NSScreen.safeAreaInsets.top` and `auxiliaryTopLeftArea/RightArea`.
    /// A screen with no notch asked for the notch style gets a notch-sized tab, so the shape still hangs from the top edge.
    static func make(display: DisplayStyle, safeTop: CGFloat, screenWidth: CGFloat, auxLeft: CGFloat, auxRight: CGFloat) -> IslandStyle {
        let hasNotch = safeTop > 0
        let w = NotchGeometry.width(screenWidth: screenWidth, left: auxLeft, right: auxRight)
        // A notched screen that reports no usable areas would give a notch as wide as the screen. Believe the numbers only when both
        // areas exist and the gap between them is a plausible notch (under a third of the screen).
        let plausible = auxLeft > 0 && auxRight > 0 && w > 0 && w < screenWidth / 3
        let size = hasNotch && plausible ? CGSize(width: w, height: safeTop) : IslandMetrics.fallbackNotch
        return IslandStyle(presentation: .resolve(display: display, screenHasNotch: hasNotch), notchSize: size, screenHasNotch: hasNotch)
    }
}

enum IslandMetrics {
    /// Island presentation: the pill floats this far below the top edge of the screen.
    static let islandTopGap: CGFloat = 12
    static let pillHeight: CGFloat = 28
    /// This Mac: 185 x 32 (screen 1728, aux areas 771.5 each, safe area 32). Used when a screen reports no notch.
    static let fallbackNotch = CGSize(width: 185, height: 32)
}

/// How the island opens and closes. One spring with no bounce, so the shape never overshoots the window it lives in.
/// The shape is the thing that moves. It grows from the top edge down, and its edge reveals the content (see `IslandRootView`).
enum IslandMotion {
    static let duration: Double = 0.26
    static let spring = Animation.spring(duration: duration, bounce: 0)
    /// The window shrinks only after the shape has finished, so the shape is never clipped by the window while it closes.
    static let shrinkDelay: Double = duration + 0.12
    /// New content waits for the edge to pass before it fades in, so it never shows over the desktop.
    static let fadeIn = Animation.easeOut(duration: 0.14).delay(0.06)
    /// Old content is gone almost at once. The shape's edge is what the eye follows on the way up.
    static let fadeOut = Animation.easeIn(duration: 0.08)
}

enum Ink {
    static let primary = Color.white.opacity(0.92)
    static let secondary = Color.white.opacity(0.64)
    static let muted = Color.white.opacity(0.52)
    static let well = Color.white.opacity(0.09)
    static let wellHover = Color.white.opacity(0.13)
    static let wellPressed = Color.white.opacity(0.17)
    /// A word with no box gets a faint well under the pointer, so it reads as a button.
    static let wordHover = Color.white.opacity(0.06)
    static let hairline = Color.white.opacity(0.10)
    static let capStroke = Color.white.opacity(0.30)
    static let danger = Color(red: 1.0, green: 0.39, blue: 0.36)
}

// MARK: environment

private struct IsRenderingKey: EnvironmentKey { static let defaultValue = false }
private struct IslandStyleKey: EnvironmentKey { static let defaultValue = IslandStyle.fallback }
extension EnvironmentValues {
    /// True only inside PreviewRender. ImageRenderer cannot draw AppKit-backed controls, so a few views draw a stand-in.
    var isRendering: Bool { get { self[IsRenderingKey.self] } set { self[IsRenderingKey.self] = newValue } }
    var islandStyle: IslandStyle { get { self[IslandStyleKey.self] } set { self[IslandStyleKey.self] = newValue } }
}

// MARK: pieces

/// Bottom corners are always rounded. Top corners are rounded only in the island presentation (the notch hangs from the top edge).
struct IslandShape: InsettableShape {
    var top: CGFloat
    var bottom: CGFloat
    var insetAmount: CGFloat = 0
    func inset(by amount: CGFloat) -> IslandShape { var s = self; s.insetAmount += amount; return s }
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }
    func path(in rect: CGRect) -> Path {
        let limit = max(0, min(rect.width, rect.height) / 2)
        let t = min(max(0, top), limit), b = min(max(0, bottom), limit)
        return UnevenRoundedRectangle(topLeadingRadius: t, bottomLeadingRadius: b, bottomTrailingRadius: b, topTrailingRadius: t, style: .continuous).path(in: rect.insetBy(dx: insetAmount, dy: insetAmount))
    }
}

/// A key's own name in a key cap, as in the owner's reference.
struct KeyCap: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(Ink.secondary)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Ink.well))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Ink.capStroke, lineWidth: 1))
            .fixedSize()
    }
}

/// A key cap that can also be clicked, for a key whose job the island has a button for (Esc). Clicking does what the key does.
struct KeyCapButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    var body: some View { Button(action: action, label: label).buttonStyle(.plain) }
}

/// A real button, drawn by SwiftUI so ImageRenderer can draw it too.
struct IslandButtonStyle: ButtonStyle {
    var prominent = false
    /// Delete: red text on a faint red well, so the one button that removes something does not look like the others (owner, 2026-12-12).
    var destructive = false
    func makeBody(configuration: Configuration) -> some View { BoxLabel(configuration: configuration, prominent: prominent, destructive: destructive) }
    struct BoxLabel: View {
        let configuration: ButtonStyle.Configuration
        let prominent: Bool
        let destructive: Bool
        @Environment(\.isEnabled) private var enabled
        @StateObject private var over = LibraryLocal(false)
        var body: some View {
            let hot = over.value && enabled
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(destructive ? Ink.danger : (prominent ? Color.black.opacity(0.88) : Ink.primary))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(destructive ? Ink.danger.opacity(configuration.isPressed ? 0.28 : (hot ? 0.22 : 0.14))
                          : prominent ? Color.white.opacity(configuration.isPressed ? 0.7 : (hot ? 1.0 : 0.92))
                                      : (configuration.isPressed ? Ink.wellPressed : (hot ? Ink.wellHover : Ink.well))))
                .opacity(enabled ? 1 : 0.4)
                .contentShape(Rectangle())
                .onHover { over.value = $0 }
        }
    }
}

/// A word that acts as a button, with no box. Used for Dismiss, tabs and the week steps.
struct IslandTextButtonStyle: ButtonStyle {
    var active = false
    func makeBody(configuration: Configuration) -> some View { WordLabel(configuration: configuration, active: active) }
    struct WordLabel: View {
        let configuration: ButtonStyle.Configuration
        let active: Bool
        @Environment(\.isEnabled) private var enabled
        @StateObject private var over = LibraryLocal(false)
        var body: some View {
            let hot = over.value && enabled
            configuration.label
                .font(.system(size: 12, weight: active ? .semibold : .medium))
                .foregroundStyle(active || configuration.isPressed || hot ? Ink.primary : Ink.secondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(active ? Ink.well : (hot || configuration.isPressed ? Ink.wordHover : Color.clear)))
                .opacity(enabled ? 1 : 0.4)
                .contentShape(Rectangle())
                .onHover { over.value = $0 }
        }
    }
}

/// A row or line that opens something when clicked (the panel's Timeline rows, Summary lines and "No note" numbers). No box at rest. The
/// faint well that a word gets under the pointer (`IslandTextButtonStyle`) is drawn 6 pt wider than the label on each side, so the text
/// does not move and the well is not cut short at the edge. The panel's lists make room for it (`PanelView.listRoom`).
struct IslandRowStyle: ButtonStyle {
    static let bleed: CGFloat = 6
    func makeBody(configuration: Configuration) -> some View { RowLabel(configuration: configuration) }
    struct RowLabel: View {
        let configuration: ButtonStyle.Configuration
        @StateObject private var over = LibraryLocal(false)
        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(configuration.isPressed ? Ink.well : (over.value ? Ink.wordHover : Color.clear))
                    .padding(.horizontal, -IslandRowStyle.bleed).padding(.vertical, -4))
                .contentShape(Rectangle())
                .onHover { over.value = $0 }
        }
    }
}

/// The only two icons the island has. Everything else is a word.
struct ChevronMark: View {
    var body: some View { Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Ink.secondary) }
}
