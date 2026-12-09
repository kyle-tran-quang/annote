import SwiftUI
import AnnoteCore

/// Timeline | Themes | Arrange, drawn like the view switcher in a Finder toolbar: one capsule, an icon per segment, and a soft grey pill behind
/// the chosen one that slides to the other when it changes. No drawn words. The names are the tooltip and what VoiceOver reads.
///
/// Why this is not a segmented `Picker`: the system draws that look only inside a toolbar. This control floats at the bottom of the
/// window, where a Picker draws its small recessed track. So the capsule is drawn here, on the same surface as the zoom control
/// and Add (`libraryGlass`: Liquid Glass on macOS 26 and later, a material pill before it).
///
/// UNVERIFIED: how it LOOKS. An offscreen render does not draw glass, so only a person looking at the real window can judge the
/// size, the grey of the chosen pill, and the slide.
struct LibraryModeSwitch: View {
    @Binding var mode: LibraryMode
    @Namespace private var chosen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let segments: [(mode: LibraryMode, symbol: String, name: String)] = [
        (.timeline, "clock", Words.timeline),
        (.themes, "square.grid.2x2", Words.Library.themes),
        (.arrange, "list.number", Words.Library.arrange),
    ]

    /// Sizes from the Figma "Segmented Control", XL, light and dark (macOS 27 Community file, node 121:11848): 4 pt around the items,
    /// a 32 x 28 button with a 13 pt medium symbol, and a 1 x 20 separator in a 3 pt slot. The slot is always there, so nothing shifts.
    private enum Figma {
        static let padding: CGFloat = 4
        static let buttonWidth: CGFloat = 32, buttonHeight: CGFloat = 28
        static let symbol: CGFloat = 13
        static let separatorSlot: CGFloat = 3, separatorHeight: CGFloat = 20
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(segments.enumerated()), id: \.element.mode) { i, s in
                // No separator on either side of the chosen segment, as in the design.
                if i > 0 { separator(shown: mode != segments[i - 1].mode && mode != s.mode) }
                segment(s.mode, symbol: s.symbol, name: s.name)
            }
        }
        .padding(Figma.padding)
        .libraryGlass("mode", radius: (Figma.buttonHeight + 2 * Figma.padding) / 2)
        .accessibilityElement(children: .contain)
    }

    private func separator(shown: Bool) -> some View {
        Rectangle().fill(Color(nsColor: .quaternaryLabelColor)).frame(width: 1, height: Figma.separatorHeight)
            .frame(width: Figma.separatorSlot).opacity(shown ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: shown)
            .accessibilityHidden(true)
    }

    private func segment(_ m: LibraryMode, symbol: String, name: String) -> some View {
        let on = mode == m
        return Button {
            if reduceMotion { mode = m } else { withAnimation(.snappy(duration: 0.22)) { mode = m } }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: Figma.symbol, weight: .medium))
                .foregroundStyle(on ? Color.primary : Color.secondary)
                .frame(width: Figma.buttonWidth, height: Figma.buttonHeight)
                .background {
                    if on { Capsule().fill(Color.primary.opacity(0.10)).matchedGeometryEffect(id: "chosen", in: chosen) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.hoverFill(radius: Figma.buttonHeight / 2, off: on))
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}
