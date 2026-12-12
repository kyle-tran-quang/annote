import AppKit
import SwiftUI
import AnnoteCore

/// Settings, a page of the Library window (a sidebar row, not a window). Laid out as a long page: a large title, a heading over each
/// rounded card, rows divided by hairlines, the control at the right edge (owner's reference, 2026-12-09).
/// The controls and the type are the system's (owner, 2026-12-09: "native macOS switchers and typography"): `Toggle` as a switch, a
/// segmented `Picker`, bordered buttons and pop-ups, and the text styles (`.largeTitle`, `.headline`, `.body`, `.callout`). Nothing
/// here draws its own switch, button or font size. Only the card and its hairlines are laid out by hand, in `SettingsStyle`.
/// AGENTS.md "Language" still rules: no help text under a row, no status dots. A line under a label is a value (a path), not an explanation.
/// Every word comes from `Words`.
struct SettingsView: View {
    let state: SettingsState
    private var model: AppModel { state.model }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsStyle.sectionGap) {
                Text(Words.menuSettings).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                // Regrouped 2026-12-09 (UX review): what saves, then how the app looks and starts, then what makes saving work, then connections.
                section(Words.secSaving) { savingRows }
                section(Words.secApp) { appRows }
                // PRD 5.15: the save folder. One root holds every project. Per-project settings are on the project settings page (5.18).
                section(Words.secAccess) { accessRows }
                // Connections: the Figma MCP setup for the agent the user picks (copies text, never edits another app's files), and the local model Ask uses.
                section(Words.secConnections) { connectionRows }
                // Feedback (owner, 2026-12-10): sent to the developer's form when Send is pressed, never otherwise.
                section(Words.secFeedback) { FeedbackForm(state: state) }
                // About: the version, the developer, and the update check (owner, 2026-12-09). No license or source rows (owner, 2026-12-09).
                section(Words.secAbout) { aboutRows }
            }
            .frame(maxWidth: SettingsStyle.pageWidth, alignment: .leading)
            .padding(.horizontal, 28).padding(.top, 28).padding(.bottom, 40)
            // The column sits in the middle of the window (owner, 2026-12-10). The text inside it still starts at the left edge of the cards.
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .sheet(isPresented: Binding(get: { state.guide != nil }, set: { if !$0 { state.closeGuide() } })) {
            if let g = state.guide { McpGuideSheet(guide: g, close: { state.closeGuide() }) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in state.refreshScreen() }
    }

    private func section<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            SettingsCard { rows() }
        }
    }

    // MARK: Saving

    @ViewBuilder private var savingRows: some View {
        // Each setting that has a demo sits in a `SettingsDemoGroup` (PRD 5.22): its row, and the demo at the right.
        SettingsDemoGroup {
            HotkeyRow(editor: state.editor)
        } below: {
            HotkeyMessage(editor: state.editor)
        } demo: {
            ShortcutDemo(caps: state.editor.model.hotkey.caps, recording: state.editor.recording)
        }
        SettingsDivider()
        // A corner macOS uses stays in the list, greyed, and says what it does (PRD 5.1).
        SettingsDemoGroup {
            SettingsRow(Words.setCorner) {
                CornerPopUp(choices: SettingsLogic.cornerChoices(model.cornerStatuses), selection: model.corner) { model.setCorner($0) }
                    .accessibilityLabel(Words.setCorner).fixedSize()
            }
        } demo: {
            HotCornerDemo(corner: model.corner, statuses: model.cornerStatuses)
        }
        SettingsDivider()
        // Reminder (open #5): off until chosen. A habit cue for saving, so it sits with the ways to save. Turning it on opens the rows that
        // shape it: the hours, weekends, and a sample, so a person sees the nudge before it ever comes unasked.
        // One demo spans the Reminder row and the rows under it, and reacts to all of them.
        SettingsDemoGroup {
            SettingsRow(Words.setReminder) {
                Picker(Words.setReminder, selection: Binding(get: { model.reminder.minutes }, set: { model.setReminder(minutes: $0) })) {
                    Text(Words.off).tag(0)
                    ForEach(Reminder.choices, id: \.self) { Text(Words.reminderChoice($0)).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            if model.reminder.isOn { reminderRows }
        } demo: {
            ReminderDemo(reminder: model.reminder, caps: model.hotkey.caps)
        }
    }

    /// The rows under the Reminder choice. From can only go as late as the hour before Until, and Until only as early as the hour after From,
    /// so the window is never empty. Nothing explains them: the sample is how a person learns what the nudge is.
    @ViewBuilder private var reminderRows: some View {
        let r = model.reminder
        SettingsDivider()
        SettingsRow(Words.reminderFrom) {
            Picker(Words.reminderFrom, selection: Binding(get: { r.startHour }, set: { model.setReminderHours(start: $0, end: r.endHour) })) {
                ForEach(Reminder.startChoices(end: r.endHour), id: \.self) { Text(Words.reminderHour($0)).tag($0) }
            }
            .labelsHidden().fixedSize()
        }
        SettingsDivider()
        SettingsRow(Words.reminderUntil) {
            Picker(Words.reminderUntil, selection: Binding(get: { r.endHour }, set: { model.setReminderHours(start: r.startHour, end: $0) })) {
                ForEach(Reminder.endChoices(start: r.startHour), id: \.self) { Text(Words.reminderHour($0)).tag($0) }
            }
            .labelsHidden().fixedSize()
        }
        SettingsDivider()
        SettingsRow(Words.reminderWeekends) {
            Toggle(Words.reminderWeekends, isOn: Binding(get: { r.weekends }, set: { model.setReminderWeekends($0) }))
                .labelsHidden().toggleStyle(.switch)
        }
        SettingsDivider()
        SettingsRow(Words.reminderSample) {
            Button(Words.reminderShow) { model.showReminderSample() }.buttonStyle(.bordered)
        }
    }

    // MARK: App

    @ViewBuilder private var appRows: some View {
        SettingsDemoGroup {
            SettingsRow(Words.setDisplay) {
                Picker(Words.setDisplay, selection: Binding(get: { model.display }, set: { model.setDisplay($0) })) {
                    ForEach(DisplayStyle.allCases, id: \.self) { Text(SettingsLogic.displayLabel($0)).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                // Off is about hover only. The demo shows that as a picture. VoiceOver gets it as words (never drawn).
                .accessibilityHint(model.display == .off ? Words.displayOffHint : "")
            }
        } demo: {
            DisplayDemo(style: model.display, screenHasNotch: SettingsLogic.thisScreenHasNotch, caps: model.hotkey.caps)
        }
        if SettingsLogic.showsAutoHide(screenHasNotch: SettingsLogic.thisScreenHasNotch) {
            SettingsDivider()
            SettingsDemoGroup {
                SettingsRow(Words.setAutoHide) {
                    Toggle(Words.setAutoHide, isOn: Binding(get: { model.hideWhenIdle }, set: { model.setHideWhenIdle($0) }))
                        .labelsHidden().toggleStyle(.switch)
                        .accessibilityHint(model.hideWhenIdle ? Words.autoHideHint : "")
                }
            } demo: {
                AutoHideDemo(isOn: model.hideWhenIdle)
            }
        }
        SettingsDivider()
        loginRows
        SettingsDivider()
        SettingsDemoGroup {
            SettingsRow(Words.setDock) {
                Toggle(Words.setDock, isOn: Binding(get: { model.dockIcon }, set: { model.setDockIcon($0) }))
                    .labelsHidden().toggleStyle(.switch)
            }
        } demo: {
            DockDemo(isOn: model.dockIcon)
        }
    }

    /// Open at login (PRD 5.11). A switch, and the reason under it only when macOS refused or is waiting for the user.
    @ViewBuilder private var loginRows: some View {
        SettingsDemoGroup {
            SettingsRow(Words.setLogin) {
                Toggle(Words.setLogin, isOn: Binding(get: { state.loginIsOn }, set: { state.setLogin($0) }))
                    .labelsHidden().toggleStyle(.switch)
                    .disabled(state.loginState == .unavailable)
            }
        } below: {
            if let m = state.loginMessage ?? (state.loginState == .needsApproval ? Words.loginApprove : nil) {
                SettingsMessage(m) { Button(Words.openSystemSettings) { if let u = SettingsLogic.loginItemsPane { QuietWindows.open(u) } }.buttonStyle(.bordered) }
            }
        } demo: {
            LoginDemo(isOn: state.loginIsOn)
        }
    }

    // MARK: Access

    @ViewBuilder private var accessRows: some View {
        SettingsDemoGroup {
            SettingsRow(Words.setAccess) {
                HStack(spacing: 12) {
                    Text(SettingsLogic.screenStatus(allowed: state.screenAllowed)).foregroundStyle(.secondary)
                    if state.screenAllowed {
                        Button(Words.openSystemSettings) { if let u = SettingsLogic.screenRecordingPane { QuietWindows.open(u) } }.buttonStyle(.bordered)
                    } else {
                        Button(Words.resetScreen) { state.resetScreen() }.buttonStyle(.bordered)
                    }
                }
            }
        } demo: {
            ScreenRecordingDemo(allowed: state.screenAllowed)
        }
        SettingsDivider()
        SettingsRow(Words.Library.saveFolder, detail: model.saveFolderText, detailIsError: model.saveFolderMissing) {
            HStack(spacing: 8) {
                Button(Words.Library.change) { state.chooseSaveFolder() }.buttonStyle(.bordered)
                if state.canUseDefaultFolder { Button(Words.Library.useDefault) { state.useDefaultFolder() }.buttonStyle(.bordered) }
                Button(Words.showInFinder) { QuietWindows.open(model.vault.root) }.buttonStyle(.bordered)
            }
        }
        if model.saveFolderMissing { SettingsMessage(Words.Library.saveFolderMissing) }
        if let ask = state.pendingMove {
            // Files already saved when the folder changes (open #18): move them or leave them. Nothing is deleted.
            SettingsMessage(Words.Library.moveAskFolder(state.pendingFolderName ?? ""), error: false) {
                HStack(spacing: 8) {
                    Button(Words.Library.moveFiles) { state.finishFolderChange(move: true) }
                    Button(Words.Library.leaveThem) { state.finishFolderChange(move: false) }
                    Button(Words.cancel) { state.pendingMove = nil }
                }
                .buttonStyle(.bordered)
            }
            .id(ask)
        }
    }

    // MARK: Connections

    @ViewBuilder private var connectionRows: some View {
        SettingsRow(Words.setAgent) {
            HStack(spacing: 8) {
                Menu(Words.copySetup) {
                    ForEach(AgentSetup.entries) { e in Button(e.name) { state.copyAgentSetup(e.name) } }
                }
                .fixedSize()
                Button(Words.setGuide) { state.openGuide() }.buttonStyle(.bordered)
            }
        }
        SettingsDivider()
        // PRD 5.12: which model Ask uses. One shared store: Annote lists every model the runtime has and keeps no copy.
        SettingsRow(Words.Library.localModel) { Text(state.modelSummary).foregroundStyle(.secondary) }
        if state.modelChoices.count > 1 {
            SettingsDivider()
            SettingsRow(Words.Library.modelChoice) {
                Picker(Words.Library.modelChoice, selection: Binding(get: { state.modelChosen }, set: { state.chooseModel($0) })) {
                    ForEach(state.modelChoices) { m in Text(m.name).tag(m.name) }
                }
                .labelsHidden().fixedSize()
            }
        }
    }

    // MARK: About

    @ViewBuilder private var aboutRows: some View {
        SettingsRow(Words.aboutVersion) { Text(state.currentVersion).foregroundStyle(.secondary) }
        SettingsDivider()
        SettingsRow(Words.aboutDeveloper) { Text(Words.aboutDeveloperValue).foregroundStyle(.secondary) }
        SettingsDivider()
        SettingsRow(Words.aboutUpdates) {
            HStack(spacing: 12) {
                updateStatus
                Button(Words.aboutCheck) { Task { await state.checkForUpdates() } }.buttonStyle(.bordered).disabled(state.checkingUpdate || state.updateBusy)
            }
        }
        if state.update == .failed { SettingsMessage(Words.aboutCheckFailed) }
        if state.updateStage == .failed { SettingsMessage(Words.aboutInstallFailed) }
    }

    /// What sits left of the Check button. Update and Restart are two presses on purpose: the app never quits by itself (AGENTS.md). A copy that
    /// cannot replace itself (run from a disk image, say) has no Update button and keeps Download, the way it worked before.
    @ViewBuilder private var updateStatus: some View {
        switch state.updateStage {
        case .preparing: Text(Words.aboutDownloading).foregroundStyle(.secondary)
        case .ready(let v):
            Text(Words.aboutReady(v)).foregroundStyle(.secondary)
            Button(Words.aboutRestart) { Task { await state.restartToUpdate() } }.buttonStyle(.borderedProminent)
        case .restarting: Text(Words.aboutRestarting).foregroundStyle(.secondary)
        case .idle, .failed:
            switch state.update {
            case .upToDate: Text(Words.aboutUpToDate).foregroundStyle(.secondary)
            case .available(let v, let page, _):
                Text(Words.aboutAvailable(v)).foregroundStyle(.secondary)
                if state.canInstallUpdate { Button(Words.aboutUpdate) { Task { await state.installUpdate() } }.buttonStyle(.borderedProminent) }
                if !state.canInstallUpdate || state.updateStage == .failed { Button(Words.aboutDownload) { QuietWindows.open(page) }.buttonStyle(.bordered) }
            case .failed, nil: if state.checkingUpdate { Text(Words.aboutChecking).foregroundStyle(.secondary) }
            }
        }
    }
}

// MARK: - Feedback

/// The body of the Feedback card: a message, an optional email for a reply, and Send. No sentence explains it. What Send does is its
/// tooltip and spoken hint (`Words.feedbackSendHint`). Both fields are locked while a send is out, so nothing typed then is lost when the card clears.
struct FeedbackForm: View {
    @Bindable var state: SettingsState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $state.feedbackText)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 4).padding(.vertical, 6)
                    .accessibilityLabel(Words.feedbackPlaceholder)
                if state.feedbackText.isEmpty {
                    Text(Words.feedbackPlaceholder).foregroundStyle(.secondary)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(height: 96)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))

            TextField(Words.feedbackEmailPlaceholder, text: $state.feedbackEmail)
                .textFieldStyle(.roundedBorder)
                .textContentType(.emailAddress)
                .accessibilityLabel(Words.feedbackEmailPlaceholder)

            HStack(spacing: 12) {
                status
                Spacer(minLength: 12)
                Button(Words.feedbackSend) { Task { await state.sendFeedback() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!state.canSendFeedback)
                    .help(Words.feedbackSendHint)
                    .accessibilityHint(Words.feedbackSendHint)
            }
        }
        .disabled(state.feedbackStatus == .sending)
        .padding(12)
    }

    @ViewBuilder private var status: some View {
        switch state.feedbackStatus {
        case .idle: EmptyView()
        case .sending: Text(Words.feedbackSending).foregroundStyle(.secondary)
        case .sent: Text(Words.feedbackSent).foregroundStyle(.secondary)
        case .badEmail: Text(Words.feedbackBadEmail).font(.callout).foregroundStyle(Color(nsColor: .systemRed)).fixedSize(horizontal: false, vertical: true)
        case .failed: Text(Words.feedbackFailed).font(.callout).foregroundStyle(Color(nsColor: .systemRed)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Pieces of the page

/// Sizes and colours of the page, in one place. The card is the system's fill colour, so light and dark both work.
enum SettingsStyle {
    static let pageWidth: CGFloat = 640
    static let sectionGap: CGFloat = 28
    static let radius: CGFloat = 12
    static let cardFill = Color(nsColor: .quaternarySystemFill)
}

/// The rounded card a group of rows sits in.
struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: SettingsStyle.radius, style: .continuous).fill(SettingsStyle.cardFill))
    }
}

/// The line between two rows. It stops short of the card's edges.
struct SettingsDivider: View {
    var body: some View { Divider().padding(.horizontal, 12).accessibilityHidden(true) }
}

/// One row: the label at the left, the control at the right. `detail` is a value under the label, such as the save folder's path.
struct SettingsRow<Control: View>: View {
    let title: String
    var detail: String?
    var detailIsError = false
    @ViewBuilder var control: Control

    init(_ title: String, detail: String? = nil, detailIsError: Bool = false, @ViewBuilder control: () -> Control) {
        self.title = title; self.detail = detail; self.detailIsError = detailIsError; self.control = control()
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                if let detail {
                    Text(detail).font(.callout).foregroundStyle(detailIsError ? Color(nsColor: .systemRed) : .secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 12)
            control.fixedSize()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(minHeight: 40)
    }
}

/// A line under a row inside the same card: why a change did not work, or a question about it. It can carry buttons.
struct SettingsMessage<Actions: View>: View {
    let text: String
    var error = true
    @ViewBuilder var actions: Actions

    init(_ text: String, error: Bool = true, @ViewBuilder actions: () -> Actions) { self.text = text; self.error = error; self.actions = actions() }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text).font(.callout).foregroundStyle(error ? Color(nsColor: .systemRed) : .primary).fixedSize(horizontal: false, vertical: true)
            actions
        }
        .padding(.horizontal, 12).padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
extension SettingsMessage where Actions == EmptyView {
    init(_ text: String, error: Bool = true) { self.init(text, error: error) { EmptyView() } }
}

/// The Save shortcut row (PRD 5.1). The caps always show the shortcut that is live now, never the one being tried.
/// The reason a shortcut was refused is `HotkeyMessage`, drawn under the row and its demo.
struct HotkeyRow: View {
    let editor: HotkeyEditor

    var body: some View {
        SettingsRow(Words.setShortcut) {
            HStack(spacing: 8) {
                if editor.recording {
                    Text(Words.hotkeyRecording).foregroundStyle(.secondary)
                    Button(Words.cancel) { editor.cancel() }.buttonStyle(.bordered)
                } else {
                    SettingsKeyCaps(caps: editor.model.hotkey.caps).padding(.trailing, 4)
                    Button(Words.hotkeyChange) { editor.change() }.buttonStyle(.bordered)
                    if editor.showsReset { Button(Words.hotkeyReset) { editor.reset() }.buttonStyle(.bordered) }
                }
            }
        }
    }
}

/// Why the last shortcut was refused, or that another app took the saved one. Nothing when there is no problem.
struct HotkeyMessage: View {
    let editor: HotkeyEditor
    var body: some View {
        if let m = editor.message {
            SettingsMessage(m) {
                if editor.offersMacOSPage { Button(Words.openKeyboardShortcuts) { editor.openMacOSPage() }.buttonStyle(.bordered) }
            }
        }
    }
}

/// One cap per key, drawn from the key's own symbol or name (AGENTS.md "Language"). Words for VoiceOver, not the symbols.
struct SettingsKeyCaps: View {
    let caps: [String]
    /// First run draws the shortcut big, because it is the one thing in that step.
    var large = false
    var body: some View {
        HStack(spacing: large ? 8 : 4) {
            ForEach(Array(caps.enumerated()), id: \.offset) { _, c in
                Text(c)
                    .font((large ? Font.title2 : Font.callout).weight(.medium))
                    .foregroundStyle(.primary)          // LabeledContent would draw it in the secondary colour
                    .padding(.horizontal, large ? 12 : 6).padding(.vertical, large ? 6 : 2)
                    .background(RoundedRectangle(cornerRadius: large ? 8 : 5).fill(Color(nsColor: .quaternarySystemFill)))
                    .overlay(RoundedRectangle(cornerRadius: large ? 8 : 5).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SettingsLogic.spoken(caps))
    }
}

/// The Hot corner picker: Off, then the four corners. It is an NSPopUpButton, the system's own pop-up, and not a SwiftUI Picker,
/// because a menu item's enabled state is set here by hand and can be read back. SwiftUI fills a Picker's menu only when it opens.
/// A choice that sends a corner macOS uses is refused by `AppModel.setCorner` as well.
struct CornerPopUp: NSViewRepresentable {
    var choices: [SettingsCornerChoice]
    var selection: Corner?
    var onSelect: (Corner?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSPopUpButton {
        let b = NSPopUpButton(frame: .zero, pullsDown: false)
        b.alignment = .right            // the chosen title sits at the right edge, as in SwiftUI's own pickers
        b.target = context.coordinator; b.action = #selector(Coordinator.picked(_:))
        return b
    }
    func updateNSView(_ b: NSPopUpButton, context: Context) {
        context.coordinator.onSelect = onSelect
        Self.fill(b, choices: choices, selection: selection)
    }

    /// Item 0 is Off. The rest follow `choices`. A taken corner is disabled, never removed.
    static func fill(_ b: NSPopUpButton, choices: [SettingsCornerChoice], selection: Corner?) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let off = NSMenuItem(title: Words.off, action: nil, keyEquivalent: "")
        menu.addItem(off)
        for c in choices {
            let i = NSMenuItem(title: c.label, action: nil, keyEquivalent: "")
            i.representedObject = c.corner.rawValue
            i.isEnabled = c.enabled
            menu.addItem(i)
        }
        b.menu = menu
        b.selectItem(at: selection.flatMap { s in choices.firstIndex { $0.corner == s } }.map { $0 + 1 } ?? 0)
    }

    @MainActor final class Coordinator: NSObject {
        var onSelect: (Corner?) -> Void = { _ in }
        @objc func picked(_ sender: NSPopUpButton) {
            onSelect((sender.selectedItem?.representedObject as? String).flatMap(Corner.init(rawValue:)))
        }
    }
}
