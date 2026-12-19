import SwiftUI
import AnnoteCore

/// The panel (PRD 5.7): project, two tabs, a note field (focused on open), this week, and a footer with the hotkey and a Screenshot button.
/// A click on a Timeline row, a Summary line or a "No note" number opens that item in the Library window (owner, 2026-12-10).
/// Both note fields have a microphone (owner, 2026-12-10), when `mic` is given.
struct PanelView: View {
    @Bindable var model: AppModel
    let style: IslandStyle
    var mic: PanelMic?
    var openLibrary: () -> Void = {}
    var openItem: (Int) -> Void = { _ in }

    private func submitTop() { if let mic { mic.submitTop() } else { model.submitPanelNote() } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.frame(height: 28)
            HStack(spacing: 4) {
                if let mic { MicButton(state: mic.state(for: .top), action: { mic.toggle(.top) }) }
                NoteField(text: $model.panelDraft, placeholder: Words.addNote, wantsFocus: model.editingID == nil && !model.namingProject, onSubmit: { submitTop() })
            }
            .padding(.leading, mic == nil ? 12 : 4).padding(.trailing, 12).frame(height: IslandLayout.fieldHeight)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Ink.well))
            .padding(.top, 10)
            Group {
                if model.tab == .timeline { TimelineList(model: model, mic: mic, openItem: openItem) } else { SummaryList(model: model, openItem: openItem) }
            }
            .padding(.top, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            footer.frame(height: 28).padding(.top, 8)
        }
        .padding(.horizontal, IslandLayout.side)
        .padding(.top, IslandLayout.topPad(style))
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        HStack(spacing: 0) {
            if model.namingProject {
                ProjectNameField(text: $model.projectDraft, size: 15, maxWidth: 130, onSubmit: { model.submitNewProject() }, onCancel: { model.cancelNewProject() })
            } else {
                ProjectMenu(name: model.activeName, projects: model.projects, size: 15, weight: .semibold, choose: { model.setActive($0) }, maxWidth: 130,
                            addProject: { model.beginNewProject() })
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                Button(Words.timeline) { model.tab = .timeline }.buttonStyle(IslandTextButtonStyle(active: model.tab == .timeline))
                Button(Words.summary) { model.tab = .summary }.buttonStyle(IslandTextButtonStyle(active: model.tab == .summary))
                Button(Words.menuOpen, action: openLibrary).buttonStyle(IslandButtonStyle()).padding(.leading, 6)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            ForEach(Array(model.hotkey.caps.enumerated()), id: \.offset) { KeyCap(text: $0.element) }
            Button(Words.screenshot) { model.hotkeyPressed() }.buttonStyle(IslandButtonStyle())
                .padding(.leading, 4).accessibilityHint(model.doesNow)
            Spacer(minLength: 8)
            KeyCapButton(action: { model.closePanel(keepText: false) }) { KeyCap(text: Words.hintEmptyCap) }
                .accessibilityHidden(true)   // the Close button beside it says the same thing
            Button(Words.close) { model.closePanel(keepText: false) }.buttonStyle(IslandTextButtonStyle())
        }
    }
}

// MARK: timeline

struct TimelineList: View {
    @Bindable var model: AppModel
    var mic: PanelMic?
    var openItem: (Int) -> Void = { _ in }

    private var days: [(day: Date, items: [Item])] {
        let cal = Calendar.current
        let week = WeekID(model.now())
        let all = model.items(in: week).sorted { ($0.created, $0.id) > ($1.created, $1.id) }
        return Dictionary(grouping: all) { cal.startOfDay(for: $0.created) }.map { (day: $0.key, items: $0.value) }.sorted { $0.day > $1.day }
    }

    var body: some View {
        let groups = days
        if groups.isEmpty {
            Text(Words.nothingYet).font(.system(size: 13)).foregroundStyle(Ink.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
        } else {
            IslandScroll {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(groups, id: \.day) { g in
                        Text(dayName(g.day)).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.muted)
                            .padding(.top, 8).padding(.bottom, 2)
                        ForEach(g.items) { TimelineRow(model: model, mic: mic, openItem: openItem, item: $0) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, IslandRowStyle.bleed)       // room for the hover well, which is wider than the row
            }
            .padding(.horizontal, -IslandRowStyle.bleed)
        }
    }

    private func dayName(_ d: Date) -> String {
        if Calendar.current.isDate(d, inSameDayAs: model.now()) { return Words.today }
        let f = DateFormatter(); f.dateFormat = "EEEE"; return f.string(from: d)
    }
}

struct TimelineRow: View {
    @Bindable var model: AppModel
    var mic: PanelMic?
    var openItem: (Int) -> Void = { _ in }
    let item: Item
    private var editing: Bool { model.editingID == item.id }
    private var what: String { item.kind == .note ? Kind.note.rawValue : "\(item.kind.rawValue): \(item.title)" }
    private var meta: some View { Text("#\(item.id) \(what)").font(.system(size: 11)).foregroundStyle(Ink.muted).lineLimit(1) }
    private func submitEdit() { if let mic { mic.submitEdit() } else { model.submitEdit() } }

    /// The picture on the left of every row (owner, 2026-12-12): the item's own picture, or for a Note, Text or Build the card face the Library
    /// draws, so there is no new icon. 56 by 35 points, the Library's 16:10, decoded off the main thread by the Library's shared cache.
    private var thumbnail: some View {
        LibraryItemCard(item: item, vault: model.vault, maxPixel: 128)
            .frame(width: Self.thumbWidth)
            .accessibilityHidden(true)
    }
    static let thumbWidth: CGFloat = 56

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if editing {
                thumbnail
                VStack(alignment: .leading, spacing: 2) {
                    NoteField(text: $model.editDraft, placeholder: Words.addNote, wantsFocus: true, size: 13, onSubmit: { submitEdit() })
                    meta
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // Beside Save, not before the field, so the text column keeps its width and the row keeps its height while it is edited.
                if let mic { MicButton(state: mic.state(for: .edit(item.id)), action: { mic.toggle(.edit(item.id)) }) }
                // Without these the only way out was a key (owner, 2026-12-12: "doesn't have any save button after that, feels unsafe").
                // Copy is hidden meanwhile: it would copy the old note.
                Button(Words.cancel) { model.cancelEdit() }.buttonStyle(IslandTextButtonStyle())
                Button(Words.Library.save) { submitEdit() }.buttonStyle(IslandButtonStyle(prominent: true)).disabled(!model.canSaveEdit)
            } else {
                // The picture, the note and its number open the item in the Library. Add note and Copy beside them are their own buttons.
                Button { openItem(item.id) } label: {
                    HStack(alignment: .top, spacing: 8) {
                        thumbnail
                        VStack(alignment: .leading, spacing: 2) {
                            if item.hasNote {
                                Text(item.note).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.primary).lineLimit(2)
                            } else {
                                Text(Words.noNote).font(.system(size: 13)).foregroundStyle(Ink.muted)
                            }
                            meta
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(IslandRowStyle())
                .accessibilityHint(Words.openItemHint)
                if !item.hasNote { Button(Words.addNote) { model.startEdit(item.id) }.buttonStyle(IslandTextButtonStyle()) }
                Button(Words.copy) { model.copy(item) }.buttonStyle(IslandButtonStyle())
            }
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(Ink.hairline).frame(height: 1) }
    }
}

// MARK: summary

struct SummaryList: View {
    @Bindable var model: AppModel
    var openItem: (Int) -> Void = { _ in }

    private var canStepBack: Bool {
        let earliest = model.activeItems.map { WeekID($0.created) }.min { ($0.year, $0.week) < ($1.year, $1.week) }
        guard let e = earliest else { return false }
        let s = model.shownWeek
        return (e.year, e.week) < (s.year, s.week)
    }

    var body: some View {
        let d = model.digest
        let hasNotes = !d.shipped.isEmpty || !d.decided.isEmpty
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 2) {
                Text("\(Words.week) \(model.shownWeek.week)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.primary)
                Spacer(minLength: 8)
                Button(Words.olderWeek) { model.weekOffset -= 1 }.buttonStyle(IslandTextButtonStyle()).disabled(!canStepBack)
                Button(Words.newerWeek) { model.weekOffset += 1 }.buttonStyle(IslandTextButtonStyle()).disabled(model.weekOffset >= 0)
                Button(Words.copy) { model.copySummary() }.buttonStyle(IslandButtonStyle()).disabled(!hasNotes).padding(.leading, 6)
            }
            if d.isEmpty {
                Text(Words.nothingYet).font(.system(size: 13)).foregroundStyle(Ink.muted)
            } else {
                IslandScroll {
                    VStack(alignment: .leading, spacing: 12) {
                        section(Words.shipped, d.shipped)
                        section(Words.decided, d.decided)
                        if !hasNotes { Text(Words.noNotesYet).font(.system(size: 13)).foregroundStyle(Ink.muted) }
                        if !d.noNote.isEmpty { noNoteLine(d.noNote) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, IslandRowStyle.bleed)       // room for the hover well, which is wider than the line
                }
                .padding(.horizontal, -IslandRowStyle.bleed)
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ items: [Item]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.muted)
                ForEach(items) { i in
                    Button { openItem(i.id) } label: {
                        (Text(i.note).foregroundColor(Ink.primary) + Text("  #\(i.id)").foregroundColor(Ink.muted))
                            .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(IslandRowStyle())
                    .accessibilityHint(Words.openItemHint)
                }
            }
        }
    }

    /// "No note: #3, #5" with each number a button. Same words as `Words.noNoteList`.
    private func noNoteLine(_ list: [Item]) -> some View {
        LibraryFlowLayout(spacing: 4, lineSpacing: 6) {
            Text(Words.noNotePrefix).font(.system(size: 12)).foregroundStyle(Ink.muted)
            ForEach(Array(list.enumerated()), id: \.element.id) { n, i in
                Button { openItem(i.id) } label: {
                    Text("#\(i.id)" + (n < list.count - 1 ? "," : "")).font(.system(size: 12)).foregroundStyle(Ink.secondary)
                }
                .buttonStyle(IslandRowStyle())
                .accessibilityLabel("#\(i.id)").accessibilityHint(Words.openItemHint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
