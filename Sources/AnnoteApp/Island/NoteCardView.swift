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
            ProjectMenu(name: model.name(of: item?.project ?? model.activeProject), projects: model.projects,
                        size: 13, weight: .semibold, choose: { model.moveCardItem(to: $0) }, maxWidth: 180)
            Spacer(minLength: 8)
            hint
        }
    }

    /// One hint at a time. Without the keyboard there is no key to press, so the hint says how to get it.
    @ViewBuilder private var hint: some View {
        if !model.cardHasKeyboard {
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
                case .image: CardImage(url: model.vault.imageURL(item))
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
                NoteField(text: $model.draft, placeholder: Words.placeholder, wantsFocus: model.cardHasKeyboard,
                          onSubmit: { model.closeCard(.save) }, onEdit: { model.draftChanged() })
                    .allowsHitTesting(model.cardHasKeyboard)
                // A corner save leaves the keyboard with the user's app. A click on the note asks for it (AGENTS.md).
                if !model.cardHasKeyboard { Color.clear.contentShape(Rectangle()).onTapGesture { model.cardClicked() } }
            }
        }
    }

    /// Real buttons, never shortcuts (AGENTS.md). Under the field so the field keeps the full width, as in the reference.
    private var actionRow: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Button(Words.copy) { model.copyFromCard() }.buttonStyle(IslandButtonStyle())
            Button(Words.undo) { model.undo() }.buttonStyle(IslandButtonStyle())
        }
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
