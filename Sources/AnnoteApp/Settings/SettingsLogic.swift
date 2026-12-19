import AppKit
import AnnoteCore

/// Anything that can capture the next key combination. `HotkeyRecorder` (Input/HotkeyRecorder.swift) has exactly this shape,
/// so connecting it is `extension HotkeyRecorder: HotkeyRecording {}` (Wiring.swift). Settings never imports the recorder itself.
@MainActor protocol HotkeyRecording: AnyObject {
    /// `onKey` gets the combination as typed, even one that is not allowed. A plain Esc calls `onCancel`. Each call ends the recording.
    func start(onKey: @escaping (Hotkey) -> Void, onCancel: @escaping () -> Void)
    func stop()
}

/// A recorder that records nothing, for a Library made without the real one.
@MainActor final class NoRecorder: HotkeyRecording {
    func start(onKey: @escaping (Hotkey) -> Void, onCancel: @escaping () -> Void) { onCancel() }
    func stop() {}
}

/// One row of the Hot corner picker.
struct SettingsCornerChoice: Equatable, Identifiable {
    var corner: Corner
    var label: String
    var enabled: Bool
    var id: Corner { corner }
}

/// The pure parts of Settings, so they can be checked without a window.
enum SettingsLogic {
    /// PRD 5.1: the list comes from macOS. A corner macOS uses is DISABLED and says what it does. It is never hidden.
    /// A corner with no reading yet is disabled too: never offer one that macOS has not confirmed as free.
    static func cornerChoices(_ statuses: [CornerStatus]) -> [SettingsCornerChoice] {
        Corner.allCases.map { c in
            guard let s = statuses.first(where: { $0.corner == c }) else { return SettingsCornerChoice(corner: c, label: c.title, enabled: false) }
            if let action = s.macAction { return SettingsCornerChoice(corner: c, label: "\(c.title): \(Words.cornerTakenRow(action))", enabled: false) }
            return SettingsCornerChoice(corner: c, label: c.title, enabled: true)
        }
    }

    static func displayLabel(_ d: DisplayStyle) -> String {
        switch d { case .automatic: Words.automatic; case .notch: Words.notch; case .island: Words.island; case .off: Words.off }
    }

    static func screenStatus(allowed: Bool) -> String { allowed ? Words.on : Words.off }

    /// The Display demo's "Automatic" follows the screen the island is on (the first one, as `IslandController` picks it). Same test as
    /// `IslandStyle.make`: a top safe area means a hardware notch. ASSUMED on this Mac's display, as AGENTS.md says of all notch geometry.
    static func screenHasNotch(safeTop: CGFloat) -> Bool { safeTop > 0 }
    /// Autohide only means something on a screen with no notch (owner, 2026-12-12), so the row is drawn only there.
    static func showsAutoHide(screenHasNotch: Bool) -> Bool { !screenHasNotch }
    /// Set only by AnnoteChecks, so a shot can draw the page as a Mac with no notch shows it. Always nil in the app.
    @MainActor static var simulatedNotch: Bool?
    @MainActor static var thisScreenHasNotch: Bool { simulatedNotch ?? screenHasNotch(safeTop: NSScreen.screens.first?.safeAreaInsets.top ?? 0) }

    /// ASSUMED: this deep link opens the Screen Recording pane on macOS 14 and later. Not run here.
    static let screenRecordingPane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    /// ASSUMED, like the one above: the same deep link with another privacy anchor. Not run here.
    static func privacyPane(_ anchor: String) -> URL? { URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") }

    /// The page in System Settings where macOS turns this shortcut off, or nil when there is none (`SystemSettingsPage`).
    static func shortcutsPane(for p: HotkeyProblem) -> URL? { SystemSettingsPage.link(for: p).flatMap(URL.init(string:)) }
    /// Opens it. If the section link is refused, the Keyboard pane itself opens, so the button never does nothing. UNVERIFIED: that the
    /// section lands where it should (see `SystemSettingsPage`). Goes through `QuietWindows`, so a check run opens nothing.
    @MainActor static func openShortcutsPane(for p: HotkeyProblem, open: (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        guard let url = shortcutsPane(for: p) else { return }
        if QuietWindows.on { QuietWindows.open(url); return }
        if !open(url), let f = URL(string: SystemSettingsPage.fallback) { _ = open(f) }
    }

    /// ASSUMED: this deep link opens the Login Items pane on macOS 14 and later. Not run here.
    static let loginItemsPane = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")

    /// For VoiceOver. The key caps are symbols that it would read as "control key" or not at all.
    static func spoken(_ caps: [String]) -> String { caps.map { Words.spokenKeys[$0] ?? $0 }.joined(separator: " ") }
}

/// The Save shortcut row (PRD 5.1, the owner's request: the hotkey must be assignable). All the rules are here, not in the view.
///
/// - Change starts recording. The next combination goes to `model.assignHotkey`.
/// - A refused combination keeps the old shortcut, shows the reason, and stays in recording so the user can try again.
/// - Esc, or the Cancel button, stops recording and keeps the old shortcut.
@MainActor @Observable final class HotkeyEditor {
    let model: AppModel
    let recorder: HotkeyRecording
    var recording = false
    /// The reason the last attempt was refused. Cleared by a success, by Esc and by a new Change.
    var attempt: HotkeyProblem?

    init(model: AppModel, recorder: HotkeyRecording) { self.model = model; self.recorder = recorder }

    /// A failed attempt wins over the saved shortcut's own problem (macOS or another app took it after it was set).
    var message: String? { problem?.message }
    /// What the message is about. A failed attempt wins over the saved shortcut's own problem.
    var problem: HotkeyProblem? { attempt ?? model.hotkeyProblem }
    /// True when macOS holds the shortcut, so the message offers the page in System Settings where it is turned off.
    var offersMacOSPage: Bool { problem.flatMap(SettingsLogic.shortcutsPane) != nil }
    func openMacOSPage() { if let p = problem { SettingsLogic.openShortcutsPane(for: p) } }
    /// Only when the shortcut is not the default. Hidden while recording, so there is one thing to do at a time.
    var showsReset: Bool { model.hotkey != .default && !recording }

    func change() { attempt = nil; listen() }

    func received(_ h: Hotkey) {
        if let p = model.assignHotkey(h) { attempt = p; listen() }     // refused: stay in recording
        else { attempt = nil; recording = false }
    }

    func cancel() { if recording { recorder.stop() }; recording = false; attempt = nil }

    func reset() { attempt = model.resetHotkey() }

    private func listen() {
        recording = true
        // The recorder ends each recording by itself, so a retry has to start it again.
        recorder.start(onKey: { [weak self] h in self?.received(h) }, onCancel: { [weak self] in self?.cancel() })
    }
}

/// What the Settings window reads that is not in `AppModel`.
@MainActor @Observable final class SettingsState {
    let model: AppModel
    let editor: HotkeyEditor
    let login: LoginItem
    var screenAllowed: Bool
    var projectName: String
    var loginState: LoginState
    /// Why the last change of "Open at login" did not work. Cleared by the next try and when the window opens.
    var loginMessage: String?
    /// A folder the user picked, waiting for "Move files" or "Leave them" (PRD 5.15, open #18).
    var pendingMove: URL?
    /// Opens the system's folder picker. A closure so AnnoteChecks can answer it without a panel.
    @ObservationIgnored var pickFolder: () -> URL? = {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.allowsMultipleSelection = false
        p.directoryURL = Vault.defaultRoot.deletingLastPathComponent()
        return QuietWindows.runModal(p) ? p.url : nil
    }
    /// The models, as the app's one hub reports them (PRD 5.12). Settings and the Ask pane read the same one, so they cannot disagree.
    var hub: ModelHub { model.models }
    var modelChoices: [LocalModelInfo] { hub.models }
    var modelChosen: String { hub.activeModel?.name ?? "" }
    /// What the row says: the model in use and where it runs, or what is missing.
    var modelSummary: String {
        let s = hub.shown
        switch s.state {
        case .ready:
            guard let c = hub.activeModel else { return Words.off }
            return [c.name, c.sizeText, c.name == AppleModel.modelName ? "" : Self.runtimeName(s.runtime)].filter { !$0.isEmpty }.joined(separator: ", ")
        case .notFound: return Words.Library.noLocalModel
        case .notRunning: return Words.Library.startToAsk
        case .noModel: return Words.Library.noModelInstalled
        case .cannotReach: return Words.Library.cannotReachModel
        case .appleOff: return Words.Library.appleOff
        case .appleDownloading: return Words.Library.appleDownloading
        }
    }
    static func runtimeName(_ r: ModelRuntime) -> String {
        switch r { case .apple: Words.Library.sourceApple; case .ollama: Words.Library.sourceOllama; case .server: Words.Library.sourceServer }
    }
    func refreshModel() async { await hub.refresh(); portDraft = hub.serverPort.map(String.init) ?? "" }
    func chooseSource(_ p: ModelPreference) { hub.choose(p); Task { await hub.refresh() } }
    /// The port as typed. Kept as text so a half-typed number is not thrown away.
    var portDraft = ""
    /// Commits the typed port, then looks again. Not a port: the old one comes back and nothing else changes.
    func commitPort() {
        if hub.setServerPort(portDraft) { Task { await hub.refresh() } }
        portDraft = hub.serverPort.map(String.init) ?? ""
    }
    /// The one button for the state shown. Nil when there is nothing to press, or when it would not help (an Other server has no download).
    var modelButton: (title: String, action: ModelHub.Action)? {
        let a = hub.action
        switch a {
        case .none, .tryAgain: return nil
        case .setUp: return (Words.Library.setUp, a)
        case .start: return (Words.Library.start, a)
        case .getModel: return (Words.Library.getModel, a)
        case .copyCommand: return (Words.Library.copyCommand, a)
        case .openAppleSettings: return (Words.Library.openAppleSettings, a)
        }
    }
    func pressModelButton() {
        guard let b = modelButton else { return }
        if b.action == .getModel { hub.showGetModel = true; return }
        Task { await hub.perform(b.action) { model.clipboard.write($0) }; await refreshModel() }
    }
    func chooseModel(_ name: String) { hub.choose(model: name) }

    /// Change opens the picker. The folder is not used until the user says what happens to the files already saved.
    /// A folder that already holds nothing of Annote's and a log with nothing in it need no question.
    func chooseSaveFolder() { if let url = pickFolder() { proposeFolder(url) } }
    /// Use default: the same flow as Change, pointed at `~/Annote`, so files are never moved without being asked.
    func useDefaultFolder() { proposeFolder(Vault.defaultRoot) }
    /// Only offered when the save folder is not already the default.
    var canUseDefaultFolder: Bool { model.saveFolder.standardizedFileURL.path != Vault.defaultRoot.standardizedFileURL.path }
    /// The folder's own name, for the question. A path would not fit the line and the name is what the person picked.
    var pendingFolderName: String? { pendingMove.map { $0.lastPathComponent } }
    private func proposeFolder(_ url: URL) {
        // The folder in use is not a change: no question, nothing moves.
        if url.standardizedFileURL.path == model.saveFolder.standardizedFileURL.path { pendingMove = nil; return }
        if model.vault.movableEntries().isEmpty { _ = model.changeSaveFolder(to: url, move: false); projectName = model.activeName } else { pendingMove = url }
    }
    func finishFolderChange(move: Bool) {
        guard let url = pendingMove else { return }
        pendingMove = nil
        _ = model.changeSaveFolder(to: url, move: move)
        projectName = model.activeName
    }
    init(model: AppModel, recorder: HotkeyRecording, login: LoginItem? = nil) {
        let login = login ?? SystemLoginItem()
        self.model = model; self.login = login
        editor = HotkeyEditor(model: model, recorder: recorder)
        screenAllowed = model.capture.hasPermission
        projectName = model.activeName
        loginState = login.state
    }

    /// The switch is on when macOS has it on, and also while it waits for the user's approval (it IS registered, and says so below).
    var loginIsOn: Bool { loginState == .on || loginState == .needsApproval }
    func setLogin(_ on: Bool) {
        loginMessage = login.set(on)
        loginState = login.state
        // Asked on, and macOS says it is still waiting for the user: that is not a failure, but the user has to act, so the message stays.
        if loginMessage == nil && on && loginState == .off { loginMessage = Words.loginFailed }
    }
    /// UNVERIFIED: that the real `hasPermission` reports a grant made in System Settings without a relaunch.
    func refreshScreen() { screenAllowed = model.capture.hasPermission }
    /// The Screen Recording row's button while access is off. Clears this app's own entry and asks again. A grant takes effect when the person
    /// answers the prompt, and `refreshScreen` runs when Annote becomes active again.
    func resetScreen() { model.resetScreenAccess(); refreshScreen() }

    // MARK: About and updates

    /// The version the running app says it is. A `swift run` build has no bundle, so it reads "0".
    /// The About row's button (owner, 2026-12-17): plays first run again. The app sets what it does (`AppModel.viewTutorial`).
    func viewTutorial() { model.viewTutorial() }
    @ObservationIgnored var currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    /// The update check's answer. Nil until the person presses the button. Never run by itself (AGENTS.md: no background network).
    var update: UpdateResult?
    var checkingUpdate = false
    @ObservationIgnored var updateTransport: UpdateTransport = UpdateCheck.githubTransport()
    func checkForUpdates() async {
        guard !checkingUpdate, !updateBusy else { return }
        checkingUpdate = true; update = nil; updateStage = .idle
        update = await UpdateCheck.check(current: currentVersion, transport: updateTransport)
        checkingUpdate = false
    }

    // MARK: Installing an update (owner, 2026-12-12)

    /// Where the install has got to. Starts only when the person presses Update, and the app quits only when they press Restart.
    var updateStage: UpdateStage = .idle
    @ObservationIgnored var updateEnv: UpdateEnvironment = .live()
    /// The folder the unpacked app waits in until Restart. Removed by the swap script, or here when the install is dropped.
    @ObservationIgnored private var staged: (app: URL, work: URL, version: String)?
    /// True while the zip is downloading or the app is leaving: the Check button and a second Update press do nothing.
    var updateBusy: Bool { updateStage == .preparing || updateStage == .restarting }
    /// The Update button is offered only for a release the app can check, and only from a copy that is allowed to replace itself.
    /// Anything else keeps the Download button (the release page), which is how every update worked before.
    var canInstallUpdate: Bool {
        guard case .available(_, _, .some) = update, let app = updateEnv.appURL else { return false }
        return UpdateInstall.canReplace(app: app, bundleID: updateEnv.bundleID)
    }
    /// Fetches, checks and unpacks the new app. Replaces nothing and quits nothing.
    func installUpdate() async {
        guard !updateBusy, canInstallUpdate, case .available(let version, _, let pkg?) = update else { return }
        updateStage = .preparing
        dropStaged()
        let work = updateEnv.workRoot.appendingPathComponent("annote-update-\(UUID().uuidString)", isDirectory: true)
        do {
            let app = try await UpdateInstall.prepare(pkg, version: version, current: currentVersion, workDir: work, fetch: updateEnv.fetch)
            staged = (app, work, version)
            updateStage = .ready(version: version)
        } catch {
            updateStage = .failed
        }
    }
    /// Swaps the new app in and quits. Typed notes are kept first, the same as clicking away. A step that fails leaves this app running.
    func restartToUpdate() async {
        guard case .ready = updateStage, let s = staged, let app = updateEnv.appURL, canInstallUpdate else { return }
        updateStage = .restarting
        model.closeForUpdate()
        do {
            try await updateEnv.startSwap(s.app, s.work, app, s.version, currentVersion, updateEnv.pid)
        } catch {
            try? FileManager.default.removeItem(at: s.work); staged = nil
            updateStage = .failed
            return
        }
        staged = nil
        updateEnv.quit()
    }
    private func dropStaged() {
        if let s = staged { try? FileManager.default.removeItem(at: s.work) }
        staged = nil
    }

    // MARK: Feedback

    /// What the Feedback card is doing. `sent` shows its line until the person types again. The two errors stay until the next try or edit.
    enum FeedbackStatus: Equatable { case idle, sending, sent, badEmail, failed }
    var feedbackText = "" { didSet { if feedbackText.count > Feedback.maxLength { feedbackText = String(feedbackText.prefix(Feedback.maxLength)) }; if feedbackStatus != .sending { feedbackStatus = .idle } } }
    var feedbackEmail = "" { didSet { if feedbackStatus != .sending { feedbackStatus = .idle } } }
    var feedbackStatus: FeedbackStatus = .idle
    @ObservationIgnored var feedbackTransport: FeedbackTransport = Feedback.formspreeTransport()
    /// Send is live only with something typed, and not while a send is out (a double press must not post twice).
    var canSendFeedback: Bool { feedbackStatus != .sending && !feedbackText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// The one place text leaves the Mac besides the update check. Runs only from the Send button. A failure keeps the text, so nothing typed is lost.
    func sendFeedback() async {
        guard canSendFeedback else { return }
        let (text, email) = (feedbackText, feedbackEmail)
        feedbackStatus = .sending
        switch await Feedback.send(message: text, email: email, transport: feedbackTransport) {
        case .sent:
            feedbackText = ""; feedbackEmail = ""; feedbackStatus = .sent
        case .badEmail: feedbackStatus = .badEmail
        case .empty: feedbackStatus = .idle
        case .failed: feedbackStatus = .failed
        }
    }

    /// The MCP guide sheet (owner, 2026-12-09). Made when the button is pressed, dropped when it closes, so it always starts on Figma and empty.
    var guide: McpGuideState?
    func openGuide() { guide = McpGuideState(model: model) }
    func closeGuide() { guide = nil }

    /// Agent setup (PRD 5.15, reading A): puts one agent's setup text on the clipboard. Only writes, never reads. Nothing is run and no
    /// other app's file is touched. A name that is not in the list copies nothing and says nothing.
    func copyAgentSetup(_ name: String) {
        guard let e = AgentSetup.entry(named: name) else { return }
        model.clipboard.write(e.text)
        model.show(.confirm(Words.copied))
    }

    /// Every time the window comes forward (PRD 5.1: the corner list is re-read when Settings opens).
    func opened() {
        model.refreshSystem(); refreshScreen(); projectName = model.activeName; loginState = login.state; loginMessage = nil; pendingMove = nil
        Task { await refreshModel() }
    }

    /// Return, leaving the field and closing the window all end here. An empty name puts the old one back.
    func commitName() {
        let t = projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty, t != model.activeName { model.renameActive(t) }
        projectName = model.activeName
    }

    /// Esc, Cancel, leaving the window and closing it. The old shortcut stays.
    func windowLeft() { editor.cancel(); commitName() }
}
