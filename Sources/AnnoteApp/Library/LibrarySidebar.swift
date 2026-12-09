import SwiftUI
import AnnoteCore

/// All projects, the projects with a square initial tile, then Hand off and Settings at the bottom (PRD 5.8, 5.11).
/// Settings is a row like the others and shows its page in the content area. Hand off is a button because it opens a sheet.
/// Choosing a project here does not make it active (PRD 5.6). "New project" at the bottom of the list turns into a name field in
/// place (owner, 2026-12-09). The Add button at the bottom right of All projects makes a project too. Both call
/// `LibraryState.createProject`, so a project made in either place is made active and shown the same way.
/// The sidebar folds away with the toggle at the top (LibraryView), and the system draws that.
struct LibrarySidebar: View {
    let state: LibraryState
    private var model: AppModel { state.model }
    @StateObject private var naming = LibraryLocal(false)
    @StateObject private var name = LibraryLocal("")
    @FocusState private var nameFocused: Bool

    /// A real type for what is selected, so "All projects" can never be mistaken for a project whose folder is called "all-projects".
    private enum Pick: Hashable { case all, project(String), settings }

    private var selection: Binding<Pick?> {
        Binding(get: { state.page == .settings ? .settings : (model.libraryProject.map(Pick.project) ?? .all) },
                set: { new in
                    switch new {
                    case .all?: state.select(project: nil)
                    case .project(let id)?: state.select(project: id)
                    case .settings?: state.showSettings()
                    case nil: break
                    }
                })
    }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: selection) {
                row(.all, symbol: "square.grid.2x2", title: Words.Library.allProjects)
                Section {
                    ForEach(model.projects) { p in
                        // The same thumbnail the grid and the project page show: the one the user chose, else the newest picture, else the letter.
                        SidebarRow(icon: { LibraryProjectTile(name: p.name, size: SidebarMetrics.icon, cover: model.thumbnailURL(of: p.id)) }, title: { Text(p.name) })
                            .hoverFill(radius: SidebarMetrics.hoverRadius, outsetX: SidebarMetrics.hoverOutset, off: current == .project(p.id))
                            .tag(Pick.project(p.id))
                            .projectMenu(p.id, state: state)
                            .takesItems(for: p.id, state: state)
                    }
                } header: {
                    // Same size and weight as the rows. Only the colour tells it apart, so the sidebar has one kind of type.
                    // Room under it, so the first project's selection pill never touches it (owner, 2026-12-09), and a little above it.
                    Text(Words.Library.projectsHeading).font(SidebarMetrics.font).foregroundStyle(.secondary).selectionDisabled()
                        .padding(.top, SidebarMetrics.headerTop).padding(.bottom, SidebarMetrics.headerBottom)
                }
                // Actions, not places, so they take no selection. They sit in this list so the system gives them the same insets as the rows above.
                Section {
                    newProjectRow
                }
            }
            .listStyle(.sidebar)

            Divider()
            // A row of its own, below the projects, so it reads as part of the window and not as one more project.
            List(selection: selection) {
                row(.settings, symbol: "gearshape", title: Words.menuSettings)
            }
            .listStyle(.sidebar).scrollDisabled(true).frame(height: 52)
        }
        // In the sidebar's own part of the toolbar (seen over the sidebar column in an offscreen render, not in the live window).
        .toolbar { ToolbarItem(placement: .automatic) { SidebarToggleButton(state: state) } }
    }

    private var current: Pick { selection.wrappedValue ?? .all }

    /// A place you can go to. The system draws the chosen row. The hover fill is for the others.
    private func row(_ pick: Pick, symbol: String, title: String) -> some View {
        SidebarRow(symbol: symbol, title: title)
            .hoverFill(radius: SidebarMetrics.hoverRadius, outsetX: SidebarMetrics.hoverOutset, off: current == pick)
            .tag(pick)
    }

    /// A button, then a one-line name field in the same place. Return makes the project (an empty name does nothing and keeps the field).
    /// Esc closes it, and so does clicking away from an empty field. Works from Settings too: making a project leaves that page.
    @ViewBuilder private var newProjectRow: some View {
        if naming.value {
            SidebarRow(symbol: "plus", title: {
                TextField(Words.Library.newProject, text: $name.value)
                    .textFieldStyle(.plain)
                    .focused($nameFocused)
                    .onSubmit { if state.createProject(trimmedName) { closeNameField() } }
                    .onExitCommand { closeNameField() }
                    .onAppear { nameFocused = true }
                    .onChange(of: nameFocused) { _, now in if !now && trimmedName.isEmpty { closeNameField() } }
            })
            .selectionDisabled()
        } else {
            actionRow(Words.Library.newProject, "plus", enabled: true) { name.value = ""; naming.value = true }
        }
    }

    private var trimmedName: String { name.value.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func closeNameField() { naming.value = false; name.value = "" }

    private func actionRow(_ title: String, _ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { SidebarRow(symbol: symbol, title: title) }
            .buttonStyle(.hoverFill(radius: SidebarMetrics.hoverRadius, outsetX: SidebarMetrics.hoverOutset))
            .disabled(!enabled).opacity(enabled ? 1 : 0.45)
            .selectionDisabled()
    }
}

/// The button that folds the sidebar away and brings it back. It is in the sidebar's own toolbar. An offscreen render showed it beside the
/// window buttons with the sidebar open, and still there with the sidebar folded, so the content's toolbar does not carry a second one.
struct SidebarToggleButton: View {
    let state: LibraryState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            let next = !state.sidebarVisible
            if reduceMotion { state.setSidebar(next) } else { withAnimation(SidebarMetrics.slide) { state.setSidebar(next) } }
        } label: { Image(systemName: "sidebar.leading") }
        .help(Words.Library.sidebar).accessibilityLabel(Words.Library.sidebar)
    }
}

/// The one size for everything in the sidebar: one font, one icon slot, one gap, one row height.
enum SidebarMetrics {
    static let font = Font.system(size: 14)
    static let icon: CGFloat = 20
    static let gap: CGFloat = 10
    static let rowHeight: CGFloat = 28
    /// Space above and below the "Projects" heading. The system draws the selection pill flush under a header, so the room is ours.
    static let headerTop: CGFloat = 6
    static let headerBottom: CGFloat = 8
    /// How the sidebar folds and opens. Ease in and out with no bounce, so it settles without overshooting the content next to it.
    static let slide = Animation.easeInOut(duration: 0.28)
    static let hoverRadius: CGFloat = 8
    /// How far a hover fill reaches past the row's content, to the edge of the system's own selection pill.
    static let hoverOutset: CGFloat = 8
}

/// One sidebar row: an icon in a fixed square, then the title in the sidebar font. A symbol, a project tile and a text field all
/// sit in the same slot, so every title starts at the same x.
struct SidebarRow<Icon: View, Title: View>: View {
    let icon: Icon
    let title: Title

    init(@ViewBuilder icon: () -> Icon, @ViewBuilder title: () -> Title) { self.icon = icon(); self.title = title() }

    var body: some View {
        HStack(spacing: SidebarMetrics.gap) {
            icon.font(SidebarMetrics.font).frame(width: SidebarMetrics.icon, height: SidebarMetrics.icon)
            title.font(SidebarMetrics.font).lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(minHeight: SidebarMetrics.rowHeight)
        .contentShape(Rectangle())
    }
}

extension SidebarRow where Icon == Image, Title == Text {
    init(symbol: String, title: String) {
        self.init(icon: { Image(systemName: symbol) }, title: { Text(title) })
    }
}

extension SidebarRow where Icon == Image {
    init(symbol: String, @ViewBuilder title: () -> Title) {
        self.init(icon: { Image(systemName: symbol) }, title: title)
    }
}
