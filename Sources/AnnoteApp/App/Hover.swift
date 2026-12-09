import SwiftUI

// Pointer feedback for buttons that draw their own look. Buttons drawn by the system (.bordered, .borderedProminent, menus) keep the
// system's own treatment. The island is always dark and has its own colours (see IslandTokens), so it does not use these.
//
// UNVERIFIED: how the fills look next to the system's sidebar selection, and in dark mode. An offscreen render has no pointer, so only
// a person moving the mouse over build/Annote.app can judge them.

/// One tint for every hover fill. It is the label colour at a low opacity, so it is a darker patch in light mode and a lighter one in dark mode.
enum HoverTint {
    static let over = 0.07
    static let pressed = 0.14
}

/// Fills behind a button's label while the pointer is over it, and a little stronger while it is pressed.
/// `outsetX` and `outsetY` let the fill reach past the label, so a card's fill frames its picture and caption.
struct HoverButtonStyle: ButtonStyle {
    var radius: CGFloat = 6
    var outsetX: CGFloat = 0
    var outsetY: CGFloat = 0
    /// Keeps the fill away, for a button that is already drawn as chosen.
    var off = false

    func makeBody(configuration: Configuration) -> some View {
        Filled(configuration: configuration, radius: radius, outsetX: outsetX, outsetY: outsetY, off: off)
    }

    private struct Filled: View {
        let configuration: ButtonStyleConfiguration
        let radius: CGFloat
        let outsetX: CGFloat
        let outsetY: CGFloat
        let off: Bool
        @StateObject private var over = LibraryLocal(false)
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            configuration.label
                .background {
                    shape.fill(Color.primary.opacity(fill)).padding(.horizontal, -outsetX).padding(.vertical, -outsetY)
                }
                .contentShape(shape)
                .onHover { over.value = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: fill)
        }

        private var fill: Double {
            guard enabled, !off else { return 0 }
            return configuration.isPressed ? HoverTint.pressed : (over.value ? HoverTint.over : 0)
        }
    }
}

/// For a button with a solid fill of its own (a switch, the Ask pane's send button), where a tint behind it would not show.
/// The whole button gets a little lighter while the pointer is over it, and lighter again while it is pressed.
struct HoverDimButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Dimmed(configuration: configuration) }

    private struct Dimmed: View {
        let configuration: ButtonStyleConfiguration
        @StateObject private var over = LibraryLocal(false)
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .opacity(opacity)
                .onHover { over.value = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: opacity)
        }

        private var opacity: Double {
            guard enabled else { return 1 }
            return configuration.isPressed ? 0.65 : (over.value ? 0.82 : 1)
        }
    }
}

/// For a button that is a picture. A fill behind it would run into the next picture, so the picture gets a thin outline instead.
/// `off` keeps it away when the picture already has its own chosen outline.
struct HoverOutlineButtonStyle: ButtonStyle {
    var radius: CGFloat = 3
    var off = false

    func makeBody(configuration: Configuration) -> some View { Outlined(configuration: configuration, radius: radius, off: off) }

    private struct Outlined: View {
        let configuration: ButtonStyleConfiguration
        let radius: CGFloat
        let off: Bool
        @StateObject private var over = LibraryLocal(false)
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let lit = enabled && !off && (over.value || configuration.isPressed)
            configuration.label
                .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.primary.opacity(lit ? 0.45 : 0), lineWidth: 1.5).allowsHitTesting(false) }
                .contentShape(Rectangle())
                .onHover { over.value = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: lit)
        }
    }
}

/// For a picture that sits quiet until the pointer is over it, such as the other pictures in the carousel. Full strength on hover.
struct HoverRaiseButtonStyle: ButtonStyle {
    var rest: Double = 0.7

    func makeBody(configuration: Configuration) -> some View { Raised(configuration: configuration, rest: rest) }

    private struct Raised: View {
        let configuration: ButtonStyleConfiguration
        let rest: Double
        @StateObject private var over = LibraryLocal(false)
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .opacity(configuration.isPressed ? rest * 0.85 : (over.value ? 1 : rest))
                .contentShape(Rectangle())
                .onHover { over.value = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: over.value)
        }
    }
}

/// A word that acts as a link. Quiet at rest, full strength and underlined under the pointer.
struct HoverLinkButtonStyle: ButtonStyle {
    var resting: Color = .secondary
    var lit: Color = .primary

    func makeBody(configuration: Configuration) -> some View { Lit(configuration: configuration, resting: resting, litColor: lit) }

    private struct Lit: View {
        let configuration: ButtonStyleConfiguration
        let resting: Color
        let litColor: Color
        @StateObject private var over = LibraryLocal(false)
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            let lit = enabled && (over.value || configuration.isPressed)
            configuration.label
                .foregroundStyle(lit ? litColor : resting)
                .underline(lit)
                .contentShape(Rectangle())
                .onHover { over.value = $0 }
                .opacity(enabled ? 1 : 0.4)
        }
    }
}

extension ButtonStyle where Self == HoverButtonStyle {
    static func hoverFill(radius: CGFloat = 6, outsetX: CGFloat = 0, outsetY: CGFloat = 0, off: Bool = false) -> HoverButtonStyle {
        HoverButtonStyle(radius: radius, outsetX: outsetX, outsetY: outsetY, off: off)
    }
}
extension ButtonStyle where Self == HoverDimButtonStyle {
    static var hoverDim: HoverDimButtonStyle { HoverDimButtonStyle() }
}
extension ButtonStyle where Self == HoverLinkButtonStyle {
    static var hoverLink: HoverLinkButtonStyle { HoverLinkButtonStyle() }
    static func hoverLink(resting: Color, lit: Color = .primary) -> HoverLinkButtonStyle { HoverLinkButtonStyle(resting: resting, lit: lit) }
}
extension ButtonStyle where Self == HoverOutlineButtonStyle {
    static func hoverOutline(radius: CGFloat = 3, off: Bool = false) -> HoverOutlineButtonStyle { HoverOutlineButtonStyle(radius: radius, off: off) }
}
extension ButtonStyle where Self == HoverRaiseButtonStyle {
    static func hoverRaise(rest: Double = 0.7) -> HoverRaiseButtonStyle { HoverRaiseButtonStyle(rest: rest) }
}

/// The same fill for a view that is not a Button, such as a row in a List or a Menu.
/// `off` keeps the fill away, for a row that is already drawn as chosen.
struct HoverFillModifier: ViewModifier {
    var radius: CGFloat
    var outsetX: CGFloat
    var off: Bool
    @StateObject private var over = LibraryLocal(false)
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let on = enabled && !off && over.value
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.primary.opacity(on ? HoverTint.over : 0))
                    .padding(.horizontal, -outsetX)
            }
            .onHover { over.value = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: on)
    }
}

extension View {
    func hoverFill(radius: CGFloat = 6, outsetX: CGFloat = 0, off: Bool = false) -> some View {
        modifier(HoverFillModifier(radius: radius, outsetX: outsetX, off: off))
    }
}
