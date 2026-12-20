import SwiftUI
import AnnoteCore

/// The detail of one item (PRD 5.8): the full note, its properties, the image, the exact comment Copy will give, and the actions.
/// Same templates as everywhere else: the comment is `model.comment`, so the preview, the clipboard and the panel always agree.
struct LibraryItemDetail: View {
    let state: LibraryState
    private var model: AppModel { state.model }

    var body: some View {
        // One pane, one thing at a time (PRD 5.12). Selecting an item shows its detail. The Ask button brings the conversation back.
        Group {
            if state.pane == .ask { LibraryAskPane(state: state) }
            else if let item = state.selectedItem { LibraryItemDetailBody(state: state, item: item).id(item.id) }
            else { Text(Words.Library.selectAnItem).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// The item's note (as its title), source, the "Copy as prompt for agents" accordion and actions. In the side pane it also draws the picture.
/// On the full page (`fullPage`) the picture is the page's own, so it is left out here, the title is larger and the project is always listed.
struct LibraryItemDetailBody: View {
    let state: LibraryState
    let item: Item
    var fullPage = false
    @StateObject private var copied = LibraryLocal(false)
    private var model: AppModel { state.model }
    private var imageURL: URL? { model.vault.shownImageURL(item).flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } }
    private var wantsImage: Bool { item.image != nil || item.kind == .frame }

    var body: some View {
        // The picture editor takes the whole column while it is open (PRD 5.24). Everything else is the quiet view.
        if fullPage, let editor = state.editor, editor.itemID == item.id {
            PictureEditorPanel(state: state, editor: editor)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: fullPage ? 28 : 16) {
                    if wantsImage && !fullPage { image }
                    LibraryNoteTitle(state: state, item: item, fullPage: fullPage)
                    properties
                    promptSection
                    actions
                }.padding(fullPage ? EdgeInsets(top: 56, leading: 32, bottom: 28, trailing: 32) : EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The detail's actions are icons with a tooltip and a spoken name and no drawn word, the same rule as the card's hover strip (PRD 5.16).
    /// Bare glyphs, no button chrome (the owner's reference): a quiet grey with the same hover fill as every other control.
    private func iconLabel(_ symbol: String) -> some View { Image(systemName: symbol).font(.system(size: 15)).frame(width: 30, height: 28).foregroundStyle(.secondary) }
    private func iconButton(_ symbol: String, _ name: String, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) { iconLabel(symbol) }.buttonStyle(.hoverFill(radius: 6)).help(name).accessibilityLabel(name)
    }

    private var image: some View {
        Group {
            if let url = imageURL { LibraryItemImage(url: url, maxPixel: 960, contentMode: .fit).frame(maxWidth: .infinity) }
            else { Text(Words.Library.noImage).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 90).background(.quaternary) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        .modifier(ItemImageCopyMenu(state: state, item: item))
    }

    /// The source, read only: where the item came from. The note above is the only thing here that can be typed into.
    /// Not private, so a check can read what is drawn without parsing pixels.
    var rows: [(String, String)] {
        let p = item.props
        func r(_ l: String, _ v: String?) -> [(String, String)] { v.flatMap { $0.isEmpty ? nil : $0 }.map { [(l, $0)] } ?? [] }
        // The facts first, in the same two columns as the source: when it was saved, then the number and kind (owner, 2026-12-12: minimal).
        var out: [(String, String)] = [
            (Words.Library.rowDate, LibraryGrouping(now: model.now()).captureStamp(item.created)),
            (Words.Library.rowItem, "#\(item.id) \(item.kind.rawValue)"),
        ]
        switch item.kind {
        case .frame: out += r(Words.Library.propFile, p.file) + r(Words.Library.propLink, p.link)
        case .text: out += r(Words.Library.propSite, p.site) + r(Words.Library.propQuote, p.quote)
        case .build: out += r(Words.Library.propRepo, p.repo) + r(Words.Library.propBranch, p.branch) + r(Words.Library.propChanged, p.files?.joined(separator: "\n"))
        // App and Size are not drawn (owner, 2026-12-15): the window says which app, and the picture shows its own size. Copy still has both.
        case .image: out += r(Words.Library.propWindow, p.window) + r(Words.Library.propFile, p.dropped)
        case .note: break
        }
        if state.projectID == nil || fullPage { out.insert((Words.Library.propProject, model.name(of: item.project)), at: 2) }
        // The name read from the picture is a fact about it, not the person's words, so it sits with the facts and not in the heading.
        if let name = state.namer.name(for: item) { out.insert((Words.Library.pictureShows, name), at: min(2, out.count)) }
        return out
    }

    /// The facts are reference, not content (owner, 2026-12-15: they "can be smaller" and must not compete with the note). The label and the
    /// value are the same size, 13 pt on the page and 12 pt in the side pane, in regular weight, so the note above them (17 pt, semibold)
    /// is the one loud thing. The label is a step quieter than the value. A long window title wraps to three lines and is cut in the middle.
    static func factSize(fullPage: Bool) -> CGFloat { fullPage ? 13 : 12 }

    @ViewBuilder private var properties: some View {
        if !rows.isEmpty {
            let size = Self.factSize(fullPage: fullPage)
            VStack(alignment: .leading, spacing: fullPage ? 10 : 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(row.0).font(.system(size: size)).foregroundStyle(.tertiary).frame(width: 64, alignment: .leading)
                        Text(row.1).font(.system(size: size)).textSelection(.enabled)
                            .lineLimit(row.0 == Words.Library.propLink ? 1 : (row.0 == Words.Library.propWindow ? 3 : 6)).truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    /// "Copy as prompt for agents" (owner, 2026-12-12), closed until opened. The text is exactly what Copy writes (`model.comment`). The Copy
    /// icon sits in the header, so Copy stays one click while it is closed. Hand built, not a DisclosureGroup, so the Copy button inside the
    /// label cannot be taken by the group's own toggle (UNVERIFIED which one a DisclosureGroup would give the click to).
    private var promptSection: some View {
        let open = state.promptOpen
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button { state.promptOpen.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 10)
                        Text(Words.Library.copyAsPrompt).font(.system(size: 13)).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(open ? Words.Library.expanded : Words.Library.collapsed)
                Spacer()
                copyButton
            }
            if open {
                Text(model.comment(item)).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10).background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.quaternary))
            }
        }
    }

    private func flashCopied() {
        copied.value = true
        Task { @MainActor in try? await Task.sleep(nanoseconds: 2_000_000_000); copied.value = false }
    }

    /// Copy the prompt text. The picture is copied from its right-click menu (owner, 2026-12-12), not from here.
    /// The icon turns into a check for two seconds after a copy, so "Copied" is still shown, as a symbol, and spoken.
    private var copyButton: some View {
        iconButton(copied.value ? "checkmark" : "doc.on.doc", copied.value ? Words.copied : Words.copy) { model.copy(item); flashCopied() }
    }

    /// Move to another project (PRD 5.2). An icon with a tooltip and a spoken name. Off when there is no other project.
    private var moveMenu: some View {
        let others = model.projects.filter { $0.id != item.project }
        return Menu {
            ForEach(others) { p in Button(p.name) { state.moveItem(item.id, to: p.id) } }
        } label: { iconLabel("arrow.right.square") }
        .menuIndicator(.hidden).menuStyle(.button).buttonStyle(.hoverFill(radius: 6)).fixedSize().disabled(others.isEmpty)
        .help(Words.Library.moveTo).accessibilityLabel(Words.Library.moveTo)
    }

    /// Star, edit picture, move and delete, as bare icons in one row (owner, 2026-12-12). The pencil is only on a Frame or Image with a picture:
    /// it opens the editor (PRD 5.24), it never edits the note, which is changed by clicking it. No theme control (themes are worked out).
    private var actions: some View {
        HStack(spacing: 4) {
            // Ask about this (owner, 2026-12-18: "in the details of the note itself"). First, because it is the one that opens a conversation.
            iconButton("sparkles", Words.Library.askAbout(1)) { state.askAbout([item.id]) }
            let star = item.starred ? Words.Library.unstar : Words.Library.star
            Button { state.toggleStar(item.id) } label: { iconLabel(item.starred ? "star.fill" : "star").foregroundStyle(item.starred ? Color.yellow : Color.secondary) }
                .buttonStyle(.hoverFill(radius: 6)).help(star).accessibilityLabel(star)
            if fullPage && state.canEditPicture(item) { iconButton("pencil", Words.Library.editPicture) { state.beginEditing(item.id) } }
            iconButton("folder", Words.Library.showInFinder) { state.showInFinder(item) }
            moveMenu
            iconButton("trash", Words.Library.delete, role: .destructive) { state.deleteItem(item.id) }
        }
        .padding(.leading, -6)
    }
}

/// Right-click a picture to copy it (owner, 2026-12-12). Copy image, and Copy image and note when there is a note. Both go through
/// `AppModel.copyImage`, which puts the full size PNG file on the pasteboard, never the downsampled picture drawn here (that is at most
/// 1800 px and would be written as TIFF only). With no picture on disk there is no menu. A context menu has no control to flash, so the
/// picture shows "Copied" for two seconds.
struct ItemImageCopyMenu: ViewModifier {
    let state: LibraryState
    let item: Item
    @StateObject private var copied = LibraryLocal(false)

    func body(content: Content) -> some View {
        let model = state.model
        if (item.kind == .frame || item.kind == .image), model.hasImageFile(item) {
            content
                .contextMenu {
                    Button(Words.Library.askAbout(1)) { state.askAbout([item.id]) }
                    Button(Words.Library.addToChat) { state.addToChat([item.id]) }
                    Divider()
                    Button(Words.Library.copyImage) { copy(withNote: false) }
                    if item.hasNote { Button(Words.Library.copyImageAndNote) { copy(withNote: true) } }
                }
                .overlay(alignment: .bottom) {
                    if copied.value {
                        Text(Words.copied).font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.regularMaterial, in: Capsule()).padding(10).allowsHitTesting(false)
                    }
                }
        } else {
            content
        }
    }

    private func copy(withNote: Bool) {
        guard state.model.copyImage(item, withNote: withNote, announce: false) else { return }
        copied.value = true
        Task { @MainActor in try? await Task.sleep(nanoseconds: 2_000_000_000); copied.value = false }
    }
}
