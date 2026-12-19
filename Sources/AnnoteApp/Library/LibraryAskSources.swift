import SwiftUI
import AnnoteCore

/// What an answer used, under the answer (owner, 2026-12-18: "the reference numbers look very distracting. The references can be at the
/// bottom"). The model is asked not to write numbers in its sentences and to end with one `Entries:` line (`Ask.system`). That line becomes
/// this row, so the prose reads as prose and the evidence sits in one place, as in the chats people already know.
///
/// A chip is a picture and its number. It is a real button, so the first press on it works even while the window is not key (a link inside
/// text did not, in a measured run). A press opens the item and Back brings the chat back (`LibraryState.show(item:fromAsk:)`).
struct LibraryAskSources: View {
    let state: LibraryState
    let ids: [Int]
    @State private var expanded = false

    /// Up to five show. More than that shows four and "N more", so the row stays one line of chips and never grows with a long answer.
    static let limit = 5
    private var shown: [Int] { expanded || ids.count <= Self.limit ? ids : Array(ids.prefix(Self.limit - 1)) }
    private var hidden: Int { expanded || ids.count <= Self.limit ? 0 : ids.count - shown.count }

    var body: some View {
        let items = shown.compactMap { id in state.model.items.first { $0.id == id } }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(Words.Library.sources).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                LibraryFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(items) { chip($0) }
                    if hidden > 0 {
                        Button { withAnimation(.easeOut(duration: 0.15)) { expanded = true } } label: {
                            Text(Words.Library.moreSources(hidden)).font(.system(size: 12)).foregroundStyle(.secondary)
                                .padding(.horizontal, 10).frame(height: Self.chipHeight + 14)
                        }
                        .buttonStyle(.hoverFill(radius: 8))
                    }
                }
            }
        }
    }

    static let chipWidth: CGFloat = 56, chipHeight: CGFloat = 36

    /// A picture, or a small symbol when the item has none, with its number under it. A press opens the item.
    private func chip(_ item: Item) -> some View {
        Button { state.show(item: item.id, fromAsk: true) } label: {
            VStack(spacing: 3) {
                ZStack {
                    if let url = state.model.vault.shownImageURL(item) {
                        LibraryItemImage(url: url, maxPixel: 112)
                    } else {
                        Rectangle().fill(.quaternary)
                        Image(systemName: item.kind == .note ? "text.alignleft" : "photo").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: Self.chipWidth, height: Self.chipHeight)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                Text("#\(item.id)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverFill(radius: 8, outsetX: 3))
        .help(Self.tooltip(item, now: state.model.now()))
        .accessibilityLabel(Self.spoken(item, now: state.model.now()))
    }

    /// The person's own words if there are any, else "No note", and the day. Held in one place so the tooltip and VoiceOver agree.
    static func spoken(_ item: Item, now: Date) -> String {
        Words.Library.sourceSpoken(id: item.id, note: item.hasNote ? Comment.oneLine(item.note, 80) : Words.noNote, day: dayText(item, now: now))
    }
    static func tooltip(_ item: Item, now: Date) -> String { (item.hasNote ? Comment.oneLine(item.note, 80) : Words.noNote) + ", " + dayText(item, now: now) }
    private static func dayText(_ item: Item, now: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "MMMM d"
        return f.string(from: item.created)
    }
}
