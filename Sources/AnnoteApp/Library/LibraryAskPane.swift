import SwiftUI
import AnnoteCore

/// Ask (PRD 5.12), in the trailing pane that also shows an item's detail. From the owner's picture: a header (mark, "Ask", close), a card
/// with the question field, a hint and a send button, then below it the conversation, or in the empty state one line and three suggestions.
/// Read-only: it cannot edit, move or delete anything. A number in an answer is a link that shows that item.
struct LibraryAskPane: View {
    let state: LibraryState
    private var ask: AskState { state.ask }
    @FocusState private var focused: Bool

    private var canSend: Bool { !ask.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !ask.asking }
    /// The suggestions are questions for a model. With no model, a word match on "Feedback I got" would list almost anything, so they wait for one.
    private var showsSuggestions: Bool { ask.isReady && ask.turns.isEmpty && !ask.asking }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            card
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let m = ask.stateMessage { unavailable(m) }
                        if showsSuggestions { suggestions }
                        ForEach(ask.turns) { t in turn(t).id(t.id) }
                        if ask.asking { Text(Words.Library.thinking).foregroundStyle(Color(nsColor: .secondaryLabelColor)).accessibilityAddTraits(.updatesFrequently) }
                    }
                    .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: ask.turns.count) { _, _ in if let last = ask.turns.last { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
        }
        .onAppear { focused = true }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(Words.Library.ask).font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            // Same as the toolbar's Ask button: the pane closes and the conversation stays until the Library closes.
            Button { state.pane = .detail } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.hoverFill(radius: 7)).help(Words.close).accessibilityLabel(Words.close)
        }
        .padding(.leading, 18).padding(.trailing, 10).padding(.top, 12).padding(.bottom, 10)
    }

    /// The question field. It is two lines tall when empty and grows to six. ASSUMED, not tried: that Return sends and Option-Return
    /// starts a new line in a vertical text field on macOS. The send button works either way.
    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            TextField(Words.Library.askPlaceholder, text: Binding(get: { ask.question }, set: { ask.question = $0 }), axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 17)).lineLimit(2...6)
                .focused($focused).focusEffectDisabled()
                .onSubmit { ask.submit() }
                .accessibilityLabel(Words.Library.ask)
            HStack(spacing: 8) {
                Image(systemName: "list.bullet").font(.system(size: 12)).accessibilityHidden(true)
                Text(Words.Library.askHint).font(.system(size: 14))
                Spacer(minLength: 0)
                sendButton
            }.foregroundStyle(Color(nsColor: .secondaryLabelColor))
        }
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 10)
        .background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay(shape.strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
        .padding(.horizontal, 12)
    }

    private var sendButton: some View {
        Button { ask.submit() } label: {
            Image(systemName: "arrow.up").font(.system(size: 14, weight: .medium))
                .foregroundStyle(canSend ? Color(nsColor: .controlBackgroundColor) : Color(nsColor: .tertiaryLabelColor))
                .frame(width: 40, height: 32)
                .background(canSend ? Color(nsColor: .labelColor) : Color(nsColor: .labelColor).opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverDim).disabled(!canSend).accessibilityLabel(Words.Library.send)
    }

    /// One line, then three questions. Clicking one asks it at once.
    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Words.Library.askIntro).font(.system(size: 14)).foregroundStyle(Color(nsColor: .secondaryLabelColor)).padding(.bottom, 8)
            ForEach(Words.Library.askSuggestions, id: \.self) { q in
                Button { ask.question = q; ask.submit() } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: "arrow.turn.down.right").font(.system(size: 13)).foregroundStyle(Color(nsColor: .tertiaryLabelColor)).frame(width: 18).accessibilityHidden(true)
                        Text(q).font(.system(size: 16)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8).contentShape(Rectangle())
                }.buttonStyle(.hoverFill(radius: 8, outsetX: 8))
            }
        }
    }

    /// The states of PRD 5.12: nothing found, found but not running, running with no model, cannot reach. One line and one button.
    private func unavailable(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(message).font(.system(size: 14))
            if ask.prompt == .setUp {
                // Two steps (open #13): the runtime's download page, then one command. Annote downloads nothing itself.
                Text(Words.Library.commandStep).font(.system(size: 12)).foregroundStyle(.secondary)
                Text(LocalModel.pullCommand()).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
            }
            HStack {
                Button(buttonTitle) { Task { await ask.primary() } }
                if ask.prompt != .tryAgain { Button(Words.Library.checkAgain) { Task { await ask.refresh() } } }
            }
            Text(Words.Library.wordMatchNote).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
    private var buttonTitle: String {
        switch ask.prompt { case .setUp: Words.Library.setUp; case .start: Words.Library.start; case .copyCommand: Words.Library.copyCommand; case .tryAgain: Words.Library.tryAgain; case .none: "" }
    }

    @ViewBuilder private func turn(_ t: AskState.Turn) -> some View {
        switch t.kind {
        case .question:
            Text(t.text).font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
        case .answer:
            VStack(alignment: .leading, spacing: 8) { Text(t.text).font(.system(size: 14)).textSelection(.enabled); links(t.cited) }
        case .matches:
            VStack(alignment: .leading, spacing: 8) { Text(t.text).font(.system(size: 12)).foregroundStyle(.secondary); matchRows(t.cited) }
        case .status:
            Text(t.text).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    /// Clicking a number shows that item (PRD 5.12). Only numbers of real items are offered.
    private func links(_ ids: [Int]) -> some View {
        LibraryFlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(ids, id: \.self) { id in
                Button("#\(id)") { state.show(item: id) }.buttonStyle(.hoverLink(resting: .accentColor, lit: .accentColor)).font(.system(size: 12, design: .monospaced)).accessibilityLabel("#\(id)")
            }
        }
    }
    private func matchRows(_ ids: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(ids, id: \.self) { id in
                if let it = state.model.items.first(where: { $0.id == id }) {
                    Button { state.show(item: id) } label: {
                        (Text("#\(id) ").font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary) + Text(LibraryGrouping.title(it)).font(.system(size: 13)))
                            .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.hoverFill(radius: 6, outsetX: 6))
                }
            }
        }
    }
}

/// The one Undo bar (PRD 5.17): at the bottom of the Library content area, over every page, for item and project deletes.
/// It never opens the detail, and Undo restores without selecting. With reduced motion it shows with no transition, and VoiceOver announces it.
/// A failure shows one inline message here, not on the island.
struct LibraryUndoBar: View {
    let state: LibraryState
    private var model: AppModel { state.model }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let m = model.libraryError {
            bar { Text(m).foregroundStyle(.secondary).lineLimit(2); Spacer(); Button(Words.dismiss) { model.dismissLibraryError() } }
        } else if let r = state.arrange.removedText {
            bar { Text(r).foregroundStyle(.secondary).lineLimit(1); Spacer(); Button(Words.undo) { state.undo() } }
        } else if let u = model.undoBar {
            bar {
                switch u {
                case .item(let n): Text(Words.Library.deletedNumber(n)).foregroundStyle(.secondary)
                case .project(let name): Text(Words.Library.deletedProject(name)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(); Button(Words.undo) { state.undo() }
            }
        }
    }

    private func bar<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10, content: content).padding(.horizontal, 16).padding(.vertical, 10).background(.bar)
        }
        .transition(reduceMotion ? .identity : .opacity)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.updatesFrequently)
    }
}
