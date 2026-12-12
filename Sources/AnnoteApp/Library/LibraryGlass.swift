import SwiftUI

/// The look of the three floating controls at the bottom of the Library (zoom, Timeline and Themes, Add), in one place.
///
/// macOS 26 and later: the system's Liquid Glass (`glassEffect`, `GlassEffectContainer`, `buttonStyle(.glass)`).
/// macOS 14 to 25: what the code drew before glass existed, a regular material with a hairline stroke and a soft shadow.
///
/// The only checks of the macOS version in the Library's views are the literal `#available(macOS 26.0, *)` below. The deployment
/// target is macOS 14, so the compiler refuses a glass call outside one. A build that succeeds proves the guards are there.
///
/// Glass is not drawn by an offscreen render (`AnnoteChecks --shots`), so a picture of the glass branch shows these controls without
/// their surface. That is a limit of the render, not of the app. `forceFallback` draws the older look on any macOS, and the shots
/// tool uses it to write the `-fallback` pictures. Only a person looking at the real window on macOS 26 or later can judge the glass.
enum LibraryGlass {
    enum Branch: Hashable { case glass, fallback }

    /// Forces the older look. The shots tool sets it. `ANNOTE_NO_GLASS=1` in the environment sets it too (read once, the first time this
    /// is used). Nothing in the app's own UI sets it, and there is no setting for it.
    static var forceFallback: Bool = envForcesFallback(ProcessInfo.processInfo.environment)
    static func envForcesFallback(_ env: [String: String]) -> Bool { env["ANNOTE_NO_GLASS"] == "1" }

    /// Which branch each control drew last, by role ("zoom", "mode", "add"). Written while a view draws and read by AnnoteChecks: a check
    /// cannot see glass in a picture, so this is how it proves which branch ran, and that each control goes through this helper.
    private(set) static var drawn: [String: Branch] = [:]
    /// The roles whose glass branch carries its own hover (`LibraryGlassHover`). The older look gets its hover from `hoverFill`, but
    /// `buttonStyle(.glass)` replaces the button style, so without this a glass control has no hover at all.
    private(set) static var hovering: Set<String> = []
    static func resetRecord() { drawn = [:]; hovering = [] }
    fileprivate static func note(_ role: String, _ b: Branch) { drawn[role] = b }
    fileprivate static func noteHover(_ role: String) { hovering.insert(role) }
}

/// Hover for a round glass button (owner, 2026-12-12: the Add button had none). The system's `.glass` button style takes the place of
/// `hoverFill`, so the same tint as every other control (`HoverTint`) is laid over the circle, and the circle lifts a little so it also
/// reads over the glass, which a 7 percent tint alone may not. Reduce Motion keeps the tint and drops the lift and the animation.
/// UNVERIFIED how it looks on the real glass: an offscreen render does not draw glass, so only the tint and the lift can be seen there.
struct LibraryGlassHover: ViewModifier {
    let role: String
    @StateObject private var over = LibraryLocal(false)
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let lift: CGFloat = 1.06

    func body(content: Content) -> some View {
        let _ = LibraryGlass.noteHover(role)
        let on = enabled && over.value
        content
            .overlay { Circle().fill(Color.primary.opacity(on ? HoverTint.over : 0)).allowsHitTesting(false) }
            .scaleEffect(on && !reduceMotion ? Self.lift : 1)
            .onHover { over.value = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: on)
    }
}

/// A floating control surface. Glass is a capsule. The older look is a rounded rectangle of `radius`, as it always was.
/// The glass is not `.interactive()`: the pieces on it (a Slider, a text field, a segmented control) already react to the pointer,
/// and a surface that moves under a drag is not something this shell can look at. A person may want it later.
struct LibraryGlassSurface: ViewModifier {
    let role: String
    let radius: CGFloat

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !LibraryGlass.forceFallback {
            let _ = LibraryGlass.note(role, .glass)
            content.glassEffect(.regular, in: Capsule())
        } else {
            let _ = LibraryGlass.note(role, .fallback)
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.10), radius: 6, y: 1)
        }
    }
}

/// The system's own glass button on macOS 26 and later (a circle). Before that, a plain button on the older surface.
struct LibraryGlassButtonStyle: ViewModifier {
    let role: String
    let radius: CGFloat

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !LibraryGlass.forceFallback {
            let _ = LibraryGlass.note(role, .glass)
            content.buttonStyle(.glass).buttonBorderShape(.circle)
        } else {
            content.buttonStyle(.hoverFill(radius: radius)).modifier(LibraryGlassSurface(role: role, radius: radius))
        }
    }
}

/// The big round button at the bottom right of the Library (Add). One set of sizes, so the plus, its menu and its field cannot drift apart.
/// `size` is the circle's width and height, 56 points: a little over half again as big as the 36 point button it replaces, and taller than the
/// 34 point Timeline and Themes switch beside it. The glass button style draws its own padding around its label, so the glass label is
/// smaller (`glassLabel`) and the system brings the circle to about `size`. The older look has no such padding, so its label is `size`.
/// MEASURED in an offscreen render (see the shots tool), not in the real window: a 52 point label under `.extraLarge` came out near 72.
/// ASSUMED: that this reads as the main action. Only a person looking at the real window can say.
enum LibraryBigAdd {
    static let size: CGFloat = 56
    static let glassLabel: CGFloat = 36
    static let glyph: CGFloat = 22
}

/// The Add menu drawn as the system's big glass button on macOS 26 and later (`buttonStyle(.glass)`, `.controlSize(.extraLarge)`, a circle),
/// and as the older material circle before that. A `Menu` with `.borderlessButton` ignores a glass button style, so this uses the
/// `.button` menu style, which takes it.
struct LibraryBigGlassMenu<Items: View>: View {
    let role: String
    let name: String
    @ViewBuilder let items: Items

    var body: some View {
        let plus = Image(systemName: "plus").font(.system(size: LibraryBigAdd.glyph, weight: .regular))
        Group {
            if #available(macOS 26.0, *), !LibraryGlass.forceFallback {
                let _ = LibraryGlass.note(role, .glass)
                Menu { items } label: { plus.frame(width: LibraryBigAdd.glassLabel, height: LibraryBigAdd.glassLabel).contentShape(Circle()) }
                    .menuStyle(.button).menuIndicator(.hidden)
                    .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.extraLarge)
                    .fixedSize().modifier(LibraryGlassHover(role: role))
            } else {
                let _ = LibraryGlass.note(role, .fallback)
                // `.borderlessButton` draws the label at its own small size and ignores a frame, so the circle is drawn on the label itself and the
                // menu is a plain button style, which keeps the label's frame and its hit area.
                Menu { items } label: {
                    plus.frame(width: LibraryBigAdd.size, height: LibraryBigAdd.size)
                        .background(.regularMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.10), radius: 6, y: 1)
                        .contentShape(Circle())
                }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.hoverFill(radius: LibraryBigAdd.size / 2))
            }
        }
        .fixedSize().help(name).accessibilityLabel(name)
    }
}

struct LibraryBigGlassButtonStyle: ViewModifier {
    let role: String

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !LibraryGlass.forceFallback {
            let _ = LibraryGlass.note(role, .glass)
            content.frame(width: LibraryBigAdd.glassLabel, height: LibraryBigAdd.glassLabel)
                .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.extraLarge)
                .fixedSize().modifier(LibraryGlassHover(role: role))
        } else {
            let _ = LibraryGlass.note(role, .fallback)
            content.frame(width: LibraryBigAdd.size, height: LibraryBigAdd.size)
                .background(.regularMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.10), radius: 6, y: 1)
                .buttonStyle(.hoverFill(radius: LibraryBigAdd.size / 2))
        }
    }
}

/// Pieces that sit together. On macOS 26 and later their glass shares one sampling region and can merge. Before that, nothing changes.
struct LibraryGlassGroup<Content: View>: View {
    let spacing: CGFloat
    let content: Content
    init(spacing: CGFloat, @ViewBuilder content: () -> Content) { self.spacing = spacing; self.content = content() }

    @ViewBuilder var body: some View {
        if #available(macOS 26.0, *), !LibraryGlass.forceFallback {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

extension View {
    /// A floating surface behind this view. `radius` is the corner radius of the older look (macOS 14 to 25). `role` names the control for the checks.
    func libraryGlass(_ role: String, radius: CGFloat) -> some View { modifier(LibraryGlassSurface(role: role, radius: radius)) }
    /// The big round button (Add): the system's extra large glass circle on macOS 26 and later, the older material circle before that.
    func libraryBigGlassButton(_ role: String) -> some View { modifier(LibraryBigGlassButtonStyle(role: role)) }
    /// A round icon button: glass on macOS 26 and later, plain on the older surface before it.
    func libraryGlassButton(_ role: String, radius: CGFloat) -> some View { modifier(LibraryGlassButtonStyle(role: role, radius: radius)) }
}
