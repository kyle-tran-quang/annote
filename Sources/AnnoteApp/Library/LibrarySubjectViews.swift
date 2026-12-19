import SwiftUI
import AnnoteCore

/// What the chat is about, shown where the person can see and change it (owner, 2026-12-18: "ask about this", from a right-click, the item page
/// or a selection). The chip sits above the question field. Each question's own bubble carries small pictures of what it was asked about.

/// A tile: the picture, or a symbol when the item has none. The number is its spoken name.
struct LibrarySubjectTile: View {
    let state: LibraryState
    let item: Item
    var width: CGFloat = 52, height: CGFloat = 40
    var body: some View {
        ZStack {
            if let url = state.model.vault.shownImageURL(item) { LibraryItemImage(url: url, maxPixel: Int(width * 2)) }
            else {
                Rectangle().fill(.quaternary)
                Image(systemName: item.kind == .note ? "text.alignleft" : "photo").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }
}

/// The set the chat is about, above the field: up to four small pictures, how many there are, and a cross that lets go of all of them. A press on
/// a picture shows that item and Back brings the chat back. Each picture has its own cross on hover, so one can be taken out.
struct LibrarySubjectChip: View {
    let state: LibraryState
    private var ask: AskState { state.ask }
    @State private var hovered: Int?

    var body: some View {
        let items = ask.subjectItems
        if !items.isEmpty {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    ForEach(items.prefix(4)) { it in
                        Button { state.show(item: it.id, fromAsk: true) } label: { LibrarySubjectTile(state: state, item: it, width: 40, height: 30) }
                            .buttonStyle(.plain)
                            .overlay(alignment: .topTrailing) {
                                if hovered == it.id {
                                    Button { ask.detach(it.id) } label: {
                                        Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(.white, Color.black.opacity(0.6))
                                    }.buttonStyle(.plain).offset(x: 4, y: -4).help(Words.Library.detachItem).accessibilityLabel(Words.Library.detachItem)
                                }
                            }
                            .onHover { hovered = $0 ? it.id : (hovered == it.id ? nil : hovered) }
                            .help(LibraryAskSources.tooltip(it, now: state.model.now()))
                            .accessibilityLabel(LibraryAskSources.spoken(it, now: state.model.now()))
                            // The cross above shows only on hover, so VoiceOver and a right-click reach the same thing (review, 2026-12-18).
                            .accessibilityAction(named: Words.Library.detachItem) { ask.detach(it.id) }
                            .contextMenu { Button(Words.Library.detachItem) { ask.detach(it.id) } }
                    }
                    if items.count > 4 { Text(Words.Library.moreItems(items.count - 4)).font(.system(size: 12)).foregroundStyle(.secondary) }
                }
                Text(Words.Library.itemCount(items.count)).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Button { ask.clearSubject() } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.hoverFill(radius: 11)).help(Words.Library.detachItem).accessibilityLabel(Words.Library.detachItem)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary))
            .padding(.horizontal, 12).padding(.top, 6)
            .accessibilityElement(children: .contain)
        }
    }
}

/// Small pictures above a question that was about a set, right aligned like the bubble: up to four and "+N".
struct LibrarySubjectStrip: View {
    let state: LibraryState
    let ids: [Int]
    var body: some View {
        let byID = Dictionary(state.model.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let items = ids.compactMap { byID[$0] }
        if !items.isEmpty {
            HStack(spacing: 5) {
                Spacer(minLength: 36)
                if items.count > 4 { Text(Words.Library.moreItems(items.count - 4)).font(.system(size: 12)).foregroundStyle(.secondary) }
                ForEach(items.prefix(4)) { it in
                    Button { state.show(item: it.id, fromAsk: true) } label: { LibrarySubjectTile(state: state, item: it) }
                        .buttonStyle(.plain)
                        .help(LibraryAskSources.tooltip(it, now: state.model.now()))
                        .accessibilityLabel(LibraryAskSources.spoken(it, now: state.model.now()))
                }
            }
        }
    }
}

/// The pane takes a dragged tile or a dragged pick (`ItemsDrag`). It is outlined while something is over it. Several items are one payload that
/// only this pane reads, so dropping a pick on a project in the sidebar can never move them all by mistake.
struct LibrarySubjectDrop: ViewModifier {
    let state: LibraryState
    @State private var over = false
    func body(content: Content) -> some View {
        content
            .onDrop(of: [.plainText], isTargeted: $over) { providers in
                Task { @MainActor in
                    var ids: [Int] = []
                    for p in providers where p.canLoadObject(ofClass: NSString.self) {
                        let text: String? = await withCheckedContinuation { c in _ = p.loadObject(ofClass: NSString.self) { obj, _ in c.resume(returning: obj as? String) } }
                        if let text { ids += ItemsDrag.ids(from: text) }
                    }
                    if !ids.isEmpty { state.addToChat(ids) }
                }
                return true
            }
            .overlay { if over { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2).padding(4).allowsHitTesting(false) } }
    }
}
