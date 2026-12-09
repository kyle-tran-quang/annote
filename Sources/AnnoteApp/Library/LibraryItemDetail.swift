import SwiftUI
import AnnoteCore

/// The detail of one item (PRD 5.8): the full note, its properties, the image, the exact comment Copy will give, and the actions.
/// Same templates as everywhere else: the comment is `model.comment`, so the preview, the clipboard and the panel always agree.
struct LibraryItemDetail: View {
    let state: LibraryState
    private var model: AppModel { state.model }

    var body: some View {
        // One pane, one thing at a time (PRD 5.12). Selecting an item shows its detail. The Ask button brings the conversation back.
        Group {
            if state.pane == .ask { LibraryAskPane(state: state) }
            else if let item = state.selectedItem { LibraryItemDetailBody(state: state, item: item).id(item.id) }
            else { Text(Words.Library.selectAnItem).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// The item's note, properties, Copy comment and actions. In the side pane it also draws the picture. On the full page (`fullPage`) the
/// picture is the page's own, so it is left out here, the title is larger and the project is always listed.
struct LibraryItemDetailBody: View {
    let state: LibraryState
    let item: Item
    var fullPage = false
    @StateObject private var copied = LibraryLocal(false)
    @StateObject private var editing = LibraryLocal(false)
    @StateObject private var draft = LibraryLocal("")
    @StateObject private var newTheme = LibraryLocal<String?>(nil)
    @StateObject private var titleText = LibraryLocal("")
    @StateObject private var renaming = LibraryLocal(false)
    @StateObject private var wasTitleFocused = LibraryLocal(false)
    @FocusState private var noteFocused: Bool
    @FocusState private var themeFocused: Bool
    @FocusState private var titleFocused: Bool
    private var model: AppModel { state.model }
    private var imageURL: URL? { model.vault.imageURL(item).flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } }
    private var wantsImage: Bool { item.image != nil || item.kind == .frame }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if wantsImage && !fullPage { image }
                noteSection
                properties
                commentSection
                actions
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }
        // One image was just added by hand: its note field opens, with no note yet. Esc or Cancel leaves it as "No note" (PRD 5.14).
        .onAppear {
            if state.consumeNoteFocus(item.id) { draft.value = ""; editing.value = true }
            if state.consumeRename(item.id) { startRename() }
        }
        // Rename from a card's strip arrives after the detail is already showing this item.
        .onChange(of: state.renamingID) { _, now in if now == item.id, state.consumeRename(item.id) { startRename() } }
        // The microphone never outlives the note it is typing into: another item, the page closing and the editor closing all stop it.
        .onDisappear { state.mic.stop() }
        .onChange(of: editing.value) { _, now in if !now { state.mic.stop() } }
    }

    /// The detail's actions are icons with a tooltip and a spoken name and no drawn word, the same rule as the card's hover strip (PRD 5.16).
    private func iconLabel(_ symbol: String) -> some View { Image(systemName: symbol).frame(width: 22, height: 18) }
    private func iconButton(_ symbol: String, _ name: String, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) { iconLabel(symbol) }.buttonStyle(.bordered).help(name).accessibilityLabel(name)
    }

    private func startRename() { titleText.value = item.title; renaming.value = true; wasTitleFocused.value = false; titleFocused = true }
    /// Return saves, clicking away saves, an empty title keeps the old one. Esc cancels.
    private func finishRename() { guard renaming.value else { return }; renaming.value = false; wasTitleFocused.value = false; state.commitRename(item.id, titleText.value) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("#\(item.id) \(item.kind.rawValue)").font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
            if renaming.value {
                TextField(Words.Library.titleField, text: $titleText.value).textFieldStyle(.roundedBorder).font(.system(size: fullPage ? 22 : 15, weight: .semibold))
                    .focused($titleFocused)
                    .onSubmit { finishRename() }
                    .onExitCommand { renaming.value = false; wasTitleFocused.value = false }
                    .onChange(of: titleFocused) { _, f in
                        if f {
                            wasTitleFocused.value = true
                        } else if wasTitleFocused.value {
                            wasTitleFocused.value = false
                            finishRename()
                        }
                    }
                    .onAppear {
                        wasTitleFocused.value = false
                        titleFocused = true
                    }
                    .accessibilityLabel(Words.Library.titleField)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(LibraryGrouping.title(item)).font(.system(size: fullPage ? 26 : 17, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "pencil").font(.system(size: 11)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
                .onTapGesture { startRename() }
                .help(Words.Library.renameItem)
            }
            Text(item.created.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private var image: some View {
        Group {
            if let url = imageURL { LibraryItemImage(url: url, maxPixel: 960, contentMode: .fit).frame(maxWidth: .infinity) }
            else { Text(Words.Library.noImage).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 90).background(.quaternary) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }

    @ViewBuilder private var noteSection: some View {
        if editing.value {
            VStack(alignment: .leading, spacing: 8) {
                TextField(Words.placeholder, text: $draft.value, axis: .vertical)
                    .textFieldStyle(.roundedBorder).lineLimit(2...8).focused($noteFocused)
                    .onSubmit { commit() }
                    .onExitCommand { cancelEdit() }
                    .onAppear { noteFocused = true }
                HStack {
                    Button(Words.Library.save) { commit() }.disabled(draft.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button(Words.Library.cancel) { cancelEdit() }
                    Spacer(minLength: 0)
                    micButton
                }
            }
        } else if item.hasNote {
            VStack(alignment: .leading, spacing: 8) {
                Text(item.note).font(.system(size: 14)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                iconButton("square.and.pencil", Words.Library.editNote) { draft.value = item.note; editing.value = true }
            }
        } else {
            HStack {
                Text(Words.noNote).foregroundStyle(.secondary)
                Spacer()
                iconButton("note.text.badge.plus", Words.addNote) { draft.value = ""; editing.value = true }
            }
        }
    }

    private func commit() {
        state.mic.stop()                              // first, so the last words heard are in the draft before it is read
        model.startEdit(item.id); model.editDraft = draft.value; model.submitEdit()
        editing.value = false
    }

    private func cancelEdit() { state.mic.stop(); editing.value = false }

    /// Dictation for the note (owner, 2026-12-09). Same icons and words as the island's: Dictate, Stop dictating, Microphone is off.
    /// Spoken words go after what is typed. The field takes the keyboard back after a press, so Return still saves.
    private var micButton: some View {
        let mic = state.mic
        let name = mic.state == .listening ? Words.islandMicListening : mic.state == .denied ? Words.islandMicDenied : Words.islandMicIdle
        let symbol = mic.state == .listening ? "mic.fill" : mic.state == .denied ? "mic.slash" : "mic"
        return Button {
            mic.toggle(current: draft.value) { draft.value = $0 }
            noteFocused = true
        } label: { Image(systemName: symbol).frame(width: 22, height: 18).foregroundStyle(mic.state == .listening ? Color.red : Color.primary) }
            .buttonStyle(.bordered).help(name).accessibilityLabel(name)
    }

    private var rows: [(String, String)] {
        let p = item.props
        func r(_ l: String, _ v: String?) -> [(String, String)] { v.flatMap { $0.isEmpty ? nil : $0 }.map { [(l, $0)] } ?? [] }
        var out: [(String, String)] = []
        switch item.kind {
        case .frame: out = r(Words.Library.propFile, p.file) + r(Words.Library.propLink, p.link)
        case .text: out = r(Words.Library.propSite, p.site) + r(Words.Library.propQuote, p.quote)
        case .build: out = r(Words.Library.propRepo, p.repo) + r(Words.Library.propBranch, p.branch) + r(Words.Library.propChanged, p.files?.joined(separator: "\n"))
        case .image: out = r(Words.Library.propApp, p.app) + r(Words.Library.propWindow, p.window) + r(Words.Library.propSize, p.size) + r(Words.Library.propFile, p.dropped)
        case .note: break
        }
        if state.projectID == nil || fullPage { out.insert((Words.Library.propProject, model.name(of: item.project)), at: 0) }
        return out
    }

    @ViewBuilder private var properties: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(row.0).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                        Text(row.1).textSelection(.enabled).lineLimit(6).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    }.font(.system(size: 12))
                }
            }
        }
    }

    private var commentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(Words.Library.comment).font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                copyControl
            }
            Text(model.comment(item)).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                .padding(10).background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.quaternary))
        }
    }

    private func flashCopied() {
        copied.value = true
        Task { @MainActor in try? await Task.sleep(nanoseconds: 2_000_000_000); copied.value = false }
    }

    /// One Copy per item. On a Frame or Image it is a pull-down: Copy (text, unchanged), Copy image, Copy image and note (PRD 5.17).
    /// Other kinds keep a plain button. A missing picture turns the image choices off, and the detail already says "No image".
    /// The icon turns into a check for two seconds after a copy, so "Copied" is still shown, as a symbol, and spoken.
    @ViewBuilder private var copyControl: some View {
        let name = copied.value ? Words.copied : Words.copy
        let symbol = copied.value ? "checkmark" : "doc.on.doc"
        if item.kind == .frame || item.kind == .image {
            let hasFile = model.hasImageFile(item)
            Menu {
                Button(Words.copy) { model.copy(item); flashCopied() }
                Button(Words.Library.copyImage) { if model.copyImage(item) { flashCopied() } }.disabled(!hasFile)
                // Not listed when there is no note (PRD 5.17).
                if item.hasNote { Button(Words.Library.copyImageAndNote) { if model.copyImage(item, withNote: true) { flashCopied() } }.disabled(!hasFile) }
            } label: { iconLabel(symbol) } primaryAction: { model.copy(item); flashCopied() }
            .fixedSize().help(name).accessibilityLabel(name)
        } else {
            iconButton(symbol, name) { model.copy(item); flashCopied() }
        }
    }

    /// Move to another project (PRD 5.2). An icon with a tooltip and a spoken name. Off when there is no other project.
    private var moveMenu: some View {
        let others = model.projects.filter { $0.id != item.project }
        return Menu {
            ForEach(others) { p in Button(p.name) { state.moveItem(item.id, to: p.id) } }
        } label: { iconLabel("folder") }
        .menuIndicator(.hidden).fixedSize().disabled(others.isEmpty)
        .help(Words.Library.moveTo).accessibilityLabel(Words.Library.moveTo)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The theme name field replaces the theme icon while it is open, as the theme button did before.
            if state.projectID != nil, let _ = newTheme.value {
                TextField(Words.Library.themeName, text: Binding(get: { newTheme.value ?? "" }, set: { newTheme.value = $0 }))
                    .textFieldStyle(.roundedBorder).focused($themeFocused)
                    .onSubmit { if state.createTheme(newTheme.value ?? "", adding: item.id) { newTheme.value = nil } }
                    .onExitCommand { newTheme.value = nil }
                    .onAppear { themeFocused = true }
                if state.nameTaken((newTheme.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) {
                    Text(Words.Library.nameTaken).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                if state.projectID != nil, newTheme.value == nil {
                    Menu {
                        ForEach(state.themes) { t in
                            Button { state.toggle(item: item.id, in: t.name) } label: {
                                if state.isIn(item: item.id, theme: t.name) { Label(t.name, systemImage: "checkmark") } else { Text(t.name) }
                            }
                        }
                        if !state.themes.isEmpty { Divider() }
                        Button(Words.Library.newTheme) { newTheme.value = "" }
                    } label: { iconLabel("rectangle.stack.badge.plus") }
                    .menuIndicator(.hidden).fixedSize().help(Words.Library.addToTheme).accessibilityLabel(Words.Library.addToTheme)
                }
                let star = item.starred ? Words.Library.unstar : Words.Library.star
                Button { state.toggleStar(item.id) } label: { iconLabel(item.starred ? "star.fill" : "star").foregroundStyle(item.starred ? Color.yellow : Color.primary) }
                    .buttonStyle(.bordered).help(star).accessibilityLabel(star)
                iconButton("pencil", Words.Library.renameItem) { startRename() }
                moveMenu
                iconButton("trash", Words.Library.delete, role: .destructive) { state.deleteItem(item.id) }
            }
        }
    }
}
