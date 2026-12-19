import SwiftUI
import AnnoteCore

/// Ask (PRD 5.12), in the trailing pane that also shows an item's detail. Laid out like the chats people already know (owner, 2026-12-17:
/// "doesn't look like a proper AI chat interface"): the field is pinned at the bottom, and the conversation scrolls above it. A question is
/// a bubble on the right. An answer is plain text on the page, with its item numbers as links inside the sentences, and Copy under it.
/// Read-only: it cannot edit, move or delete anything.
struct LibraryAskPane: View {
    let state: LibraryState
    private var ask: AskState { state.ask }
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// True while the last row is on screen. The conversation follows new text only then, so someone reading an earlier answer is not pulled away.
    @State private var atBottom = true
    /// The finished chains the person opened. A running one is always open, and a finished one is closed until it is pressed.
    @State private var openChains: Set<Int> = []

    private var canSend: Bool { !ask.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !ask.asking }
    /// The suggestions are requests for a model. With no model, a word match on "Feedback I got" would list almost anything, so they wait for one.
    private var showsSuggestions: Bool { ask.isReady && ask.turns.isEmpty && !ask.asking && !ask.questionFailed }
    private var hasConversation: Bool { !ask.turns.isEmpty || ask.asking }
    private static let bottom = "ask-bottom"

    var body: some View {
        VStack(spacing: 0) {
            header
            conversation
            LibrarySubjectChip(state: state)
            composer
        }
        .modifier(LibrarySubjectDrop(state: state))
        .onAppear { focused = true }
        // A number in an answer is a link to its item (PRD 5.12). Only those links come from here, and the system opener never gets them.
        .environment(\.openURL, OpenURLAction { url in
            guard let id = AskAnswerText.item(in: url) else { return .discarded }
            state.show(item: id, fromAsk: true); return .handled
        })
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 4) {
            Text(Words.Library.ask).font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if hasConversation { iconButton("square.and.pencil", Words.Library.newChat) { ask.newChat(); focused = true } }
            // Same as the toolbar's Ask button: the pane closes and the conversation stays until the Library closes.
            iconButton("xmark", Words.close) { state.pane = .detail }
        }
        .padding(.leading, 18).padding(.trailing, 10).padding(.top, 12).padding(.bottom, 10)
    }

    private func iconButton(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.hoverFill(radius: 7)).help(name).accessibilityLabel(name)
    }

    // MARK: the conversation

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if ask.questionFailed { failedLine } else if !ask.isReady { welcome }
                    if showsSuggestions { suggestions }
                    ForEach(ask.turns) { t in turn(t).id(t.id) }
                    if !ask.followUps.isEmpty { followUps }
                    // The end of the conversation. When it is on screen the view follows new text, and when it is not, it stays where it is.
                    Color.clear.frame(height: 1).id(Self.bottom)
                        .onAppear { atBottom = true }.onDisappear { atBottom = false }
                }
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12).frame(maxWidth: .infinity, alignment: .leading)
            }
            // A conversation and the suggestions both sit against the field, as in a chat. The list of models to choose from reads from the top.
            .defaultScrollAnchor(hasConversation || showsSuggestions ? .bottom : .top)
            .onChange(of: ask.turns.count) { _, _ in follow(proxy, force: ask.turns.last?.kind == .question) }
            .onChange(of: ask.asking) { _, on in if on { follow(proxy, force: true) } }
            // A step arriving makes the working turn taller. Followed only when already at the end, like new text.
            .onChange(of: ask.workingTrace?.steps.count) { _, _ in follow(proxy, force: false) }
        }
    }

    /// A question you just sent always brings the end into view. An answer arriving does only when you were already at the end.
    private func follow(_ proxy: ScrollViewProxy, force: Bool) {
        guard force || atBottom else { return }
        if reduceMotion { proxy.scrollTo(Self.bottom, anchor: .bottom) }
        else { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.bottom, anchor: .bottom) } }
    }

    @ViewBuilder private func turn(_ t: AskState.Turn) -> some View {
        switch t.kind {
        case .question:
            VStack(alignment: .trailing, spacing: 6) {
                if !t.subject.isEmpty { LibrarySubjectStrip(state: state, ids: t.subject) }
                HStack(spacing: 0) {
                    Spacer(minLength: 36)
                    Text(t.text).font(.system(size: 14)).textSelection(.enabled)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color(nsColor: .labelColor).opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        case .working:
            if let tr = t.trace { chain(tr, id: t.id, working: true) }
        case .answer:
            VStack(alignment: .leading, spacing: 8) {
                if let tr = t.trace { chain(tr, id: t.id, working: false) }
                // The sentences carry no numbers (the model is asked for one Entries line, and `AskCitations` takes it off). A number it still
                // wrote inside a sentence stays a link, so a compare answer keeps saying which entry is which.
                Text(AskAnswerText.attributed(t.prose.isEmpty ? t.text : t.prose, existing: ask.existingItems)).font(.system(size: 14)).lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                if !t.cited.isEmpty { LibraryAskSources(state: state, ids: t.cited) }
                HStack(spacing: 0) { iconButton("doc.on.doc", Words.copy) { ask.copy(t) }; Spacer(minLength: 0) }.padding(.leading, -6)
            }
        case .matches:
            VStack(alignment: .leading, spacing: 8) {
                if let tr = t.trace { chain(tr, id: t.id, working: false) }
                Text(t.text).font(.system(size: 12)).foregroundStyle(.secondary); matchRows(t.cited)
            }
        case .status:
            VStack(alignment: .leading, spacing: 8) {
                if let tr = t.trace { chain(tr, id: t.id, working: false) }
                Text(t.text).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: the chain (owner, 2026-12-18: "a thinking chain for each request, 4 or 5 simple words, it has to show something")

    /// What Ask did for this request, a few plain words a step (`AskTrace`). Open and moving while it works, so there is always something
    /// to see, then one quiet line, "Worked for 3 seconds", that opens to the same steps. Real steps of the code, not the model's own reasoning.
    @ViewBuilder private func chain(_ tr: AskTrace, id: Int, working: Bool) -> some View {
        let open = working || openChains.contains(id)
        VStack(alignment: .leading, spacing: 6) {
            if !working {
                Button { if open { openChains.remove(id) } else { openChains.insert(id) } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(open ? 90 : 0)).frame(width: 10)
                        Text(tr.header).font(.system(size: 12)).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityValue(open ? Words.Library.expanded : Words.Library.collapsed)
            }
            if open {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(tr.steps) { step in
                        ChainLine(step: step)
                    }
                }
                .padding(.leading, working ? 0 : 16)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(working ? .updatesFrequently : [])
    }

    // MARK: the field

    /// The field, pinned at the bottom. Return sends. Option Return starts a new line (ASSUMED, not tried, in a vertical field on macOS).
    /// While a question is running the send button becomes Stop, so there is always one way out.
    private var composer: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return HStack(alignment: .bottom, spacing: 8) {
            TextField(ask.hasSubject ? Words.Library.askAboutThese : (hasConversation ? Words.Library.askFollowUp : Words.Library.askPlaceholder), text: Binding(get: { ask.question }, set: { ask.question = $0 }), axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 14)).lineLimit(1...6)
                .focused($focused).focusEffectDisabled()
                .onSubmit { send() }
                .padding(.vertical, 6).padding(.leading, 4)
                .accessibilityLabel(Words.Library.ask)
            sendButton
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay(shape.strokeBorder(Color(nsColor: .separatorColor).opacity(0.7), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 12)
    }

    private func send() { if canSend { ask.submit(); focused = true } }

    /// Up arrow to send, a square to stop. The same round button either way, so it does not jump.
    private var sendButton: some View {
        let stops = ask.asking
        return Button { if stops { ask.stop() } else { send() } } label: {
            Image(systemName: stops ? "stop.fill" : "arrow.up").font(.system(size: stops ? 11 : 13, weight: .semibold))
                .foregroundStyle(canSend || stops ? Color(nsColor: .controlBackgroundColor) : Color(nsColor: .tertiaryLabelColor))
                .frame(width: 28, height: 28)
                .background(canSend || stops ? Color(nsColor: .labelColor) : Color(nsColor: .labelColor).opacity(0.08), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.hoverDim).disabled(!canSend && !stops)
        .help(stops ? Words.Library.stopAsking : Words.Library.send).accessibilityLabel(stops ? Words.Library.stopAsking : Words.Library.send)
    }

    /// Three requests, then the person's own words. A request asks at once.
    /// A few next requests under the newest answer (owner, 2026-12-18: "needs some follow up options after the first response"). Chosen from
    /// facts about the answer, with no model (`AskFollowUps`). A press sends it as typed. One short row that wraps, so it never takes the pane.
    private var followUps: some View {
        LibraryFlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(ask.followUps, id: \.self) { q in
                Button { ask.question = q; ask.submit(); focused = true } label: {
                    Text(q).font(.system(size: 12.5)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                        .contentShape(Capsule())
                }.buttonStyle(.hoverFill(radius: 14))
            }
        }
        .id("ask-follow-ups")
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Words.Library.askIntro).font(.system(size: 14)).foregroundStyle(Color(nsColor: .secondaryLabelColor)).padding(.bottom, 8)
            ForEach(ask.hasSubject ? Words.Library.askSubjectSuggestions : Words.Library.askSuggestions, id: \.self) { q in
                Button { ask.question = q; ask.submit() } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: "arrow.turn.down.right").font(.system(size: 13)).foregroundStyle(Color(nsColor: .tertiaryLabelColor)).frame(width: 18).accessibilityHidden(true)
                        Text(q).font(.system(size: 15)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8).contentShape(Rectangle())
                }.buttonStyle(.hoverFill(radius: 8, outsetX: 8))
            }
        }
    }

    /// The welcome list (PRD 5.12, owner 2026-12-17). Shown when no model is ready: one row per source this Mac can use, each with where it
    /// stands and one button. A press chooses that source and takes its step. Settings has the rest, and says so in one line.
    /// The question field above stays live: with no model it matches words, so it is never dead.
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Words.Library.chooseModel).font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(ask.rows.enumerated()), id: \.element.id) { i, row in
                    if i > 0 { Divider().padding(.horizontal, 12) }
                    welcomeRow(row)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary))
            HStack(spacing: 14) {
                Button(Words.Library.moreInSettings) { state.showSettings() }.buttonStyle(.hoverLink(resting: .accentColor, lit: .accentColor))
                Button(Words.Library.checkAgain) { Task { await ask.refresh() } }.buttonStyle(.hoverLink(resting: .secondary, lit: .primary))
            }.font(.system(size: 12))
            Text(Words.Library.wordMatchNote).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    /// One source: its name, where it stands, and the one step. A row with nothing to press (Apple still getting ready) has no button.
    private func welcomeRow(_ row: ModelRow) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).font(.system(size: 13, weight: .medium))
                Text(row.statusText).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let title = row.stepTitle { Button(title) { Task { await ask.press(row) } }.accessibilityLabel("\(title), \(row.name)") }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }

    /// A question that was sent and not answered. The list is for choosing a model, so this is only the way to look again.
    private var failedLine: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Words.Library.cannotReachModel).font(.system(size: 14))
            Button(Words.Library.tryAgain) { Task { await ask.refresh() } }
            Text(Words.Library.wordMatchNote).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    /// A question that matched words and no model: each match opens its item.
    private func matchRows(_ ids: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(ids, id: \.self) { id in
                if let it = state.model.items.first(where: { $0.id == id }) {
                    Button { state.show(item: id, fromAsk: true) } label: {
                        (Text("#\(id) ").font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary) + Text(LibraryGrouping.title(it)).font(.system(size: 13)))
                            .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.hoverFill(radius: 6, outsetX: 6))
                }
            }
        }
    }
}

/// One step of the chain: its few words, dim once it is done and full while it runs. No check mark and no dot (PRD 5.12): the colour says it,
/// and VoiceOver is told. A running step breathes slowly, and sits still with reduced motion.
private struct ChainLine: View {
    let step: AskStep
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false
    var body: some View {
        let running = step.state == .running
        Text(step.text).font(.system(size: 12.5))
            .foregroundStyle(running ? Color(nsColor: .labelColor) : Color(nsColor: .secondaryLabelColor))
            .opacity(running && dim ? 0.55 : 1)
            .animation(running && !reduceMotion ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true) : .default, value: dim)
            .onAppear { if running && !reduceMotion { dim = true } }
            .accessibilityLabel(step.text)
            .accessibilityValue(Self.spoken(step.state))
    }
    static func spoken(_ s: AskStep.State) -> String {
        switch s { case .running: Words.Library.stepRunning; case .done: Words.Library.stepDone; case .failed: Words.Library.stepFailed }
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
                case .item(let n): Text(model.deletedItem.map { Words.Library.deleted($0) } ?? Words.Library.deletedNumber(n)).foregroundStyle(.secondary)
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
