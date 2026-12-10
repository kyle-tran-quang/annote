import AppKit
import SwiftUI
import AnnoteCore

/// PRD 5.11: one small window. Name the first project, allow Screen Recording if it is off, then press the shortcut once. The allow step
/// is the only permission asked here (owner, 2026-12-10), and only when the person presses Allow. The others are asked at first use.
enum FirstRun {
    static let doneKey = "firstRunDone"
    /// The step the person had reached. Kept so a quit (a Screen Recording grant can need one) resumes at step two, not at the name.
    static let stepKey = "firstRunStep"
    enum Step: String { case welcome, name, allow, tryIt }

    /// The window's content size for a step. The welcome is large because it carries the video. The others are the small window they always were.
    static func size(for step: Step) -> CGSize { step == .welcome ? CGSize(width: 560, height: 624) : CGSize(width: 380, height: 200) }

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
        if saved == .allow || saved == .tryIt {
            guard itemCount == 0 else { return nil }
            return granted ? .tryIt : .allow
        }
        guard shouldShow(projectNames: projectNames, itemCount: itemCount, done: done) else { return nil }
        // A quit at the name step comes back to the name step. The welcome (and its video) is shown once, not on every launch until a name is typed.
        return saved == .name ? .name : .welcome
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
/// forwards the buttons. The last step ends on the first item whose card has closed with the item still saved. Undo does not end it
/// (`AppModel.onCardClosed` is not called for Undo), and neither does a missing grant, a cancelled selection or a failed capture.
@MainActor @Observable final class FirstRunFlow {
    private(set) var step: FirstRun.Step {
        didSet { if step != oldValue { stepChanged(step) } }
    }
    private(set) var finished = false
    /// Called after every step change. The window controller resizes the window for the new step. Set by the window controller.
    @ObservationIgnored var stepChanged: (FirstRun.Step) -> Void = { _ in }
    /// True once Allow has asked macOS. macOS asks only once, so the button then opens System Settings instead.
    private(set) var asked = false
    var name: String
    @ObservationIgnored let model: AppModel
    /// Closes the window. Set by the window controller.
    @ObservationIgnored var closeWindow: () -> Void = {}

    init(model: AppModel, step: FirstRun.Step = .name) {
        self.model = model; self.step = step; name = model.activeName
        model.onCardClosed = { [weak self] id, _ in self?.cardClosed(id) }
        if step == .allow { watchPermission() }
    }
    /// The timer key for the permission check, so it can be cancelled and so the checks can fire it.
    static let watchKey = "firstRunPermission"

    /// The welcome's button and Return. Goes to the name step and remembers it, so a quit from there does not play the video again.
    func begin() {
        guard step == .welcome, !finished else { return }
        go(to: .name)
    }

    /// The name step's button and Return. Renames the project, then goes to the allow step, or straight to the try step when Screen Recording is
    /// already on. If something is already saved (the shortcut works from the first second), there is nothing to try, so it ends here.
    func next() {
        guard step == .name, !finished else { return }
        applyName()
        if !model.items.isEmpty { finish(payoff: false); return }
        go(to: model.capture.hasPermission ? .tryIt : .allow)
    }
    /// The allow step's button. The first press asks macOS, which shows its own prompt. Later presses open the Screen Recording pane,
    /// because macOS does not prompt twice. UNVERIFIED on a real Mac.
    func allow() {
        guard step == .allow, !finished else { return }
        if model.capture.hasPermission { permissionChanged(); return }       // granted a moment ago: nothing to ask
        if asked { if let url = SettingsLogic.screenRecordingPane { QuietWindows.open(url) } }
        else { model.capture.requestPermission(); asked = true }
    }
    /// Re-reads the grant. Called by the timer while the allow step is up. Moves on when it is granted, or ends when something was saved
    /// in the meantime. UNVERIFIED: that the real `hasPermission` reports a grant without a relaunch. If it does not, the step is remembered,
    /// and the launch after the grant opens at the try step.
    func permissionChanged() {
        guard step == .allow, !finished, model.capture.hasPermission else { return }
        // A card is open: the person is already saving. Go to the try step and let that card's closing end first run with the Timeline.
        if model.items.isEmpty || model.view == .card { go(to: .tryIt) } else { finish(payoff: false) }
    }
    private func go(to next: FirstRun.Step) {
        step = next
        model.defaults.set(next.rawValue, forKey: FirstRun.stepKey)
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
    /// Skip and Esc, on the allow step and the try step. Saves nothing and invents nothing: the Timeline stays empty.
    func skip() { finish(payoff: false) }
    /// The close button. At step one it keeps the name that was typed, like Next, and ends first run for good.
    func windowClosed() { finish(payoff: false) }

    private func cardClosed(_ id: Int) {
        // The shortcut is live from the first second, so a save on the welcome or the name step is not the lesson. One that worked on the allow step counts.
        guard step != .welcome, step != .name, !finished, model.items.contains(where: { $0.id == id }) else { return }
        finish(payoff: true)
    }

    private func applyName() {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty, t != model.activeName { model.renameActive(t) }       // an empty name changes nothing
    }

    /// Once. `payoff` opens the Timeline so the person sees their own note in the log. The panel does not take the keyboard.
    private func finish(payoff: Bool) {
        guard !finished else { return }
        finished = true
        if step == .name { applyName() }
        model.onCardClosed = nil
        model.scheduler.cancel(Self.watchKey)
        model.defaults.set(true, forKey: FirstRun.doneKey)
        model.defaults.removeObject(forKey: FirstRun.stepKey)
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
    /// The folder row. Agreeing costs nothing: it shows the default and a Change button (PRD 5.15).
    var folderText: String = ""
    var change: () -> Void = {}
    /// Where the welcome looks for its video and poster. The app's own bundle, except in the shots tool, which has none.
    var mediaBundle: Bundle = .main
    @FocusState private var focused: Bool
    @AccessibilityFocusState private var headingFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The welcome's parts fade in one after another, a short beat each. Reduce Motion shows them at once.
    @State private var revealed = false

    var body: some View {
        let size = FirstRun.size(for: flow.step)
        Group {
            switch flow.step {
            case .welcome: welcomeStep
            case .name: nameStep
            case .allow: allowStep
            case .tryIt: tryStep
            }
        }
        .padding(flow.step == .welcome ? 24 : 20)
        // One size for the three small steps, so the window does not jump between them. The welcome is larger, and the window follows it.
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .transition(.opacity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: flow.step)
        // ASSUMED: focusing the field from here selects its text, as it does when the user tabs into it. Not run here.
        .onAppear {
            focused = true
            if reduceMotion { revealed = true } else { withAnimation(.easeOut(duration: 0.5)) { revealed = true } }
        }
        .onChange(of: flow.step) { _, new in
            headingFocused = true                                          // VoiceOver follows the new heading
            if new == .name { focused = true }                             // the field is new, so onAppear does not reach it
        }
        // Esc on the welcome ends first run, like the close button. The other steps have their own Skip button.
        .onExitCommand { if flow.step == .welcome { flow.skip() } }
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

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Words.firstRunTitle).font(.headline).accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocused)
            TextField(Words.setProject, text: $flow.name)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(flow.next)
            HStack(spacing: 8) {
                Text(Words.Library.saveFolder).foregroundStyle(.secondary)
                Text(folderText).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Button(Words.Library.change, action: change)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(Words.firstRunNext, action: flow.next).keyboardShortcut(.defaultAction)
            }
        }
    }

    private var allowStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Words.firstRunAllowTitle).font(.headline).accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocused)
            Text(Words.firstRunAllowLine).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(Words.firstRunSkip, action: flow.skip).keyboardShortcut(.cancelAction)
                Button(flow.asked ? Words.openSystemSettings : Words.firstRunAllow, action: flow.allow).keyboardShortcut(.defaultAction)
            }
        }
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
    /// "~/Annote", redrawn when the user changes it. First run has no items, so a change never needs the move question.
    private var folderText: String
    /// Set before `show()`. Only the shots tool changes it.
    var mediaBundle: Bundle = .main
    var pickFolder: () -> URL? = {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.allowsMultipleSelection = false
        return QuietWindows.runModal(p) ? p.url : nil
    }
    private func changeFolder() {
        guard let u = pickFolder(), model.changeSaveFolder(to: u, move: false) else { return }
        folderText = model.saveFolderText
        flow.name = model.activeName.isEmpty ? flow.name : (flow.name.isEmpty ? model.activeName : flow.name)
        rebuild()
    }
    private func rebuild() { window?.contentViewController = nil; window = nil; show() }

    init(model: AppModel, step: FirstRun.Step = .name, openSettings: @escaping () -> Void) {
        self.model = model; self.openSettings = openSettings; folderText = model.saveFolderText
        flow = FirstRunFlow(model: model, step: step)
        super.init()
        flow.closeWindow = { [weak self] in self?.close() }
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

    var isVisible: Bool { window?.isVisible == true }

    func show() {
        if window == nil {
            let view = FirstRunView(model: model, flow: flow, openSettings: { [weak self] in self?.openSettings() },
                                    folderText: folderText, change: { [weak self] in self?.changeFolder() }, mediaBundle: mediaBundle)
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
    }
}
