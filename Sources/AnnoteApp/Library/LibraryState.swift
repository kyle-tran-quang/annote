import SwiftUI
import Observation
import AnnoteCore

public enum LibraryMode: String, Sendable { case timeline, themes, arrange }

/// What the content area shows: the project views, Settings, or one project's settings. Both are pages of this window, not windows of their own.
public enum LibraryPage: Equatable, Sendable { case library, settings, project }

/// What the trailing pane shows (PRD 5.12): one thing at a time. Selecting an item shows its detail. The Ask button brings the conversation back.
public enum LibraryPane: Equatable, Sendable { case detail, ask }

/// What the Add button (bottom right) makes. It is only a project's timeline, where it opens the Add menu (Note, Image, Screenshot, PRD 5.16).
/// On All projects a new project is the first tile of the grid (owner, 2026-12-12), and Themes and Arrange have no Add.
public enum LibraryAdd: Equatable, Sendable { case note }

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
    public var mode: LibraryMode = .timeline { didSet { if mode != oldValue { picks.clear() } } }
    /// The Themes canvas (PRD 5.9) and the stop the zoom pill shows while it is up. Not the Timeline's stop and not remembered: the canvas
    /// opens on the whole project, and pinching it must not change how the Timeline is zoomed.
    @ObservationIgnored lazy var canvas: ThemeCanvasModel = {
        let m = ThemeCanvasModel()
        m.onStop = { [weak self] k in self?.themeStop = ZoomStop(rawValue: k + 1) ?? .bigPicture }
        return m
    }()
    public private(set) var themeStop: ZoomStop = .bigPicture
    public var query = "" { didSet { if query != oldValue { prunePicks() } } }
    /// Whatever sets this away from the item being edited (another item, the page closing, a project switch, Settings, a delete) ends the editor, so it never comes back on its own.
    public var selectedID: Int? { didSet { if let e = editor, e.itemID != selectedID { endEditing() } } }
    public var handoff: HandoffController?
    /// The sidebar is open or folded away. Remembered.
    public private(set) var sidebarVisible: Bool
    public private(set) var page: LibraryPage = .library
    /// What the Settings page reads and writes. Made once, so the hotkey recorder and the project name keep their state.
    @ObservationIgnored let settings: SettingsState
    /// The project's themes, worked out from its items every time they change (owner, 2026-12-12). Nothing is stored and nothing is asked
    /// of a model. Cached by what the grouping reads, so a redraw does not group again.
    public var themes: [LibraryTheme] {
        guard projectID != nil else { return [] }
        let items = scopeItems
        // Exactly what `ThemeGrouper` reads. A star, a move to a picture's file or a new date changes no theme, so it does not regroup.
        let key = ThemeGrouper.signature(of: items)
        if let c = themeCache, c.key == key { return c.themes }
        let t = ThemeGrouper.group(items)
        themeCache = (key, t)
        return t
    }
    @ObservationIgnored private var themeCache: (key: Int, themes: [LibraryTheme])?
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
        didSet { if starredOnly { starredKeep = [] }; if starredOnly != oldValue { prunePicks() } }
    }
    /// Items un-starred while the toggle is on stay in view until the toggle, project or zoom changes (PRD 5.17).
    public private(set) var starredKeep: Set<Int> = []
    /// The item whose note is open for typing in the detail (owner, 2026-12-12: the note is the title, and the only input). Return, Save and
    /// clicking away save it, Esc drops it. The draft lives here, not in the view, so leaving the item or the page can save what was typed.
    public private(set) var noteEditingID: Int?
    public var noteDraft = ""
    /// The "Copy as prompt for agents" accordion. Closed when the window opens. It stays as it was while the person moves between items.
    public var promptOpen = false
    /// The picture editor, while it is open (PRD 5.24). It belongs to one item. Leaving the item, the page or the window ends it.
    public private(set) var editor: PictureEditorState?
    /// The item whose Add one-line Note field is open, if the Add menu chose Note.
    public var noteFieldOpen = false
    /// The trailing pane (PRD 5.12).
    public var pane: LibraryPane = .detail
    /// True while an item is open that was reached from an answer, so Back brings the chat back (`AskReturn`, owner 2026-12-18). Set only by a
    /// source or a reference in the Ask pane. Arrows and the strip keep it. Every other way off the page clears it.
    public private(set) var returnToAsk = false
    /// The items picked in the Timeline (owner, 2026-12-18). A pick is only a set to act on: today the one action is to ask about it. It is not
    /// kept when the Library closes, the project changes, or Settings opens.
    public private(set) var picks = ItemSelection()
    /// The modifier keys of the click being handled. The click reaches a SwiftUI button with no event, so it is read from the current event. A
    /// seam, so a check can press Cmd or Shift without a real click (a nil event under `window.sendEvent` was measured).
    @ObservationIgnored var modifiers: () -> NSEvent.ModifierFlags = { NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags }
    /// A project menu asked for the name field (Rename) or the thumbnail picker. Each is used once by the project settings page.
    public var focusName = false
    public var pickingThumbnail = false
    /// The project a dragged item is over in the sidebar, so the row can show it will take the item.
    public var dropProject: String?
    /// Ask and Arrange and theme suggestions. Made once, so a conversation lasts until the Library closes and is never written to disk.
    @ObservationIgnored public lazy var ask = AskState(model: model, scope: { [unowned self] in (self.projectID, self.scopeItems) })
    /// Names made from what is on a picture (owner, 2026-12-18). In memory only, started from a button, and gone when the Library closes.
    @ObservationIgnored public lazy var namer: TitleNamer = {
        let made = TitleNamer(model: model, pictures: ask.pictures, hub: model.models)
        // Built first and wired after: reaching `self.namer` from inside its own initialiser would re-enter it. A question stops a run when it
        // starts (`willAsk`), and a run does not start while a question is running (`isAsking`).
        ask.willAsk = { [weak made] in made?.stop() }
        made.isAsking = { [weak self] in self?.ask.asking ?? false }
        return made
    }()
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
    /// Dictation for the note editor. One for the window, so closing the window can stop it. Replaced by a fake in the checks.
    @ObservationIgnored var mic = LibraryMic()

    init(model: AppModel, recorder: HotkeyRecording? = nil, login: LoginItem? = nil) {
        self.model = model
        settings = SettingsState(model: model, recorder: recorder ?? NoRecorder(), login: login)
        stop = ZoomStop.stored(model.defaults.integer(forKey: Self.zoomKey))
        sidebarVisible = model.defaults.object(forKey: Self.sidebarKey) as? Bool ?? true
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
        commitAbout(); commitProjectName(); settleNote()
        page = .settings; selectedID = nil; handoff = nil; returnToAsk = false; picks.clear()
        settings.opened()
    }
    /// One project's settings page (PRD 5.18). From the toolbar icon once a project is selected. It does not make the project active.
    public var canShowProjectSettings: Bool { projectID != nil && page != .settings }
    public func showProjectSettings() {
        guard canShowProjectSettings, page != .project else { return }
        settleNote()
        page = .project; selectedID = nil; pane = .detail; returnToAsk = false; picks.clear()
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
        settleNote()
        selectedID = nil; noteFieldOpen = false; pickingThumbnail = false; returnToAsk = false
        picks.clear()
        namer.stop()                              // a name run belongs to the project it started in
        focusNoteID = nil                         // a pending note field belongs to an item of the project just left
        starredOnly = false                       // resets on a project switch (PRD 5.17)
        if page == .project && projectID == nil { page = .library }
        arrange.load()
        canvas.reset(); themeStop = .bigPicture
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

    /// Add is for one project's Timeline and for Arrange (owner, 2026-12-12: the section builder needs it too, for convenience). It is off on
    /// All projects, in Themes, on Settings and while the Hand off sheet is up, because the result would not be seen there.
    private var modeTakesAdd: Bool { mode == .timeline || mode == .arrange }
    /// It does not depend on `add`, so removing the Note control leaves it in place.
    public var canAddImages: Bool { projectID != nil && page == .library && modeTakesAdd }
    public var canPasteImage: Bool { projectID != nil && page == .library && modeTakesAdd && !model.paused }

    /// In Arrange the person is building the story, so what they add goes to the end of it. Left alone it would land under "Not placed",
    /// below the divider and out of sight. In the Timeline this does nothing.
    private func placeInStory(_ ids: [Int]) {
        guard mode == .arrange else { return }
        for id in ids { arrange.place(id) }
    }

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
        if id == nil { placeInStory([itemID]) }            // a paste onto a card goes on that card and leaves the story alone
        selectedID = itemID; focusNoteID = itemID; pane = .detail; returnToAsk = false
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
        placeInStory(addedIDs)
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
        placeInStory(r.added)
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

    /// The Add menu's Screenshot entry. Off in All projects and on pages. The menu itself is not drawn in Themes. Pause turns it off in the model.
    public var canScreenshot: Bool { projectID != nil && page == .library && !model.paused }
    /// Screen Recording, then hide the Library, select, show the Library again on every outcome. The new item's detail opens with its
    /// note field focused (PRD 5.16). Works on the project in view, which may not be the active one.
    public func addScreenshot() async {
        guard canScreenshot, let project = projectID else { return }
        commitAbout()
        let id = await model.libraryScreenshot(into: project, hide: hideWindow, restore: showWindow)
        guard let id, projectID == project else { return }
        query = ""; starredOnly = false
        placeInStory([id])
        selectedID = id; focusNoteID = id; pane = .detail; returnToAsk = false
        if NoteRules.cornerTakesKeyboard(secondsSinceKey: model.secondsSinceKey()) { activate() }
    }
    /// The Add menu's Note entry opens a one-line field in place. Return adds a Note item.
    public func openNoteField() { guard add == .note else { return }; noteFieldOpen = true }

    public var add: LibraryAdd? { projectID != nil && modeTakesAdd ? .note : nil }
    /// The words in the Add field. They already exist elsewhere in the app, so the Library adds none.
    public var addPlaceholder: String { Words.addNote }

    /// Return in the Add field. False keeps the field open: the text was empty, or there is nowhere to add it.
    @discardableResult
    public func submitAdd(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, add != nil, let project = projectID else { return false }
        let known = Set(model.items.map(\.id))
        guard model.addNote(t, to: project) else { return false }
        placeInStory(model.items.filter { $0.project == project && !known.contains($0.id) }.map(\.id))
        return true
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

    /// The note is the item's name in the Library (owner, 2026-12-12). Editing it selects the card and opens the title field in the detail.
    /// A first note starts empty. Return, Save and clicking away save it. Esc keeps what was stored. An empty note never replaces a stored one.
    public func beginNote(_ id: Int) {
        guard let it = model.items.first(where: { $0.id == id }) else { return }
        if noteEditingID != id { settleNote() }
        endEditing()        // the note and the picture editor never share the page's right column
        pane = .detail; selectedID = id; returnToAsk = false
        noteEditingID = id; noteDraft = it.note
    }
    /// An image was just added by hand and has no note yet: the field opens empty.
    func beginFreshNote(_ id: Int) { settleNote(); noteEditingID = id; noteDraft = "" }
    /// Saves what was typed and closes the field. The microphone stops first, so the last words heard are in the draft.
    /// True when the stored note now equals the typed text. An empty draft changes nothing.
    @discardableResult
    public func commitNote() -> Bool {
        guard let id = noteEditingID else { return false }
        mic.stop()
        let ok = model.setNote(id, to: noteDraft)
        noteEditingID = nil; noteDraft = ""
        return ok
    }
    /// Esc: drops what was typed, keeps the stored note.
    public func cancelNote() { mic.stop(); noteEditingID = nil; noteDraft = "" }
    /// The window lost the keyboard: what is typed is saved, and the field stays open (AGENTS.md: clicking away saves what is typed).
    public func flushNote() {
        guard let id = noteEditingID else { return }
        mic.stop()
        model.setNote(id, to: noteDraft)
    }
    /// Leaving the item (another item, the page closing, another project, Settings) saves a note still being typed.
    func settleNote() { if noteEditingID != nil { commitNote() } }

    // MARK: picture editor (PRD 5.24)

    /// Frame and Image items that have a picture on disk. Text, Build and Note items have nothing to put on a backdrop.
    public func canEditPicture(_ item: Item) -> Bool { (item.kind == .frame || item.kind == .image) && model.hasImageFile(item) }
    /// Opens the editor for the open item. The note is saved first, so the two never share the right column.
    @discardableResult
    public func beginEditing(_ id: Int) -> Bool {
        guard let it = model.items.first(where: { $0.id == id }), canEditPicture(it), let url = model.vault.imageURL(it) else { return false }
        if editor?.itemID == id { return true }
        settleNote()
        editor?.stop()
        // The editor starts from the picture as it was saved (`imageURL`), never from a styled one, so styling twice never stacks backdrops.
        let ed = PictureEditorState(itemID: id, url: url, defaults: model.defaults,
                                    library: BackgroundLibrary(folder: BackgroundLibrary.folder(in: model.vault.root)), hasEdit: it.edited != nil)
        ed.putInNote = { [weak model] id, png in model?.setEditedPicture(id, png: png) ?? false }
        editor = ed
        return true
    }
    public func endEditing() { editor?.stop(); editor = nil }

    /// **Save** in the editor: the styled picture goes into the note and the editor closes, so the page shows it. On a failure the editor stays
    /// open and says so in its footer. True when the note now shows the styled picture.
    @discardableResult
    public func saveEditedPicture() async -> Bool {
        guard let e = editor, await e.saveToNote() else { return false }
        // The thumbnail cache is keyed by file and each save is a new file, so nothing stale can show. Nothing to clear.
        // The drawing takes a moment. If the person left meanwhile, or opened another item's editor, that one is not ours to close.
        if editor === e { endEditing() }
        return true
    }
    /// "Use original picture": the note shows the picture as it was saved again.
    @discardableResult
    public func useOriginalPicture() -> Bool { editor?.useOriginal() ?? false }

    /// The system's file panel for a background. A closure so AnnoteChecks can answer it. Never opens a panel in checks (QuietWindows).
    @ObservationIgnored var pickBackground: () -> URL? = { LibraryState.runImagePicker(multiple: false).first }
    /// The tile that adds a background: opens the file panel, then adds and chooses the picture.
    @discardableResult
    public func addBackgroundFromFile() async -> Bool {
        guard let e = editor, let url = pickBackground() else { return false }
        return await e.addBackground(from: url)
    }
    /// Left and Right on an open item: the neighbour in the strip. Left is newer, Right is older. Nothing wraps, and nothing is found at an end.
    public func neighbour(of id: Int, _ delta: Int) -> Int? {
        guard let it = model.items.first(where: { $0.id == id }) else { return nil }
        let strip = carousel(for: it)
        guard let k = strip.firstIndex(where: { $0.id == id }) else { return nil }
        let n = k + delta
        return strip.indices.contains(n) ? strip[n].id : nil
    }
    @discardableResult
    public func openNeighbour(_ delta: Int) -> Bool {
        guard showsItemPage, let id = selectedID, let n = neighbour(of: id, delta) else { return false }
        navigate(to: n); return true
    }
    /// Only a plain Left or Right moves. Anything with a modifier, any other key, and any key while a note is being typed (the arrows then move the caret) do not.
    public static func arrowStep(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, editing: Bool) -> Int? {
        guard !editing, modifiers.intersection([.command, .option, .control, .shift]).isEmpty else { return nil }
        switch keyCode { case 123: return -1; case 124: return 1; default: return nil }
    }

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
        if noteEditingID == id { cancelNote() }
        model.delete(id)
        picks.remove(id)
        if selectedID == id { selectedID = nil; leaveItem() }
    }
    /// The bar's Undo. A removal from the story is the newest thing the person did when one is pending, so it goes first.
    public func undo() { if arrange.removed != nil { arrange.undoRemoved() } else { model.undoLast() } }

    // MARK: item page, move (PRD 5.2, 5.8)

    /// An item opens as a page that fills the window, not as a side pane. The Ask pane still uses the side. Back closes it.
    public var showsItemPage: Bool { page == .library && pane == .detail && selectedItem != nil }
    public func open(item id: Int) {
        guard model.items.contains(where: { $0.id == id }) else { return }
        if noteEditingID != id { settleNote() }
        returnToAsk = AskReturn.remembers(route: .other, chatShowing: pane == .ask, was: returnToAsk)
        pane = .detail; selectedID = id
    }
    /// The arrows and the strip along the bottom of an item page: another item on the same page. The memory of the chat stays, so Back
    /// from the third neighbour still brings the conversation back (owner, 2026-12-18).
    public func navigate(to id: Int) {
        guard model.items.contains(where: { $0.id == id }) else { return }
        if noteEditingID != id { settleNote() }
        returnToAsk = AskReturn.remembers(route: .navigate, chatShowing: pane == .ask, was: returnToAsk)
        pane = .detail; selectedID = id
    }
    /// Closing the page from Arrange returns to the row of the item that is open now, which may not be the one that was clicked: the strip and
    /// the arrows move to others. The page covers the whole list and hides the mode switch, so the mode cannot change while it is up.
    public func closeItem() {
        settleNote()
        if mode == .arrange, let id = selectedID { arrange.opening(id) }
        selectedID = nil
        leaveItem()
    }
    /// The page is gone by Back, a delete or a move. If it was reached from an answer the chat comes back, once. Otherwise nothing changes.
    private func leaveItem() {
        guard returnToAsk else { return }
        returnToAsk = false
        if page == .library { pane = .ask }
    }
    /// The strip under an open item: everything saved in the same project, in timeline order.
    public func carousel(for item: Item) -> [Item] { model.items.filter { $0.project == item.project } }

    /// Moves one item to another project: the card's menu, the page's menu and a drop on a sidebar project. The picture goes with it.
    /// It does not change the active project. A project in view loses the item, so an open page for it closes. All projects keeps it.
    @discardableResult
    public func moveItem(_ id: Int, to project: String) -> Bool {
        if noteEditingID == id { commitNote() }
        guard model.move(id, to: project) else { return false }
        if projectID != nil {
            if selectedID == id { selectedID = nil; leaveItem() }
        }
        picks.remove(id)
        arrange.load()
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
    /// Shows the item in Finder: its picture if it has one on disk, else its note file. The same rule as the Windows build's reveal.
    public func showInFinder(_ item: Item) {
        if let pic = model.vault.shownImageURL(item), FileManager.default.fileExists(atPath: pic.path) { QuietWindows.reveal(pic); return }
        QuietWindows.reveal(model.vault.root.appendingPathComponent(item.project, isDirectory: true).appendingPathComponent("items").appendingPathComponent(item.fileName))
    }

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
    /// True for two seconds after the line for agents was copied (PRD 5.26). The button says "Copied" meanwhile.
    public private(set) var agentLineCopied = false
    /// Copies the one line that points an agent at this project's DECISIONS.md. The file is written first, so the path is a real file.
    public func copyAgentLine() {
        guard let p = projectID, let line = model.agentLine(for: p) else { return }
        model.clipboard.write(line)
        agentLineCopied = true
        model.scheduler.after(2, "agent-line") { [weak self] in self?.agentLineCopied = false }
    }
    public func showProjectFolder() { if let p = projectID { QuietWindows.open(model.vault.root.appendingPathComponent(p, isDirectory: true)) } }

    // MARK: picking items (owner, 2026-12-18)

    /// A click on a tile. Plain opens it, as it always did. Cmd adds it to or takes it from the pick. Shift picks the range from the last one
    /// picked to this one, in the order the tiles are drawn. Only the Timeline's tiles call this. A Themes tile and an Arrange row open on a plain click and have no modifier click (PRD 5.16).
    public func tileClicked(_ id: Int) {
        let flags = modifiers()
        if flags.contains(.shift) { picks.extend(to: id, order: readingOrder); return }
        if flags.contains(.command) { picks.toggle(id); return }
        // A plain click on a tile while items are picked opens that tile and leaves the picks alone (decided: a pick is not a mode).
        open(item: id)
    }
    /// The box on a tile, and the tile's own accessibility action: the same as Cmd-click.
    public func togglePick(_ id: Int) { picks.toggle(id) }
    public func clearPicks() { picks.clear() }
    /// Whether the Timeline's tiles are what is on screen: a project's Timeline, not Themes, Arrange, an item, Settings, or the project grid.
    public var canPick: Bool { page == .library && mode == .timeline && !showsItemPage && !showsProjectGrid }
    /// Cmd-A: every item the Timeline shows.
    public func selectAllShown() { picks.selectAll(readingOrder) }
    /// What a menu opened on this item acts on: every pick when it is one of them, otherwise only it.
    public func targets(for id: Int) -> [Int] { picks.targets(for: id, order: readingOrder) }
    public var hasPicks: Bool { !picks.isEmpty }
    /// Every pick, in the order the tiles are drawn.
    public var picksInOrder: [Int] {
        let rank = Dictionary(readingOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return picks.ids.sorted { (rank[$0] ?? Int.max, $0) < (rank[$1] ?? Int.max, $1) }
    }

    /// The bar's button: ask about every pick, in the order the tiles are drawn. One named call, so the bar and the checks share it and a bar that
    /// passed the picks in another order would be a change to this function, which the checks see (review, 2026-12-18).
    public func askAboutPicks() { askAbout(picksInOrder) }
    /// "Ask about this", "Ask about 3 items": opens the chat about exactly these. The picks are used up, so the next click starts clean.
    public func askAbout(_ ids: [Int]) {
        guard !ids.isEmpty else { return }
        openAsk()
        ask.setSubject(ids)
        picks.clear()
    }
    /// "Add to chat": these items as well as the ones the chat is already about.
    public func addToChat(_ ids: [Int]) {
        guard !ids.isEmpty else { return }
        if pane != .ask { openAsk() }
        ask.attach(ids)
        picks.clear()
    }
    /// A pick follows what is on the page: an item that was deleted, moved out of view or hidden by a search is not picked any more.
    /// With the project grid showing (a search on All projects was cleared) there are no tiles, so there is nothing to have picked.
    private func prunePicks() { if showsProjectGrid { picks.clear() } else { picks.prune(to: Set(shownItems.map(\.id))) } }

    // MARK: Ask pane (PRD 5.12)

    public func openAsk() {
        settleNote()
        pane = .ask; selectedID = nil; returnToAsk = false
        Task { await ask.refresh() }
    }
    public var showsPane: Bool { page == .library && (pane == .ask || selectedItem != nil || model.undoBar != nil || arrange.removed != nil) }
    /// Clicking a number in an answer shows that item. A row in the island panel does the same (`LibraryWindowController.show(item:)`),
    /// possibly while the window is on Settings or a project's settings, so those pages are left first: the item page only shows on the
    /// Library page.
    public func show(item id: Int, fromAsk: Bool = false) {
        guard model.items.contains(where: { $0.id == id }) else { return }
        leaveSettings(); leaveProjectSettings()
        if noteEditingID != id { settleNote() }
        // A reference from the chat keeps the Library where it is. Switching project here moved the scope under the answer: from a Harbor
        // chat, one reference to another project took the Library to that project and the next question saw 9 items, not 53 (measured).
        if !fromAsk, let p = model.items.first(where: { $0.id == id })?.project, projectID != nil, projectID != p { select(project: p) }
        returnToAsk = AskReturn.remembers(route: fromAsk ? .fromAsk : .other, chatShowing: pane == .ask, was: returnToAsk)
        pane = .detail; selectedID = id
    }
    /// Reset when the window closes. The conversation is never kept.
    public func windowClosed() { settleNote(); endEditing(); ask.close(); namer.close(); pane = .detail; returnToAsk = false; picks.clear(); mic.stop(); promptOpen = false }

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
        prunePicks()        // an item that stayed in view only because it was just un-starred is gone now, and so is its pick
        model.defaults.set(s.rawValue, forKey: Self.zoomKey)
        zoomTick += 1
    }
    /// +1 is one stop toward Big picture, -1 one stop toward Close-up. A pinch and the arrow keys both come here.
    public func step(_ n: Int) { setStop(stop.moved(by: n)) }

    /// The zoom pill, in Themes. It zooms the canvas to the stop's scale and keeps what is in the middle of the view there.
    public func setThemeStop(_ s: ZoomStop) {
        guard s != themeStop else { return }
        themeStop = s
        canvas.stopChanged(s.rawValue - 1)
    }
    /// The pill works in the Timeline, and in Themes once there is a canvas to zoom. Not in Arrange.
    public var zoomPillEnabled: Bool { zoomEnabled && (mode == .timeline || (mode == .themes && !themes.isEmpty)) }

    // MARK: themes (PRD 5.9, worked out from the items)

    /// The items of a theme that still exist in the project, newest first.
    public func items(of theme: LibraryTheme) -> [Item] {
        let byID = Dictionary(uniqueKeysWithValues: scopeItems.map { ($0.id, $0) })
        return theme.items.compactMap { byID[$0] }
    }
}
