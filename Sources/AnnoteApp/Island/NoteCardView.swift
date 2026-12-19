import SwiftUI
import AppKit
import AnnoteCore

/// The note card (PRD 5.2), laid out after the owner's Margin reference: where it went, one key hint, a preview, the note.
/// Return, Command-Return and Esc are not handled here: Return is the field's submit, the other two are routed by the controller's
/// local key monitor, which exists only while the island has the keyboard.
struct NoteCardView: View {
    @Bindable var model: AppModel
    let style: IslandStyle
    var micState: MicState = .idle
    var onMic: () -> Void = {}

    private var item: Item? { model.cardItem }
    private var typing: Bool { !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.frame(height: IslandLayout.headerHeight)
            if let item, item.kind == .frame {
                // PRD 5.4: the file the link points at, so a stale clipboard link is visible.
                Text(Words.linkedTo(item.props.file ?? item.title))
                    .font(.system(size: 11)).foregroundStyle(Ink.muted).lineLimit(1).truncationMode(.middle)
                    .frame(height: IslandLayout.linkedHeight).padding(.top, 8)
            }
            preview
            noteRow.frame(height: IslandLayout.fieldHeight).padding(.top, IslandLayout.gap)
            actionRow.frame(height: IslandLayout.actionHeight).padding(.top, IslandLayout.actionGap)
        }
        .padding(.horizontal, IslandLayout.side)
        .padding(.top, IslandLayout.topPad(style))
        .padding(.bottom, IslandLayout.cardBottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 6) {
            Text(Words.savedToPrefix).font(.system(size: 13)).foregroundStyle(Ink.secondary)
            if model.namingProject {
                ProjectNameField(text: $model.projectDraft, size: 13, maxWidth: 180, onSubmit: { model.submitNewProject() }, onCancel: { model.cancelNewProject() })
            } else {
                ProjectMenu(name: model.name(of: item?.project ?? model.activeProject), projects: model.projects,
                            size: 13, weight: .semibold, choose: { model.moveCardItem(to: $0) }, maxWidth: 180, addProject: { model.beginNewProject() })
            }
            Spacer(minLength: 8)
            hint
        }
    }

    /// One hint at a time. Without the keyboard there is no key to press, so the hint says how to get it. A status ("Copied", "Image copied")
    /// takes the hint's place for a moment, so the card never has more words than its budget.
    @ViewBuilder private var hint: some View {
        if let status = model.cardStatus {
            Text(status).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.primary)
        } else if !model.cardHasKeyboard {
            Text(Words.clickToType).font(.system(size: 12)).foregroundStyle(Ink.secondary)
        } else if typing {
            HStack(spacing: 6) { KeyCap(text: Words.hintTypingCap); Text(Words.hintTyping).font(.system(size: 12)).foregroundStyle(Ink.secondary) }
        } else {
            // Clicking "esc to dismiss" does what Esc does: skip the note, keep the item.
            KeyCapButton(action: { model.closeCard(.skip) }) {
                HStack(spacing: 6) { KeyCap(text: Words.hintEmptyCap); Text(Words.hintEmpty).font(.system(size: 12)).foregroundStyle(Ink.secondary) }
                    .contentShape(Rectangle())
            }
        }
    }

    // MARK: preview

    @ViewBuilder private var preview: some View {
        let kind = CardPreview(item)
        if kind != .none, let item {
            Group {
                switch kind {
                case .image: CopyablePicture(url: model.vault.shownImageURL(item)) { model.copyCardImage() }
                case .quote: PreviewText(text: "\u{201C}\(item.props.quote ?? "")\u{201D}")
                case .files: PreviewText(text: (item.props.files ?? []).joined(separator: ", "))
                case .none: EmptyView()
                }
            }
            .frame(height: kind.height).padding(.top, IslandLayout.gap)
        }
    }

    // MARK: note

    private var noteRow: some View {
        HStack(spacing: 8) {
            MicButton(state: micState, action: onMic)
            ZStack {
                NoteField(text: $model.draft, placeholder: Words.placeholder, wantsFocus: model.cardHasKeyboard && !model.namingProject,
                          onSubmit: { model.closeCard(.save) }, onEdit: { model.draftChanged() })
                    .allowsHitTesting(model.cardHasKeyboard)
                // A corner save leaves the keyboard with the user's app. A click on the note asks for it (AGENTS.md).
                if !model.cardHasKeyboard { Color.clear.contentShape(Rectangle()).onTapGesture { model.cardClicked() } }
            }
        }
    }

    /// Real buttons, never shortcuts (AGENTS.md). Delete at the left, in red and away from Save. Save at the right, the one bright button
    /// (owner, 2026-12-12: "the save button can be more prominent and at the bottom"). Return saves, Command-Return saves and copies, Esc skips:
    /// those keys are the controller's and the field's, not these buttons'.
    private var actionRow: some View {
        HStack(spacing: 8) {
            Button(Words.delete) { model.deleteCardItem() }.buttonStyle(IslandButtonStyle(destructive: true))
            Spacer(minLength: 0)
            SaveSplit(save: { model.closeCard(.save) }, saveAndCopy: { model.saveAndCopyCard() }, copyOnly: { model.copyCardOnly() })
        }
    }
}

/// Save, with a menu beside it for the one other thing a person might want: copy the comment too, or copy without saving yet. One bright
/// pill, split by a hairline. The left part is Save. The right part is a chevron that opens "Save and copy" and "Copy only".
/// ASSUMED, not run on a real display: that a SwiftUI Menu works inside the non-activating panel. The project menu in the header is the
/// same pattern and is equally unproven. While it is open the key monitor may also see Esc (unverified).
struct SaveSplit: View {
    let save: () -> Void
    let saveAndCopy: () -> Void
    let copyOnly: () -> Void
    @Environment(\.isRendering) private var rendering
    @StateObject private var overSave = LibraryLocal(false)
    @StateObject private var overMenu = LibraryLocal(false)

    var body: some View {
        HStack(spacing: 0) {
            Button(action: save) {
                Text(Words.save).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.black.opacity(0.88))
                    .padding(.leading, 14).padding(.trailing, 10).frame(height: IslandLayout.actionHeight)
                    .background(Color.white.opacity(overSave.value ? 1.0 : 0.92))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { overSave.value = $0 }
            Rectangle().fill(Color.black.opacity(0.18)).frame(width: 1, height: 16)
            if rendering { chevron } else {
                Menu {
                    Button(Words.saveAndCopy, action: saveAndCopy)
                    Button(Words.copyOnly, action: copyOnly)
                } label: { chevron }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
        }
        .background(Color.white.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private var chevron: some View {
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.black.opacity(0.7))
            .frame(width: 26, height: IslandLayout.actionHeight)
            .background(Color.white.opacity(overMenu.value ? 1.0 : 0.92))
            .contentShape(Rectangle()).onHover { overMenu.value = $0 }
            .accessibilityLabel(Words.saveOptions)
    }
}

/// The saved picture as a button: a click puts the image on the clipboard and leaves the island open (owner, 2026-12-12). "Copy image" shows
/// over it while the pointer is on it, which is also its spoken name.
struct CopyablePicture: View {
    let url: URL?
    let copy: () -> Void
    @StateObject private var over = LibraryLocal(false)
    var body: some View {
        Button(action: copy) {
            CardImage(url: url)
                .overlay(alignment: .bottomTrailing) {
                    if over.value {
                        Text(Words.copyImageLabel).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.primary)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(Color.black.opacity(0.72)))
                            .padding(6)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over.value = $0 }
        .accessibilityLabel(Words.copyImageLabel)
    }
}

/// The saved picture, fitted into a fixed height so the card does not change size when the file is large or missing.
struct CardImage: View {
    let url: URL?
    var body: some View {
        Group {
            if let url, let img = Thumbnail.image(at: url) {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Ink.hairline, lineWidth: 1))
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

struct PreviewText: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Ink.secondary).lineLimit(3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(10)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

/// The microphone. DESIGNED only: the action is whatever the voice code hands in. Three states, drawn from the plain inputs.
struct MicButton: View {
    let state: MicState
    let action: () -> Void
    @StateObject private var over = LibraryLocal(false)
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .regular))
                .foregroundStyle(tint).frame(width: 28, height: 28)
                .background(Circle().fill(state == .listening ? Ink.danger.opacity(0.18) : (over.value ? Ink.wordHover : Color.clear)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { over.value = $0 }
        .accessibilityLabel(label)
    }
    private var symbol: String { state == .listening ? "mic.fill" : state == .denied ? "mic.slash" : "mic" }
    private var tint: Color { state == .listening ? Ink.danger : state == .denied ? Ink.muted : Ink.secondary }
    private var label: String { state == .listening ? Words.islandMicListening : state == .denied ? Words.islandMicDenied : Words.islandMicIdle }
}
