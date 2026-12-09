import SwiftUI
import UniformTypeIdentifiers
import AnnoteCore

/// Arrange (PRD 5.13): one ordered list for the project. Above the divider is the story, below it under "Not placed" is every item that is
/// not in the story, newest first. A section is a heading row with one line of text. There is no body text, no formatting and no extra images.
/// Dragging a row is native, and every drag has a button: Move up, Move down, Add to story, Remove from story. The list works without dragging.
/// UNVERIFIED: dragging a row across the divider in this list on a real display, and reordering from the keyboard.
struct LibraryArrangeView: View {
    let state: LibraryState
    private var arrange: ArrangeState { state.arrange }
    @StateObject private var sectionText = LibraryLocal<String?>(nil)
    @FocusState private var sectionFocused: Bool
    @StateObject private var renamingRow = LibraryLocal<Int?>(nil)
    @StateObject private var renameText = LibraryLocal("")
    @FocusState private var renameFocused: Bool
    /// Where the pointer is while something is dragged over the list. Draws the insertion line, so "above or below this row" is visible.
    @State private var hover: ArrangeHover?

    var body: some View {
        let story = arrange.shown
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                toolbar
                if story.entries.isEmpty {
                    Text(Words.Library.emptyStory).font(.system(size: 15)).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 40)
                        .onDrop(of: [.plainText], delegate: ArrangeDropDelegate(arrange: arrange, target: .emptyStory, rowHeight: 0, hover: $hover))
                }
                ForEach(Array(story.entries.enumerated()), id: \.offset) { index, entry in
                    row(entry, index: index, count: story.entries.count)
                }
                // Only the divider and the Not placed list take an item out of the story. The margins and the toolbar do not (UX review).
                VStack(alignment: .leading, spacing: 0) {
                    Divider().padding(.vertical, 16)
                    Text(Words.Library.notPlaced).font(.system(size: 12)).foregroundStyle(.secondary).padding(.bottom, 8)
                    ForEach(arrange.notPlaced) { it in itemRow(it, placedAt: nil, count: 0) }
                }
                .contentShape(Rectangle())
                .onDrop(of: [.plainText], delegate: ArrangeDropDelegate(arrange: arrange, target: .notPlaced, rowHeight: 0, hover: $hover))
            }
            .padding(EdgeInsets(top: 20, leading: 40, bottom: 130, trailing: 40)).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
        .onAppear { arrange.load() }
    }

    private var toolbar: some View {
        HStack(spacing: 14) {
            if let _ = sectionText.value {
                TextField(Words.Library.sectionName, text: Binding(get: { sectionText.value ?? "" }, set: { sectionText.value = $0 }))
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 240).focused($sectionFocused)
                    .onSubmit { if arrange.addSection(sectionText.value ?? "") { sectionText.value = nil } }
                    .onExitCommand { sectionText.value = nil }
                    .onAppear { sectionFocused = true }
            } else {
                Button(Words.Library.addSection) { sectionText.value = "" }.disabled(arrange.readOnly)
            }
            Menu(Words.Library.addTheme) {
                ForEach(state.themes) { t in Button(t.name) { arrange.addTheme(t) } }
            }.fixedSize().disabled(state.themes.isEmpty || arrange.readOnly)
            Spacer()
            Button(Words.Library.copyOutline) { arrange.copyOutline() }.disabled(arrange.isEmpty)
        }.padding(.bottom, 14)
    }

    @ViewBuilder private func row(_ e: StoryEntry, index: Int, count: Int) -> some View {
        switch e {
        case .section(let t):
            HStack(spacing: 10) {
                if renamingRow.value == index {
                    TextField(Words.Library.sectionName, text: Binding(get: { renameText.value }, set: { renameText.value = $0 }))
                        .textFieldStyle(.roundedBorder).frame(maxWidth: 260).focused($renameFocused)
                        .onSubmit { _ = arrange.renameHeading(at: index, to: renameText.value); renamingRow.value = nil }
                        .onExitCommand { renamingRow.value = nil }
                        .onAppear { renameFocused = true }
                } else {
                    Text(t).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                        .contentShape(Rectangle())
                        .onTapGesture { if !arrange.readOnly { renameText.value = t; renamingRow.value = index } }
                        .help(Words.rename).accessibilityAddTraits(.isButton).accessibilityHint(Words.rename)
                }
                Spacer()
                button(Words.Library.moveUp, "arrow.up", enabled: index > 0 && !arrange.readOnly) { arrange.moveRow(at: index, by: -1) }
                button(Words.Library.moveDown, "arrow.down", enabled: index < count - 1 && !arrange.readOnly) { arrange.moveRow(at: index, by: 1) }
                button(Words.Library.removeSection, "minus.circle", enabled: !arrange.readOnly) { arrange.removeHeading(at: index) }
            }
            .padding(.top, index == 0 ? 0 : 18).padding(.bottom, 6)
            .overlay(alignment: .top) { insertionLine(.storyRow(index, after: false)) }
            .onDrag { NSItemProvider(object: ArrangeDrag.sectionPayload(index) as NSString) }
            .modifier(ArrangeRowDrop(arrange: arrange, target: .storyRow(index, after: false), hover: $hover))
        case .item(let id):
            if let it = arrange.item(id) { itemRow(it, placedAt: index, count: count) }
        }
    }

    /// The same item row used everywhere: number, title, note, thumbnail. The note is the caption, so the reason travels with the item.
    private func itemRow(_ it: Item, placedAt index: Int?, count: Int) -> some View {
        HStack(alignment: .top, spacing: 12) {
            LibraryItemCard(item: it, vault: state.model.vault, maxPixel: 128).frame(width: 64)
            VStack(alignment: .leading, spacing: 2) {
                (Text("#\(it.id) ").font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary) + Text(LibraryGrouping.title(it)).font(.system(size: 14, weight: .semibold)))
                    .lineLimit(2)
                Text(it.hasNote ? it.note : Words.noNote).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(3)
            }
            Spacer(minLength: 8)
            if let index {
                button(Words.Library.moveUp, "arrow.up", enabled: index > 0 && !arrange.readOnly) { arrange.moveRow(at: index, by: -1) }
                button(Words.Library.moveDown, "arrow.down", enabled: index < count - 1 && !arrange.readOnly) { arrange.moveRow(at: index, by: 1) }
                button(Words.Library.removeFromStory, "minus.circle", enabled: !arrange.readOnly) { arrange.remove(it.id) }
            } else {
                addControl(it)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .overlay(alignment: .top) { if let index { insertionLine(.storyRow(index, after: false)) } }
        .overlay(alignment: .bottom) { if let index { insertionLine(.storyRow(index, after: true)) } }
        .onDrag { NSItemProvider(object: ArrangeDrag.itemPayload(it.id) as NSString) }
        // A row in the story takes a drop above or below it. A row under Not placed has no drop of its own: the list's drop takes the item out.
        .modifier(ArrangeRowDrop(arrange: arrange, target: index.map { .storyRow($0, after: false) } ?? .notPlaced, hover: $hover))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("#\(it.id) \(LibraryGrouping.title(it)). \(it.hasNote ? it.note : Words.noNote)")
    }

    /// The plus on a Not placed row. With no headings it adds to the end. With headings it lists them, so the item lands in the section the
    /// person means and does not have to be moved up row by row (UX review: every add went to the bottom).
    @ViewBuilder private func addControl(_ it: Item) -> some View {
        let heads = arrange.headings
        if heads.isEmpty {
            button(Words.Library.addToStory, "plus.circle", enabled: !arrange.readOnly) { arrange.place(it.id) }
        } else {
            Menu {
                ForEach(heads, id: \.row) { h in Button(h.name) { arrange.place(it.id, underHeadingAt: h.row) } }
                Divider()
                Button(Words.Library.addToStoryEnd) { arrange.place(it.id) }
            } label: { Image(systemName: "plus.circle").frame(width: 22, height: 22).contentShape(Rectangle()) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .disabled(arrange.readOnly).help(Words.Library.addToStory).accessibilityLabel(Words.Library.addToStory)
        }
    }

    /// The line that shows where a drop would land. Drawn only on the row the pointer is over, at its top or bottom edge.
    @ViewBuilder private func insertionLine(_ place: ArrangeTarget) -> some View {
        if let h = hover, h.target == place {
            Capsule().fill(Color.accentColor).frame(height: 2).padding(.horizontal, -4).allowsHitTesting(false)
        }
    }

    private func button(_ name: String, _ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 22, height: 22).contentShape(Rectangle()) }
            .buttonStyle(.hoverFill(radius: 5)).disabled(!enabled).opacity(enabled ? 1 : 0.3).help(name).accessibilityLabel(name)
    }
}

/// Reads a drop on one row of Arrange. The row's own place is known when the delegate is made. Where inside the row the pointer is decides
/// above or below: the lower half lands after the row, which is the only way to drop an item at the end of the story. The decision itself is
/// `ArrangeState.drop`, which the checks drive without a window.
struct ArrangeDropDelegate: DropDelegate {
    let arrange: ArrangeState
    let target: ArrangeTarget
    /// The row's height, to tell its upper half from its lower half. 0 for a target that has no halves.
    let rowHeight: CGFloat
    @Binding var hover: ArrangeHover?

    private func landing(_ info: DropInfo) -> ArrangeTarget {
        if case .storyRow(let row, _) = target, rowHeight > 0 { return .storyRow(row, after: info.location.y > rowHeight / 2) }
        return target
    }
    func validateDrop(info: DropInfo) -> Bool { !arrange.readOnly && info.hasItemsConforming(to: [.plainText]) }
    func dropEntered(info: DropInfo) { hover = ArrangeHover(target: landing(info)) }
    func dropUpdated(info: DropInfo) -> DropProposal? { hover = ArrangeHover(target: landing(info)); return DropProposal(operation: .move) }
    func dropExited(info: DropInfo) { if hover?.target == landing(info) || hover?.target == target { hover = nil } }

    func performDrop(info: DropInfo) -> Bool {
        guard let p = info.itemProviders(for: [.plainText]).first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        let to = landing(info)
        hover = nil
        _ = p.loadObject(ofClass: NSString.self) { text, _ in
            guard let text = text as? String else { return }
            Task { @MainActor in arrange.drop(text, on: to) }
        }
        return true
    }
}

/// Puts a drop on a row and measures the row, so the upper half and the lower half are the real ones. Rows differ in height with the length
/// of their note, so a fixed number would put the line in the wrong place.
struct ArrangeRowDrop: ViewModifier {
    let arrange: ArrangeState
    let target: ArrangeTarget
    @Binding var hover: ArrangeHover?
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .background(GeometryReader { g in
                Color.clear.onAppear { height = g.size.height }.onChange(of: g.size.height) { _, new in height = new }
            })
            .onDrop(of: [.plainText], delegate: ArrangeDropDelegate(arrange: arrange, target: target, rowHeight: height, hover: $hover))
    }
}

/// Where the pointer is over the list while a row is dragged. The view draws the insertion line from it.
struct ArrangeHover: Equatable { var target: ArrangeTarget }
