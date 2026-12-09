import SwiftUI
import AnnoteCore

/// One item, filling the content area (the owner's reference): the picture large on the left with a strip of the project's other items
/// under it, the title, note, properties and actions on the right. Back is an icon at the top left. It closes the page and returns to
/// the timeline where it was. Esc is also wired to Back (`onExitCommand`). UNVERIFIED: whether it fires here depends on which view has focus.
/// The right column is the same view the side pane used, so the note, rename, Copy, star, move and delete all behave as before.
/// UNVERIFIED: a person has not driven this page. Layout was checked in an offscreen render only.
struct LibraryItemPage: View {
    let state: LibraryState
    let item: Item
    private var model: AppModel { state.model }
    private var imageURL: URL? { model.vault.imageURL(item).flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } }
    private var hasPicture: Bool { item.image != nil || item.kind == .frame }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Button { state.closeItem() } label: { Image(systemName: "chevron.left").frame(width: 22, height: 18) }
                        .buttonStyle(.bordered).help(Words.Library.back).accessibilityLabel(Words.Library.back)
                    Spacer()
                }
                .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 10)
                preview.padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity)
                LibraryCarousel(state: state, item: item)
            }
            Divider()
            LibraryItemDetailBody(state: state, item: item, fullPage: true).id(item.id).frame(width: 380)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onExitCommand { state.closeItem() }
    }

    /// A picture fills the space, fitted. Other kinds draw their card large, so a quote or a list of files has a face too.
    @ViewBuilder private var preview: some View {
        if hasPicture {
            if let url = imageURL {
                LibraryItemImage(url: url, maxPixel: 1800, contentMode: .fit, backdrop: false)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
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
