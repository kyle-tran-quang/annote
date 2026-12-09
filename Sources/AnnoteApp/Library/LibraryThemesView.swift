import SwiftUI
import AnnoteCore

/// Themes (PRD 5.9, hand made): a name and a set of item numbers. Shown as clusters of small thumbnails with the title and the count.
/// With a local model ready, the view groups the project by itself when it opens and shows the proposals to accept or drop (PRD 5.9).
/// Nothing is applied until the user accepts it. Without a model it is exactly the hand made view.
struct LibraryThemesView: View {
    let state: LibraryState
    @StateObject private var naming = LibraryLocal<String?>(nil)
    @StateObject private var renaming = LibraryLocal<String?>(nil)
    @StateObject private var text = LibraryLocal("")
    @FocusState private var fieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                if state.ask.suggesting {
                    // The items the model is reading: the ones no theme holds. Screenshots count by their title and note, as in Ask.
                    LibraryThemesLoading(items: state.unplacedItems, vault: state.model.vault, read: state.ask.suggestionsRead)
                }
                if state.themes.isEmpty && naming.value == nil && state.ask.suggestions.isEmpty && !state.ask.suggesting {
                    Text(Words.Library.noThemes).font(.system(size: 17)).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 90)
                }
                suggestions
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 420), spacing: 30, alignment: .top)], alignment: .center, spacing: 40) {
                    ForEach(state.themes) { t in cluster(t) }
                    if naming.value != nil { nameField(placeholder: Words.Library.themeName) { n in
                        if state.createTheme(n) { naming.value = nil; text.value = "" } } }
                }
                if naming.value == nil {
                    HStack(spacing: 16) {
                        Button(Words.Library.newTheme) { text.value = ""; naming.value = "" }
                        // PRD 5.9: only with a local model ready. Nothing is applied until the user accepts it.
                        if state.ask.isReady { Button(Words.Library.suggestThemes) { Task { await state.suggestThemes() } }.disabled(state.ask.suggesting) }
                    }.frame(maxWidth: .infinity)
                    if !state.ask.suggesting, state.ask.suggestionsEmpty { Text(Words.Library.noSuggestions).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
                }
            }
            .padding(EdgeInsets(top: 28, leading: 40, bottom: 130, trailing: 40))
        }
        .background(dots)
        // Look at the runtime, then group by itself. `id` makes a project switch inside Themes do it again. The run belongs to Ask, so
        // leaving this view does not cancel it. Only the look at the runtime is tied to the view.
        .task(id: state.projectID) { await state.ask.refresh(); state.themesOpened() }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: state.ask.suggesting)
    }

    /// Proposed themes, each with its items. Accept, rename (by editing the name first) or drop each one. A suggestion never moves an item
    /// the user already placed, and an accepted theme is an ordinary theme (PRD 5.9).
    @ViewBuilder private var suggestions: some View {
        let list = state.ask.suggestions
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(list) { s in
                    HStack(alignment: .top, spacing: 14) {
                        LibraryFlowLayout(spacing: 4, lineSpacing: 4) {
                            ForEach(s.items.compactMap { id in state.model.items.first { $0.id == id } }.prefix(10)) { it in
                                LibraryItemCard(item: it, vault: state.model.vault, maxPixel: 96).frame(width: 40)
                            }
                        }.frame(maxWidth: 240, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(s.name).font(.system(size: 15, weight: .semibold))
                            Text(Words.Library.itemCount(s.items.count)).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(Words.Library.accept) { state.acceptSuggestion(s) }
                        Button(Words.Library.drop) { state.ask.dropSuggestion(s.name) }
                    }
                }
            }
            .padding(16).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary))
            if let r = state.ask.suggestionsRead {
                Text(Words.Library.askingModel(r.used, r.total)).font(.system(size: 12)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
        }
    }

    /// A quiet dot grid behind the clusters, as in the reference.
    private var dots: some View {
        Canvas { ctx, size in
            let step: CGFloat = 28
            var y: CGFloat = 14
            while y < size.height { var x: CGFloat = 14
                while x < size.width { ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)), with: .color(.secondary.opacity(0.25))); x += step }
                y += step }
        }.allowsHitTesting(false)
    }

    private func cluster(_ t: LibraryTheme) -> some View {
        let items = state.items(of: t)
        return VStack(spacing: 10) {
            LibraryFlowLayout(spacing: 6, lineSpacing: 6, centered: true) {
                ForEach(items.prefix(14)) { it in
                    Button { state.open(item: it.id) } label: {
                        LibraryItemCard(item: it, vault: state.model.vault, maxPixel: 128).frame(width: 52)
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.accentColor, lineWidth: state.selectedID == it.id ? 2 : 0))
                    }.buttonStyle(.hoverOutline(off: state.selectedID == it.id)).accessibilityLabel("#\(it.id) \(LibraryGrouping.title(it))")
                }
            }.frame(maxWidth: 300)
            if renaming.value == t.name {
                nameField(placeholder: t.name) { n in if state.renameTheme(t.name, to: n) { renaming.value = nil } }
            } else {
                Text(t.name).font(.system(size: 20, weight: .semibold)).multilineTextAlignment(.center).lineLimit(3)
                    .onTapGesture(count: 2) { text.value = t.name; renaming.value = t.name }
                Text(Words.Library.itemCount(items.count)).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                Button(Words.rename) { text.value = t.name; renaming.value = t.name }.buttonStyle(.hoverLink)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func nameField(placeholder: String, commit: @escaping (String) -> Void) -> some View {
        VStack(spacing: 6) {
            TextField(placeholder, text: $text.value).textFieldStyle(.roundedBorder).focused($fieldFocused).frame(maxWidth: 260)
                .onSubmit { commit(text.value) }
                .onExitCommand { naming.value = nil; renaming.value = nil }
                .onAppear { fieldFocused = true }
            if state.nameTaken(text.value.trimmingCharacters(in: .whitespacesAndNewlines), except: renaming.value) {
                Text(Words.Library.nameTaken).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }
}
