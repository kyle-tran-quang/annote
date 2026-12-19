import Foundation
import Observation
import ImageIO
import AnnoteCore

/// `undo` is the message after a delete, with an Undo button. It lasts as long as the delete can be undone (`NoteRules.undoSeconds`).
public enum IslandView: Equatable { case collapsed, peek, selecting, card, panel, error(IslandError), confirm(String), nudge(Int), undo(String) }
public enum PanelTab: String, Equatable { case timeline, summary }
public enum IslandError: Equatable {
    case screenOff, captureFailed, saveFailed, deleteFailed, undoFailed, paused, folderMissing
    case cornerTaken(corner: Corner, action: String)
    public var text: String {
        switch self {
        case .screenOff: Words.screenOff
        case .captureFailed: Words.captureFailed
        case .saveFailed: Words.saveFailed
        case .deleteFailed: Words.Library.deleteFailed
        case .undoFailed: Words.Library.undoFailed
        case .paused: Words.paused
        case .folderMissing: Words.Library.saveFolderMissing
        case .cornerTaken(let c, let a): Words.cornerTaken(c.title, a)
        }
    }
    public var fix: String? { self == .screenOff ? Words.resetScreen : self == .folderMissing ? Words.openSettings : nil }
}

/// Settings, Display. `off` is about hover only (owner, 2026-12-10): the island is drawn as Automatic draws it, and still opens for the save
/// shortcut, the hot corner and a click. What it turns off is the peek that hovering used to open. Keep it last: the picker follows `allCases`.
public enum DisplayStyle: String, Codable, CaseIterable, Sendable { case automatic, notch, island, off }

/// The product's state. UI reads it and calls its methods. It never touches AppKit, so the whole save flow is checked against fakes.
@MainActor @Observable
public final class AppModel {
    // services
    let vault: Vault
    let clipboard: Clipboard, front: FrontApp, capture: ScreenCapture, hotkeys: HotkeyRegistrar
    let systemShortcuts: SystemShortcutReader, corners: CornerReader, scheduler: Scheduler
    let defaults: UserDefaults
    public var now: () -> Date = { Date() }
    /// Called at the end of `closeCard` with the item's number and whether the comment was copied. Not called by Delete, which removes the item.
    /// First run listens here to know the person's first save is done (FirstRun.swift). Nothing else uses it.
    @ObservationIgnored public var onCardClosed: ((_ id: Int, _ copied: Bool) -> Void)?
    /// Plays first run again (Settings, About, View tutorial: owner, 2026-12-17). Set by the app, which owns the first-run window. Until it
    /// is set the button does nothing, which is what the checks see.
    @ObservationIgnored public var viewTutorial: () -> Void = {}
    /// Which models this Mac has and which one Ask uses (PRD 5.12). One for the app, so Settings and the Ask pane always agree.
    @ObservationIgnored public lazy var models = ModelHub(defaults: defaults)

    // what the island shows
    public private(set) var view: IslandView = .collapsed
    public private(set) var cardItemID: Int?
    public var draft = ""
    public private(set) var cardHasKeyboard = false
    /// A word that replaces the card's key hint for a moment: "Copied" after Copy only, "Image copied" after a click on the picture (owner,
    /// 2026-12-12). Cleared by the timer, and whenever the card opens or closes.
    public private(set) var cardStatus: String?
    public var tab: PanelTab = .timeline
    public var panelDraft = ""
    public var editingID: Int?
    public var editDraft = ""
    public var weekOffset = 0

    // data
    public private(set) var projects: [Project] = []
    public private(set) var items: [Item] = []
    public private(set) var activeProject = ""
    public var libraryProject: String?               // nil means All projects. Does not change the active project (PRD 5.6)

    // settings
    public private(set) var hotkey: Hotkey
    public private(set) var hotkeyProblem: HotkeyProblem?
    /// The problem the shortcut notice window shows (owner, 2026-12-12: the island line vanished too fast). Set when the saved shortcut
    /// cannot work. It stays until the person closes the window or the problem goes away. A closed notice is not raised again for the same problem.
    public private(set) var hotkeyNotice: HotkeyProblem?
    /// A closed notice is remembered across launches (owner, 2026-12-12: the "next input source" notice came back at every launch, for a
    /// shortcut the person had already decided to keep). It names the shortcut and the problem, so a different shortcut, or a different
    /// problem with the same one, is raised again. It is forgotten when the problem goes away or a working shortcut is assigned.
    private static let noticeClosedKey = "hotkeyNoticeClosed"
    @ObservationIgnored private var hotkeyNoticeClosed: String? {
        get { defaults.string(forKey: Self.noticeClosedKey) }
        set { if let newValue { defaults.set(newValue, forKey: Self.noticeClosedKey) } else { defaults.removeObject(forKey: Self.noticeClosedKey) } }
    }
    private func noticeKey(_ p: HotkeyProblem) -> String { "\(hotkey.display)|\(p.key)" }
    /// The person closed the notice window.
    public func closeHotkeyNotice() { if let p = hotkeyNotice { hotkeyNoticeClosed = noticeKey(p) }; hotkeyNotice = nil }
    private func raiseHotkeyNotice(_ p: HotkeyProblem) { if hotkeyNoticeClosed != noticeKey(p) { hotkeyNotice = p } }
    private func clearHotkeyNotice() { hotkeyNotice = nil; hotkeyNoticeClosed = nil }

    /// Screen Recording is asked once per version of the app (owner, 2026-12-12: it must not ask again and again). macOS lists an app in the
    /// Screen Recording pane only after it has asked, and a rebuilt app with an ad hoc signature is a new entry, so a new version may ask
    /// once more. Inside one version a save with no grant shows the island error, whose button opens System Settings. Returns true when
    /// this call asked. ASSUMED, not run: that one ask per version is enough for macOS to list the app.
    public var screenAsked: Bool { defaults.string(forKey: "screenAskedVersion") == Self.appVersion }
    static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
    @discardableResult func askScreenOnce() -> Bool {
        guard !screenAsked else { return false }
        defaults.set(Self.appVersion, forKey: "screenAskedVersion")
        capture.resetPermission()        // not just an ask: after an update a stale entry makes a plain ask show nothing
        return true
    }
    /// The island error's button and the Settings row's button while access is off. Always acts, whatever was asked before.
    public func resetScreenAccess() {
        defaults.set(Self.appVersion, forKey: "screenAskedVersion")
        capture.resetPermission()
    }
    /// Speech Recognition and Microphone, for the first-run permissions step. Replaceable so the checks never reach the real prompts.
    @ObservationIgnored var voiceAccess: VoiceAccess = SystemVoiceAccess()
    public private(set) var corner: Corner?
    public private(set) var cornerStatuses: [CornerStatus] = []
    public private(set) var display: DisplayStyle
    public private(set) var paused: Bool
    /// Hover and click on the notch or island. On unless the user turned it off in the menu bar menu. Off: hovering shows no peek and a click on
    /// the collapsed island does nothing. The hotkey, the hot corner, and a card, error or nudge already on screen are not affected.
    public private(set) var notchGestures: Bool
    /// Whether hovering the collapsed island opens the peek. Both the menu bar's Notch gestures and Display Off can turn it off.
    public var hoverOpensPeek: Bool { notchGestures && display != .off }
    /// Autohide (owner, 2026-12-12): on a screen with no notch the resting island is not drawn. The pointer resting at the top middle
    /// shows it, and it hides again when the pointer leaves. On by default, and only ever applies on a screen with no notch.
    public private(set) var hideWhenIdle: Bool
    /// Written only by the island's controller, which knows the screen. False until then, so a model with no island (the checks, first
    /// run, a render) never hides anything.
    public var islandOnNotchlessScreen = false
    public private(set) var islandRevealed = false
    /// Whether the resting pill is not drawn. Notch gestures do not matter here (owner, 2026-12-12: "disabling notch/island gestures gets
    /// the island pill persist on display. I don't want that"). They used to keep the pill drawn so it could never be out of reach. Now
    /// turning them off on a screen with no notch hides it. The way back is the save shortcut, the hot corner or the menu bar icon.
    public var hidesIdleIsland: Bool { hideWhenIdle && islandOnNotchlessScreen }
    /// Whether the reveal strip at the top middle is watched. Showing the pill by resting the pointer is a hover gesture, so it is off
    /// with the rest of them: gestures off means the pill only appears for a save, an error or a nudge.
    public var watchesReveal: Bool { hidesIdleIsland && notchGestures }
    /// Draw nothing. Every state but the resting one is on screen whatever this says, so a save, a nudge or an error never waits for a reveal.
    public var islandHidden: Bool { view == .collapsed && hidesIdleIsland && !islandRevealed }
    public func revealIsland() { guard watchesReveal, view == .collapsed || view == .peek else { return }; islandRevealed = true }
    public func unrevealIsland() { islandRevealed = false }
    public func setHideWhenIdle(_ on: Bool) { hideWhenIdle = on; defaults.set(on, forKey: "hideIdleIsland"); islandRevealed = false }
    /// The nudge (Nudge.swift, PRD 5.20). Off until the person turns it on in Settings (owner, 2026-12-17). It replaces the reminder.
    public private(set) var nudgeOn: Bool
    /// What the rules remember: active minutes, how many showed today, and any quiet period. Kept in preferences, so a relaunch keeps it.
    @ObservationIgnored var nudgeState: Nudge.State
    /// When the first change not yet written to a project's DECISIONS.md happened, so a steady stream of changes still writes (PRD 5.26).
    @ObservationIgnored var contextFirstChange: Date?
    /// Whether the Library window puts an icon in the Dock while it is open (DockIcon.swift). On unless the user turned it off.
    public private(set) var dockIcon: Bool
    /// Seconds since the user last pressed a key anywhere. The real value is `CGEventSource.secondsSinceLastEventType`, which needs no permission.
    /// UNVERIFIED on this Mac: that it reports keystrokes made in other apps while Annote is in the background.
    public var secondsSinceKey: () -> Double = { 1000 }
    /// Seconds since any key, click, scroll or pointer movement, in any app. The real value is `CGEventSource.secondsSinceLastEventType` with
    /// the any-input type, which needs no permission and says only that something happened. UNVERIFIED on this Mac with a real keyboard and
    /// mouse: the probe ran from a shell with no one at the machine.
    public var secondsSinceInput: () -> Double = { 1000 }
    public private(set) var systemList: [SystemShortcut] = []

    public init(vault: Vault, clipboard: Clipboard, front: FrontApp, capture: ScreenCapture, hotkeys: HotkeyRegistrar,
                systemShortcuts: SystemShortcutReader, corners: CornerReader, scheduler: Scheduler, defaults: UserDefaults) {
        self.vault = vault; self.clipboard = clipboard; self.front = front; self.capture = capture; self.hotkeys = hotkeys
        self.systemShortcuts = systemShortcuts; self.corners = corners; self.scheduler = scheduler; self.defaults = defaults
        hotkey = (defaults.data(forKey: "hotkey").flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) }) ?? .default
        display = DisplayStyle(rawValue: defaults.string(forKey: "display") ?? "") ?? .automatic
        paused = defaults.bool(forKey: "paused")
        notchGestures = defaults.object(forKey: "notchGestures") as? Bool ?? true
        hideWhenIdle = defaults.object(forKey: "hideIdleIsland") as? Bool ?? true
        // The reminder became the nudge (owner, 2026-12-17). Someone who had the reminder on keeps a nudge on, and its old keys are removed.
        let hadReminder = defaults.integer(forKey: "reminderMinutes") > 0
        let on = defaults.object(forKey: "nudge") as? Bool ?? hadReminder
        nudgeOn = on
        nudgeState = defaults.data(forKey: "nudgeState").flatMap { try? JSONDecoder().decode(Nudge.State.self, from: $0) } ?? Nudge.State()
        for k in ["reminderMinutes", "reminderStart", "reminderEnd", "reminderWeekends"] { defaults.removeObject(forKey: k) }
        if defaults.object(forKey: "nudge") == nil, on { defaults.set(true, forKey: "nudge") }
        dockIcon = defaults.object(forKey: "dockIcon") as? Bool ?? true
        corner = defaults.string(forKey: "corner").flatMap(Corner.init(rawValue:))
    }

    /// Reads the vault from disk, makes the first project on first run, registers the hotkey and reads the system lists.
    public func start() {
        do {
            try vault.reload()
            if vault.projects.isEmpty { try vault.createProject("My project") }
        } catch { islandRevealed = false; view = .error(.saveFailed) }
        refresh()
        activeProject = vault.projects.contains { $0.id == defaults.string(forKey: "active") } ? defaults.string(forKey: "active")! : (vault.projects.first?.id ?? "")
        if !paused { applyHotkey() }
        refreshSystem()
        if nudgeOn { armNudgeTimer() }
        noteContextChange()        // catches up: a project whose file is missing or behind is written, and one that is current is left alone
    }

    func refresh() { projects = vault.projects; items = vault.items; noteContextChange() }

    // MARK: derived

    public var activeName: String { projects.first { $0.id == activeProject }?.name ?? "" }
    public func name(of project: String) -> String { projects.first { $0.id == project }?.name ?? project }
    public var cardItem: Item? { cardItemID.flatMap { id in items.first { $0.id == id } } }
    public var activeItems: [Item] { items.filter { $0.project == activeProject } }
    public var shownWeek: WeekID { WeekID(now()).shifted(weekOffset) }
    public func items(in week: WeekID, project: String? = nil) -> [Item] { items.filter { $0.project == (project ?? activeProject) && WeekID($0.created) == week } }
    public var digest: Digest { Digest(items(in: shownWeek)) }
    public var summaryText: String { digest.markdown(week: shownWeek, project: activeName) }
    public func comment(_ i: Item) -> String { Comment.make(i, vault: vault.root) }
    public var isCornerActive: Bool { corner != nil }
    /// What the hover state says the hotkey will save. Names the app, never the clipboard.
    public var doesNow: String { front.bundleID == "com.figma.Desktop" ? Words.doesFigma : Words.doesImage }

    // MARK: settings

    public func setActive(_ id: String) { guard projects.contains(where: { $0.id == id }) else { return }; activeProject = id; defaults.set(id, forKey: "active") }
    public func setDisplay(_ d: DisplayStyle) {
        display = d; defaults.set(d.rawValue, forKey: "display")
        if !hoverOpensPeek, view == .peek { view = .collapsed }
    }
    /// Settings, Nudge. Turning it on starts a fresh count, so minutes worked before it was on never show up in its first line.
    public func setNudge(_ on: Bool) {
        guard on != nudgeOn else { return }
        nudgeOn = on; defaults.set(on, forKey: "nudge")
        nudgeState = Nudge.State(); saveNudgeState()
        if on { armNudgeTimer() } else { scheduler.cancel("nudge"); if case .nudge = view { view = .collapsed } }
    }
    private func saveNudgeState() { defaults.set(try? JSONEncoder().encode(nudgeState), forKey: "nudgeState") }
    func armNudgeTimer() {
        scheduler.cancel("nudge")
        guard nudgeOn else { return }
        scheduler.after(60, "nudge") { [weak self] in self?.checkNudge(); self?.armNudgeTimer() }
    }
    /// The newest save in any project. nil when nothing was ever saved, and then nothing is overdue.
    var lastSave: Date? { items.map(\.created).max() }
    /// One check a minute. Counts the minute if the person was at the machine, and shows the nudge when the rules say so and the island is
    /// quiet. It never replaces a card, a panel, a screenshot selection, an error or the hover state, and never takes the keyboard (the
    /// island is a non-activating panel).
    func checkNudge() {
        guard nudgeOn else { return }
        let ready = view == .collapsed && !isBusy && !paused
        let m = Nudge.tick(&nudgeState, now: now(), idle: secondsSinceInput(), sinceKey: secondsSinceKey(), lastSave: lastSave, ready: ready)
        saveNudgeState()
        if let m { show(.nudge(m)) }
    }
    /// Dismiss closes it and keeps it quiet for the rest of today. Two days in a row, and it stays quiet for a week (Nudge.swift).
    public func dismissNudge() {
        Nudge.dismiss(&nudgeState, now: now()); saveNudgeState()
        if case .nudge = view { view = .collapsed }
    }
    public func setDockIcon(_ on: Bool) { dockIcon = on; defaults.set(on, forKey: "dockIcon") }
    public func setNotchGestures(_ on: Bool) {
        notchGestures = on; defaults.set(on, forKey: "notchGestures")
        if !on { islandRevealed = false }
        if !on, view == .peek { view = .collapsed }
    }
    public func setPaused(_ p: Bool) {
        paused = p; defaults.set(p, forKey: "paused")
        if p { hotkeys.unregister() } else if hotkeyProblem == nil || hotkeyProblem == .needsModifier { applyHotkey() }
    }
    /// First run and Settings. Goes through the same rename as the Library, so a name another project has is refused here too.
    public func renameActive(_ name: String) { rename(project: activeProject, to: name) }

    /// Renames any project and its folder in Finder (PRD 5.18). Returns the project's id afterwards, which is a new one whenever the folder
    /// moved: the id is the folder name. nil, and nothing written or moved, when the name is empty, taken by another project, or the
    /// folder or project.json cannot be written (the Library says so). A name that differs only in case or spacing is another project's name.
    @discardableResult
    public func rename(project id: String, to raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, projects.contains(where: { $0.id == id }),
              !projects.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(t) == .orderedSame }) else { return nil }
        // A project deleted in the last 6 seconds keeps its folder name for Undo, which refuses to restore over a folder that is there.
        let new: String
        do { new = try vault.renameProject(id, to: t, avoiding: deletedProject.map { [$0.id] } ?? []) }
        catch { tellLibrary(Words.Library.renameFailed); return nil }
        refresh()
        if new != id { follow(renamed: id, to: new) }
        return new
    }

    /// Everything the model holds by folder name moves to the new one. Item files, themes, stories and Hand off folders were inside the
    /// folder and moved with it. Names that other types hold are told through `onProjectRenamed`.
    private func follow(renamed old: String, to new: String) {
        if activeProject == old { activeProject = new; defaults.set(new, forKey: "active") }
        if libraryProject == old { libraryProject = new }
        // A deleted item that Undo would bring back must go to the folder that exists now, not recreate the old one.
        deletedItems = deletedItems.map { var d = $0; if d.item.project == old { d.item.project = new }; return d }
        for f in renameObservers { f(old, new) }
    }
    @ObservationIgnored private var renameObservers: [(String, String) -> Void] = []
    /// For types that keep a project's id in a draft or a controller (the Library). Called with the old id and the new one, after the model
    /// has followed. The closure should hold its owner weakly: there is no way to remove it.
    public func onProjectRenamed(_ f: @escaping (String, String) -> Void) { renameObservers.append(f) }

    /// The About text of a project (PRD 5.14). Empty when there is none.
    public func about(of project: String) -> String { projects.first { $0.id == project }?.about ?? "" }
    /// Saves the About text. False, and the island says the save failed, when project.json cannot be written.
    /// Only `projects` is refreshed: the items did not change, and the Library must not redraw its timeline on every pause in typing.
    @discardableResult
    public func setAbout(_ text: String, in project: String) -> Bool {
        do { try vault.setAbout(project, text) } catch { tell(.saveFailed); return false }
        projects = vault.projects
        noteContextChange()
        return true
    }
    public func newProject(_ name: String) { if let p = try? vault.createProject(name) { refresh(); setActive(p.id) } }

    /// The island's project menu has "New project" (owner, 2026-12-17). A menu entry cannot hold a text field, so choosing it turns the
    /// project's name in the card or panel header into a name field. Return makes the project (`submitNewProject`), Esc closes the field and
    /// nothing else (`KeyRouter`). The field is not kept across views: any change of the island's view drops it and what was typed.
    public var namingProject = false
    public var projectDraft = ""

    /// Opens the name field. On a card that has not got the keyboard (a corner save), choosing the entry is the click that asks for it.
    public func beginNewProject() {
        guard view == .card || view == .panel else { return }
        projectDraft = ""; namingProject = true
        if view == .card { cardClicked() }
    }
    /// Closes the field. The idle timer fired once while it was open and did nothing, so an empty card asks for it again now.
    public func cancelNewProject() { let was = namingProject; dropNewProject(); if was { armIdle() } }
    private func dropNewProject() { namingProject = false; projectDraft = "" }
    /// Makes the project and makes it the active one, as in the Library. From a card the item moves into it too, as for any other choice in
    /// the card's menu. An empty name makes nothing and keeps the field open. A project that cannot be written closes the field and says so.
    @discardableResult
    public func submitNewProject() -> Bool {
        let name = projectDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard namingProject, !name.isEmpty else { return false }
        let before = Set(projects.map(\.id))
        newProject(name)
        let made = projects.first { !before.contains($0.id) }
        cancelNewProject()
        guard let made else { tell(.saveFailed); return false }
        if view == .card { moveCardItem(to: made.id) }
        return true
    }

    public func refreshSystem() {
        systemList = systemShortcuts.read()
        cornerStatuses = HotCornerRule.all(corners.read())
        // PRD 5.1: if macOS takes our corner later, ours turns off and says so.
        if let c = corner, let s = cornerStatuses.first(where: { $0.corner == c }), let action = s.macAction {
            corner = nil; defaults.removeObject(forKey: "corner")
            tell(.cornerTaken(corner: c, action: action))
        }
        // The saved shortcut may have been taken by macOS since last time. Say so once per new problem, not on every refresh.
        if let p = HotkeyRule.validate(hotkey, system: systemList), case .macOS = p {
            if hotkeyProblem != p { hotkeyProblem = p; raiseHotkeyNotice(p) }
        } else if let old = hotkeyProblem, case .macOS = old { hotkeyProblem = nil; clearHotkeyNotice() }
    }

    /// Returns the problem, or nil when the new shortcut is now live. A failed attempt keeps the old shortcut.
    @discardableResult
    public func assignHotkey(_ h: Hotkey) -> HotkeyProblem? {
        refreshSystemListOnly()
        if let p = HotkeyRule.validate(h, system: systemList) { return p }
        if let p = hotkeys.register(h, handler: { [weak self] in self?.hotkeyPressed() }) { return p }
        hotkey = h; hotkeyProblem = nil; clearHotkeyNotice()
        defaults.set(try? JSONEncoder().encode(h), forKey: "hotkey")
        return nil
    }
    public func resetHotkey() -> HotkeyProblem? { assignHotkey(.default) }
    private func refreshSystemListOnly() { systemList = systemShortcuts.read() }
    private func applyHotkey() {
        if let p = hotkeys.register(hotkey, handler: { [weak self] in self?.hotkeyPressed() }) { hotkeyProblem = p; raiseHotkeyNotice(p) }
    }

    public func setCorner(_ c: Corner?) {
        refreshSystem()
        if let c { guard cornerStatuses.first(where: { $0.corner == c })?.isFree == true else { return }; defaults.set(c.rawValue, forKey: "corner") }
        else { defaults.removeObject(forKey: "corner") }
        corner = c
    }

    // MARK: transitions

    /// A message that arrived while the user was typing. It waits and shows when the island is next idle. A card with text never closes by itself.
    private(set) var waitingError: IslandError?
    /// Whether the island is somewhere the user is working. An error from the system must not replace it.
    var isBusy: Bool { view == .card || view == .panel || view == .selecting }
    func tell(_ e: IslandError) {
        if isBusy { waitingError = e } else { show(.error(e)) }
    }

    /// An error stays until the person acts on it (owner, 2026-12-12: "island action needs to be persistent, remove the set interval"):
    /// Dismiss, its fix button, or another island state taking its place. Only the two things with no button of their own are timed: the
    /// "Saved" toast, which is a status and not an action, and the nudge, which is an unprompted nudge that must not nag.
    func show(_ v: IslandView) {
        scheduler.cancel("idle"); scheduler.cancel("toast"); scheduler.cancel("error")
        dropNewProject()
        view = v
        if v != .collapsed { islandRevealed = false }       // whatever shows now is on screen anyway, and afterwards the island hides again
        if !isBusy, let e = waitingError, v == .collapsed { waitingError = nil; view = .error(e); return }
        switch v {
        // Through show(), so an error that arrived while the toast was up still surfaces when it ends.
        case .confirm: scheduler.after(NoteRules.toastSeconds, "toast") { [weak self] in if case .confirm = self?.view { self?.show(.collapsed) } }
        // The delete message stays as long as the delete can be undone, and then goes the way a toast does. Another state replacing it cancels this.
        case .undo: scheduler.after(NoteRules.undoSeconds, "toast") { [weak self] in if case .undo = self?.view { self?.show(.collapsed) } }
        // The nudge goes away by itself. That is not a dismissal: it counts as shown, and the next one needs another stretch of work.
        case .nudge: scheduler.after(NoteRules.errorSeconds, "error") { [weak self] in if case .nudge = self?.view { self?.view = .collapsed } }
        default: break
        }
    }
    /// An empty card with the pointer away hands the keyboard back after a while (AGENTS.md). It no longer closes (owner, 2026-12-12: the
    /// island needs to stay until the person acts on it). The card then says "Click the note to type." and is closed by Save, Delete, Esc
    /// is not live without the keyboard, so any click away closes it too.
    func armIdle(_ s: Double = NoteRules.idleSeconds) {
        scheduler.cancel("idle")
        guard view == .card, cardHasKeyboard else { return }
        scheduler.after(s, "idle") { [weak self] in
            guard let self, self.view == .card, self.cardHasKeyboard, !self.holdIdle, !self.namingProject, NoteRules.shouldIdleClose(draft: self.draft, pointerInside: self.pointerInside) else { return }
            self.cardHasKeyboard = false
        }
    }
    public var pointerInside = false
    /// True while the microphone is open or its permission prompt is up. An empty card then does not hand the keyboard back.
    public var holdIdle = false
    public func pointerEntered() { pointerInside = true; if view == .collapsed, hoverOpensPeek { view = .peek }; if view == .card { scheduler.cancel("idle") } }
    public func pointerLeft() { pointerInside = false; if view == .peek { view = .collapsed }; if view == .card { armIdle(NoteRules.hoverRearmSeconds) } }

    // MARK: save

    /// The hotkey, a click on the screenshot item, or the corner. While the card is open it keeps the note and closes (AGENTS.md).
    public func hotkeyPressed() { trigger(viaCorner: false) }
    public func cornerFired() { trigger(viaCorner: true) }

    private var saving = false
    func trigger(viaCorner: Bool) {
        if paused { show(.error(.paused)); return }
        if view == .card { closeCard(.save); return }
        if view == .selecting || saving { return }
        if !vault.isAvailable { show(.error(.folderMissing)); return }
        saving = true
        flushPanelNote()
        let keyboard = !viaCorner || NoteRules.cornerTakesKeyboard(secondsSinceKey: secondsSinceKey())
        let req = SelectionRequest(frontApp: front.name, frontWindow: front.windowTitle, takesKeyboard: keyboard)
        // PRD 5.4: Frame only when Figma is in front AND the clipboard holds a Figma link with node-id. Read once, now.
        let link = front.bundleID == "com.figma.Desktop" ? clipboard.readString().flatMap(FigmaLink.parse) : nil
        guard capture.hasPermission else { askScreenOnce(); saving = false; show(.error(.screenOff)); return }
        show(.selecting)
        Task { @MainActor in
            let outcome = await self.capture.select(req)
            self.saving = false
            switch outcome {
            case .cancelled: self.show(.collapsed)
            case .noPermission: self.show(.error(.screenOff))
            case .failed: self.show(.error(.captureFailed))
            // A Figma link read at the hotkey belongs to the Figma window then. If the person went elsewhere before choosing, it is not in the shot.
            case .saved(let shot): self.save(shot: shot, link: shot.leftFrontApp ? nil : link, keyboard: keyboard)
            }
        }
    }

    func save(shot: Shot, link: FigmaLink?, keyboard: Bool) {
        let t = now()
        do {
            let it: Item
            if let link {
                it = try vault.add(kind: .frame, title: link.fileName.isEmpty ? "Figma frame" : link.fileName,
                                   props: Props(link: link.url, file: link.fileName.isEmpty ? nil : link.fileName), image: shot.png, project: activeProject, created: t)
            } else {
                it = try vault.add(kind: .image, title: "Screenshot of \(shot.app)", props: Props(app: shot.app, window: shot.window, size: shot.size),
                                   image: shot.png, project: activeProject, created: t)
            }
            refresh(); openCard(it.id, keyboard: keyboard)
        } catch { show(.error(.saveFailed)) }
    }

    func openCard(_ id: Int, keyboard: Bool) {
        cardItemID = id; draft = ""; clearCardStatus(); cardHasKeyboard = keyboard
        show(.card); armIdle()
    }

    /// The user clicked into the note after a corner trigger that did not take the keyboard.
    public func cardClicked() { if view == .card { cardHasKeyboard = true; scheduler.cancel("idle") } }
    public func draftChanged() { if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { armIdle() } else { scheduler.cancel("idle") } }

    /// Return, the Save button, clicking away and the hotkey keep the text. Esc drops it. `copy` is ⌘Return or "Save and copy".
    /// A close that is the person saving says "Saved" for a moment (owner, 2026-12-12: "saving needs a quick status"). Esc is a dismissal and
    /// says nothing. `announce: false` is for the app closing the card on its way to something else (the panel, a move, a screenshot).
    public func closeCard(_ mode: CloseMode, copy: Bool = false, announce: Bool = true) {
        guard view == .card, let id = cardItemID else { return }
        if let n = NoteRules.noteToStore(mode, draft: draft) { try? vault.setNote(id, n) }
        refresh()
        let it = items.first { $0.id == id }
        if copy, let it { clipboard.write(comment(it)) }
        draft = ""; cardItemID = nil; cardHasKeyboard = false; clearCardStatus()
        if copy { show(.confirm(Words.savedCopied)) }
        else if announce, mode == .save { show(.confirm(Words.saved)) }
        else { show(.collapsed) }
        onCardClosed?(id, copy)
    }

    /// Delete, in red on the card (owner, 2026-12-12: "Undo" read as unclear). Removes what this card saved, to the Trash, and the Library's
    /// Undo bar can bring it back for 6 seconds. A button, never a key (AGENTS.md). A failed write keeps the card and says so.
    public func deleteCardItem() {
        guard view == .card, let id = cardItemID, let gone = items.first(where: { $0.id == id }) else { return }
        guard delete(id) else { tell(.deleteFailed); return }
        draft = ""; cardItemID = nil; cardHasKeyboard = false; clearCardStatus()
        // "Note deleted" with an Undo button (owner, 2026-12-18), for as long as the delete can be undone. Another kind keeps the word it had.
        show(.undo(gone.kind == .note ? Words.noteDeleted : Words.deleted))
    }
    /// The island's Undo button: brings back the newest deleted item and closes the message. If the Library's bar already brought it back
    /// there is nothing to restore and the message just closes. A restore that fails stays on the island as an error with its own words.
    public func undoFromIsland() {
        guard case .undo = view else { return }
        let restored = deletedItems.isEmpty || undoDelete() != nil
        show(.collapsed)
        if !restored { tell(.undoFailed) }
    }
    public func saveAndCopyCard() { closeCard(.save, copy: true) }

    /// Before the app quits to install an update (owner, 2026-12-12). Whatever is typed in the island is kept, as for a click away: the card
    /// saves its note, the panel keeps both of its fields. Nothing is asked and nothing is lost. Idle states have nothing to keep.
    public func closeForUpdate() {
        switch view {
        case .card: closeCard(.save, announce: false)
        case .panel: closePanel(keepText: true)
        default: break
        }
    }

    /// "Copy only" in the Save menu. It copies the comment as it would read with the typed note, and keeps the card open and the item as it
    /// is: nothing is saved, nothing closes, the keyboard and the draft stay. Saying so in the header for a moment is the only change.
    public func copyCardOnly() {
        guard view == .card, var it = cardItem else { return }
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { it.note = t }
        clipboard.write(comment(it))
        setCardStatus(Words.copied)
    }
    /// A click on the picture on the card. It puts the image on the clipboard and leaves the island open (owner, 2026-12-12). A write, never
    /// a read. It does not take the keyboard. Nothing happens for an item with no picture.
    @discardableResult
    public func copyCardImage() -> Bool {
        guard view == .card, let it = cardItem, copyImage(it, announce: false) else { return false }
        setCardStatus(Words.imageCopied)
        return true
    }
    private func setCardStatus(_ s: String) {
        cardStatus = s
        scheduler.after(NoteRules.toastSeconds, "cardStatus") { [weak self] in self?.cardStatus = nil }
    }
    private func clearCardStatus() { cardStatus = nil; scheduler.cancel("cardStatus") }

    /// The card's project menu. It moves this item and makes that project the one saves go to, so the choice is kept: the next hotkey save,
    /// the panel title and the Library all agree with what the user just picked. The same project again changes nothing.
    public func moveCardItem(to project: String) {
        guard let id = cardItemID, projects.contains(where: { $0.id == project }) else { return }
        if items.first(where: { $0.id == id })?.project != project {
            do { try vault.move(id, to: project) } catch { tell(.saveFailed); return }
            refresh()
        }
        setActive(project)
    }

    /// Moves one item to another project (the Library's menu and drag and drop). The picture goes with it. Item numbers do not change.
    /// False, and nothing moved, when the item or project is unknown or the item is already there. A failed write is told in the Library.
    /// It does not change the active project: the user is arranging, not saving.
    @discardableResult
    public func move(_ id: Int, to project: String) -> Bool {
        guard let it = items.first(where: { $0.id == id }), it.project != project, projects.contains(where: { $0.id == project }) else { return false }
        if let c = cardItem, c.id == id { closeCard(.save, announce: false) }
        do { try vault.move(id, to: project) } catch { tellLibrary(Words.Library.moveItemFailed); return false }
        refresh()
        return true
    }

    // MARK: thumbnail

    /// What stands for a project in the Library: the picture the user chose, else the newest item that has one. nil gives the letter tile.
    public func thumbnailURL(of project: String) -> URL? {
        if let p = projects.first(where: { $0.id == project }), let u = vault.coverURL(p) { return u }
        return items.first { $0.project == project && $0.image != nil }.flatMap { vault.shownImageURL($0) }
    }
    /// True when the user chose the picture. False means automatic.
    public func hasChosenThumbnail(_ project: String) -> Bool { projects.first { $0.id == project }.map { vault.coverURL($0) != nil } ?? false }
    /// The project's own pictures, newest first, for the thumbnail picker.
    public func images(in project: String) -> [Item] { items.filter { $0.project == project && $0.image != nil } }

    /// Uses one of the project's own item pictures, or nil for automatic. False when the item is not an item of that project with a picture.
    @discardableResult
    public func setThumbnail(of project: String, to item: Item?) -> Bool {
        if let item, item.project != project || item.image == nil { return false }
        do { try vault.setCover(project, to: item?.image) } catch { tellLibrary(Words.Library.thumbnailFailed); return false }
        projects = vault.projects
        return true
    }
    /// Uses an image file the user chose. It is read, converted to PNG like any image added by hand, and copied into the project.
    /// The original is never moved or changed. False when macOS cannot read the file as a whole image, or the copy cannot be written.
    public func setThumbnail(of project: String, fromFile url: URL) async -> Bool {
        guard projects.contains(where: { $0.id == project }) else { return false }
        guard let png = await Task.detached(priority: .userInitiated, operation: { ImageImport.png(from: url) }).value else { tellLibrary(Words.Library.thumbnailRefused); return false }
        do { try vault.setCoverImage(project, png: png) } catch { tellLibrary(Words.Library.thumbnailFailed); return false }
        projects = vault.projects
        return true
    }

    // MARK: panel

    public func openPanel(_ tab: PanelTab = .timeline) {
        if view == .card { closeCard(.save, announce: false) }
        self.tab = tab; editingID = nil; weekOffset = 0; show(.panel)
    }
    /// The end of first run: the Timeline opens once, so the person sees their own note in the log. It never takes the keyboard (`KeyRule`:
    /// a panel is key only after a click). Does nothing when Notch gestures are off, or when the island is showing something else.
    public func showFirstSave() {
        // A plain "Saved" toast does not count as busy: the Timeline replaces it. "Saved and copied" does, and still blocks it.
        guard notchGestures, view == .collapsed || view == .confirm(Words.saved) else { return }
        openPanel(.timeline)
    }
    /// `keepText` is every way of leaving that is not "Close" or Esc: clicking away, opening the Library, a click on a row. Both fields keep
    /// what was typed or dictated: the top one becomes a Note, the inline one becomes the row's note (AGENTS.md: clicking away saves what is typed).
    public func closePanel(keepText: Bool) {
        if keepText { submitEdit(); flushPanelNote() } else { panelDraft = "" }
        editingID = nil; show(.collapsed)
    }
    @discardableResult
    public func flushPanelNote() -> Bool {
        let t = panelDraft.trimmingCharacters(in: .whitespacesAndNewlines); panelDraft = ""
        return addNote(t, to: activeProject)
    }
    /// A Note item: the text is both its title and its note. Used by the panel's field and by the Library's Add button.
    /// False when the text is empty or the project is unknown. A write that fails tells the user, like any other save.
    @discardableResult
    public func addNote(_ text: String, to project: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, projects.contains(where: { $0.id == project }) else { return false }
        do { _ = try vault.add(kind: .note, title: t, props: Props(), note: t, project: project, created: now()) }
        catch { tell(.saveFailed); return false }
        refresh()
        return true
    }
    /// What an import of image files did (PRD 5.14). `added` holds the new item numbers in the order the files were given.
    /// `refused` counts files macOS cannot read as a whole image, and `failed` counts files that could not be written.
    public struct ImageImportResult: Equatable, Sendable {
        public var added: [Int] = [], refused = 0, failed = 0
        public init(added: [Int] = [], refused: Int = 0, failed: Int = 0) { self.added = added; self.refused = refused; self.failed = failed }
    }

    /// Adds each file as an Image item in `project`, which is the project in view in the Library and may not be the active one.
    /// One file at a time and in order, so only one decoded picture is in memory. The conversion runs off the main actor (a 24 megapixel
    /// JPEG took 1.6 s) and the write runs on it. An item shows as soon as it is written, which is the only progress there is.
    /// The original file is only read. `paused` is not asked: this is an import into a project the user is looking at, not a save trigger.
    /// No file content is logged.
    public func addImages(_ urls: [URL], to project: String) async -> ImageImportResult {
        var r = ImageImportResult()
        guard projects.contains(where: { $0.id == project }) else { r.refused = urls.count; return r }
        var told = false
        for url in urls {
            let name = url.lastPathComponent
            guard let png = await Task.detached(priority: .userInitiated, operation: { ImageImport.png(from: url) }).value else { r.refused += 1; continue }
            // The project may have been removed while the file was converting. Nothing is written for a project that is not there.
            guard projects.contains(where: { $0.id == project }) else { r.refused += 1; continue }
            do {
                let item = try vault.add(kind: .image, title: ImageImport.title(forFileName: name), props: Props(dropped: name), image: png, note: "", project: project, created: now())
                r.added.append(item.id)
            } catch {
                r.failed += 1
                if !told { told = true; tell(.saveFailed) }
            }
            refresh()
        }
        return r
    }

    /// True when `item` can take a picture of its own: a Note with none. Anything else gets a new Image item instead.
    public func canAttachImage(to id: Int) -> Bool { items.first { $0.id == id }.map { $0.kind == .note && $0.image == nil } ?? false }

    /// Puts one image file on an existing Note, so the picture joins the decision that was already written (PRD 5.16).
    /// Same result type as `addImages`: `added` holds the note's number, `refused` is a file that is not an image, `failed` is a write
    /// that did not work (told once, as in `addImages`). An item that is gone or no longer a Note without a picture changes nothing and counts as neither.
    /// Same conversion as `addImages`, off the main actor. The original file is only read. No file content is logged.
    public func attachImage(_ url: URL, to id: Int) async -> ImageImportResult {
        var r = ImageImportResult()
        guard canAttachImage(to: id) else { return r }
        guard let png = await Task.detached(priority: .userInitiated, operation: { ImageImport.png(from: url) }).value else { r.refused = 1; return r }
        guard canAttachImage(to: id) else { return r }              // the note may have been deleted or filled while the file converted
        do { if try vault.attachImage(id, png: png, dropped: url.lastPathComponent) { r.added = [id] }; refresh() }
        catch { r.failed = 1; tell(.saveFailed) }
        return r
    }

    /// Adds a screenshot or image from the clipboard into `project` (or attaches it to `card` if specified).
    /// Returns the item ID if added/attached, or nil if no valid image on clipboard or write failed.
    @discardableResult
    public func addScreenshotFromClipboard(to project: String, card: Int? = nil) async -> Int? {
        guard projects.contains(where: { $0.id == project }) else { return nil }
        guard let png = clipboard.readImage() else { return nil }
        if let card, canAttachImage(to: card) {
            do {
                if try vault.attachImage(card, png: png, dropped: Words.screenshot) {
                    refresh()
                    return card
                }
            } catch {
                tell(.saveFailed)
                return nil
            }
        }
        let sizeText: String?
        if let src = CGImageSourceCreateWithData(png as CFData, nil),
           let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            sizeText = "\(cg.width) x \(cg.height)"
        } else {
            sizeText = nil
        }
        do {
            let item = try vault.add(
                kind: .image,
                title: Words.screenshot,
                props: Props(app: "Clipboard", size: sizeText),
                image: png,
                note: "",
                project: project,
                created: now()
            )
            refresh()
            return item.id
        } catch {
            tell(.saveFailed)
            return nil
        }
    }

    /// Adds raw image data (e.g. dropped from Photos or a browser) as an Image item in `project`.
    @discardableResult
    public func addImageData(_ data: Data, suggestedName: String? = nil, to project: String) async -> Int? {
        guard projects.contains(where: { $0.id == project }) else { return nil }
        guard let png = await Task.detached(priority: .userInitiated, operation: { ImageImport.png(from: data) }).value else { return nil }
        guard projects.contains(where: { $0.id == project }) else { return nil }
        let fileName = suggestedName ?? Words.screenshot
        let title = ImageImport.title(forFileName: fileName)
        let droppedName = fileName.contains(".") ? fileName : "\(fileName).png"
        let sizeText: String?
        if let src = CGImageSourceCreateWithData(png as CFData, nil),
           let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            sizeText = "\(cg.width) x \(cg.height)"
        } else {
            sizeText = nil
        }
        do {
            let item = try vault.add(
                kind: .image,
                title: title,
                props: Props(size: sizeText, dropped: droppedName),
                image: png,
                note: "",
                project: project,
                created: now()
            )
            refresh()
            return item.id
        } catch {
            tell(.saveFailed)
            return nil
        }
    }

    /// Sets or clears a custom timeline heading for a day or group key.
    @discardableResult
    public func setTimelineHeading(_ key: String, in project: String, to heading: String) -> Bool {
        guard projects.contains(where: { $0.id == project }) else { return false }
        do {
            try vault.setTimelineHeading(project, key: key, heading: heading)
            refresh()
            return true
        } catch {
            tell(.saveFailed)
            return false
        }
    }

    public func timelineHeadings(of project: String) -> [String: String] {
        projects.first(where: { $0.id == project })?.timelineHeadings ?? [:]
    }

    public func submitPanelNote() { flushPanelNote(); tab = .timeline; weekOffset = 0 }
    public func startEdit(_ id: Int) { editingID = id; editDraft = "" }
    /// Esc and the row's Cancel button: drops the text and ends the edit.
    public func cancelEdit() { editingID = nil; editDraft = "" }
    /// The row's Save button is live once there is something to save.
    public var canSaveEdit: Bool { !editDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// Writes a note from the Library (owner, 2026-12-12). Not through `editingID` and `editDraft`, which belong to the island panel's row, so a
    /// Library save never wipes a note half typed there. Trimmed. Empty or unchanged writes nothing, so a note cannot be cleared this way.
    /// Returns true when the stored note now equals the text. A write that fails says so on the island.
    @discardableResult
    public func setNote(_ id: Int, to raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let it = items.first(where: { $0.id == id }) else { return false }
        if it.note == t { return true }
        do { try vault.setNote(id, t); refresh(); return true } catch { tell(.saveFailed); return false }
    }
    public func submitEdit() { if let id = editingID, !editDraft.trimmingCharacters(in: .whitespaces).isEmpty { try? vault.setNote(id, editDraft); refresh() }; editingID = nil; editDraft = "" }
    // MARK: delete and Undo (PRD 5.17, 5.18)

    /// What Undo needs to put an item back: the item as it was (note and star included) and its picture.
    public struct DeletedItem: Equatable { public var item: Item; var image: Data?; var edited: Data? = nil }
    /// A project folder that is in the Trash. `trashed` is where it went, so Undo can move it back.
    public struct DeletedProject: Equatable { public var id: String; public var name: String; public var count: Int; var trashed: URL }
    /// What the one Undo bar says (PRD 5.17). The number or the project name is data, not a fixed word.
    public enum UndoBar: Equatable { case item(Int), project(String) }

    /// A stack: a second delete inside 6 seconds does not lose the first Undo. Each delete restarts the 6 seconds and Undo takes the newest first.
    public private(set) var deletedItems: [DeletedItem] = []
    /// A project has a slot of its own, for 6 seconds. Undo moves the folder back and never changes the active project.
    public private(set) var deletedProject: DeletedProject?
    private var projectIsNewest = false
    /// The newest deleted item, for the Library's Undo bar.
    public var deletedItem: Item? { deletedItems.last?.item }
    /// One inline message in the Library (not the island) when a delete or an Undo fails. Cleared after a few seconds.
    public private(set) var libraryError: String?

    public var undoBar: UndoBar? {
        if projectIsNewest, let p = deletedProject { return .project(p.name) }
        if let i = deletedItems.last { return .item(i.item.id) }
        return deletedProject.map { .project($0.name) }
    }

    func tellLibrary(_ m: String) {
        libraryError = m
        scheduler.after(NoteRules.errorSeconds, "library-error") { [weak self] in self?.libraryError = nil }
    }
    public func dismissLibraryError() { scheduler.cancel("library-error"); libraryError = nil }

    /// Delete from the panel or Library. The item goes to the Trash. The number is never reused (PRD 7). Undo lasts 6 seconds.
    @discardableResult
    public func delete(_ id: Int) -> Bool {
        guard let it = items.first(where: { $0.id == id }) else { return false }
        let image = vault.imageURL(it).flatMap { try? Data(contentsOf: $0) }
        let edited = it.edited.flatMap { e in Vault.isEditPath(e) ? try? Data(contentsOf: vault.root.appendingPathComponent(it.project).appendingPathComponent(e)) : nil }
        do { try vault.trash(id) } catch { tellLibrary(Words.Library.deleteFailed); return false }
        deletedItems.append(DeletedItem(item: it, image: image, edited: edited)); projectIsNewest = false
        refresh()
        scheduler.after(NoteRules.undoSeconds, "undo-delete") { [weak self] in self?.deletedItems = [] }
        return true
    }
    /// Brings back the newest deleted item.
    @discardableResult
    public func undoDelete() -> Int? {
        guard let d = deletedItems.last else { return nil }
        do { try vault.restore(d.item, from: d.item.project, imageData: d.image, editedData: d.edited) } catch { tellLibrary(Words.Library.undoFailed); return nil }
        deletedItems.removeLast()
        if deletedItems.isEmpty { scheduler.cancel("undo-delete") }
        refresh()
        return d.item.id
    }
    /// The Undo bar's button: whichever delete is shown.
    public func undoLast() {
        switch undoBar {
        case .project?: undoDeleteProject()
        case .item?: undoDelete()
        case nil: break
        }
    }

    /// The project that would take over saving if `id` were deleted while it is active: the one holding the newest item, else the first.
    public func replacementProject(afterDeleting id: String) -> Project? {
        let rest = projects.filter { $0.id != id }
        let newest = items.filter { $0.project != id }.max { ($0.created, $0.id) < ($1.created, $1.id) }
        return rest.first { $0.id == newest?.project } ?? rest.first
    }
    /// How many items a delete would remove, for the alert.
    public func itemCount(in project: String) -> Int { items.filter { $0.project == project }.count }
    /// Delete is off on the only project (PRD 5.18).
    public var canDeleteProject: Bool { projects.count > 1 }

    /// The whole folder to the Trash, with its own Undo slot. The caller has already asked (the alert). False and nothing removed on failure.
    /// A note card on an item of that project is saved and closed first. Pending item Undos of that project go. If it was the active
    /// project, saving goes to `replacementProject` (the one time Annote picks the active project). The Library clears its own view.
    @discardableResult
    public func deleteProject(_ id: String) -> Bool {
        guard canDeleteProject, let p = projects.first(where: { $0.id == id }) else { return false }
        let count = itemCount(in: id)
        if let c = cardItem, c.project == id { closeCard(.save) }
        let next = activeProject == id ? replacementProject(afterDeleting: id)?.id : nil
        let place: URL?
        do { place = try vault.deleteProject(id) } catch { tellLibrary(Words.Library.deleteProjectFailed); return false }
        deletedItems.removeAll { $0.item.project == id }
        if deletedItems.isEmpty { scheduler.cancel("undo-delete") }
        refresh()
        if let next { setActive(next) }
        if libraryProject == id { libraryProject = nil }
        scheduler.cancel("undo-project")
        deletedProject = place.map { DeletedProject(id: id, name: p.name, count: count, trashed: $0) }
        projectIsNewest = deletedProject != nil
        if deletedProject != nil { scheduler.after(6, "undo-project") { [weak self] in self?.deletedProject = nil } }
        return true
    }
    @discardableResult
    public func undoDeleteProject() -> String? {
        guard let d = deletedProject else { return nil }
        do { try vault.restoreProject(d.id, from: d.trashed) } catch { tellLibrary(Words.Library.undoFailed); return nil }
        scheduler.cancel("undo-project"); deletedProject = nil
        refresh()
        return d.id
    }

    // MARK: the picture in the note (PRD 5.24)

    /// Puts a styled picture into the note, or with nil takes it out so the saved picture shows again. The saved picture is never changed.
    /// True when the item now shows what was asked. False for an item that is gone or has no picture. It throws nothing and tells nothing:
    /// the picture editor says so in its own footer, so a failed write is never told twice.
    @discardableResult
    public func setEditedPicture(_ id: Int, png: Data?) -> Bool {
        do { let ok = try vault.setEdited(id, png: png); if ok { refresh() }; return ok } catch { return false }
    }

    // MARK: rename, star, copy image (PRD 5.16, 5.17)

    /// Changes the item's title. An empty title keeps the old one. Copy, the Summary and Hand off's log never read it (PRD 5.16).
    @discardableResult
    public func rename(_ id: Int, to raw: String) -> Bool {
        do { let changed = try vault.setTitle(id, raw); if changed { refresh() }; return changed }
        catch { tell(.saveFailed); return false }
    }
    public func setStarred(_ id: Int, _ on: Bool) {
        do { try vault.setStarred(id, on); refresh() } catch { tell(.saveFailed) }
    }
    /// True when the picture is on disk, so the image choices can be offered.
    public func hasImageFile(_ i: Item) -> Bool { vault.imageURL(i).map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
    /// "Copy image" and "Copy image and note" (PRD 5.17). Only Frame and Image, only when the user clicks. Never reads the clipboard.
    /// False, and nothing written, when the picture is missing or when the note was asked for and there is none.
    @discardableResult
    public func copyImage(_ i: Item, withNote: Bool = false, announce: Bool = true) -> Bool {
        guard i.kind == .frame || i.kind == .image, let u = vault.shownImageURL(i), let png = try? Data(contentsOf: u) else { return false }
        var text: String?
        if withNote { guard let t = Comment.imageNote(i) else { return false }; text = t }
        clipboard.write(png: png, text: text)
        if announce { show(.confirm(Words.copied)) }
        return true
    }

    // MARK: a screenshot started in the Library (PRD 5.16)

    /// Runs after the Library is hidden, so the app in front is the user's. Replaceable so checks do not wait.
    public var afterHide: () async -> Void = { try? await Task.sleep(nanoseconds: 150_000_000) }

    /// Add, then Screenshot. Order: check Screen Recording, hide the Library, select, show the Library again on every outcome.
    /// Never reads the clipboard and only makes an Image item, whatever app is in front. Returns the new item's number.
    /// Pause stops this. A missing grant shows the island error and the Library stays.
    public func libraryScreenshot(into project: String, hide: () -> Void, restore: () -> Void) async -> Int? {
        if paused { show(.error(.paused)); return nil }
        guard projects.contains(where: { $0.id == project }), !saving, view != .selecting else { return nil }
        if view == .card { closeCard(.save) }
        guard capture.hasPermission else { askScreenOnce(); show(.error(.screenOff)); return nil }
        saving = true
        hide()
        await afterHide()
        let req = SelectionRequest(frontApp: front.name, frontWindow: front.windowTitle, takesKeyboard: true)
        show(.selecting)
        let outcome = await capture.select(req)
        saving = false
        restore()
        switch outcome {
        case .cancelled: show(.collapsed); return nil
        case .noPermission: show(.error(.screenOff)); return nil
        case .failed: show(.error(.captureFailed)); return nil
        case .saved(let shot):
            do {
                let it = try vault.add(kind: .image, title: "Screenshot of \(shot.app)", props: Props(app: shot.app, window: shot.window, size: shot.size),
                                       image: shot.png, project: project, created: now())
                refresh(); show(.collapsed)
                return it.id
            } catch { show(.error(.saveFailed)); return nil }
        }
    }
    public func copy(_ i: Item) { clipboard.write(comment(i)); show(.confirm(Words.copied)) }
    public func copySummary() { clipboard.write(summaryText); show(.confirm(Words.copied)) }
    public func dismissError() { show(.collapsed) }
    public func reload() { try? vault.reload(); refresh() }
}

// MARK: - save folder (PRD 5.15)

extension AppModel {
    public var saveFolder: URL { vault.root }
    /// "~/Annote" style text for the row in Settings.
    public var saveFolderText: String { (vault.root.path as NSString).abbreviatingWithTildeInPath }
    public var saveFolderMissing: Bool { !vault.isAvailable }

    /// Points Annote at another folder (PRD 5.15). `move` moves the projects and the counter there first. Deletes nothing.
    /// Image paths already pasted into agents point to the old place when files are moved. Known limit.
    /// False, and nothing changed, if the move fails or the folder is the same. The path goes in preferences, never in the vault.
    @discardableResult
    public func changeSaveFolder(to url: URL, move: Bool) -> Bool {
        let dest = url.standardizedFileURL
        guard dest.path != vault.root.standardizedFileURL.path else { return true }
        if move {
            do { try vault.moveEverything(to: dest) } catch { tellLibrary(Words.Library.moveFailed); return false }
        }
        vault.relocate(to: dest)
        defaults.set(dest.path, forKey: Vault.saveFolderKey)
        do { try vault.reload() } catch { islandRevealed = false; view = .error(.saveFailed) }
        refresh()
        // The folder may hold other projects (or none). Keep the active one if it is there, otherwise the first.
        if !projects.contains(where: { $0.id == activeProject }) {
            if projects.isEmpty { _ = try? vault.createProject("My project"); refresh() }
            if let first = projects.first { setActive(first.id) }
        }
        if let l = libraryProject, !projects.contains(where: { $0.id == l }) { libraryProject = nil }
        deletedItems = []; deletedProject = nil
        scheduler.cancel("undo-delete"); scheduler.cancel("undo-project")
        return true
    }
}
