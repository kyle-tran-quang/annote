import AppKit
import SwiftUI
import AnnoteCore

/// The window that says the save shortcut cannot work (owner, 2026-12-12). It used to be one line in the island that went away after 7 seconds,
/// before anyone could read why. This stays until the person closes it. It never takes the keyboard or activates Annote: it is ordered in
/// front and nothing more, the same rule as the island (AGENTS.md "Never steal focus unprompted").
///
/// What it holds: the shortcut as key caps, a title, what holds the shortcut, and what to do. "Open Settings" goes to the shortcut row.
/// Closing it keeps it closed for that same problem (`AppModel.closeHotkeyNotice`), so it does not come back at every refresh.
///
/// ASSUMED, not run here: that `orderFrontRegardless` shows a titled window of an accessory app without making it key, and that the Keyboard
/// Shortcuts pane is where macOS turns the input source shortcut off (System Settings, Keyboard, Keyboard Shortcuts, Input Sources).
struct ShortcutNoticeView: View {
    let caps: [String]
    let problem: HotkeyProblem
    let openSettings: () -> Void
    let close: () -> Void

    var isMacOS: Bool { if case .macOS = problem { true } else { false } }
    /// Opens where macOS turns the shortcut off. Only drawn when macOS holds it.
    var openMacOS: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsKeyCaps(caps: caps, large: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(Words.noticeTitle).font(.headline).accessibilityAddTraits(.isHeader)
                Text(Words.noticeCause(problem)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Text(Words.noticeFix).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack {
                // macOS holds it: the button that turns it off there comes first, and Pick another stays the default (Return).
                if isMacOS { Button(Words.openKeyboardShortcuts, action: openMacOS).fixedSize() }
                Spacer(minLength: 8)
                Button(Words.close, action: close).keyboardShortcut(.cancelAction)
                Button(Words.openSettings, action: openSettings).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380, height: 230, alignment: .topLeading)
    }
}

@MainActor final class ShortcutNoticeController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let openSettings: () -> Void
    private(set) var window: NSWindow?
    private var closing = false

    init(model: AppModel, openSettings: @escaping () -> Void) { self.model = model; self.openSettings = openSettings }

    var isVisible: Bool { window?.isVisible == true }

    /// Shows the window for `problem`, or updates it when it is already up.
    func show(_ problem: HotkeyProblem) {
        closing = false
        var view = ShortcutNoticeView(caps: model.hotkey.caps, problem: problem,
                                      openSettings: { [weak self] in self?.openSettings(); self?.dismiss() },
                                      close: { [weak self] in self?.dismiss() })
        // The window stays: the person goes to System Settings, turns it off, and comes back to this window or Settings.
        view.openMacOS = { SettingsLogic.openShortcutsPane(for: problem) }
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.styleMask = [.titled, .closable]
            w.title = ""                        // the heading is in the window
            w.isReleasedWhenClosed = false
            w.level = .floating                 // it stays where it can be read until it is closed
            w.delegate = self
            w.center()
            window = w
        } else {
            (window?.contentViewController as? NSHostingController<ShortcutNoticeView>)?.rootView = view
        }
        if QuietWindows.on { QuietWindows.apply(window) } else { window?.orderFrontRegardless() }     // never makeKey, never activate
    }

    /// The model no longer has a problem: the person fixed it, or macOS changed. Closes without saying it was closed by hand.
    func hide() {
        guard window != nil else { return }
        closing = true
        window?.close()
    }

    /// The person closed it (the button, the title bar, Esc). The model remembers, so the same problem does not raise it again.
    private func dismiss() { model.closeHotkeyNotice() }

    func windowWillClose(_ notification: Notification) {
        if !closing { model.closeHotkeyNotice() }
        closing = false
    }
}
