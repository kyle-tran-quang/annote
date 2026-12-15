import SwiftUI
import AppKit
import AnnoteCore

// Small shared pieces of the Library window. Native window: it follows the macOS theme, so colours are system colours.

/// A square tile with the project's first letter. The colour comes from the name, so it never changes.
/// With a `cover` (the project's thumbnail, from `AppModel.thumbnailURL(of:)`) the picture fills the same square instead of the letter.
struct LibraryProjectTile: View {
    let name: String
    var size: CGFloat = 26
    var cover: URL? = nil
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
        Group {
            if let cover {
                // Decoded at twice the tile's size so it stays sharp on a 2x display. The one bucket is shared by every tile of this size.
                LibraryItemImage(url: cover, maxPixel: Int(size * 4))
                    .frame(width: size, height: size).clipShape(shape)
                    .overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
            } else {
                shape.fill(Self.color(name))
                    .frame(width: size, height: size)
                    .overlay(Text(String(name.first.map { Character($0.uppercased()) } ?? "?")).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(.white))
            }
        }
        .accessibilityHidden(true)
    }
    static func color(_ name: String) -> Color {
        let h = name.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 360 }
        return Color(hue: Double(h) / 360, saturation: 0.45, brightness: 0.55)
    }
}

/// View-local state. `@State` is a macro in this SDK and its plugin ships only with Xcode.app, which is not selected here,
/// so the Library keeps small local values in an ObservableObject held by `@StateObject`.
@MainActor final class LibraryLocal<Value>: ObservableObject {
    @Published var value: Value
    init(_ v: Value) { value = v }
}

/// An item's image, decoded small. The grid never loads a full size image.
struct LibraryItemImage: View {
    let url: URL?
    let maxPixel: Int
    var contentMode: ContentMode = .fill
    /// The grey behind a picture while it loads and around a picture that does not fill its box. The item page turns it off.
    var backdrop = true
    @StateObject private var loaded = LibraryLocal<(url: URL, image: NSImage)?>(nil)
    private struct Key: Hashable { var url: URL?; var px: Int }

    var body: some View {
        let cached = url.flatMap { LibraryThumbnailCache.shared.cached($0, maxPixel: maxPixel) }
        let shown = (loaded.value?.url == url ? loaded.value?.image : nil) ?? cached
        ZStack {
            if backdrop { Rectangle().fill(.quaternary) }
            if let shown { Image(nsImage: shown).resizable().aspectRatio(contentMode: contentMode) }
        }
        .task(id: Key(url: url, px: maxPixel)) {
            guard let url else { loaded.value = nil; return }
            if let hit = LibraryThumbnailCache.shared.cached(url, maxPixel: maxPixel) {
                loaded.value = (url, hit)
                return
            }
            if let img = await LibraryThumbnailCache.shared.image(url, maxPixel: maxPixel) {
                loaded.value = (url, img)
            } else {
                loaded.value = nil
            }
        }
    }
}

/// One item drawn from its kind: image for Frame and Image, the quote for Text, changed files for Build, the note for Note.
/// 16:10 at every size. Text is sized from the card's width, so the same card works at all four stops.
struct LibraryItemCard: View {
    let item: Item
    let vault: Vault
    let maxPixel: Int

    var body: some View {
        Color.clear.aspectRatio(1.6, contentMode: .fit)
            .overlay { GeometryReader { g in content(width: g.size.width).frame(width: g.size.width, height: g.size.height, alignment: .topLeading).clipped() } }
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }

    private func font(_ w: CGFloat, _ cq: CGFloat, weight: Font.Weight = .regular, mono: Bool = false) -> Font {
        .system(size: min(max(w * cq / 100, 3), 15), weight: weight, design: mono ? .monospaced : .default)
    }

    @ViewBuilder private func content(width w: CGFloat) -> some View {
        switch item.kind {
        case .frame, .image:
            LibraryItemImage(url: vault.shownImageURL(item), maxPixel: maxPixel)
        case .text:
            let q = item.props.quote ?? item.title
            Text(q).font(font(w, 6.4)).foregroundStyle(.primary).lineSpacing(w * 0.01)
                .padding(EdgeInsets(top: w * 0.08, leading: w * 0.11, bottom: w * 0.08, trailing: w * 0.06))
                .overlay(alignment: .leading) { Rectangle().fill(.secondary.opacity(0.6)).frame(width: max(1, w * 0.01)).padding(.vertical, w * 0.08).padding(.leading, w * 0.06) }
        case .build:
            VStack(alignment: .leading, spacing: w * 0.012) {
                ForEach(Array((item.props.files ?? [item.title]).prefix(8).enumerated()), id: \.offset) { _, f in Text(f).lineLimit(1).truncationMode(.middle) }
            }
            .font(font(w, 5.4, mono: true)).foregroundStyle(.secondary).padding(w * 0.07)
        case .note:
            Text(item.hasNote ? item.note : item.title).font(font(w, 7.2, weight: .semibold)).foregroundStyle(.primary).padding(w * 0.07)
        }
    }
}

/// Link style button used for Close, Add app and Remove.
struct LibraryLinkButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View { Button(title, action: action).buttonStyle(.hoverLink) }
}
