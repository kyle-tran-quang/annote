import AppKit
import SwiftUI
import AnnoteCore

/// PRD 5.11: one small window that names the first project. Permissions are asked at first use, never here.
enum FirstRun {
    static let doneKey = "firstRunDone"

    /// Only when the vault has just been made: one project, still called "My project", nothing saved, and not done before.
    static func shouldShow(projectNames: [String], itemCount: Int, done: Bool) -> Bool {
        projectNames == ["My project"] && itemCount == 0 && !done
    }
    @MainActor static func shouldShow(_ model: AppModel) -> Bool {
        shouldShow(projectNames: model.projects.map(\.name), itemCount: model.items.count, done: model.defaults.bool(forKey: doneKey))
    }
}

struct FirstRunView: View {
    let model: AppModel
    @Binding var name: String
    let done: () -> Void
    let openSettings: () -> Void
    /// The folder row. Agreeing costs nothing: it shows the default and a Change button (PRD 5.15).
    var folderText: String = ""
    var change: () -> Void = {}
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Words.firstRunTitle).font(.headline)
            TextField(Words.setProject, text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(done)
            HStack(spacing: 8) {
                Text(Words.Library.saveFolder).foregroundStyle(.secondary)
                Text(folderText).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Button(Words.Library.change, action: change)
            }
            if model.hotkeyProblem != nil {
                // The shortcut could not be registered, so the line that names it would be wrong (UX 4.2, the conflict variant).
                Text(Words.hotkeyLost).font(.callout).foregroundStyle(Color(nsColor: .systemRed)).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 6) {
                    SettingsKeyCaps(caps: model.hotkey.caps)
                    Text(Words.firstRunLine).foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                if model.hotkeyProblem != nil { Button(Words.openSettings, action: openSettings) }
                Button(Words.firstRunDone, action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        // ASSUMED: focusing the field from here selects its text, as it does when the user tabs into it. Not run here.
        .onAppear { focused = true }
    }
}

@MainActor final class FirstRunWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let openSettings: () -> Void
    private var window: NSWindow?
    private var name: String
    private var finished = false
    /// "~/Annote", redrawn when the user changes it. First run has no items, so a change never needs the move question.
    private var folderText: String
    var pickFolder: () -> URL? = {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.allowsMultipleSelection = false
        return QuietWindows.runModal(p) ? p.url : nil
    }
    private func changeFolder() {
        guard let u = pickFolder(), model.changeSaveFolder(to: u, move: false) else { return }
        folderText = model.saveFolderText
        name = model.activeName.isEmpty ? name : (name.isEmpty ? model.activeName : name)
        rebuild()
    }
    private func rebuild() { window?.contentViewController = nil; window = nil; show() }

    init(model: AppModel, openSettings: @escaping () -> Void) {
        self.model = model; self.openSettings = openSettings; name = model.activeName; folderText = model.saveFolderText
        super.init()
    }

    var isVisible: Bool { window?.isVisible == true }

    func show() {
        if window == nil {
            let view = FirstRunView(model: model, name: Binding(get: { [unowned self] in self.name }, set: { [unowned self] in self.name = $0 }),
                                    done: { [weak self] in self?.finish() }, openSettings: { [weak self] in self?.openSettings() },
                                    folderText: folderText, change: { [weak self] in self?.changeFolder() })
            let host = NSHostingController(rootView: view)
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable]
            w.title = ""                      // the heading is in the window. A title would add words.
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Done, Return and the close button all end here. Once.
    private func finish(closing: Bool = true) {
        guard !finished else { return }
        finished = true
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty, t != model.activeName { model.renameActive(t) }       // an empty name changes nothing
        model.defaults.set(true, forKey: FirstRun.doneKey)
        if closing { window?.close() }
    }
    func windowWillClose(_ notification: Notification) { finish(closing: false) }
}
