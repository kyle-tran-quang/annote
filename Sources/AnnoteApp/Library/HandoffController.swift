import AppKit
import Observation
import UniformTypeIdentifiers
import AnnoteCore

/// What the Handoff section does. Open (it was "Send") is three steps in this order: write the folder, copy the prompt, open the folder in the chosen app.
/// It never talks to an agent, calls an API or types into a window (PRD 5.10).
/// The system calls are properties, so AnnoteChecks can drive the same code with fakes.
@MainActor @Observable
public final class HandoffController {
    public let model: AppModel
    public let projectID: String
    public var scope: HandoffScope = .everything
    public private(set) var status = ""
    /// The two messages that mean something failed. The rest (Add an app, Already in the list) are notices, so the sheet draws only these in red.
    public var statusIsError: Bool { status == Words.Library.appGone || status == Words.saveFailed }
    public private(set) var targets: [HandoffTarget] = []
    public private(set) var selected: URL?

    @ObservationIgnored public lazy var now: () -> Date = { [model] in model.now() }
    @ObservationIgnored public var reveal: (URL) -> Void = { QuietWindows.reveal($0) }
    /// Opens the folder in the app. Returns an error, or nil when macOS accepted it. NOT VERIFIED: nobody has run this here.
    @ObservationIgnored public var openIn: (URL, URL) async -> Error? = { folder, app in await QuietWindows.open(folder, in: app) }
    /// The file picker, on /Applications. The user chooses a .app and nothing is guessed from its name. NOT VERIFIED: needs a person.
    @ObservationIgnored public var pickApp: () -> URL? = {
        let p = NSOpenPanel()
        p.canChooseFiles = true; p.canChooseDirectories = false; p.allowsMultipleSelection = false
        p.allowedContentTypes = [.application]
        p.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        p.prompt = Words.Library.addApp
        return QuietWindows.runModal(p) ? p.url : nil
    }

    @ObservationIgnored private let store: HandoffTargets

    public init(model: AppModel, projectID: String) {
        self.model = model; self.projectID = projectID
        store = HandoffTargets(defaults: model.defaults)
        reloadTargets()
        if targets.isEmpty { status = Words.Library.addAppFirst }
    }

    // MARK: what is shared

    public var projectName: String { model.name(of: projectID) }
    private var builder: HandoffBuilder { HandoffBuilder(vaultRoot: model.vault.root, now: now()) }
    private var projectItems: [Item] { model.items.filter { $0.project == projectID } }
    public var everythingCount: Int { projectItems.count }
    public var weekCount: Int { builder.scoped(projectItems, scope: .thisWeek).count }
    /// The story as the Library shows it: deleted items are not in it. nil when there is none.
    public var story: Story? {
        guard let s = StoryStore(root: model.vault.root).load(project: projectID) else { return nil }
        return s.present(Set(projectItems.map(\.id)))
    }
    public var storyCount: Int { story?.itemIDs.count ?? 0 }
    public func count(_ s: HandoffScope) -> Int {
        switch s { case .everything: everythingCount; case .thisWeek: weekCount; case .story: storyCount }
    }
    /// The instruction exactly as Copy the prompt and Send will put it on the clipboard, built without writing the folder, so the sheet can
    /// show what will be pasted. It reads the same scope, story, dates and folder as `build`, and a check holds the two equal.
    public var promptPreview: String {
        let b = builder
        let items = b.scoped(projectItems, scope: scope, story: scope == .story ? story : nil)
        return b.prompt(projectName: projectName, folder: b.folderURL(project: projectID, scope: scope), items: items)
    }
    /// The folder for the chosen scope as a URL. For AnnoteChecks, which reads HANDOFF.md back.
    public var folderURLForChecks: URL { builder.folderURL(project: projectID, scope: scope) }
    public var folderPath: String { (builder.folderURL(project: projectID, scope: scope).path as NSString).abbreviatingWithTildeInPath }

    /// A scope with nothing in it cannot be chosen.
    public func choose(_ s: HandoffScope) {
        guard count(s) > 0 else { return }
        scope = s; status = targets.isEmpty ? Words.Library.addAppFirst : ""
    }

    // MARK: the three actions

    /// Runs before the folder is written. The page sets it to save the About field, which `HANDOFF.md` starts with (PRD 5.14). The page has no
    /// sheet to open first, so a button can be pressed while that field still holds text that is not saved.
    @ObservationIgnored public var beforeBuild: () -> Void = {}

    private func prepare() -> HandoffResult? {
        beforeBuild()
        do { return try builder.build(projectID: projectID, projectName: projectName, about: model.about(of: projectID), items: model.items, scope: scope, story: scope == .story ? story : nil, comment: { [model] in model.comment($0) }) }
        catch { status = error as? HandoffError == .nothingToShare ? Words.nothingYet : Words.saveFailed; return nil }
    }

    public func showInFinder() {
        guard let r = prepare() else { return }
        reveal(r.folder.appendingPathComponent("HANDOFF.md"))
        status = Words.Library.folderReady
    }
    public func copyPrompt() {
        guard let r = prepare() else { return }
        model.clipboard.write(r.prompt)
        status = "\(Words.Library.folderReady) \(Words.Library.promptCopied)"
    }
    public func send() async {
        guard let app = selected, let t = targets.first(where: { $0.url == app }), let r = prepare() else { return }
        model.clipboard.write(r.prompt)
        status = "\(Words.Library.folderReady) \(Words.Library.promptCopied)"
        if await openIn(r.folder, t.url) == nil { status += " \(Words.Library.openedIn(t.name)) \(Words.Library.pasteThere)" } else { status = Words.Library.appGone }
    }

    // MARK: Open folder in

    private func reloadTargets() { targets = store.load(); selected = store.selected }
    public func addApp() {
        guard let url = pickApp() else { return }
        if store.add(url) { status = "" } else { store.select(url); status = Words.Library.alreadyListed }
        reloadTargets()
    }
    public func select(_ t: HandoffTarget) { store.select(t.url); reloadTargets(); status = "" }
    public func remove(_ t: HandoffTarget) {
        store.remove(t); reloadTargets()
        status = targets.isEmpty ? Words.Library.addAppFirst : ""
    }
    public var selectedTarget: HandoffTarget? { targets.first { $0.url == selected } }
}
