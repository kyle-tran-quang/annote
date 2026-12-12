import SwiftUI
import AnnoteCore

/// All projects: a grid of cards with the tile, the name and the item count (PRD 5.8). The first tile makes a project (owner, 2026-12-12),
/// the same size as a card, so the plus is not a button floating in the corner.
struct LibraryProjectGrid: View {
    let state: LibraryState
    private var model: AppModel { state.model }
    /// Shared with the New project tile, so the tile and a card cannot drift apart.
    static let coverAspect: CGFloat = 1.6, coverRadius: CGFloat = 4, nameSize: CGFloat = 17

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 24, alignment: .top)], alignment: .leading, spacing: 30) {
                LibraryNewProjectTile(state: state)
                ForEach(model.projects) { p in
                    let mine = model.items.filter { $0.project == p.id }
                    let count = mine.count
                    // The picture the user chose stands for the project, else the newest one, as in the reference. A project with none shows its tile.
                    let cover = model.thumbnailURL(of: p.id)
                    Button {
                        model.libraryProject = p.id; state.projectChanged()
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Color.clear.aspectRatio(Self.coverAspect, contentMode: .fit)
                                .background(Color(nsColor: .controlBackgroundColor))
                                .overlay {
                                    if let cover { GeometryReader { g in LibraryItemImage(url: cover, maxPixel: 640).frame(width: g.size.width, height: g.size.height).clipped() } }
                                    else { LibraryProjectTile(name: p.name, size: 64) }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: Self.coverRadius, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Self.coverRadius, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                            HStack(alignment: .firstTextBaseline) {
                                Text(p.name).font(.system(size: Self.nameSize, weight: .semibold)).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(Words.Library.itemCount(count)).font(.system(size: 14)).foregroundStyle(.secondary)
                            }
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.hoverFill(radius: 8, outsetX: 8, outsetY: 8))
                    .projectMenu(p.id, state: state)
                    .takesItems(for: p.id, state: state)
                    .accessibilityLabel("\(p.name), \(Words.Library.itemCount(count))")
                }
            }
            .padding(EdgeInsets(top: 28, leading: 40, bottom: 40, trailing: 40))
        }
    }
}

/// The first tile of All projects. A dashed picture box with a plus and "New project" where a card has its name. Clicking it turns the label
/// into a name field in place, as the sidebar's New project row does: Return makes the project, Esc or a click away closes it. The text
/// stays in the layout (hidden) under the field, so the tile does not change height when it opens. It takes no dropped items and has no menu.
struct LibraryNewProjectTile: View {
    let state: LibraryState
    @StateObject private var naming = LibraryLocal(false)
    @StateObject private var text = LibraryLocal("")
    @StateObject private var wasFocused = LibraryLocal(false)
    @FocusState private var focused: Bool

    var body: some View {
        Button { open() } label: { content }
            .buttonStyle(.hoverFill(radius: 8, outsetX: 8, outsetY: 8))
            .accessibilityLabel(Words.Library.newProject)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear.aspectRatio(LibraryProjectGrid.coverAspect, contentMode: .fit)
                .background(Color(nsColor: .controlBackgroundColor))
                .overlay { Image(systemName: "plus").font(.system(size: 28, weight: .regular)).foregroundStyle(.secondary) }
                .clipShape(RoundedRectangle(cornerRadius: LibraryProjectGrid.coverRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: LibraryProjectGrid.coverRadius, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            Text(Words.Library.newProject).font(.system(size: LibraryProjectGrid.nameSize, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
                .opacity(naming.value ? 0 : 1)
                .overlay(alignment: .leading) { if naming.value { field } }
        }.contentShape(Rectangle())
    }

    private var field: some View {
        TextField(Words.Library.newProject, text: $text.value)
            .textFieldStyle(.plain).font(.system(size: LibraryProjectGrid.nameSize, weight: .semibold))
            .focused($focused)
            .onSubmit { make() }
            .onExitCommand { close() }
            .onChange(of: focused) { _, f in
                if f { wasFocused.value = true }
                else if wasFocused.value { wasFocused.value = false; close() }       // a click away closes an empty field and makes nothing
            }
            .onAppear { wasFocused.value = false; focused = true }
    }

    private func open() { guard !naming.value else { return }; text.value = ""; naming.value = true }
    private func close() { naming.value = false; text.value = ""; wasFocused.value = false }
    private func make() {
        // An empty name makes nothing and keeps the field open. `createProject` refuses it too.
        if state.createProject(text.value) { close() }
    }
}
