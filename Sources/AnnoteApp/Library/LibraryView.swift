import SwiftUI
import AnnoteCore

/// The Library window (PRD 5.8). It follows the macOS theme: nothing here forces a colour scheme.
///
/// Layout, from the owner's feedback and the reference: a clean header (the sidebar toggle by the window buttons, search at the right,
/// no title and no zoom bar). The zoom control floats at the bottom left of the content, the Add button at the bottom right,
/// and the Timeline and Themes switch at the bottom centre.
public struct LibraryView: View {
    let state: LibraryState
    private var model: AppModel { state.model }

    public init(state: LibraryState) { self.state = state }

    public var body: some View {
        NavigationSplitView(columnVisibility: Binding(get: { state.sidebarVisible ? .all : .detailOnly },
                                                       set: { state.setSidebar($0 != .detailOnly) })) {
            LibrarySidebar(state: state).navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            ZStack {
                VStack(spacing: 0) {
                    content
                    // One Undo bar at the bottom of the content area, over every page (PRD 5.17).
                    LibraryUndoBar(state: state)
                }
                bottomBar
            }
            // The timeline and the grid sit on the text background. Settings does not: it is the system's grouped form on the system's own
            // background (it was a 560 pt column on a page of another colour, which read as a box).
            .background { if state.page == .library { Color(nsColor: .textBackgroundColor) } }
            // Files over the window: an outline inside the edge shows it will take them. No words and no motion.
            .overlay { if state.dropTargeted && state.canAddImages { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 3).padding(6).allowsHitTesting(false) } }
            // The side pane is for Ask. An item opens as a page that fills the content area (LibraryItemPage).
            .inspector(isPresented: Binding(get: { state.page == .library && state.pane == .ask },
                                            set: { if !$0 { state.selectedID = nil; state.pane = .detail } })) {
                LibraryItemDetail(state: state).inspectorColumnWidth(min: 280, ideal: 340, max: 460)
            }
        }
        .navigationSplitViewStyle(.balanced)
        // Get a model (PRD 5.12). One sheet for the whole window, because both the Ask pane and the Settings page ask for it.
        .sheet(isPresented: Binding(get: { state.model.models.showGetModel }, set: { state.model.models.showGetModel = $0 })) {
            GetModelSheet(hub: state.model.models, close: { state.model.models.showGetModel = false; state.model.models.clearDownload() })
        }
        .onDrop(of: [.fileURL, .image, .png, .tiff], delegate: LibraryDropDelegate(state: state))
        // The system's own toggle does not appear in this window, with or without the SDK stamp. Read from the toolbar items by the shots
        // tool, not guessed: with this button and the line below both removed, the toolbar holds only the search field, and the search
        // field moves from the right edge to the left. So the toggle is explicit and the system one is removed, so there can never be two.
        // The explicit one is `SidebarToggleButton`, in the sidebar's own toolbar (owner, 2026-12-09). It stays by the window buttons when the
        // sidebar is folded (seen in an offscreen render), so the content's toolbar has no second one.
        // On macOS 26 the system draws this button in a glass circle by itself.
        // OWNER DECISION NEEDED: a scratch probe found the system toggle DOES appear when the root view is an NSHostingView set as
        // `window.contentView`, not an NSHostingController set as `contentViewController` (see LibraryWindowController). It would also need
        // one trailing toolbar item to keep search at the right. That swap changes the window setup (minimum size, frame autosave, the
        // check that builds its own window) and needs a person to try it, so it was not made.
        .toolbar(removing: .sidebarToggle)
        .toolbar {
            if state.showsItemPage {
                // Inside an item the cluster is only Back (owner, 2026-12-15). The system draws a toolbar button in glass by itself on
                // macOS 26 and later. While the picture editor is up the toolbar is empty: its close icon at the top right is the way out.
                if state.editor == nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button { state.closeItem() } label: { Image(systemName: "chevron.left") }
                            .help(Words.Library.back).accessibilityLabel(Words.Library.back)
                    }
                }
            } else {
                // PRD 5.17: one Starred toggle, Timeline only, off when the Library opens. Spoken "Starred only", not drawn as words.
                ToolbarItem(placement: .primaryAction) {
                    Toggle(isOn: Binding(get: { state.starredOnly }, set: { state.starredOnly = $0 })) { Image(systemName: state.starredOnly ? "star.fill" : "star") }
                        .toggleStyle(.button).disabled(!state.canFilterStarred)
                        .help(Words.Library.starredOnly).accessibilityLabel(Words.Library.starredOnly)
                }
                // PRD 5.18: opened from a toolbar icon once a project is selected. It does not make the project active.
                ToolbarItem(placement: .primaryAction) {
                    Button { state.page == .project ? state.leaveProjectSettings() : state.showProjectSettings() } label: { Image(systemName: "slider.horizontal.3") }
                        .disabled(!state.canShowProjectSettings && state.page != .project)
                        .help(Words.Library.projectSettings).accessibilityLabel(Words.Library.projectSettings)
                }
                // PRD 5.12: Ask at the trailing edge. It opens the trailing pane.
                ToolbarItem(placement: .primaryAction) {
                    Button { if state.pane == .ask { state.pane = .detail } else { state.openAsk() } } label: { Image(systemName: "sparkles") }
                        .disabled(state.page != .library)
                        .help(Words.Library.ask).accessibilityLabel(Words.Library.ask)
                }
            }
        }
        .searchable(text: Binding(get: { state.query }, set: { state.query = $0 }), placement: .toolbar, prompt: Words.Library.search)
        .frame(minWidth: 900, minHeight: 600)
        .onPasteCommand(of: [.png, .tiff, .fileURL, .image]) { _ in Task { await state.pasteImageFromClipboard() } }
        // Searching from the Settings page goes back to the items, so the search field is never a dead control.
        .onChange(of: state.query) { _, q in if state.page == .settings, !q.isEmpty { state.leaveSettings() } }
    }

    @ViewBuilder private var content: some View {
        if state.page == .settings { SettingsView(state: state.settings) }
        else if state.showsItemPage, let item = state.selectedItem { LibraryItemPage(state: state, item: item) }
        else if state.page == .project { LibraryProjectSettings(state: state) }
        else if state.showsProjectGrid { LibraryProjectGrid(state: state) }
        else if state.scopeItems.isEmpty { empty }
        else if state.mode == .themes && state.projectID != nil { LibraryThemesView(state: state) }
        else if state.mode == .arrange && state.projectID != nil { LibraryArrangeView(state: state) }
        else if state.shownItems.isEmpty { Text(Words.Library.noMatch).font(.system(size: 15)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
        else { LibraryTimeline(state: state) }
    }

    /// A project with nothing saved (PRD 5.8). The picture is a small demo of how it fills up (owner, 2026-12-09), above the one line.
    /// It carries no words, so the "library, empty project" budget does not change.
    private var empty: some View {
        VStack(spacing: 22) {
            EmptyProjectDemo(caps: model.hotkey.caps, style: model.display, screenHasNotch: SettingsLogic.thisScreenHasNotch)
            VStack(spacing: 6) {
                Text(Words.nothingYet).font(.system(size: 17))
                HStack(spacing: 6) {
                    Text(model.hotkey.display).font(.system(size: 12, design: .monospaced)).padding(.horizontal, 5)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(nsColor: .separatorColor)))
                    Text(Words.Library.savesWhatYouSee)
                }.foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: the bottom row

    /// Zoom at the left, the Timeline and Themes switch in the middle, Add at the right. Nothing here takes a click that belongs to the
    /// content behind it: the three pieces are the only hit-testable parts, and the gaps between them let clicks through.
    @ViewBuilder private var bottomBar: some View {
        if state.page == .library && !state.showsItemPage { bottomRow }
    }

    private var bottomRow: some View {
        VStack { Spacer()
            // One glass container, so glass that comes close to other glass can merge with it (macOS 26 and later).
            LibraryGlassGroup(spacing: 24) {
                ZStack(alignment: .bottom) {
                    HStack(alignment: .bottom) {
                        if showsZoom {
                            let onCanvas = state.mode == .themes
                            LibraryZoomControl(stop: onCanvas ? state.themeStop : state.stop, enabled: state.zoomPillEnabled, onCanvas: onCanvas) { onCanvas ? state.setThemeStop($0) : state.setStop($0) }
                        }
                        Spacer(minLength: 0)
                        if let n = state.namer.progress {
                            HStack(spacing: 8) {
                                Text(Words.Library.naming(n.done, of: n.of)).font(.callout).foregroundStyle(.secondary).accessibilityAddTraits(.updatesFrequently)
                                Button(Words.Library.stopNaming) { state.namer.stop() }.buttonStyle(.link).font(.callout)
                            }.padding(.trailing, 8)
                        }
                        if let m = state.importMessage {
                            Text(m).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.trailing).lineLimit(2).frame(maxWidth: 280, alignment: .trailing)
                                .padding(.trailing, 8).transition(.opacity).accessibilityAddTraits(.updatesFrequently)
                        }
                        LibraryAddButton(state: state)
                    }
                    if state.projectID != nil && !state.scopeItems.isEmpty { modeSwitch }
                }
                .overlay(alignment: .bottom) { if state.hasPicks { LibrarySelectionBar(state: state).padding(.bottom, 54).transition(.opacity) } }
            }
            .padding(.horizontal, 18).padding(.bottom, 18)
        }
    }

    private var showsZoom: Bool { !state.showsProjectGrid }

    /// Timeline | Themes | Arrange: an icon switcher in one capsule, like a Finder toolbar's view switcher (see LibraryModeSwitch).
    private var modeSwitch: some View {
        LibraryModeSwitch(mode: Binding(get: { state.mode }, set: { state.mode = $0 }))
    }
}
