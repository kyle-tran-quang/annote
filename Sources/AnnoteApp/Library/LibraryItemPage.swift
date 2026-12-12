import SwiftUI
import AnnoteCore

/// One item, filling the content area (the owner's reference): the picture large on the left with a strip of the project's other items
/// under it, the title, note, properties and actions on the right. Back is an icon at the top left. It closes the page and returns to
/// the timeline where it was. Esc is also wired to Back (`onExitCommand`). UNVERIFIED: whether it fires here depends on which view has focus.
/// The right column is the same view the side pane used, so the note, rename, Copy, star, move and delete all behave as before.
/// Left and Right move to the next and previous item in the strip (owner, 2026-12-12). They are caught by a local key monitor in
/// `LibraryWindowController` while this page is up, not by SwiftUI's `onKeyPress`: nothing here can show that a SwiftUI view under a
/// split view gets the key, and the monitor does not depend on focus. It lets every key through while a text field has the keyboard.
/// UNVERIFIED: a person has not driven this page. Layout was checked in an offscreen render only.
struct LibraryItemPage: View {
    let state: LibraryState
    let item: Item
    private var model: AppModel { state.model }
    private var imageURL: URL? { model.vault.imageURL(item).flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } }
    private var hasPicture: Bool { item.image != nil || item.kind == .frame }

    private var editor: PictureEditorState? { state.editor.flatMap { $0.itemID == item.id ? $0 : nil } }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    if let editor {
                        // Editing: the page is the picture, and the close icon at the right is the way out (the owner's reference).
                        Spacer()
                        Button { state.endEditing() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).frame(width: 28, height: 28) }
                            .buttonStyle(.hoverLink).help(Words.close).accessibilityLabel(Words.close).disabled(editor.phase == .saving)
                    } else {
                        Button { state.closeItem() } label: { Image(systemName: "chevron.left").frame(width: 22, height: 18) }
                            .buttonStyle(.bordered).help(Words.Library.back).accessibilityLabel(Words.Library.back)
                        Spacer()
                    }
                }
                .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 10)
                if let editor { EditedPreview(editor: editor).padding(.horizontal, 24).padding(.bottom, 24) }
                else {
                    preview.padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity)
                    LibraryCarousel(state: state, item: item)
                }
            }
            Divider()
            LibraryItemDetailBody(state: state, item: item, fullPage: true).id(item.id).frame(width: 380)
        }
        .background(Color(nsColor: .textBackgroundColor))
        // Esc closes the editor first, then the page.
        .onExitCommand { if state.editor != nil { state.endEditing() } else { state.closeItem() } }
    }

    /// A picture fills the space, fitted. Other kinds draw their card large, so a quote or a list of files has a face too.
    @ViewBuilder private var preview: some View {
        if hasPicture {
            if let url = imageURL {
                LibraryItemImage(url: url, maxPixel: 1800, contentMode: .fit, backdrop: false)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                    .modifier(ItemImageCopyMenu(state: state, item: item))
            } else {
                Text(Words.Library.noImage).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity).background(.quaternary)
            }
        } else {
            LibraryItemCard(item: item, vault: model.vault, maxPixel: 1200).frame(maxWidth: 720)
        }
    }
}

/// The project's items in timeline order, one row, scrolled so the open one is in the middle. A click opens that item in the same page.
struct LibraryCarousel: View {
    let state: LibraryState
    let item: Item
    private let cell: CGFloat = 120

    var body: some View {
        let all = state.carousel(for: item)
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(all) { it in
                        let current = it.id == item.id
                        Button { state.open(item: it.id) } label: {
                            LibraryItemCard(item: it, vault: state.model.vault, maxPixel: 320).frame(width: cell)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.accentColor, lineWidth: current ? 2.5 : 0))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.hoverRaise(rest: current ? 1 : 0.7)).id(it.id)
                        .accessibilityLabel("#\(it.id) \(it.kind.rawValue), \(LibraryGrouping.title(it))")
                        .accessibilityAddTraits(current ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 12)
            }
            .onAppear { proxy.scrollTo(item.id, anchor: .center) }
            .onChange(of: item.id) { _, now in proxy.scrollTo(now, anchor: .center) }
        }
        .frame(height: cell * 0.625 + 28)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        .accessibilityElement(children: .contain).accessibilityLabel(Words.Library.otherItems)
    }
}

/// The picture on its backdrop, as the saved file will look. It is the editor's own render, fitted to the space, so what is shown here is
/// what Save writes. Until the first render is ready the space stays empty rather than showing the plain picture and then jumping.
struct EditedPreview: View {
    let editor: PictureEditorState

    var body: some View {
        GeometryReader { g in
            ZStack {
                if let image = editor.preview {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .accessibilityLabel(Words.Library.editPicture)
                } else if editor.unreadable {
                    Text(Words.Library.noImage).foregroundStyle(.secondary)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .onAppear { fit(g.size) }
            .onChange(of: g.size) { _, n in fit(n) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func fit(_ size: CGSize) {
        guard size.width > 20, size.height > 20 else { return }
        editor.fitting = size
        editor.render()
    }
}
