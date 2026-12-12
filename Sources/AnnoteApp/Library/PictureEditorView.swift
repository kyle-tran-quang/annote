import SwiftUI
import AppKit
import AnnoteCore

/// The picture editor's right column (PRD 5.24): Background, Picture and Size, then Reset to default and one black Save button. The look
/// is the owner's reference, in native controls. The words are the reference's own, plus "Edit" as the title. UNVERIFIED in a real window:
/// slider drag feel, the colour panel, and how the swatches sit on the system's own dark and light.
struct PictureEditorPanel: View {
    let state: LibraryState
    let editor: PictureEditorState
    private var isCustom: Bool { editor.style.size == .custom }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(Words.Library.editTitle).font(.system(size: 20, weight: .semibold))
                    section(Words.Library.background) { BackgroundGrid(editor: editor) }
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
            saveButton
            if editor.phase == .failed { Text(Words.Library.pictureSaveFailed).font(.system(size: 12)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 18)
    }

    private var saveButton: some View {
        Button { Task { await editor.save() } } label: {
            Text(editor.isSaved ? Words.Library.savedToDownloads : Words.Library.saveToDownloads)
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(editor.canSave ? 1 : 0.4)))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.hoverDim).disabled(!editor.canSave)
        .keyboardShortcut(.return, modifiers: .command)
    }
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

/// The swatches: the presets, then one tile that opens the system colour panel. Four to a row, like the reference.
struct BackgroundGrid: View {
    let editor: PictureEditorState
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(PictureBackground.Preset.allCases, id: \.self) { p in
                let on = editor.style.background == .preset(p)
                Button { editor.style.background = .preset(p) } label: {
                    SwatchTile(on: on) {
                        if let cg = PictureRenderer.swatch(p.backdrop, width: 120, height: 80) { Image(decorative: cg, scale: 2).resizable().aspectRatio(contentMode: .fill) } else { Color.gray }
                    }
                }
                .buttonStyle(.plain).help(p.title).accessibilityLabel(p.title).accessibilityAddTraits(on ? .isSelected : [])
            }
            CustomColorTile(editor: editor)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.045)))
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
