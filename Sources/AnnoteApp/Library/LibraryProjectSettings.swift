import SwiftUI
import AppKit
import AnnoteCore

/// One project's settings page (PRD 5.18): a page of the Library window, built like Settings (the system's grouped form).
/// It holds what already existed (name, About, Show project folder, and Hand off as its last section) and adds only Delete project.
/// Anything derived is read from the item files when the page opens and never stored.
struct LibraryProjectSettings: View {
    let state: LibraryState
    private var model: AppModel { state.model }
    @FocusState private var nameFocused: Bool
    @FocusState private var aboutFocused: Bool

    var body: some View {
        if let p = state.projectID {
            let f = state.facts(for: p)
            VStack(spacing: 0) {
            // Back, top left, like the item page. The toolbar icon opens this page and still closes it, but a toggle that looks the same in both
            // states did not say so. This one names the way out.
            HStack {
                Button { state.leaveProjectSettings() } label: { Label(Words.Library.back, systemImage: "chevron.left") }
                    .buttonStyle(.bordered).help(Words.Library.back)
                Spacer()
            }
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 6)
            Form {
                Section {
                    HStack(spacing: 14) {
                        cover(p)
                        VStack(alignment: .leading, spacing: 3) {
                            // The title is the name field (PRD 5.18). Return saves, clicking away saves, an empty name keeps the old one.
                            // `labelsHidden`: in a grouped Form a titled field draws the title as a label on the left and the text on the right.
                            TextField(Words.Library.nameLabel, text: Binding(get: { state.nameDraft }, set: { state.nameDraft = $0 })).labelsHidden()
                                .textFieldStyle(.plain).font(.system(size: 17, weight: .semibold)).lineLimit(1).focused($nameFocused)
                                .onSubmit { state.commitProjectName() }
                                .onChange(of: nameFocused) { _, now in if !now { state.commitProjectName() } }
                                .accessibilityLabel(Words.Library.nameLabel)
                            if let m = state.nameMessage { Text(m).font(.callout).foregroundStyle(.secondary) }
                            if let a = f.first, let b = f.last {
                                let g = LibraryGrouping(now: model.now())
                                Text(Words.Library.itemsSummary(f.count, g.shortDate(a), g.shortDate(b))).foregroundStyle(.secondary).font(.system(size: 13))
                            } else { Text(Words.Library.itemCount(0)).foregroundStyle(.secondary).font(.system(size: 13)) }
                        }
                        Spacer(minLength: 0)
                    }
                }
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Words.Library.aboutLabel)
                        // The placeholder is the prompt, inside the field. As a title it was drawn as a second "About" label beside an empty,
                        // invisible field, so clicking the word did nothing. The whole box takes the click and focuses the field.
                        TextField("", text: Binding(get: { state.aboutDraft }, set: { state.aboutDraft = $0; state.aboutEdited() }),
                                  prompt: Text(Words.Library.about), axis: .vertical).labelsHidden()
                            .textFieldStyle(.plain).lineLimit(3...8).focused($aboutFocused)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading).contentShape(Rectangle())
                            .onTapGesture { aboutFocused = true }
                            .onChange(of: aboutFocused) { _, now in if !now { state.commitAbout() } }
                            .accessibilityLabel(Words.Library.aboutLabel)
                    }
                }
                thumbnailSection(p)
                Section {
                    LabeledContent(Words.Library.withNote) { Text(Words.Library.withNoteCount(f.withNote, of: f.count)).foregroundStyle(.secondary) }
                    // The Items row is the first to cut (open #33). Kinds with none are not listed.
                    if !f.byKind.isEmpty {
                        LabeledContent(Words.Library.itemsLabel) {
                            Text(f.byKind.map { "\($0.1) \($0.0.rawValue)" }.joined(separator: ", ")).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                        }
                    }
                }
                Section {
                    // One row, each with an icon (PRD 5.18). The words stay: the icons are not enough alone.
                    HStack(spacing: 10) {
                        Button { state.showProjectFolder() } label: { Label(Words.Library.showProjectFolder, systemImage: "folder") }
                        // PRD 5.26: the decision file is written by the app, so there is no "make" step. This copies the line that points an agent at it.
                        // An icon with a tooltip and a spoken name, like the item page's Copy, so it adds no drawn words to the page's limit of 47.
                        // It turns into a check for two seconds after a copy.
                        Button { state.copyAgentLine() } label: { Image(systemName: state.agentLineCopied ? "checkmark" : "doc.on.doc") }
                            .help(state.agentLineCopied ? Words.Library.agentLineCopied : Words.Library.copyAgentLine)
                            .accessibilityLabel(state.agentLineCopied ? Words.Library.agentLineCopied : Words.Library.copyAgentLine)
                        Button(role: .destructive) { state.confirmingDelete = true } label: { Label(Words.Library.deleteProject, systemImage: "trash") }.disabled(!state.canDeleteProject)
                        Spacer(minLength: 0)
                    }
                    // Spoken hint for the only project (PRD 5.18). Not drawn.
                    if !state.canDeleteProject { Color.clear.frame(height: 0).accessibilityHint(Words.Library.onlyProject) }
                }
                // PRD 5.10: the last section. It was a sheet, a sidebar row and a button in the row above (owner, 2026-12-09).
                LibraryHandoffSection(h: state.handoff)
            }
            .formStyle(.grouped)
            .onAppear { if state.focusName { state.focusName = false; nameFocused = true } }
            .onChange(of: state.focusName) { _, now in if now { state.focusName = false; nameFocused = true } }
            .alert(Words.Library.deleteProjectAsk(model.name(of: p), f.count), isPresented: Binding(get: { state.confirmingDelete }, set: { state.confirmingDelete = $0 })) {
                // Cancel is the default and Delete is destructive. Items have no confirm. A project is bigger.
                Button(Words.cancel, role: .cancel) {}.keyboardShortcut(.defaultAction)
                Button(Words.Library.delete, role: .destructive) { state.confirmDeleteProject() }
            } message: {
                if let extra = state.deleteAlertExtra { Text(extra) }
            }
            }
        }
    }

    /// The picture the user chose, else the newest item with a picture, else the letter tile.
    @ViewBuilder private func cover(_ p: String) -> some View {
        if let url = model.thumbnailURL(of: p) {
            LibraryItemImage(url: url, maxPixel: 160).frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else { LibraryProjectTile(name: model.name(of: p), size: 64) }
    }

    /// Thumbnail (PRD 5.18): one of this project's own pictures, an image file, or Automatic. The picker lists the project's pictures,
    /// newest first. Opened from the project's right-click menu it is already showing.
    @ViewBuilder private func thumbnailSection(_ p: String) -> some View {
        let pictures = model.images(in: p)
        Section {
            HStack {
                Menu(Words.Library.thumbnail) {
                    Button(Words.Library.chooseFromProject) { state.pickingThumbnail.toggle() }.disabled(pictures.isEmpty)
                    Button(Words.Library.chooseImage) { Task { await state.chooseThumbnailImage(for: p) } }
                    Button(Words.Library.useAutomatic) { state.chooseThumbnail(nil, for: p); state.pickingThumbnail = false }.disabled(!model.hasChosenThumbnail(p))
                }.fixedSize()
                Spacer(minLength: 0)
            }
            if state.pickingThumbnail && !pictures.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(pictures) { it in
                            let chosen = model.projects.first { $0.id == p }?.cover == it.image
                            Button { if state.chooseThumbnail(it, for: p) { state.pickingThumbnail = false } } label: {
                                LibraryItemCard(item: it, vault: model.vault, maxPixel: 240).frame(width: 96)
                                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.accentColor, lineWidth: chosen ? 2.5 : 0))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.hoverOutline(off: chosen))
                            .accessibilityLabel("#\(it.id) \(LibraryGrouping.title(it))")
                            .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
                        }
                    }.padding(.vertical, 4)
                }
            }
        }
    }
}
