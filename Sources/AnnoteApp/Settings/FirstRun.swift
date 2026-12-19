import AppKit
import SwiftUI
import AnnoteCore

/// PRD 5.11: one small window. Welcome, then every permission in one step, then a model for Ask (owner, 2026-12-17, optional), then press the
/// shortcut once (owner, 2026-12-12). There is no name step: the project is "My project" and is renamed in the Library. Each permission is
/// asked only when the person presses its Allow, and a model is only looked for when its step opens.
enum FirstRun {
    static let doneKey = "firstRunDone"
    /// The step the person had reached. Kept so a quit (a Screen Recording grant can need one) resumes at that step, not at the welcome.
    static let stepKey = "firstRunStep"
    /// `name` is the retired step. A step remembered by an older version still reads as `name`, and `stepAtLaunch` sends it to `allow`.
    enum Step: String { case welcome, name, allow, model, tryIt }

    /// The window's content size for a step. The welcome is large because it carries the video. The others are the small window they always were.
    /// The permissions step is taller, for its two rows.
    static func size(for step: Step) -> CGSize {
        switch step {
        case .welcome: CGSize(width: 560, height: 624)
        case .allow: CGSize(width: 380, height: 260)
        // Three rows at most, a reason and a line on privacy, so it is taller than the permissions step.
        case .model: CGSize(width: 380, height: 340)
        case .name, .tryIt: CGSize(width: 380, height: 200)
        }
    }

    /// Only when the vault has just been made: one project, still called "My project", nothing saved, and not done before.
    static func shouldShow(projectNames: [String], itemCount: Int, done: Bool) -> Bool {
        projectNames == ["My project"] && itemCount == 0 && !done
    }
    @MainActor static func shouldShow(_ model: AppModel) -> Bool {
        shouldShow(projectNames: model.projects.map(\.name), itemCount: model.items.count, done: model.defaults.bool(forKey: doneKey))
    }

    /// The step to open at launch, or nil when first run is over. A remembered step is kept, and it ends by itself once anything is saved:
    /// a person who saved before the window came back has nothing left to learn. A remembered "try it" with Screen Recording off goes back
    /// to "allow", because the press could not save. That happens after a rebuild, since an ad hoc signature loses the grant.
    static func stepAtLaunch(projectNames: [String], itemCount: Int, done: Bool, saved: Step?, granted: Bool) -> Step? {
        if done { return nil }
        if saved == .allow || saved == .model || saved == .tryIt {
            guard itemCount == 0 else { return nil }
            // The permissions step stays until the person moves on, because it holds the voice row as well as Screen Recording.
            if saved == .allow { return .allow }
            // The model step needs no grant, so a quit there resumes there whatever macOS says. Only the try step needs Screen Recording to
            // save, so a remembered "try it" with it off goes back to "allow" (after a rebuild an ad hoc signature loses the grant).
            if saved == .model { return .model }
            return granted ? .tryIt : .allow
        }
        guard shouldShow(projectNames: projectNames, itemCount: itemCount, done: done) else { return nil }
        // A quit after the welcome comes back to the permissions step. The welcome (and its video) is shown once, not on every launch.
        // `name` is from an older version, which had that step.
        return (saved == .name) ? .allow : .welcome
    }
    /// Reads the step from preferences. Marks first run done when a remembered step found something already saved, so it is not asked again.
    @MainActor static func stepAtLaunch(_ model: AppModel) -> Step? {
        let saved = model.defaults.string(forKey: stepKey).flatMap(Step.init(rawValue:))
        let step = stepAtLaunch(projectNames: model.projects.map(\.name), itemCount: model.items.count,
                                done: model.defaults.bool(forKey: doneKey), saved: saved, granted: model.capture.hasPermission)
        if step == nil, saved != nil, !model.defaults.bool(forKey: doneKey) { model.defaults.set(true, forKey: doneKey); model.defaults.removeObject(forKey: stepKey) }
        return step
    }
}

/// What first run does, with no window in it, so the checks can drive it against the fake services. The window only draws `step` and
/// forwards the buttons. The last step ends on the first item whose card has closed with the item still saved. Delete does not end it
/// (`AppModel.onCardClosed` is not called for Delete), and neither does a missing grant, a cancelled selection or a failed capture.
@MainActor @Observable final class FirstRunFlow {
    private(set) var step: FirstRun.Step {
        didSet { if step != oldValue { stepChanged(step) } }
    }
    private(set) var finished = false
    /// Called after every step change. The window controller resizes the window for the new step. Set by the window controller.
    @ObservationIgnored var stepChanged: (FirstRun.Step) -> Void = { _ in }
    /// True once Screen Recording's Allow has asked macOS. macOS asks only once, so the button then opens System Settings instead.
    private(set) var asked = false
    /// True once the voice row's Allow has asked. The same rule.
    private(set) var askedVoice = false
    /// Re-read by the timer and after each press, so the rows follow what macOS says.
    private(set) var voiceGranted = false
    private(set) var voiceRefused = false
    /// Screen Recording, read the same way, because the system call is not observable and the row has to redraw when it changes.
    private(set) var screenGranted = false
    @ObservationIgnored let model: AppModel
    /// Closes the window. Set by the window controller.
    @ObservationIgnored var closeWindow: () -> Void = {}
    /// True when the person asked to see first run again (Settings, About, View tutorial: owner, 2026-12-17). It plays the same steps in the
    /// same window, but it is not first run, so: something already saved does not end it, a step that is already satisfied (every
    /// permission on, a model ready) is still shown, and it never reads or writes the remembered step or the done flag. A quit in the middle
    /// therefore changes nothing at the next launch. Only the first save on the try step, Skip and the close button end it.
    @ObservationIgnored let replay: Bool

    init(model: AppModel, step: FirstRun.Step = .welcome, replay: Bool = false) {
        self.model = model; self.step = step; self.replay = replay
        readGrants()
        model.onCardClosed = { [weak self] id, _ in self?.cardClosed(id) }
        if step == .allow { watchPermission() }
    }
    /// The timer key for the permission check, so it can be cancelled and so the checks can fire it.
    static let watchKey = "firstRunPermission"

    /// The welcome's button and Return. Goes to the permissions step and remembers it, so a quit from there does not play the video again.
    /// If something is already saved (the shortcut works from the first second), there is nothing to teach, so it ends here. If every
    /// permission is already on, there is nothing to ask, so it goes straight to the try step.
    func begin() {
        guard step == .welcome, !finished else { return }
        // A replay always shows the permissions step. With everything on, its rows say "On", which is what the person would see.
        if replay { go(to: .allow); return }
        if !model.items.isEmpty { finish(payoff: false); return }
        readGrants()
        go(to: screenGranted && (!voiceAvailable || voiceGranted) ? .tryIt : .allow)
    }

    /// The Screen Recording row's button. The first press asks macOS, which shows its own prompt. Later presses reset this app's own entry and
    /// ask again, because macOS does not prompt twice and an entry left by an update would otherwise need removing by hand. UNVERIFIED on a real Mac.
    func allow() {
        guard step == .allow, !finished else { return }
        if model.capture.hasPermission { readGrants(); return }              // granted a moment ago: nothing to ask
        if asked || model.screenAsked { model.resetScreenAccess() }          // a stale entry is cleared, then asked again
        else { model.askScreenOnce(); asked = true }
    }
    /// True when the Screen Recording button has been pressed before, so it now says "Reset and allow" and not "Allow".
    var screenOpensSettings: Bool { asked || model.screenAsked }

    /// The voice row's button: Speech Recognition and Microphone together. Asks macOS for the ones not answered. When one was refused,
    /// macOS will not ask again, so the press opens that pane.
    func allowVoice() async {
        guard step == .allow, !finished else { return }
        readGrants()
        if voiceGranted { return }
        if voiceRefused || askedVoice { if let url = model.voiceAccess.refusedPane { QuietWindows.open(url) }; return }
        askedVoice = true
        await model.voiceAccess.request()
        readGrants()
    }
    /// Whether the voice row is drawn at all: not in a build that has no usage strings, where asking would end the process.
    var voiceAvailable: Bool { model.voiceAccess.isAvailable }
    func readGrants() { screenGranted = model.capture.hasPermission; voiceGranted = model.voiceAccess.isGranted; voiceRefused = model.voiceAccess.isRefused }

    /// The permissions step's button, and Return. Goes on to the try step. It never waits for a grant: a person can skip a permission, and
    /// the save then says what is off. Ends here when something was saved in the meantime.
    func next() {
        guard step == .allow, !finished else { return }
        if !replay, !model.items.isEmpty { finish(payoff: false); return }
        go(to: .model)
    }

    // MARK: the model step (owner, 2026-12-17)

    /// Looks at the sources once, when the step opens. Never in the background and never on a timer: a person who is reading the step is not
    /// being watched. A press on a row looks again by itself (`ModelHub.press`). If a model is already ready (Apple's is, on a Mac that has it
    /// on), there is nothing to choose, so the step moves on to the try step by itself and the person never sees it.
    func modelStepOpened() async {
        guard step == .model, !finished else { return }
        await model.models.refresh()
        lookedAtModels = true
        // A replay keeps the step even when a model is ready, so the person sees it.
        if !replay, step == .model, !finished, modelReady { modelNext() }
    }
    /// True while the first look is still running, so the step does not flash "No model found" before it has looked.
    private(set) var lookedAtModels = false
    /// What the step draws: the same rows as the Ask pane, from the same hub, so the two never disagree.
    var modelRows: [ModelRow] { model.models.rows }
    /// True once a source is ready to answer. The step then has nothing left to ask, and Continue is all that is left.
    var modelReady: Bool { model.models.active != nil && model.models.activeModel != nil }
    /// A row's button. It chooses that source and does its step. Nothing downloads from here: Get a model opens the Library's sheet, and a
    /// download still needs its own press there.
    func pressModel(_ row: ModelRow) async {
        guard step == .model, !finished else { return }
        if row.step == .getModel {
            // The sheet is drawn by the Library window, which this small window is not. Settings is a page of it, so the press goes there
            // and the flag is set for the sheet to open. The source is still chosen, as everywhere else.
            model.models.choose(ModelPreference(row.runtime))
            openSettings()
            model.models.showGetModel = true
            return
        }
        await model.models.press(row)
    }
    /// Set by the window controller: opens Settings. Used by the one row whose step needs the Library's sheet.
    @ObservationIgnored var openSettings: () -> Void = {}
    /// The model step's Continue, and Return. Skip does the same and chooses nothing. Ends here when something was saved in the meantime.
    func modelNext() {
        guard step == .model, !finished else { return }
        if !replay, !model.items.isEmpty { finish(payoff: false); return }
        go(to: .tryIt)
    }
    /// Re-reads the grants. Called by the timer while the permissions step is up, so the rows follow System Settings. It does not move the
    /// step: the person does that with Continue. Ends when something was saved in the meantime without a card (the Library's Add).
    func permissionChanged() {
        guard step == .allow, !finished else { return }
        readGrants()
        if !replay, !model.items.isEmpty && model.view != .card { finish(payoff: false) }
    }
    private func go(to next: FirstRun.Step) {
        step = next
        if !replay { model.defaults.set(next.rawValue, forKey: FirstRun.stepKey) }
        if next == .allow { watchPermission() } else { model.scheduler.cancel(Self.watchKey) }
    }
    /// Every 1.5 s while the allow step is up. It reads one flag. No screen content, nothing logged.
    private func watchPermission() {
        model.scheduler.after(1.5, Self.watchKey) { [weak self] in
            guard let self, self.step == .allow, !self.finished else { return }
            self.permissionChanged()
            if self.step == .allow, !self.finished { self.watchPermission() }
        }
    }
    /// Skip and Esc, on the permissions step and the try step. Saves nothing and invents nothing: the Timeline stays empty.
    func skip() { finish(payoff: false) }
    /// The close button. Ends first run for good.
    func windowClosed() { finish(payoff: false) }

    private func cardClosed(_ id: Int) {
        // The shortcut is live from the first second, so a save on the welcome is not the lesson. One on the permissions step or later counts.
        guard step != .welcome, !finished, model.items.contains(where: { $0.id == id }) else { return }
        // A replay is a walk through the steps, so a save made on an earlier one is only a save. The try step is where it ends.
        if replay, step != .tryIt { return }
        finish(payoff: true)
    }

    /// Once. `payoff` opens the Timeline so the person sees their own note in the log. The panel does not take the keyboard.
    private func finish(payoff: Bool) {
        guard !finished else { return }
        finished = true
        model.onCardClosed = nil
        model.scheduler.cancel(Self.watchKey)
        // A replay leaves both alone: someone who never saw first run (an existing vault) must not have "done" set, or a step remembered.
        if !replay {
            model.defaults.set(true, forKey: FirstRun.doneKey)
            model.defaults.removeObject(forKey: FirstRun.stepKey)
        }
        if payoff { model.showFirstSave() }
        closeWindow()
    }
}

/// Fades a part in and lifts it 6 points into place. `still` draws it in place at once.
private struct RevealModifier: ViewModifier {
    let shown: Bool
    let delay: Double
    let still: Bool
    func body(content: Content) -> some View {
        content
            .opacity(shown || still ? 1 : 0)
            .offset(y: shown || still ? 0 : 6)
            .animation(still ? nil : .easeOut(duration: 0.45).delay(delay), value: shown)
    }
}

struct FirstRunView: View {
    let model: AppModel
    @Bindable var flow: FirstRunFlow
    let openSettings: () -> Void
    /// Where the welcome looks for its video and poster. The app's own bundle, except in the shots tool, which has none.
    var mediaBundle: Bundle = .main
    @AccessibilityFocusState private var headingFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The welcome's parts fade in one after another, a short beat each. Reduce Motion shows them at once.
    @State private var revealed = false

    var body: some View {
        let size = FirstRun.size(for: flow.step)
        Group {
            switch flow.step {
            case .welcome: welcomeStep
            case .allow, .name: allowStep           // `name` is retired. `stepAtLaunch` never returns it, so this is only a safe default.
            case .model: modelStep
            case .tryIt: tryStep
            }
        }
        .padding(flow.step == .welcome ? 24 : 20)
        // One size for the three small steps, so the window does not jump between them. The welcome is larger, and the window follows it.
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .transition(.opacity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: flow.step)
        .onAppear {
            if reduceMotion { revealed = true } else { withAnimation(.easeOut(duration: 0.5)) { revealed = true } }
        }
        .onChange(of: flow.step) { _, new in
            _ = new
            headingFocused = true                                          // VoiceOver follows the new heading
        }
        // The sources are looked at once, when the model step opens (never on a timer). A person who quit there comes back to it.
        .task(id: flow.step) { if flow.step == .model { await flow.modelStepOpened() } }
        // Esc on the welcome and the permissions step ends first run, like the close button. The model step's Esc is its Skip. The try step
        // has its own Skip button.
        .onExitCommand {
            switch flow.step {
            case .welcome, .allow: flow.skip()
            case .model: flow.modelNext()
            case .tryIt, .name: break
            }
        }
    }

    /// One fade and a small rise, `beat` seconds after the one before. Nothing moves with Reduce Motion.
    private func reveal(_ beat: Double) -> some ViewModifier {
        RevealModifier(shown: revealed, delay: reduceMotion ? 0 : beat, still: reduceMotion)
    }

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            // The video is the only part that can shrink, and it keeps its shape, so a window that is too short makes it narrower than the text
            // (seen at 600 high). The window is sized so it never has to. The priority keeps it full width if a font ever grows.
            WelcomeVideo(bundle: mediaBundle).layoutPriority(1).modifier(reveal(0))
            Text(Words.welcomeTitle)
                .font(.system(size: 24, weight: .semibold)).tracking(-0.3)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocused)
                .modifier(reveal(0.12))
            // The three uses are examples (owner, 2026-12-12), so a person who does something else does not read them as the whole list.
            VStack(alignment: .leading, spacing: 8) {
                Text(Words.welcomeExamples).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                    .accessibilityAddTraits(.isHeader)
                HStack(alignment: .top, spacing: 16) {
                    ForEach(Array(Words.welcomeUses.enumerated()), id: \.offset) { _, use in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(use.head).font(.callout.weight(.semibold))
                            Text(use.line).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .modifier(reveal(0.24))
            VStack(alignment: .leading, spacing: 4) {
                Text(Words.welcomePrivateHead).font(.callout.weight(.semibold))
                Text(Words.welcomePrivate).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .modifier(reveal(0.36))
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(Words.welcomeStart, action: flow.begin).keyboardShortcut(.defaultAction).controlSize(.large)
            }
            .modifier(reveal(0.48))
        }
    }

    /// Every permission in one step (owner, 2026-12-12). Each row has its own button and one line of reason. Continue never waits for a grant.
    private var allowStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Words.firstRunAllowTitle).font(.headline).accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocused)
            VStack(alignment: .leading, spacing: 12) {
                permissionRow(Words.setAccess, Words.permScreenWhy, granted: flow.screenGranted,
                              opensSettings: flow.screenOpensSettings, retryLabel: Words.resetScreen) { flow.allow() }
                if flow.voiceAvailable {
                    permissionRow(Words.permVoice, Words.permVoiceWhy, granted: flow.voiceGranted,
                                  opensSettings: flow.askedVoice || flow.voiceRefused) { Task { await flow.allowVoice() } }
                }
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(Words.firstRunContinue, action: flow.next).keyboardShortcut(.defaultAction)
            }
        }
    }

    /// A granted row shows its state by the word "On" in place of the button, the same word Settings uses for Screen Recording.
    private func permissionRow(_ name: String, _ why: String, granted: Bool, opensSettings: Bool, retryLabel: String = Words.openSystemSettings, press: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).fontWeight(.medium)
                Text(why).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if granted { Text(Words.on).foregroundStyle(.secondary).accessibilityLabel("\(name), \(Words.on)") }
            else { Button(opensSettings ? retryLabel : Words.firstRunAllow, action: press).accessibilityLabel("\(name), \(opensSettings ? retryLabel : Words.firstRunAllow)") }
        }
    }

    /// A model for Ask (owner, 2026-12-17). Optional, so it says so, and Skip is as easy to reach as Continue. The rows are the Ask pane's own.
    /// There is no field for a key: a hosted service would take the notes off this Mac, and the line says the model runs here.
    private var modelStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Words.firstRunModelTitle).font(.headline).accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocused)
                Text(Words.firstRunModelWhy).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            // Nothing is drawn until the first look is done, so the step never says "no model" about a Mac it has not looked at yet.
            if flow.lookedAtModels {
                VStack(spacing: 0) {
                    ForEach(Array(flow.modelRows.enumerated()), id: \.element.id) { i, row in
                        if i > 0 { Divider().padding(.horizontal, 12) }
                        modelRow(row)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary))
            }
            Text(Words.firstRunModelPrivate).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack {
                Button(Words.firstRunSkip, action: flow.modelNext).keyboardShortcut(.cancelAction)
                Spacer()
                Button(Words.firstRunContinue, action: flow.modelNext).keyboardShortcut(.defaultAction)
            }
        }
    }

    /// One source: its name, where it stands, and the one button. A ready one shows "Ready" in the button's place, like a permission that is on.
    /// A row with nothing to press (Apple still getting ready) has no button.
    private func modelRow(_ row: ModelRow) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).font(.system(size: 13, weight: .medium))
                Text(row.statusText).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let title = row.stepTitle {
                Button(title) { Task { await flow.pressModel(row) } }.accessibilityLabel("\(title), \(row.name)")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }

    private var tryStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Words.firstRunTry).font(.headline).accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocused)
            if model.hotkeyProblem != nil {
                // The shortcut could not be registered, so the line that names it would be wrong (UX 4.2, the conflict variant).
                Text(Words.hotkeyLost).font(.callout).foregroundStyle(Color(nsColor: .systemRed)).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    SettingsKeyCaps(caps: model.hotkey.caps, large: true)
                    Text(Words.firstRunLine).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                if model.hotkeyProblem != nil { Button(Words.openSettings, action: openSettings) }
                Button(Words.firstRunSkip, action: flow.skip).keyboardShortcut(.cancelAction)
            }
        }
    }
}

@MainActor final class FirstRunWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let openSettings: () -> Void
    private var window: NSWindow?
    let flow: FirstRunFlow
    /// Set before `show()`. Only the shots tool changes it.
    var mediaBundle: Bundle = .main
    /// Called once the window has closed, however it closed. The shortcut notice waits for this, because the try step says the same thing.
    var onClosed: () -> Void = {}

    init(model: AppModel, step: FirstRun.Step = .welcome, replay: Bool = false, openSettings: @escaping () -> Void) {
        self.model = model; self.openSettings = openSettings
        flow = FirstRunFlow(model: model, step: step, replay: replay)
        super.init()
        flow.closeWindow = { [weak self] in self?.close() }
        flow.openSettings = openSettings
        flow.stepChanged = { [weak self] step in self?.resize(for: step) }
    }

    /// Sizes the window for a step, keeping its top edge and its centre line, so the welcome shrinks up into the small window and does not
    /// jump down the screen. Animated unless Reduce Motion is on. ASSUMED, not watched: that the hosting view follows the new frame without a flicker.
    private func resize(for step: FirstRun.Step) {
        guard let w = window else { return }
        let content = FirstRun.size(for: step)
        var frame = w.frameRect(forContentRect: NSRect(origin: .zero, size: content))
        frame.origin.x = w.frame.midX - frame.width / 2
        frame.origin.y = w.frame.maxY - frame.height
        // Keep it on the screen it is on.
        if let visible = (w.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.y = max(frame.origin.y, visible.minY + 8)
            frame.origin.x = min(max(frame.origin.x, visible.minX + 8), visible.maxX - frame.width - 8)
        }
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !QuietWindows.on && w.isVisible
        w.setFrame(frame, display: true, animate: animate)
    }

    /// False once it is closing, so a notice waiting for this window can show from `onClosed`.
    var isVisible: Bool { window?.isVisible == true && !closing }

    /// Settings, About, View tutorial (owner, 2026-12-17): plays first run again from the welcome, in the same window, so a person can see
    /// how it works. Returns the controller the caller should keep. A window that is already up, the real first run or an earlier replay,
    /// is brought forward and returned, and no second flow is made: `FirstRunFlow.init` takes over `model.onCardClosed`, so a second one
    /// would stop the real first run from ending on the first save. The replay itself is `FirstRunFlow.replay`.
    static func tutorial(model: AppModel, current: FirstRunWindowController?, openSettings: @escaping () -> Void,
                         onClosed: @escaping () -> Void) -> FirstRunWindowController {
        if let current, current.isVisible { current.show(); return current }
        let c = FirstRunWindowController(model: model, step: .welcome, replay: true, openSettings: openSettings)
        c.onClosed = onClosed
        c.show()
        return c
    }

    func show() {
        if window == nil {
            let view = FirstRunView(model: model, flow: flow, openSettings: { [weak self] in self?.openSettings() }, mediaBundle: mediaBundle)
            let host = NSHostingController(rootView: view)
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable]
            w.title = ""                      // the heading is in the window. A title would add words.
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        QuietWindows.activateApp()
        if QuietWindows.on { QuietWindows.apply(window) } else { window?.makeKeyAndOrderFront(nil) }
    }

    /// Hands the front back to the app the person was in, when nothing else of Annote's is open. Without that Annote stays the active app
    /// with no window, and their own app does not get its caret back. ASSUMED: `deactivate` does that.
    private func handFrontBack() {
        let other = NSApp.windows.contains { $0 !== window && $0.isVisible && $0.canBecomeMain }
        if !other { QuietWindows.deactivateApp() }
    }
    private var closing = false
    /// From the flow (Skip, or the first save). The close button does not come through here: it is already closing the window.
    private func close() {
        guard !closing else { return }
        closing = true
        window?.close()
        handFrontBack()
    }

    func windowWillClose(_ notification: Notification) {
        let wasClosing = closing
        closing = true
        flow.windowClosed()                 // calls close(), which returns at once now
        if !wasClosing { handFrontBack() }  // the close button: the window is going away already
        onClosed()
    }
}
