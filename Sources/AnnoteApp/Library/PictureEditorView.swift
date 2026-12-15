import SwiftUI
import AppKit
import AnnoteCore

/// The picture editor's right column (PRD 5.24): Background, Picture and Size, then Reset to default and two buttons: a black **Save**, which
/// puts the styled picture in the note, and **Save to Downloads**, which writes a file and leaves the note alone. The look is the owner's
/// reference, in native controls. UNVERIFIED in a real window: slider drag feel, the colour panel, how the swatches sit on the system's own
/// dark and light, and the hover cross and right-click menu on an added background.
struct PictureEditorPanel: View {
    let state: LibraryState
    let editor: PictureEditorState
    private var isCustom: Bool { editor.style.size == .custom }
    /// An offscreen render cannot draw a SwiftUI Menu, so a plain chevron stands in for it there (as in the note card's Save). The app uses the Menu.
    @Environment(\.isRendering) private var rendering

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(Words.Library.editTitle).font(.system(size: 20, weight: .semibold))
                    section(Words.Library.background) { VStack(alignment: .leading, spacing: 8) { BackgroundGrid(state: state, editor: editor); if editor.addFailed { Text(Words.Library.backgroundRefused).font(.system(size: 12)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) } } }
                    section(Words.Library.pictureSection) { sliders }
                    section(Words.Library.sizeSection) { sizes }
                }
                .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 12).frame(maxWidth: .infinity, alignment: .leading)
            }
            footer
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 14, weight: .semibold))
            content()
        }
    }

    // MARK: sliders

    private var sliders: some View {
        VStack(spacing: 4) {
            slider(Words.Library.padding, \.padding)
            slider(Words.Library.corners, \.corners)
            Divider().padding(.vertical, 3)
            slider(Words.Library.shadow, \.shadow)
            slider(Words.Library.softness, \.softness)
            slider(Words.Library.distance, \.distance)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045)))
    }

    private func slider(_ name: String, _ key: WritableKeyPath<PictureStyle, Double>) -> some View {
        PictureSlider(name: name, value: Binding(get: { editor.style[keyPath: key] }, set: { editor.style[keyPath: key] = $0 }))
    }

    // MARK: size

    private var sizes: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 2) {
                ForEach(PictureSize.allCases, id: \.self) { s in
                    let on = editor.style.size == s
                    Button { editor.style.size = s } label: {
                        Text(Self.name(s)).font(.system(size: 13, weight: on ? .semibold : .regular)).foregroundStyle(on ? Color.white : Color.secondary)
                            .lineLimit(1).fixedSize().padding(.horizontal, 10).frame(height: 28)
                            .background(Capsule().fill(on ? Color.black : Color.clear))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(4).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.045)))
            if isCustom { customFields }
        }
    }

    static func name(_ s: PictureSize) -> String {
        switch s { case .auto: return Words.Library.sizeAuto; case .wide: return Words.Library.size169; case .standard: return Words.Library.size43
                   case .square: return Words.Library.size11; case .custom: return Words.Library.sizeCustom }
    }

    private var customFields: some View {
        HStack(spacing: 10) {
            dimension(Words.Library.sizeWidth, Binding(get: { editor.style.customWidth }, set: { editor.style.customWidth = $0 }))
            dimension(Words.Library.sizeHeight, Binding(get: { editor.style.customHeight }, set: { editor.style.customHeight = $0 }))
        }
    }

    private func dimension(_ name: String, _ value: Binding<Int>) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.system(size: 12)).foregroundStyle(.secondary)
            TextField("", value: value, format: .number.grouping(.never)).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
                .frame(width: 70).accessibilityLabel(name)
        }
    }

    // MARK: footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(Words.Library.resetToDefault) { editor.reset() }
                    .buttonStyle(.hoverLink).font(.system(size: 13)).disabled(editor.isDefault)
                Spacer(minLength: 8)
                Text(editor.outputSize.map(PictureExport.readout) ?? "").font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 8) {
                saveButton
                moreButton
                if editor.hasEdit { originalButton }
            }
            // The menu closes when a choice is made, so the file being written is told here for the two seconds the state lasts.
            if editor.isSaved { Text(Words.Library.savedToDownloads).font(.system(size: 12)).foregroundStyle(.secondary).transition(.opacity) }
            if let failure = editor.failureText { Text(failure).font(.system(size: 12)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 18)
    }

    /// The height of Save and of the buttons beside it, so the row reads as one line of equal buttons.
    private static let rowHeight: CGFloat = 46
    private static let corner: CGFloat = 14

    /// **Save**: the picture goes into the note and the editor closes. A big black rounded button. The whole shape is the click target.
    private var saveButton: some View {
        Button { Task { await state.saveEditedPicture() } } label: {
            Text(Words.Library.save)
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: Self.rowHeight)
                .background(RoundedRectangle(cornerRadius: Self.corner, style: .continuous).fill(Color.black.opacity(editor.canSave ? 1 : 0.4)))
                .contentShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
        }
        .buttonStyle(.hoverDim).disabled(!editor.canSave)
        .keyboardShortcut(.return, modifiers: .command)
        .accessibilityHint(Words.Library.saveInNoteHint)
    }

    /// The menu beside Save (owner, 2026-12-15: Save to Downloads "can be a dropdown option from save", then "too small and hard to hit ...
    /// a hover state ... a big rounded button"). Its own black rounded button, as tall as Save and 56 wide, and the whole shape is the target.
    ///
    /// Why it is built this way: a `Menu` with `.borderlessButton` draws its label at the glyph's own small size and ignores the frame, which is
    /// what made the first chevron hard to hit. The `.button` menu style keeps the label's frame and hit area (the Library's Add button is
    /// built the same way, see `LibraryBigGlassMenu`), and the shape is drawn on the label itself. A Menu has no pressed state of its own that
    /// shows on a black fill, so `LiftOnHover` lightens it while the pointer is over it.
    /// UNVERIFIED in a real window: the hit area and the hover. An offscreen render has no pointer and cannot draw a Menu.
    private var moreButton: some View {
        Group {
            if rendering { moreLabel } else {
                Menu {
                    Button(Words.Library.saveToDownloads) { Task { await editor.save() } }
                        .disabled(!editor.canSave)
                } label: { moreLabel }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize()
                .modifier(LiftOnHover(enabled: editor.canSave))
            }
        }
        .disabled(!editor.canSave)
        .help(Words.saveOptions)
    }

    private var moreLabel: some View {
        Image(systemName: "chevron.down").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
            .frame(width: Self.moreWidth, height: Self.rowHeight)
            .background(RoundedRectangle(cornerRadius: Self.corner, style: .continuous).fill(Color.black.opacity(editor.canSave ? 1 : 0.4)))
            .contentShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
            .accessibilityLabel(Words.saveOptions)
    }
    /// The chevron button's width. Wide enough to hit without aiming.
    static let moreWidth: CGFloat = 56
    /// For a check that measures the drawn row.
    static var rowHeightForChecks: CGFloat { rowHeight }

    /// Only while the note shows a styled picture. Puts the picture as it was saved back, and the editor stays open. An icon with a tooltip
    /// and a spoken name, so it draws no word and the editor stays within its 24 (PRD 5.24).
    private var originalButton: some View {
        Button { state.useOriginalPicture() } label: {
            Image(systemName: "arrow.uturn.backward").font(.system(size: 13, weight: .medium)).frame(width: Self.moreWidth, height: Self.rowHeight)
                .background(RoundedRectangle(cornerRadius: Self.corner, style: .continuous).fill(Color.primary.opacity(0.07)))
                .contentShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
        }
        .buttonStyle(.hoverDim).disabled(editor.phase == .saving)
        .help(Words.Library.useOriginal).accessibilityLabel(Words.Library.useOriginal)
    }
}

/// Lightens its view while the pointer is over it, and a little more while the mouse is down on it. For a solid button that a `ButtonStyle`
/// cannot reach, such as a `Menu` (the same look as `HoverDimButtonStyle`: 0.82 over it, 0.65 pressed).
struct LiftOnHover: ViewModifier {
    var enabled = true
    @StateObject private var over = LibraryLocal(false)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(enabled && over.value ? LiftOnHover.hoverOpacity : 1)
            .onHover { over.value = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: over.value)
    }
    /// The same strength as the Save button beside it.
    static let hoverOpacity = 0.82
}

/// A slider in the reference's shape: the name on a soft track at the left, a thin handle, the number at the right. Drag anywhere on the
/// row, or use the arrow keys when it has the keyboard. The value is 0 to 100.
struct PictureSlider: View {
    let name: String
    @Binding var value: Double
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, x = CGFloat(value / 100) * w
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06))
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(focused ? 0.10 : 0.07)).frame(width: max(0, x))
                HStack {
                    Text(name).font(.system(size: 13)).foregroundStyle(.primary)
                    Spacer()
                    Text("\(Int(value.rounded()))").font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
                }.padding(.horizontal, 12)
                Capsule().fill(Color.primary).frame(width: 2, height: 20).offset(x: min(max(x - 1, 0), w - 2))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in value = min(max(Double(v.location.x / max(w, 1)) * 100, 0), 100).rounded() })
        }
        .frame(height: 30)
        .focusable().focused($focused).focusEffectDisabled()
        .onKeyPress(.leftArrow) { value = max(0, value - 1); return .handled }
        .onKeyPress(.rightArrow) { value = min(100, value + 1); return .handled }
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue("\(Int(value.rounded()))")
        .accessibilityAdjustableAction { d in
            switch d { case .increment: value = min(100, value + 5); case .decrement: value = max(0, value - 5); @unknown default: break }
        }
    }
}

/// The swatches: the presets, then one tile that opens the system colour panel, then one that adds a picture, then the pictures already
/// added. Four to a row, like the reference. An added picture shows a small cross when the pointer is over it and has a right-click menu with
/// Remove, so the pictures can be tidied without a settings page.
struct BackgroundGrid: View {
    let state: LibraryState
    let editor: PictureEditorState
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(PictureBackground.Preset.allCases, id: \.self) { p in
                let on = editor.style.background == .preset(p)
                Button { editor.style.background = .preset(p) } label: {
                    SwatchTile(on: on) {
                        if let cg = SwatchCache.image(p) { Image(decorative: cg, scale: 2).resizable().aspectRatio(contentMode: .fill) } else { Color.gray }
                    }
                }
                .buttonStyle(.plain).help(p.title).accessibilityLabel(p.title).accessibilityAddTraits(on ? .isSelected : [])
            }
            CustomColorTile(editor: editor)
            if editor.canAddBackground { AddBackgroundTile(state: state) }
            ForEach(editor.added, id: \.self) { name in AddedBackgroundTile(editor: editor, name: name) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.045)))
    }
}

/// The preset swatches are drawn once. They depend on nothing the person changes, and the grid's body runs on every slider tick, so
/// drawing them there repeated the same eleven pictures many times a second.
@MainActor enum SwatchCache {
    private static var made: [PictureBackground.Preset: CGImage] = [:]
    static func image(_ p: PictureBackground.Preset) -> CGImage? {
        if let c = made[p] { return c }
        guard let cg = PictureRenderer.swatch(p.backdrop, width: 120, height: 80) else { return nil }
        made[p] = cg
        return cg
    }
}

/// A picture the person added. Click to use it. The pointer over it shows a small cross, and the right-click menu has Remove. Both go to the
/// Trash, never past it. Gone files are not listed, so a tile never shows an empty box.
private struct AddedBackgroundTile: View {
    let editor: PictureEditorState
    let name: String
    @StateObject private var over = LibraryLocal(false)
    @StateObject private var picture = LibraryLocal<CGImage?>(nil)
    private var on: Bool { editor.style.background == .image(name) }

    var body: some View {
        Button { editor.style.background = .image(name) } label: {
            SwatchTile(on: on) {
                if let cg = picture.value { Image(decorative: cg, scale: 2).resizable().aspectRatio(contentMode: .fill) } else { Color.primary.opacity(0.08) }
            }
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if over.value {
                Button { editor.removeBackground(name) } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 16, height: 16).background(Circle().fill(Color.black.opacity(0.62)))
                        .padding(5).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(Words.Library.removeBackground).accessibilityLabel(Words.Library.removeBackground)
                .transition(.opacity)
            }
        }
        .onHover { over.value = $0 }
        .contextMenu { Button(Words.Library.removeBackground, role: .destructive) { editor.removeBackground(name) } }
        .help(Words.Library.yourBackground).accessibilityLabel(Words.Library.yourBackground).accessibilityAddTraits(on ? .isSelected : [])
        .task(id: name) {
            guard let u = editor.backgroundURL(name) else { picture.value = nil; return }
            picture.value = await Task.detached(priority: .utility) { LibraryThumbnailCache.decode(u, maxPixel: BackgroundLibrary.tilePixels) }.value
        }
    }
}

/// The tile that adds a picture: a dashed box with a plus, like the grid's own New project tile. It opens the system's file panel.
private struct AddBackgroundTile: View {
    let state: LibraryState
    var body: some View {
        Button { Task { await state.addBackgroundFromFile() } } label: {
            SwatchTile(on: false) {
                ZStack {
                    Color.primary.opacity(0.04)
                    Image(systemName: "plus").font(.system(size: 14, weight: .regular)).foregroundStyle(.secondary)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), style: StrokeStyle(lineWidth: 1, dash: [4, 3])).padding(2).allowsHitTesting(false))
        }
        .buttonStyle(.plain).help(Words.Library.addBackground).accessibilityLabel(Words.Library.addBackground)
    }
}

/// One tile: the picture of the backdrop, a hairline, and a ring when it is the chosen one.
private struct SwatchTile<Content: View>: View {
    let on: Bool
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity).aspectRatio(1.5, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
            .padding(2)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary, lineWidth: on ? 2 : 0))
            .contentShape(Rectangle())
    }
}

/// The last tile. At rest it is a pale tile with a colour wheel dot, like the reference. After a colour is chosen it is that colour.
/// A click opens the system colour panel (`PictureEditorState.chooseColor`), which writes the colour as it is moved.
private struct CustomColorTile: View {
    let editor: PictureEditorState
    private var chosen: Color? {
        if case .color(let c) = editor.style.background { return Color(.sRGB, red: c.r, green: c.g, blue: c.b) }
        return nil
    }

    var body: some View {
        Button { editor.chooseColor() } label: {
            SwatchTile(on: chosen != nil) {
                ZStack(alignment: .bottomTrailing) {
                    (chosen ?? Color.primary.opacity(0.07))
                    Circle().fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5)).frame(width: 14, height: 14).padding(6)
                }
            }
        }
        .buttonStyle(.plain).help(Words.Library.customColor).accessibilityLabel(Words.Library.customColor).accessibilityAddTraits(chosen != nil ? .isSelected : [])
    }
}
