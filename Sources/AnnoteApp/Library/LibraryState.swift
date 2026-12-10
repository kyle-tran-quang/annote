import SwiftUI
import Observation
import AnnoteCore

public enum LibraryMode: String, Sendable { case timeline, themes, arrange }

/// What the content area shows: the project views, Settings, or one project's settings. Both are pages of this window, not windows of their own.
public enum LibraryPage: Equatable, Sendable { case library, settings, project }

/// What the trailing pane shows (PRD 5.12): one thing at a time. Selecting an item shows its detail. The Ask button brings the conversation back.
public enum LibraryPane: Equatable, Sendable { case detail, ask }

/// What the Add button (bottom right) makes. It follows where the user is: All projects makes a project, a project's timeline
/// opens the Add menu (Note, Image, Screenshot, PRD 5.16). Themes has its own New theme button, so Add is not shown there.
public enum LibraryAdd: Equatable, Sendable { case project, note }

/// Remembers where the cards on screen are, so a zoom can keep the item the user was reading in view.
/// A plain class on purpose: writing to it never redraws a view, and scrolling writes to it every frame.
final class LibraryVisibleTracker {
    struct Box: Equatable { var minY: CGFloat; var maxY: CGFloat }
    var frames: [Int: Box] = [:]
    var viewHeight: CGFloat = 600

    /// The first item that starts inside the view. If none does, the first one still showing (the prototype's `anchor`).
    /// `order` is the reading order, so two cards on one row resolve to the left one.
    func firstVisible(order: [Int]) -> Int? {
        var best: (id: Int, y: CGFloat)?
        for id in order {
            guard let f = frames[id], f.minY >= -1, f.minY < viewHeight else { continue }
            if let b = best { if f.minY < b.y - 0.5 { best = (id, f.minY) } } else { best = (id, f.minY) }
        }
        if let best { return best.id }
        return order.first { id in frames[id].map { $0.maxY > 8 && $0.minY < viewHeight } ?? false }
    }
}

/// What the Library window remembers while it is open. Data comes from `AppModel`. Nothing here writes an item.
@MainActor @Observable
public final class LibraryState {
    public static let zoomKey = "libraryZoom", sidebarKey = "librarySidebar"
    public let model: AppModel
    public private(set) var stop: ZoomStop
    public var mode: LibraryMode = .timeline
    public var query = ""
    public var selectedID: Int?
    public var handoff: HandoffController?
    /// The sidebar is open or folded away. Remembered.
    public private(set) var sidebarVisible: Bool
    public private(set) var page: LibraryPage = .library
    /// What the Settings page reads and writes. Made once, so the hotkey recorder and the project name keep their state.
    @ObservationIgnored let settings: SettingsState
    public private(set) var themes: [LibraryTheme] = []
    /// What is typed in the project's About field, and the project it was loaded for (PRD 5.14). A write always goes to `aboutProject`,
    /// never to the project in view: the model changes `libraryProject` first and `projectChanged()` runs after, so the two can differ.
    public var aboutDraft = ""
    public private(set) var aboutProject: String?
    /// The project name field on the project settings page (PRD 5.18), and "That name is taken." when it clashes.
    public var nameDraft = ""
    public private(set) var nameMessage: String?
    /// The delete project alert is up.
    public var confirmingDelete = false
    /// Adding images by hand (PRD 5.14). `importMessage` is the refusal, shown beside the Add control for a few seconds.
    public private(set) var importMessage: String?
    /// The item whose note field should open by itself, set when exactly one image was added. It is used once (`consumeNoteFocus`).
    public private(set) var focusNoteID: Int?
    /// True while files are dragged over the window, so it can show where they would land.
    public var dropTargeted = false
    /// The Starred toggle in the toolbar (PRD 5.17). Timeline only, off when the Library opens, reset on a project switch.
    public var starredOnly = false {
        didSet { if starredOnly { starredKeep = [] } }
    }
    /// Items un-starred while the toggle is on stay in view until the toggle, project or zoom changes (PRD 5.17).
    public private(set) var starredKeep: Set<Int> = []
    /// The card whose title is being renamed in the detail (PRD 5.16). Rename selects the card and puts the cursor in the title field.
    public private(set) var renamingID: Int?
    /// The item whose Add one-line Note field is open, if the Add menu chose Note.
    public var noteFieldOpen = false
    /// The trailing pane (PRD 5.12).
    public var pane: LibraryPane = .detail
    /// A project menu asked for the name field (Rename) or the thumbnail picker. Each is used once by the project settings page.
    public var focusName = false
    public var pickingThumbnail = false
    /// The project a dragged item is over in the sidebar, so the row can show it will take the item.
    public var dropProject: String?
    /// Ask and Arrange and theme suggestions. Made once, so a conversation lasts until the Library closes and is never written to disk.
    @ObservationIgnored public lazy var ask = AskState(model: model, scope: { [unowned self] in (self.projectID, self.scopeItems) })
    @ObservationIgnored public lazy var arrange = ArrangeState(model: model, project: { [unowned self] in self.projectID })
    /// The file picker. A closure so AnnoteChecks can answer it without opening a panel (the same way as `HandoffController.pickApp`).
    @ObservationIgnored var pickImages: () -> [URL] = { LibraryState.runImagePicker() }
    /// One file, for a note that takes a single picture. Same panel, one choice.
    @ObservationIgnored var pickImage: () -> URL? = { LibraryState.runImagePicker(multiple: false).first }
    /// Brings the app forward for the note field. Only called when the user has not typed in the last 2 s, so a drop never swallows a sentence.
    @ObservationIgnored var activate: () -> Void = { QuietWindows.activateApp() }
    /// Bumps on every change of stop. The timeline watches it to scroll back to `anchorID`.
    public private(set) var zoomTick = 0
    public private(set) var anchorID: Int?
    /// How far below the top of the view the anchored item was. A zoom puts it back there.
    public private(set) var anchorOffset: CGFloat = 0
    public func height(of id: Int) -> CGFloat? { tracker.frames[id].map { $0.maxY - $0.minY } }
    public var viewHeight: CGFloat { tracker.viewHeight }

    @ObservationIgnored let tracker = LibraryVisibleTracker()
    @ObservationIgnored let themeStore: ThemeStore
    /// Dictation for the note editor. One for the window, so closing the window can stop it. Replaced by a fake in the checks.
    @ObservationIgnored var mic = LibraryMic()

    init(model: AppModel, recorder: HotkeyRecording? = nil, login: LoginItem? = nil) {
        self.model = model
        settings = SettingsState(model: model, recorder: recorder ?? NoRecorder(), login: login)
        stop = ZoomStop.stored(model.defaults.integer(forKey: Self.zoomKey))
        sidebarVisible = model.defaults.object(forKey: Self.sidebarKey) as? Bool ?? true
        themeStore = ThemeStore(root: model.vault.root)
        loadAbout()
        // A project's id is its folder name, so a rename (which renames the folder) gives it a new id. What this state keeps by id follows.
        model.onProjectRenamed { [weak self] old, new in self?.projectRenamed(from: old, to: new) }
    }

    /// The model has already moved `libraryProject`. A pending About text goes to the folder that exists now (a write to the old id is
    /// refused, so the text would be lost without a word), Arrange reloads (it refuses edits while its loaded id is not the project's), and
    /// Hand off is made again for the new folder, on the same scope.
    private func projectRenamed(from old: String, to new: String) {
        if aboutProject == old { aboutProject = new }
        if projectID == new { arrange.load() }
        ask.renamed(from: old, to: new)
        if let h = handoff, h.projectID == old {
            let scope = h.scope
            handoff = makeHandoff(); handoff?.scope = scope
        }
    }

    // MARK: what is shown

    /// The project in view, or nil for All projects (the model says so, PRD 5.6).
    public var projectID: String? { model.libraryProject }
    public var scopeItems: [Item] { projectID.map { p in model.items.filter { $0.project == p } } ?? model.items }
    public var shownItems: [Item] {
        let found = LibraryGrouping.filter(scopeItems, query: query)
        // PRD 5.17: Timeline only. An item un-starred while the toggle is on stays until the toggle, project or zoom changes.
        guard starredOnly, mode == .timeline else { return found }
        return found.filter { $0.starred || starredKeep.contains($0.id) }
    }
    public var canFilterStarred: Bool { page == .library && mode == .timeline && projectID != nil && !scopeItems.isEmpty }
    public var selectedItem: Item? { selectedID.flatMap { id in model.items.first { $0.id == id } } }
    public var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    /// The timeline shows for one project, or for All projects while a search is active. Plain All projects is the grid.
    public var showsProjectGrid: Bool { projectID == nil && !isSearching }
    /// The zoom control is off for a project with nothing in it (PRD 5.8).
    public var zoomEnabled: Bool { !scopeItems.isEmpty }
    /// Hand off belongs to one project (owner, 2026-12-09), the one on screen, and lives on that project's page. With All projects chosen there is
    /// none. It used to fall back to the active project, which handed off a project the window was not showing.
    public var canHandOff: Bool { projectID.map { p in model.items.contains { $0.project == p } } ?? false }
    /// The page's Hand off section (PRD 5.10). Made when the page opens for a project that has an item, dropped when the page closes, so every
    /// visit starts on Everything. It saves a typed About first, keeping the cursor, because the page has no step between typing and pressing.
    private func makeHandoff() -> HandoffController? {
        guard let p = projectID, canHandOff else { return nil }
        let h = HandoffController(model: model, projectID: p)
        h.beforeBuild = { [weak self] in _ = self?.commitAbout(keepCursor: true) }
        return h
    }

    public func setSidebar(_ visible: Bool) {
        guard visible != sidebarVisible else { return }
        sidebarVisible = visible
        model.defaults.set(visible, forKey: Self.sidebarKey)
    }

    /// nil is All projects. Looking at a project does not make it the active one (PRD 5.6). Leaves Settings if it was open.
    public func select(project id: String?) { leaveSettings(); leaveProjectSettings(); model.libraryProject = id; projectChanged() }

    /// The Settings page. Re-reads macOS every time it comes up (corners, shortcuts, Screen Recording), as the old window did.
    public func showSettings() {
        guard page != .settings else { return }
        commitAbout(); commitProjectName(); renamingID = nil
        page = .settings; selectedID = nil; handoff = nil
        settings.opened()
    }
    /// One project's settings page (PRD 5.18). From the toolbar icon once a project is selected. It does not make the project active.
    public var canShowProjectSettings: Bool { projectID != nil && page != .settings }
    public func showProjectSettings() {
        guard canShowProjectSettings, page != .project else { return }
        page = .project; selectedID = nil; renamingID = nil; pane = .detail
        handoff = makeHandoff()
        loadAbout(); nameDraft = projectID.map { model.name(of: $0) } ?? ""; nameMessage = nil; confirmingDelete = false
    }
    /// "Done" returns to the project's timeline.
    public func leaveProjectSettings() {
        guard page == .project else { return }
        commitAbout(); commitProjectName()
        pickingThumbnail = false; focusName = false
        handoff = nil
        page = .library
    }
    /// Leaving the page does what closing the old window did: stop listening for a shortcut and save a typed project name.
    public func leaveSettings() {
        guard page == .settings else { return }
        settings.windowLeft()
        page = .library
    }

    public func projectChanged() {
        commitAbout()
        clearImportMessage()
        selectedID = nil; renamingID = nil; noteFieldOpen = false; pickingThumbnail = false
        focusNoteID = nil                         // a pending note field belongs to an item of the project just left
        starredOnly = false                       // resets on a project switch (PRD 5.17)
        if page == .project && projectID == nil { page = .library }
        reloadThemes(); arrange.load(); ask.clearSuggestions()
        if projectID == nil { mode = .timeline }
        loadAbout()
        nameDraft = projectID.map { model.name(of: $0) } ?? ""; nameMessage = nil; confirmingDelete = false
    }

    // MARK: About (PRD 5.14)

    /// PRD 5.18: the About text is edited on the project settings page. It replaces the header above the timeline.
    public var showsAbout: Bool { page == .project && projectID != nil }
    /// Seconds after the last key press before the text is saved. ASSUMED.
    static let aboutDelay = 0.8

    /// Reads the text of the project in view into the field. Call it after the project changes or the vault is reloaded.
    public func loadAbout() {
        model.scheduler.cancel("about")
        aboutProject = projectID
        aboutDraft = projectID.map { model.about(of: $0) } ?? ""
    }
    /// A key press in the field. Saves after a pause, so a sentence is never written one letter at a time.
    public func aboutEdited() {
        model.scheduler.after(Self.aboutDelay, "about") { [weak self] in self?.commitAbout(keepCursor: true) }
    }
    /// Writes the draft to the project it was loaded for. False keeps the draft and the island says the save failed.
    /// After a good write the field shows the trimmed text, except while the user is still typing (`keepCursor`), so a pause never moves the cursor.
    @discardableResult
    public func commitAbout(keepCursor: Bool = false) -> Bool {
        model.scheduler.cancel("about")
        guard let p = aboutProject else { return true }
        guard model.setAbout(aboutDraft, in: p) else { return false }
        if !keepCursor { aboutDraft = model.about(of: p) }
        return true
    }

    // MARK: images (PRD 5.14)

    /// Add images is for one project's timeline. It is off on All projects, in Themes, on Settings and while the Hand off sheet is up,
    /// because the result would not be seen there. It does not depend on `add`, so removing the Note control leaves it in place.
    public var canAddImages: Bool { projectID != nil && page == .library && mode == .timeline }
    public var canPasteImage: Bool { projectID != nil && page == .library && mode == .timeline && !model.paused }

    /// Pastes a screenshot or image from clipboard into the project timeline (or onto `card` if specified).
    @discardableResult
    public func pasteImageFromClipboard(card id: Int? = nil) async -> Bool {
        guard canPasteImage, let project = projectID else { return false }
        commitAbout()
        guard let itemID = await model.addScreenshotFromClipboard(to: project, card: id) else {
            importMessage = Words.Library.noImageOnClipboard
            model.scheduler.after(NoteRules.errorSeconds, "import") { [weak self] in self?.importMessage = nil }
            return false
        }
        guard projectID == project else { return true }
        query = ""; starredOnly = false
        selectedID = itemID; focusNoteID = itemID; pane = .detail
        if NoteRules.cornerTakesKeyboard(secondsSinceKey: model.secondsSinceKey()) { activate() }
        return true
    }

    /// Adds dropped files or images to the project in view.
    public func addDroppedItems(from providers: [NSItemProvider]) async {
        guard canAddImages, !providers.isEmpty, let project = projectID else { return }
        let dropped = await LibraryDrop.droppedItems(from: providers)
        guard !dropped.isEmpty else {
            let urls = await LibraryDrop.fileURLs(from: providers)
            if !urls.isEmpty { await addImages(urls) }
            return
        }
        var addedIDs: [Int] = []
        var refused = 0
        for item in dropped {
            switch item {
            case .file(let url):
                let r = await model.addImages([url], to: project)
                addedIDs.append(contentsOf: r.added)
                refused += r.refused
            case .image(let data, let name):
                if let id = await model.addImageData(data, suggestedName: name, to: project) {
                    addedIDs.append(id)
                } else {
                    refused += 1
                }
            }
        }
        guard projectID == project else { return }
        if refused > 0 && addedIDs.isEmpty {
            importMessage = Words.Library.imagesRefused
            model.scheduler.after(NoteRules.errorSeconds, "import") { [weak self] in self?.importMessage = nil }
        }
        if !addedIDs.isEmpty { query = "" }
        if addedIDs.count == 1, let id = addedIDs.first {
            selectedID = id; focusNoteID = id
            if NoteRules.cornerTakesKeyboard(secondsSinceKey: model.secondsSinceKey()) { activate() }
        }
    }

    /// Adds the files to the project in view, as it is right now. Files macOS cannot read as an image are counted and told once.
    /// Exactly one file added: its note field opens, and the app is only brought forward when the user was not typing.
    public func addImages(_ urls: [URL]) async {
        guard canAddImages, !urls.isEmpty, let project = projectID else { return }
        let r = await model.addImages(urls, to: project)
        guard projectID == project else { return }          // the user moved on while the files were being read
        if r.refused > 0 {
            importMessage = Words.Library.imagesRefused
            model.scheduler.after(NoteRules.errorSeconds, "import") { [weak self] in self?.importMessage = nil }
        }
        if !r.added.isEmpty { query = "" }                  // a search must not hide what was just added
        if urls.count == 1, r.added.count == 1, let id = r.added.first {
            selectedID = id; focusNoteID = id
            if NoteRules.cornerTakesKeyboard(secondsSinceKey: model.secondsSinceKey()) { activate() }
        }
    }
    /// The Add menu's Image entry. From a card that is a Note with no picture, the file goes on that note (the owner, 2026-12-09: "add to
    /// the existing note, not to create a new one"). Anywhere else it adds new Image items, as before. One file is asked for in the first
    /// case, because a note holds one picture. The card is not selected, as for every hover action (PRD 5.16).
    public func addImageFromMenu(card id: Int? = nil) async {
        if let id, model.canAttachImage(to: id) { await attachImage(pickImage(), to: id) }
        else { await addImages(pickImages()) }
    }

    /// Puts one file on an existing Note. Same rules as `addImages`: only on a timeline, a refusal is told once, and nothing happens if the
    /// user moved to another project while the file was read.
    public func attachImage(_ url: URL?, to id: Int) async {
        guard canAddImages, let url, let project = projectID, model.items.first(where: { $0.id == id })?.project == project else { return }
        let r = await model.attachImage(url, to: id)
        guard projectID == project else { return }
        if r.refused > 0 {
            importMessage = Words.Library.imagesRefused
            model.scheduler.after(NoteRules.errorSeconds, "import") { [weak self] in self?.importMessage = nil }
        }
    }

    /// True once for the item that asked for its note field, then false.
    public func consumeNoteFocus(_ id: Int) -> Bool {
        guard focusNoteID == id else { return false }
        focusNoteID = nil; return true
    }
    func clearImportMessage() { model.scheduler.cancel("import"); importMessage = nil }

    /// The system's own file panel, images only, several allowed. Needs a person: AnnoteChecks never opens it.
    static func runImagePicker(multiple: Bool = true) -> [URL] {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]; p.allowsMultipleSelection = multiple
        p.canChooseDirectories = false; p.canChooseFiles = true
        return QuietWindows.runModal(p) ? p.urls : []
    }

    // MARK: add (PRD 5.16)

    /// Brings the Library window back after a screenshot. Set by the window controller. Checks leave it empty.
    @ObservationIgnored var hideWindow: () -> Void = {}
    @ObservationIgnored var showWindow: () -> Void = {}

    /// The Add menu's Screenshot entry. Off in All projects, on pages, in Themes and Arrange. Pause turns it off in the model.
    public var canScreenshot: Bool { projectID != nil && page == .library && !model.paused }
    /// Screen Recording, then hide the Library, select, show the Library again on every outcome. The new item's detail opens with its
    /// note field focused (PRD 5.16). Works on the project in view, which may not be the active one.
    public func addScreenshot() async {
        guard canScreenshot, let project = projectID else { return }
        commitAbout()
        let id = await model.libraryScreenshot(into: project, hide: hideWindow, restore: showWindow)
        guard let id, projectID == project else { return }
        query = ""; starredOnly = false
        selectedID = id; focusNoteID = id; pane = .detail
        if NoteRules.cornerTakesKeyboard(secondsSinceKey: model.secondsSinceKey()) { activate() }
    }
    /// The Add menu's Note entry opens a one-line field in place. Return adds a Note item.
    public func openNoteField() { guard add == .note else { return }; noteFieldOpen = true }

    public var add: LibraryAdd? { projectID == nil ? .project : (mode == .timeline ? .note : nil) }
    /// The words in the Add field. Both already exist elsewhere in the app, so the Library adds none.
    public var addPlaceholder: String { add == .project ? Words.Library.newProject : Words.addNote }

    /// Return in the Add field. False keeps the field open: the text was empty, or there is nowhere to add it.
    @discardableResult
    public func submitAdd(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let add else { return false }
        switch add {
        case .project: return createProject(t)
        case .note: return projectID.map { model.addNote(t, to: $0) } ?? false
        }
    }

    /// Making a project makes it the active one (as in the sidebar before), and the Library then shows it.
    @discardableResult
    public func createProject(_ name: String) -> Bool {
        // The vault turns an empty name into "My project". A Return on an empty field must make nothing.
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        // Leave Settings first. It saves its project name draft on the way out, and the draft belongs to the project that is active now.
        // After the new project became active, that save renamed the new project to the old one's name.
        leaveSettings()
        let before = Set(model.projects.map(\.id))
        model.newProject(name)
        guard let made = model.projects.first(where: { !before.contains($0.id) }) else { return false }
        select(project: made.id)
        return true
    }

    // MARK: one card (PRD 5.16, 5.17). Starred, Add and Delete act on their own card and do not select it.

    /// Rename selects the card and puts the cursor in its title field in the detail. Return saves, Esc cancels, clicking away saves.
    public func beginRename(_ id: Int) { guard model.items.contains(where: { $0.id == id }) else { return }; pane = .detail; selectedID = id; renamingID = id }
    public func consumeRename(_ id: Int) -> Bool { guard renamingID == id else { return false }; renamingID = nil; return true }
    public func cancelRename() { renamingID = nil }
    @discardableResult
    public func commitRename(_ id: Int, _ text: String) -> Bool { renamingID = nil; return model.rename(id, to: text) }

    public var timelineHeadings: [String: String] {
        guard let p = projectID else { return [:] }
        return model.timelineHeadings(of: p)
    }

    /// Renames a timeline group heading (independent of item/image names).
    @discardableResult
    public func renameTimelineGroup(_ key: String, to text: String) -> Bool {
        guard let p = projectID else { return false }
        return model.setTimelineHeading(key, in: p, to: text)
    }

    /// A star toggles in place. With "Starred only" on, an un-starred card stays in view until the toggle, project or zoom changes.
    public func toggleStar(_ id: Int) {
        guard let it = model.items.first(where: { $0.id == id }) else { return }
        if starredOnly && it.starred { starredKeep.insert(id) }
        model.setStarred(id, !it.starred)
    }
    /// Delete from a card. The card's own button never opens the detail, and Undo restores without selecting.
    public func deleteItem(_ id: Int) {
        model.delete(id)
        if selectedID == id { selectedID = nil }
        if renamingID == id { renamingID = nil }
    }
    /// The bar's Undo. A removal from the story is the newest thing the person did when one is pending, so it goes first.
    public func undo() { if arrange.removed != nil { arrange.undoRemoved() } else { model.undoLast() } }

    // MARK: item page, move (PRD 5.2, 5.8)

    /// An item opens as a page that fills the window, not as a side pane. The Ask pane still uses the side. Back closes it.
    public var showsItemPage: Bool { page == .library && pane == .detail && selectedItem != nil }
    public func open(item id: Int) {
        guard model.items.contains(where: { $0.id == id }) else { return }
        pane = .detail; selectedID = id
    }
    public func closeItem() { selectedID = nil; renamingID = nil }
    /// The strip under an open item: everything saved in the same project, in timeline order.
    public func carousel(for item: Item) -> [Item] { model.items.filter { $0.project == item.project } }

    /// Moves one item to another project: the card's menu, the page's menu and a drop on a sidebar project. The picture goes with it.
    /// It does not change the active project. A project in view loses the item, so an open page for it closes. All projects keeps it.
    @discardableResult
    public func moveItem(_ id: Int, to project: String) -> Bool {
        guard model.move(id, to: project) else { return false }
        if projectID != nil {
            if selectedID == id { selectedID = nil }
            if renamingID == id { renamingID = nil }
        }
        reloadThemes(); arrange.load()
        return true
    }

    // MARK: project menu and thumbnail

    /// Rename from a project's menu: show that project's settings page with the name field ready. Same field as the page's own.
    public func beginProjectRename(_ id: String) { select(project: id); showProjectSettings(); focusName = true }
    /// Thumbnail, Choose from this project: the page opens with the picker over it.
    public func beginThumbnailPick(_ id: String) { select(project: id); showProjectSettings(); pickingThumbnail = true }
    /// Delete from a project's menu opens the same alert as the page's button, so a project is never deleted without it.
    public func askDeleteProject(_ id: String) {
        guard model.canDeleteProject else { return }
        select(project: id); showProjectSettings(); confirmingDelete = true
    }
    @discardableResult
    public func chooseThumbnail(_ item: Item?, for project: String) -> Bool { model.setThumbnail(of: project, to: item) }
    /// The system's file panel for one image. A closure so AnnoteChecks can answer it. Never opens a panel in checks (QuietWindows).
    @ObservationIgnored var pickOneImage: () -> URL? = { LibraryState.runImagePicker(multiple: false).first }
    @discardableResult
    public func chooseThumbnailImage(for project: String) async -> Bool {
        guard let url = pickOneImage() else { return false }
        return await model.setThumbnail(of: project, fromFile: url)
    }
    public func showFolder(of id: String) { QuietWindows.open(model.vault.root.appendingPathComponent(id, isDirectory: true)) }

    // MARK: project settings page (PRD 5.18)

    public struct ProjectFacts: Equatable {
        public var count: Int, withNote: Int, first: Date?, last: Date?
        public var byKind: [(Kind, Int)]
        public static func == (a: ProjectFacts, b: ProjectFacts) -> Bool { a.count == b.count && a.withNote == b.withNote && a.first == b.first && a.last == b.last && a.byKind.map { "\($0.0)\($0.1)" } == b.byKind.map { "\($0.0)\($0.1)" } }
    }
    /// Read from the item files when the page is drawn and never stored, so the vault stays rebuildable.
    public func facts(for project: String) -> ProjectFacts {
        let items = model.items.filter { $0.project == project }
        let kinds = Kind.allCases.compactMap { k -> (Kind, Int)? in let n = items.filter { $0.kind == k }.count; return n > 0 ? (k, n) : nil }
        return ProjectFacts(count: items.count, withNote: items.filter(\.hasNote).count, first: items.map(\.created).min(), last: items.map(\.created).max(), byKind: kinds)
    }
    /// The cover: the newest item with a picture. nil gives the letter tile.
    public func cover(for project: String) -> Item? {
        model.items.filter { $0.project == project && $0.image != nil }.max { ($0.created, $0.id) < ($1.created, $1.id) }
    }
    /// Return or leaving the field. An empty name puts the old one back. A clash says so and changes nothing.
    @discardableResult
    public func commitProjectName() -> Bool {
        guard let p = projectID ?? aboutProject, page == .project || nameDraft != "" else { return true }
        let t = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines), old = model.name(of: p)
        if t.isEmpty || t == old { nameDraft = old; nameMessage = nil; return true }
        if model.projects.contains(where: { $0.id != p && $0.name.caseInsensitiveCompare(t) == .orderedSame }) { nameMessage = Words.Library.nameTaken; return false }
        guard let now = model.rename(project: p, to: t) else { return false }
        nameDraft = model.name(of: now); nameMessage = nil
        return true
    }
    public var canDeleteProject: Bool { projectID != nil && model.canDeleteProject }
    /// The alert's second line when the project is the one saves go to.
    public var deleteAlertExtra: String? {
        guard let p = projectID, p == model.activeProject, let n = model.replacementProject(afterDeleting: p) else { return nil }
        return Words.Library.savesWillGo(n.name)
    }
    /// The user pressed Delete in the alert. The Library then shows All projects.
    public func confirmDeleteProject() {
        confirmingDelete = false
        guard let p = projectID else { return }
        commitAbout()
        model.scheduler.cancel("about")
        ask.close(); arrange.load()
        if model.deleteProject(p) { page = .library; selectedID = nil; handoff = nil; projectChanged() }
    }
    public func showProjectFolder() { if let p = projectID { QuietWindows.open(model.vault.root.appendingPathComponent(p, isDirectory: true)) } }

    // MARK: Ask pane (PRD 5.12)

    public func openAsk() {
        pane = .ask; selectedID = nil
        Task { await ask.refresh() }
    }
    public var showsPane: Bool { page == .library && (pane == .ask || selectedItem != nil || model.undoBar != nil || arrange.removed != nil) }
    /// Clicking a number in an answer shows that item. A row in the island panel does the same (`LibraryWindowController.show(item:)`),
    /// possibly while the window is on Settings or a project's settings, so those pages are left first: the item page only shows on the
    /// Library page.
    public func show(item id: Int) {
        guard model.items.contains(where: { $0.id == id }) else { return }
        leaveSettings(); leaveProjectSettings()
        if let p = model.items.first(where: { $0.id == id })?.project, projectID != nil, projectID != p { select(project: p) }
        pane = .detail; selectedID = id
    }
    /// Reset when the window closes. The conversation is never kept.
    public func windowClosed() { ask.close(); pane = .detail; mic.stop() }

    // MARK: theme suggestions (PRD 5.9)

    public func suggestThemes() async {
        guard let p = projectID else { return }
        await ask.suggestThemes(project: p, existing: themes)
    }
    /// The items no theme holds yet, newest first. What the model reads when it groups, and what the loading picture shows.
    public var unplacedItems: [Item] {
        let placed = Set(themes.flatMap(\.items))
        return scopeItems.filter { !placed.contains($0.id) }.sorted { ($0.created, $0.id) > ($1.created, $1.id) }
    }
    /// The Themes view came up: analyse by itself when a model is ready (PRD 5.9). Returns at once, and the run goes on if the view goes away.
    public func themesOpened() {
        guard let p = projectID, mode == .themes, page == .library else { return }
        ask.autoSuggestThemes(project: p, existing: themes)
    }
    /// An accepted theme is an ordinary theme. The file does not record who proposed it. A name that was taken meanwhile is refused.
    @discardableResult
    public func acceptSuggestion(_ s: ThemeSuggestion, as name: String? = nil) -> Bool {
        let n = (name ?? s.name).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, !nameTaken(n), projectID != nil else { return false }
        let placed = Set(themes.flatMap(\.items)), existing = Set(model.items.map(\.id))
        themes.append(LibraryTheme(name: n, items: s.items.filter { !placed.contains($0) && existing.contains($0) }))
        persist(); ask.dropSuggestion(s.name)
        return true
    }

    // MARK: zoom

    private var readingOrder: [Int] { LibraryGrouping(now: model.now()).groups(shownItems, by: stop.by).flatMap { $0.items.map(\.id) } }
    /// The first item that starts inside the view (or the first still showing). Zooming scrolls back to it.
    public var firstVisibleItemID: Int? { tracker.firstVisible(order: readingOrder) }
    /// Where the item's row is in the view, measured from the top of the view. nil when the row is not drawn (rows are lazy).
    public func top(of id: Int) -> CGFloat? { tracker.frames[id]?.minY }
    /// True when any part of the item's row is inside the view. Rows far off screen are not drawn, so they report false.
    public func isOnScreen(_ id: Int) -> Bool { tracker.frames[id].map { $0.maxY > 0 && $0.minY < tracker.viewHeight } ?? false }

    public func setStop(_ s: ZoomStop) {
        guard s != stop, zoomEnabled else { return }
        anchorID = firstVisibleItemID
        anchorOffset = max(0, anchorID.flatMap { top(of: $0) } ?? 0)
        stop = s
        starredKeep = []
        model.defaults.set(s.rawValue, forKey: Self.zoomKey)
        zoomTick += 1
    }
    /// +1 is one stop toward Big picture, -1 one stop toward Close-up. A pinch and the arrow keys both come here.
    public func step(_ n: Int) { setStop(stop.moved(by: n)) }

    // MARK: themes (PRD 5.9, hand made)

    public func reloadThemes() {
        guard let p = projectID else { themes = []; return }
        themes = themeStore.load(project: p, existing: Set(model.items.filter { $0.project == p }.map(\.id)))
    }
    private func persist() { if let p = projectID { try? themeStore.save(themes, project: p) } }
    public func nameTaken(_ name: String, except: String? = nil) -> Bool {
        themes.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame && $0.name != except }
    }
    /// false when the name is empty or already used.
    @discardableResult
    public func createTheme(_ raw: String, adding id: Int? = nil) -> Bool {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !nameTaken(name), projectID != nil else { return false }
        themes.append(LibraryTheme(name: name, items: id.map { [$0] } ?? []))
        persist(); return true
    }
    @discardableResult
    public func renameTheme(_ old: String, to raw: String) -> Bool {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !nameTaken(name, except: old), let k = themes.firstIndex(where: { $0.name == old }) else { return false }
        themes[k].name = name; persist(); return true
    }
    /// An item can be in several themes. Toggling puts it in or takes it out.
    public func toggle(item id: Int, in theme: String) {
        guard let k = themes.firstIndex(where: { $0.name == theme }) else { return }
        if let at = themes[k].items.firstIndex(of: id) { themes[k].items.remove(at: at) } else { themes[k].items.append(id) }
        persist()
    }
    public func isIn(item id: Int, theme: String) -> Bool { themes.first { $0.name == theme }?.items.contains(id) ?? false }
    /// The items of a theme that still exist in the project, in the order they were added.
    public func items(of theme: LibraryTheme) -> [Item] {
        let byID = Dictionary(uniqueKeysWithValues: scopeItems.map { ($0.id, $0) })
        return theme.items.compactMap { byID[$0] }
    }
}
