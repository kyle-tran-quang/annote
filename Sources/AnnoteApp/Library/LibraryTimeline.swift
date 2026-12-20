import SwiftUI
import AppKit
import AnnoteCore

struct LibraryRowFramesKey: PreferenceKey {
    static var defaultValue: [Int: LibraryVisibleTracker.Box] = [:]
    static func reduce(value: inout [Int: LibraryVisibleTracker.Box], nextValue: () -> [Int: LibraryVisibleTracker.Box]) { value.merge(nextValue()) { $1 } }
}

/// The zoomable timeline (PRD 5.8): date, dot on a line, heading, count, items. Four stops.
/// Built as a flat list of rows so it is lazy (images decode only for what is on screen) and so a zoom can scroll back to a row by id.
struct LibraryTimeline: View {
    let state: LibraryState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var fade = LibraryLocal(1.0)
    @StateObject private var pinch = LibraryLocal(false)

    private static let metaWidth: CGFloat = 112, railWidth: CGFloat = 28, leading: CGFloat = 24, trailing: CGFloat = 44

    var body: some View {
        GeometryReader { geo in
            let stop = state.stop
            let avail = max(120, geo.size.width - Self.leading - Self.metaWidth - 6 - Self.railWidth - Self.trailing)
            let cols = LibraryLayout.columns(stop, width: avail)
            let cell = LibraryLayout.width(of: stop, columns: cols, available: avail)
            let groups = LibraryGrouping(now: state.model.now()).groups(state.shownItems, by: stop.by, headings: state.timelineHeadings)
            let rows = LibraryLayout.rows(groups, columns: cols)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { row in
                            TimelineRowView(row: row, state: state, stop: stop, cell: cell, columns: cols)
                                .id(row.id)
                                .background(GeometryReader { g in
                                    let f = g.frame(in: .named("timeline"))
                                    Color.clear.preference(key: LibraryRowFramesKey.self, value: Dictionary(uniqueKeysWithValues: row.items.map { ($0.id, LibraryVisibleTracker.Box(minY: f.minY, maxY: f.maxY)) }))
                                })
                        }
                    }
                    .padding(EdgeInsets(top: 18, leading: Self.leading, bottom: 130, trailing: Self.trailing))
                    .opacity(fade.value)
                }
                .coordinateSpace(name: "timeline")
                .onPreferenceChange(LibraryRowFramesKey.self) { state.tracker.frames = $0 }
                .onChange(of: state.zoomTick) { _, _ in
                    // The item the user was reading stays in view: scroll to the row that now holds it.
                    let anchor = state.anchorID
                    fade.value = reduceMotion ? 1 : 0.35
                    if !reduceMotion { withAnimation(.easeOut(duration: 0.16)) { fade.value = 1 } }
                    guard let anchor else { return }
                    let target = LibraryTimeline.rowID(of: anchor, in: LibraryLayout.rows(LibraryGrouping(now: state.model.now()).groups(state.shownItems, by: state.stop.by, headings: state.timelineHeadings), columns: cols))
                    let offset = state.anchorOffset
                    Task { @MainActor in
                        guard let target else { return }
                        // Step 1: bring the row that holds the item to the top. Step 2: once the row is laid out and its height is known,
                        // move it back down to where the item was, so it keeps its height from the top (check-library.mjs does the same).
                        await Task.yield()
                        proxy.scrollTo(target, anchor: .top)
                        guard offset > 1 else { return }
                        try? await Task.sleep(nanoseconds: 50_000_000)       // one frame or three: the lazy list has to lay the row out first
                        let room = state.viewHeight - (state.height(of: anchor) ?? 0)
                        if room > 1 { proxy.scrollTo(target, anchor: UnitPoint(x: 0, y: min(1, offset / room))) }
                    }
                }
            }
            .onAppear { state.tracker.viewHeight = geo.size.height }
            .onChange(of: geo.size.height) { _, h in state.tracker.viewHeight = h }
            .simultaneousGesture(
                // A pinch moves one stop. Pinch out (spread) goes closer, pinch in goes to the bigger picture.
                MagnifyGesture()
                    .onChanged { v in
                        guard !pinch.value else { return }
                        if v.magnification > 1.25 { pinch.value = true; state.step(-1) }
                        else if v.magnification < 0.8 { pinch.value = true; state.step(1) }
                    }
                    .onEnded { _ in pinch.value = false }
            )
        }
    }

    static func rowID(of itemID: Int, in rows: [LibraryLayout.Row]) -> String? { rows.first { $0.items.contains { $0.id == itemID } }?.id }
}

private struct TimelineRowView: View {
    let row: LibraryLayout.Row
    let state: LibraryState
    let stop: ZoomStop
    let cell: CGFloat
    let columns: Int

    private var gap: CGFloat { LibraryLayout.gap[stop] ?? 10 }
    private var groupGap: CGFloat { switch stop { case .closeUp: 56; case .medium: 40; case .small: 30; case .bigPicture: 22 } }
    private var headingSize: CGFloat { switch stop { case .closeUp: 22; case .medium: 20; default: 18 } }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .trailing, spacing: 0) {
                if row.isFirst {
                    Text(row.group.label).font(.system(size: 17)).frame(height: 26)
                    Text(Words.Library.itemCount(row.group.items.count)).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 112, alignment: .trailing).padding(.trailing, 6)

            Rail(showDot: row.isFirst, isTop: row.isTop).frame(width: 28)

            VStack(alignment: .leading, spacing: 0) {
                if row.isFirst {
                    TimelineHeading(state: state, group: row.group, size: headingSize, canRename: stop.by == .day)
                        .frame(minHeight: 26, alignment: .leading).padding(.bottom, 14)
                }
                HStack(alignment: .top, spacing: gap) {
                    ForEach(row.items) { it in
                        TimelineCard(item: it, state: state, stop: stop).frame(width: cell)
                    }
                }
            }
            .padding(.bottom, row.isLast ? 0 : (isLastRowOfGroup ? groupGap : gap + (stop == .closeUp ? 10 : 0)))
        }
    }
    /// A row is the last of its group when the next row would start a new group. The row model does not carry that, so it is read from the sizes.
    private var isLastRowOfGroup: Bool {
        let shown = row.group.items
        guard let last = shown.last, let mine = row.items.last else { return true }
        return last.id == mine.id
    }
}

/// A group's heading in the timeline. Renaming here edits the timeline group heading (timeline name) and does NOT
/// alter any individual item or image's name. Return saves, clicking away saves, Esc cancels.
private struct TimelineHeading: View {
    let state: LibraryState
    let group: LibraryGroup
    let size: CGFloat
    let canRename: Bool
    @StateObject private var editing = LibraryLocal(false)
    @StateObject private var text = LibraryLocal("")
    @StateObject private var wasFocused = LibraryLocal(false)
    @FocusState private var focused: Bool

    var body: some View {
        if editing.value {
            TextField(Words.Library.titleField, text: $text.value).textFieldStyle(.plain).font(.system(size: size, weight: .semibold))
                .focused($focused)
                .onSubmit { finish() }
                .onExitCommand { editing.value = false; wasFocused.value = false }
                .onChange(of: focused) { _, now in
                    if now {
                        wasFocused.value = true
                    } else if wasFocused.value {
                        wasFocused.value = false
                        finish()
                    }
                }
                .onAppear {
                    wasFocused.value = false
                    focused = true
                }
                .accessibilityLabel(Words.Library.titleField)
        } else if canRename {
            HStack(spacing: 4) {
                Text(group.heading).font(.system(size: size, weight: .semibold)).lineLimit(2)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                text.value = group.heading
                editing.value = true
            }
            .help(Words.Library.renameItem)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: Words.Library.renameItem) {
                text.value = group.heading
                editing.value = true
            }
        } else {
            Text(group.heading).font(.system(size: size, weight: .semibold)).lineLimit(2)
        }
    }

    /// `editing` is cleared first, so the focus change that follows Return or Esc does not save a second time.
    private func finish() {
        guard editing.value else { return }
        editing.value = false
        state.renameTimelineGroup(group.key, to: text.value)
    }
}

/// The line and the dot. The line runs through the whole row so the rows join up.
private struct Rail: View {
    let showDot: Bool
    let isTop: Bool
    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1).padding(.top, isTop ? 12 : 0).offset(x: 14)
            if showDot { Circle().fill(Color.primary).frame(width: 10, height: 10).offset(x: 9, y: 8) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

private struct TimelineCard: View {
    let item: Item
    let state: LibraryState
    let stop: ZoomStop
    @StateObject private var hovering = LibraryLocal(false)
    @StateObject private var addingNote = LibraryLocal(false)
    @AccessibilityFocusState private var spokenFocus: Bool

    /// PRD 5.16: the strip shows at Close-up and Medium only. Cells at Small and Big picture carry no caption and are too narrow.
    private var hasStrip: Bool { stop == .closeUp || stop == .medium }

    var body: some View {
        let selected = state.selectedID == item.id
        card(selected: selected)
            // The strip sits beside the card button, never inside it, so a click on an icon is not a click on the card.
            .overlay(alignment: .topTrailing) {
                if hasStrip && (hovering.value || addingNote.value) { LibraryHoverStrip(state: state, item: item) .padding(6) }
            }
            .overlay(alignment: .topLeading) {
                // A starred card keeps its mark so the state shows without hovering (PRD 5.17). An icon with a spoken name, not a drawn word.
                if hasStrip && item.starred { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(.yellow).padding(7).accessibilityHidden(true) }
            }
            .onHover { hovering.value = $0 }
            // Drag onto a project in the sidebar or on All projects to move it there. The menu does the same without dragging.
            .onDrag { NSItemProvider(object: ItemsDrag.payload(state.targets(for: item.id)) as NSString) }
            .contextMenu {
                // Ask first (owner, 2026-12-18): it acts on every pick when this tile is one of them, otherwise on this tile alone.
                let targets = state.targets(for: item.id)
                Button(Words.Library.askAbout(targets.count)) { state.askAbout(targets) }
                    .disabled(!state.ask.canAskAbout)
                Button(Words.Library.addToChat) { state.addToChat(targets) }.disabled(!state.ask.canAskAbout)
                Button(picked ? Words.Library.deselect : Words.Library.select) { state.togglePick(item.id) }
                Divider()
                // The same entries as the hover pill (owner, 2026-12-12), so the pointer is not the only way to reach one.
                let others = state.model.projects.filter { $0.id != item.project }
                if targets.count == 1 {
                Button(item.starred ? Words.Library.unstar : Words.Library.star) { state.toggleStar(item.id) }
                Button(Words.Library.editNote) { state.beginNote(item.id) }
                }
                if targets.count == 1, LibraryCardActions.offersCopyImage(item, model: state.model) {
                    Button(Words.Library.copyImage) { state.model.copyImage(item, announce: false) }
                }
                // Not for several picks: there is no bulk move (PRD 5.16), and a menu that reads as acting on the pick must not move one tile.
                if targets.count == 1 {
                    Menu(Words.Library.moveTo) { ForEach(others) { p in Button(p.name) { state.moveItem(item.id, to: p.id) } } }.disabled(others.isEmpty)
                    if derivedName != nil { Button(Words.Library.removeName) { state.namer.remove(item.id) } }
                    else if state.namer.canName([item]) { Button(Words.Library.nameFromPicture) { state.namer.start([item]) } }
                    Divider()
                    Button(Words.Library.delete, role: .destructive) { state.deleteItem(item.id) }
                }
            }
            // Each hover action is also a VoiceOver action on the card (PRD 5.16), so the pointer is never the only way.
            .accessibilityAction(named: item.starred ? Words.Library.unstar : Words.Library.star) { state.toggleStar(item.id) }
            .accessibilityAction(named: Words.Library.editNote) { state.beginNote(item.id) }
            .accessibilityAction(named: Words.Library.menuNote) { state.openNoteField() }
            .accessibilityAction(named: Words.Library.askAbout(state.targets(for: item.id).count)) { state.askAbout(state.targets(for: item.id)) }
            .accessibilityAction(named: picked ? Words.Library.deselect : Words.Library.select) { state.togglePick(item.id) }
            .accessibilityAction(named: Words.Library.delete) { state.deleteItem(item.id) }
    }

    /// True when this tile is one of the picks (owner, 2026-12-18).
    private var picked: Bool { state.picks.contains(item.id) }
    /// The box on the picture's bottom left corner. It shows while the pointer is over the tile, and on every tile once anything is picked, so a
    /// person who started picking can carry on with plain clicks on the boxes. It sits on the picture, never on the star, and it is a real button
    /// with a spoken name, so the keyboard and VoiceOver can pick too. Not drawn at the small stops, where a tile is too small to hold one.
    @ViewBuilder private var pickBox: some View {
        if stop == .closeUp || stop == .medium, hovering.value || state.hasPicks || addingNote.value {
            Button { state.togglePick(item.id) } label: {
                Image(systemName: picked ? "checkmark.circle.fill" : "circle").font(.system(size: 16, weight: .medium))
                    .foregroundStyle(picked ? Color.white : Color.white.opacity(0.95), picked ? Color.accentColor : Color.black.opacity(0.35))
                    .shadow(color: .black.opacity(0.35), radius: 1.5)
                    .padding(7).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(picked ? Words.Library.deselect : Words.Library.select)
            .accessibilityLabel(picked ? Words.Library.deselect : Words.Library.select)
            .accessibilityAddTraits(.isToggle)
        }
    }

    /// The name read from the picture, when there is one for this item (it only ever stands in for a template title).
    private var derivedName: String? { state.namer.name(for: item) }

    /// The small line under a Close-up card: "#12 Image  Screenshot of Brave", or the name read from the picture in its place, quieter and in
    /// italics so it never reads as the person's own words (owner, 2026-12-18). Its tooltip and its spoken form say where it came from.
    @ViewBuilder private func smallLine(prefix: String, size: CGFloat, mono: Bool) -> some View {
        if let name = derivedName {
            (Text(prefix).font(.system(size: size, design: .monospaced)) + Text(name).font(.system(size: size)).italic())
                .foregroundStyle(Color(nsColor: .secondaryLabelColor)).lineLimit(1).truncationMode(.tail)
                .help(Words.Library.readFromPicture)
        } else {
            Text(prefix + LibraryGrouping.title(item)).font(.system(size: size, design: mono ? .monospaced : .default))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor)).lineLimit(1).truncationMode(.tail)
        }
    }

    /// The Medium caption. The note when there is one (owner, 2026-12-18). Otherwise the title, or the name read from the picture in its place.
    @ViewBuilder private var mediumCaption: some View {
        if !item.hasNote, let name = derivedName {
            (Text("#\(item.id) ").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary) + Text(name).italic().foregroundStyle(.secondary))
                .font(.system(size: 12)).lineLimit(1).truncationMode(.tail).padding(.top, 6).help(Words.Library.readFromPicture)
        } else {
            (Text("#\(item.id) ").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                + Text(item.hasNote ? item.note : LibraryGrouping.title(item)).fontWeight(item.hasNote ? .semibold : .regular))
                .font(.system(size: 12)).lineLimit(1).truncationMode(.tail).padding(.top, 6)
        }
    }

    private func card(selected: Bool) -> some View {
        Button { state.tileClicked(item.id) } label: {
            VStack(alignment: .leading, spacing: 0) {
                LibraryItemCard(item: item, vault: state.model.vault, maxPixel: LibraryLayout.pixels(stop))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.accentColor, lineWidth: selected || picked ? 2.5 : 0))
                    .overlay(alignment: .bottomLeading) { pickBox }
                switch stop {
                case .closeUp:
                    // The note is the heading of the card, because it is the decision (the owner, 2026-12-08). The item's own title and its
                    // number and kind are one small line under it. An item with no note shows when it was saved, in the heading's place, quieter.
                    VStack(alignment: .leading, spacing: 3) {
                        if item.hasNote {
                            Text(item.note).font(.system(size: 15, weight: .semibold)).lineLimit(3)
                        } else {
                            Text(LibraryGrouping(now: state.model.now()).captureStamp(item.created)).font(.system(size: 15)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        }
                        smallLine(prefix: "#\(item.id) \(item.kind.rawValue)  ", size: 11, mono: true)
                    }.padding(.top, 9)
                case .medium:
                    // The note is the line when there is one (owner, 2026-12-18), as at Close-up, so the decision is what you read. Without
                    // a note the item's own title stays, in the regular weight.
                    mediumCaption
                case .small, .bigPicture: EmptyView()
                }
            }
            .contentShape(Rectangle())
        }
        // Close-up and Medium show the hover strip, which is the feedback. Small and Big picture have no strip, so the picture gets an outline.
        .buttonStyle(.hoverOutline(off: selected || hasStrip))
        .help(stop.rawValue >= 3 ? "#\(item.id) \(LibraryGrouping.title(item))" : "")
        .accessibilityLabel("#\(item.id) \(item.kind.rawValue), \(derivedName.map(Words.Library.namedFromPicture) ?? LibraryGrouping.title(item)). \(item.hasNote ? item.note : "\(Words.noNote), \(LibraryGrouping(now: state.model.now()).captureStamp(item.created))")" + (item.starred ? ". \(Words.Library.starredMark)" : ""))
        .accessibilityAddTraits(selected || picked ? [.isButton, .isSelected] : .isButton)
    }
}

/// What a card offers on hover and on right-click (owner, 2026-12-12). The same entries in both, so neither is the only way. An image card
/// is not a project card: it has no Add (that made a note, image or screenshot for the whole project, which is what the bottom right
/// button does), and it gains the things that act on this one picture. Star, Rename (opens the note), Copy image, Move to, Delete.
/// Copy image is only offered when the item has a picture on disk. Delete is last and red, away from Star.
@MainActor enum LibraryCardActions {
    /// The same rule the right-click menu on the open picture uses, so the two never disagree about when Copy image is there.
    static func offersCopyImage(_ item: Item, model: AppModel) -> Bool { (item.kind == .frame || item.kind == .image) && model.hasImageFile(item) }
}

/// The hover pill (PRD 5.16): system icon buttons over the top right of the picture, in this order: Star, Rename, Copy image, Move to,
/// Delete. Each has a tooltip and a spoken name and no drawn word. Star, Copy image, Move to and Delete act on their own card and do not
/// select it. Rename is the one exception: it selects the card and puts the cursor in the note title in the detail.
/// The same actions are in the detail and are VoiceOver actions on the card, so the pointer is never the only way.
struct LibraryHoverStrip: View {
    let state: LibraryState
    let item: Item

    var body: some View {
        let model = state.model
        let others = model.projects.filter { $0.id != item.project }
        HStack(spacing: 2) {
            icon(item.starred ? "star.fill" : "star", item.starred ? Words.Library.unstar : Words.Library.star) { state.toggleStar(item.id) }
            icon("pencil", Words.Library.editNote) { state.beginNote(item.id) }
            if LibraryCardActions.offersCopyImage(item, model: model) {
                icon("photo.on.rectangle", Words.Library.copyImage) { model.copyImage(item, announce: false) }
            }
            Menu {
                ForEach(others) { p in Button(p.name) { state.moveItem(item.id, to: p.id) } }
            } label: {
                Image(systemName: "arrow.right.square").font(.system(size: 11, weight: .medium)).frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(others.isEmpty)
            .hoverFill(radius: 12).help(Words.Library.moveTo).accessibilityLabel(Words.Library.moveTo)
            icon("trash", Words.Library.delete, destructive: true) { state.deleteItem(item.id) }
        }
        .padding(2)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }

    private func icon(_ symbol: String, _ name: String, destructive: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).frame(width: 24, height: 24).contentShape(Rectangle())
                .foregroundStyle(destructive ? Color.red : Color.primary)
        }
        .buttonStyle(.hoverFill(radius: 12)).help(name).accessibilityLabel(name)
    }
}
