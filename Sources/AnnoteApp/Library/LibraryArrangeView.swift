import SwiftUI
import UniformTypeIdentifiers
import AnnoteCore

/// Arrange (PRD 5.13): one ordered list for the project. Above the divider is the story, below it under "Not placed" is every item that is
/// not in the story, newest first. A section is a heading row with one line of text. There is no body text, no formatting and no extra images.
/// Dragging a row is native, and every drag has a button: Move up, Move down, Add to story, Remove from story. The list works without dragging.
///
/// Motion (owner, 2026-12-12: "very rough for interactions and not very smooth"). It adds no words and no controls.
/// - Every row has a stable identity (`StoryRowID`), so a move slides the row and the rows it passes, and a row that comes or goes fades.
/// - A row that has just landed (added, dropped, moved, put back by Undo, renamed) takes the accent for about a second, and the list scrolls
///   to it when it was added or moved. A row sent out of the story lights under "Not placed" and the list stays where it is.
/// - While something is dragged: the insertion line fades in, the empty story and "Not placed" show that they take a drop, and the drag
///   picture is a small chip, not the whole row.
/// - At rest: a row fills under the pointer and shows a grip, Copy outline says "Copied" in place, the section field slides in, and an
///   empty name shakes the field.
/// With Reduce Motion on, nothing moves. The light on a landed row stays, because it is not motion.
///
/// Opening (owner, 2026-12-12: "when I click an item in there it should be able to let me preview it, and edit the content"). A click on an
/// item's picture or words opens the same page as a Timeline card: the large picture, and the note and title to change. The move, add and
/// remove buttons are separate and do not open it. Back (the arrow or Esc) returns here with that row lit and in the middle of the list.
///
/// UNVERIFIED (an offscreen render has no pointer, no drag and no time): how any of this feels, that the rows slide and fade as meant, that
/// `scrollTo` with no anchor moves the list only as far as needed, the drag chip, and dragging a row across the divider on a real display.
struct LibraryArrangeView: View {
    let state: LibraryState
    private var arrange: ArrangeState { state.arrange }
    @StateObject private var sectionText = LibraryLocal<String?>(nil)
    @FocusState private var sectionFocused: Bool
    /// The heading being renamed, by its identity and not its row, so a move cannot carry the field to another heading.
    @StateObject private var renamingRow = LibraryLocal<StoryRowID?>(nil)
    @StateObject private var renameText = LibraryLocal("")
    @FocusState private var renameFocused: Bool
    /// The rows that are lit right now. Set when an edit lands, cleared a moment later.
    @StateObject private var flashed = LibraryLocal<Set<StoryRowID>>([])
    /// Counts the times an empty section name was refused. The field shakes once for each.
    @StateObject private var shakes = LibraryLocal(0)
    /// `copyRun` counts presses of Copy outline, `showCopied` is true for a moment after one.
    @StateObject private var copyRun = LibraryLocal(0)
    @StateObject private var showCopied = LibraryLocal(false)
    /// Where the pointer is while something is dragged over the list. Draws the insertion line, so "above or below this row" is visible.
    @State private var hover: ArrangeHover?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One row as the list draws it: its place, its identity, and what it is.
    private struct ArrangeRow: Identifiable {
        let index: Int
        let id: StoryRowID
        let entry: StoryEntry
    }
    /// Everything that changes the order or the set of rows. The list animates when this changes.
    private struct ArrangeShape: Equatable {
        let rows: [StoryRowID]
        let notPlaced: [Int]
    }

    private var moveAnimation: Animation? { reduceMotion ? nil : .snappy(duration: 0.28) }
    private var fade: Animation? { reduceMotion ? nil : .easeOut(duration: 0.14) }
    private var rowTransition: AnyTransition {
        reduceMotion ? .identity : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)), removal: .opacity)
    }

    var body: some View {
        let story = arrange.shown
        let rows = zip(story.rowIDs, story.entries).enumerated().map { ArrangeRow(index: $0.offset, id: $0.element.0, entry: $0.element.1) }
        let notPlaced = arrange.notPlaced
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    toolbar
                    if rows.isEmpty { emptyStory }
                    ForEach(rows) { r in row(r, count: rows.count).transition(rowTransition) }
                    notPlacedBlock(notPlaced)
                }
                .padding(EdgeInsets(top: 20, leading: 40, bottom: 130, trailing: 40)).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
                .animation(moveAnimation, value: ArrangeShape(rows: rows.map(\.id), notPlaced: notPlaced.map(\.id)))
                .animation(fade, value: hover)
            }
            // Runs again for every edit that lands a row, and is cancelled by the next one, so two quick edits never fight over the light.
            .task(id: arrange.landing?.serial) { await showLanding(proxy) }
        }
        .onAppear { arrange.load(); arrange.showReturn() }
        .onDisappear { arrange.clearLanding() }
    }

    /// Lights the rows that landed, scrolls to the one that should be seen, then lets the light go.
    private func showLanding(_ proxy: ScrollViewProxy) async {
        guard let landing = arrange.landing else { flashed.value = []; return }
        flashed.value = landing.rows
        if let target = landing.scrollTo {
            try? await Task.sleep(for: .milliseconds(60))          // a row that was just added has to be laid out before it can be scrolled to
            guard !Task.isCancelled else { return }
            if landing.centered { proxy.scrollTo(target, anchor: .center) }           // coming back from a page: no slide, the list was just rebuilt
            else if reduceMotion { proxy.scrollTo(target) } else { withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(target) } }
        }
        try? await Task.sleep(for: .milliseconds(1100))
        guard !Task.isCancelled else { return }
        flashed.value = []
    }

    // MARK: toolbar

    private var toolbar: some View {
        HStack(spacing: 14) {
            if let _ = sectionText.value {
                TextField(Words.Library.sectionName, text: Binding(get: { sectionText.value ?? "" }, set: { sectionText.value = $0 }))
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 240).focused($sectionFocused)
                    .modifier(ArrangeShake(animatableData: CGFloat(shakes.value)))
                    .onSubmit {
                        if arrange.addSection(sectionText.value ?? "") { sectionText.value = nil }
                        else if !reduceMotion { withAnimation(.linear(duration: 0.32)) { shakes.value += 1 } }     // an empty name: say so, do not just sit there
                    }
                    .onExitCommand { sectionText.value = nil }
                    .onAppear { sectionFocused = true }
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
            } else {
                Button(Words.Library.addSection) { sectionText.value = "" }.disabled(arrange.readOnly)
                    .transition(.opacity)
            }
            Menu(Words.Library.addTheme) {
                ForEach(state.themes.filter { !$0.isOther }) { t in Button(t.name) { arrange.addTheme(t) } }
            }.fixedSize().disabled(state.themes.filter { !$0.isOther }.isEmpty || arrange.readOnly)
            Spacer()
            Button {
                arrange.copyOutline(); copyRun.value += 1
            } label: {
                // "Copied" is the island's word for the same thing. The island can be out of sight, so the button says it too.
                Text(showCopied.value ? Words.copied : Words.Library.copyOutline).contentTransition(.opacity)
            }
            .disabled(arrange.isEmpty)
            .animation(fade, value: showCopied.value)
            .task(id: copyRun.value) {
                guard copyRun.value > 0 else { return }
                showCopied.value = true
                try? await Task.sleep(for: .milliseconds(1400))
                if !Task.isCancelled { showCopied.value = false }
            }
        }
        .padding(.bottom, 14)
        .animation(fade, value: sectionText.value != nil)
    }

    // MARK: the story

    /// The empty story is a place to drop, so it looks like one: a faint dashed outline at rest, and the accent while something is over it.
    private var emptyStory: some View {
        let on = hover?.target == .emptyStory
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Text(Words.Library.emptyStory).font(.system(size: 15)).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 40)
            .background(shape.fill(Color.accentColor.opacity(on ? 0.07 : 0)))
            .overlay(shape.strokeBorder(on ? Color.accentColor : Color(nsColor: .separatorColor), style: StrokeStyle(lineWidth: on ? 1.5 : 1, dash: [6, 4])))
            .scaleEffect(on && !reduceMotion ? 1.01 : 1)
            .onDrop(of: [.plainText], delegate: ArrangeDropDelegate(arrange: arrange, target: .emptyStory, rowHeight: 0, hover: $hover))
            .transition(.opacity)
    }

    @ViewBuilder private func row(_ r: ArrangeRow, count: Int) -> some View {
        switch r.entry {
        case .section(let t): heading(t, r, count: count)
        case .item(let id): if let it = arrange.item(id) { itemRow(it, placedAt: r.index, count: count, id: r.id) }
        }
    }

    @ViewBuilder private func heading(_ t: String, _ r: ArrangeRow, count: Int) -> some View {
        let renaming = renamingRow.value == r.id
        HStack(spacing: 10) {
            if renaming {
                TextField(Words.Library.sectionName, text: Binding(get: { renameText.value }, set: { renameText.value = $0 }))
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 260).focused($renameFocused)
                    .onSubmit { _ = arrange.renameHeading(at: r.index, to: renameText.value); renamingRow.value = nil }
                    .onExitCommand { renamingRow.value = nil }
                    .onAppear { renameFocused = true }
                    .transition(.opacity)
            } else {
                Text(t).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    .contentShape(Rectangle())
                    .onTapGesture { if !arrange.readOnly { renameText.value = t; renamingRow.value = r.id } }
                    .help(Words.rename).accessibilityAddTraits(.isButton).accessibilityHint(Words.rename)
                    .transition(.opacity)
            }
            Spacer()
            button(Words.Library.moveUp, "arrow.up", enabled: r.index > 0 && !arrange.readOnly) { arrange.moveRow(at: r.index, by: -1) }
            button(Words.Library.moveDown, "arrow.down", enabled: r.index < count - 1 && !arrange.readOnly) { arrange.moveRow(at: r.index, by: 1) }
            button(Words.Library.removeSection, "minus.circle", enabled: !arrange.readOnly) { arrange.removeHeading(at: r.index) }
        }
        .animation(fade, value: renaming)
        .modifier(ArrangeRowChrome(flash: flashed.value.contains(r.id), draggable: !arrange.readOnly, outsetY: 4))
        .padding(.top, r.index == 0 ? 0 : 18).padding(.bottom, 6)
        .overlay(alignment: .top) { insertionLine(.storyRow(r.index, after: false)) }
        .onDrag({ NSItemProvider(object: ArrangeDrag.sectionPayload(r.index) as NSString) }, preview: { dragChip(heading: t) })
        .modifier(ArrangeRowDrop(arrange: arrange, target: .storyRow(r.index, after: false), hover: $hover))
    }

    /// The same item row used everywhere: number, title, note, thumbnail. The note is the caption, so the reason travels with the item.
    private func itemRow(_ it: Item, placedAt index: Int?, count: Int, id: StoryRowID) -> some View {
        let label = "#\(it.id) \(LibraryGrouping.title(it)). \(it.hasNote ? it.note : Words.noNote)"
        return HStack(alignment: .top, spacing: 12) {
            // The picture and the words open the item. The buttons at the right are beside this, not inside it, so a click on one is not a click on the row.
            HStack(alignment: .top, spacing: 12) {
                LibraryItemCard(item: it, vault: state.model.vault, maxPixel: 128).frame(width: 64)
                VStack(alignment: .leading, spacing: 2) {
                    (Text("#\(it.id) ").font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary) + Text(LibraryGrouping.title(it)).font(.system(size: 14, weight: .semibold)))
                        .lineLimit(2)
                    Text(it.hasNote ? it.note : Words.noNote).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(3)
                }
                Spacer(minLength: 8)
            }
            .contentShape(Rectangle())
            .onTapGesture { state.open(item: it.id) }
            .modifier(LibraryAskMenu(state: state, id: it.id))
            .accessibilityElement(children: .ignore).accessibilityLabel(label)
            .accessibilityAddTraits(.isButton).accessibilityAction { state.open(item: it.id) }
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
        .modifier(ArrangeRowChrome(flash: flashed.value.contains(id), draggable: !arrange.readOnly))
        .overlay(alignment: .top) { if let index { insertionLine(.storyRow(index, after: false)) } }
        .overlay(alignment: .bottom) { if let index { insertionLine(.storyRow(index, after: true)) } }
        .onDrag({ NSItemProvider(object: ArrangeDrag.itemPayload(it.id) as NSString) }, preview: { dragChip(it) })
        // A row in the story takes a drop above or below it. A row under Not placed has no drop of its own: the list's drop takes the item out.
        .modifier(ArrangeRowDrop(arrange: arrange, target: index.map { .storyRow($0, after: false) } ?? .notPlaced, hover: $hover))
        .accessibilityElement(children: .contain)
    }

    // MARK: Not placed

    /// The divider and the list under it take an item out of the story, so while something is dragged over them they show it.
    private func notPlacedBlock(_ items: [Item]) -> some View {
        let on = hover?.target == .notPlaced
        return VStack(alignment: .leading, spacing: 0) {
            Divider().padding(.vertical, 16)
                .overlay { Capsule().fill(Color.accentColor).frame(height: 2).opacity(on ? 1 : 0).allowsHitTesting(false) }
            Text(Words.Library.notPlaced).font(.system(size: 12)).foregroundStyle(.secondary).padding(.bottom, 8)
            // Keyed like the story's rows, so Back can scroll to one of them.
            ForEach(items, id: \.storyRowID) { it in itemRow(it, placedAt: nil, count: 0, id: it.storyRowID).transition(rowTransition) }
        }
        .contentShape(Rectangle())
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(on ? 0.06 : 0)).padding(.horizontal, -10).padding(.vertical, -6)
        }
        .onDrop(of: [.plainText], delegate: ArrangeDropDelegate(arrange: arrange, target: .notPlaced, rowHeight: 0, hover: $hover))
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

    /// The line that shows where a drop would land. It is on every row and fades in on the one the pointer is over, at its top or bottom edge.
    private func insertionLine(_ place: ArrangeTarget) -> some View {
        let on = hover?.target == place
        return Capsule().fill(Color.accentColor).frame(height: 2).padding(.horizontal, -4)
            .scaleEffect(x: on || reduceMotion ? 1 : 0.4).opacity(on ? 1 : 0).allowsHitTesting(false)
    }

    private func button(_ name: String, _ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 22, height: 22).contentShape(Rectangle()) }
            .buttonStyle(ArrangeIconButtonStyle()).disabled(!enabled).opacity(enabled ? 1 : 0.3)
            .animation(fade, value: enabled)
            .help(name).accessibilityLabel(name)
    }

    // MARK: the drag picture

    /// What follows the pointer while an item is dragged: its picture and name, small. The row itself is the full width of the list.
    private func dragChip(_ it: Item) -> some View {
        HStack(spacing: 8) {
            LibraryItemCard(item: it, vault: state.model.vault, maxPixel: 128).frame(width: 40)
            Text("#\(it.id) \(LibraryGrouping.title(it))").font(.system(size: 13, weight: .semibold)).lineLimit(1)
        }
        .modifier(ArrangeChip())
    }
    private func dragChip(heading t: String) -> some View {
        Text(t).font(.system(size: 15, weight: .semibold)).lineLimit(1).modifier(ArrangeChip())
    }
}

private extension Item {
    /// The identity a row of this item has in the list, wherever it sits (in the story or under Not placed).
    var storyRowID: StoryRowID { .item(id) }
}

/// The drag picture's body: a small card with a soft shadow, with room around it so the shadow is not cut off.
private struct ArrangeChip: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(8).frame(maxWidth: 260, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .windowBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            .padding(10)
    }
}

/// What a row does for the pointer and for a landing: a fill while the pointer is over it, a grip in the left margin that says the row can
/// be dragged, and the accent for a moment after an edit put it where it is. The grip sits outside the row, so nothing shifts.
/// The light fades in fast and out slowly. It is not motion, so it stays with Reduce Motion on, only without the fade.
private struct ArrangeRowChrome: ViewModifier {
    let flash: Bool
    let draggable: Bool
    /// How far the fill reaches above and below the row. A heading has no padding of its own, so it asks for a little.
    var outsetY: CGFloat = 0
    @StateObject private var over = LibraryLocal(false)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(Color.primary.opacity(over.value ? HoverTint.over : 0))
                    shape.fill(Color.accentColor.opacity(flash ? 0.16 : 0))
                }
                .padding(.horizontal, -8).padding(.vertical, -outsetY)
            }
            .overlay(alignment: .leading) {
                Image(systemName: "line.3.horizontal").font(.system(size: 11, weight: .medium)).foregroundStyle(.tertiary)
                    .opacity(over.value && draggable ? 1 : 0).offset(x: -24)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .onHover { over.value = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: over.value)
            .animation(reduceMotion ? nil : (flash ? .easeOut(duration: 0.12) : .easeOut(duration: 0.8)), value: flash)
    }
}

/// The small icon buttons on a row. The same fill under the pointer as everywhere in the Library, and a quick give while pressed, so a
/// click is felt even when the row it moves jumps away from under the pointer.
private struct ArrangeIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Pressed(configuration: configuration) }

    private struct Pressed: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            HoverButtonStyle(radius: 5).makeBody(configuration: configuration)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.86 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.6), value: configuration.isPressed)
        }
    }
}

/// A side to side wobble, one for each whole step of `animatableData`. It rests at zero on every whole number.
private struct ArrangeShake: GeometryEffect {
    var travel: CGFloat = 6
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: travel * sin(animatableData * .pi * 4), y: 0))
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
