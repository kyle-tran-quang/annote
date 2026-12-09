import SwiftUI
import AnnoteCore

/// The panel (PRD 5.7): project, two tabs, a note field (focused on open), this week, and a footer with the hotkey and a Screenshot button.
struct PanelView: View {
    @Bindable var model: AppModel
    let style: IslandStyle
    var openLibrary: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.frame(height: 28)
            NoteField(text: $model.panelDraft, placeholder: Words.addNote, wantsFocus: model.editingID == nil, onSubmit: { model.submitPanelNote() })
                .padding(.horizontal, 12).frame(height: IslandLayout.fieldHeight)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Ink.well))
                .padding(.top, 10)
            Group {
                if model.tab == .timeline { TimelineList(model: model) } else { SummaryList(model: model) }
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
            ProjectMenu(name: model.activeName, projects: model.projects, size: 15, weight: .semibold, choose: { model.setActive($0) }, maxWidth: 130)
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
                        ForEach(g.items) { TimelineRow(model: model, item: $0) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func dayName(_ d: Date) -> String {
        if Calendar.current.isDate(d, inSameDayAs: model.now()) { return Words.today }
        let f = DateFormatter(); f.dateFormat = "EEEE"; return f.string(from: d)
    }
}

struct TimelineRow: View {
    @Bindable var model: AppModel
    let item: Item
    private var editing: Bool { model.editingID == item.id }
    private var what: String { item.kind == .note ? Kind.note.rawValue : "\(item.kind.rawValue): \(item.title)" }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if editing {
                    NoteField(text: $model.editDraft, placeholder: Words.addNote, wantsFocus: true, size: 13, onSubmit: { model.submitEdit() })
                } else if item.hasNote {
                    Text(item.note).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.primary).lineLimit(2)
                } else {
                    Text(Words.noNote).font(.system(size: 13)).foregroundStyle(Ink.muted)
                }
                Text("#\(item.id) \(what)").font(.system(size: 11)).foregroundStyle(Ink.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            if !item.hasNote && !editing { Button(Words.addNote) { model.startEdit(item.id) }.buttonStyle(IslandTextButtonStyle()) }
            Button(Words.copy) { model.copy(item) }.buttonStyle(IslandButtonStyle())
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(Ink.hairline).frame(height: 1) }
    }
}

// MARK: summary

struct SummaryList: View {
    @Bindable var model: AppModel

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
                        if !d.noNote.isEmpty { Text(Words.noNoteList(Digest.cite(d.noNote))).font(.system(size: 12)).foregroundStyle(Ink.muted) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ items: [Item]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.muted)
                ForEach(items) { i in
                    (Text(i.note).foregroundColor(Ink.primary) + Text("  #\(i.id)").foregroundColor(Ink.muted))
                        .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
