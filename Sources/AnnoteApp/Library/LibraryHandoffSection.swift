import SwiftUI
import AnnoteCore

/// Handoff to agent (PRD 5.10), the last section of a project's page. It hands one project to an agent as a folder, and there are two ways to do it.
/// Names no agent. It replaces the sheet and the sidebar entry (owner, 2026-12-09: "the whole hand off UI in the page, a separate section at the end").
///
/// Rows, top to bottom: what is shared (a segmented control, then the folder it lands in), Open folder in (an app from the user's own list,
/// such as an agent app; Open writes the folder, copies the prompt and opens the folder there, and the status line says to paste), and
/// "Point AI agent to folder with this prompt" (the instruction shown in full, with Copy the prompt and Show in Finder, then one line of
/// feedback), then the folder's contents. The owner found "Send to" unclear (2026-12-09): it never sent anything, so the row names what it does. The controls are the system's, so they keep the system's own hover and press look (see Hover.swift).
/// The path, app names, counts and the instruction are data, so the fixed words are the ones counted in `Words.libraryBudgets`.
///
/// `h` is nil for a project with nothing saved: there is nothing to hand off, and the section says so.
/// UNVERIFIED: how it looks in the real window. An offscreen render draws it in an inactive window, so the prominent Send button comes out
/// grey there and blue in the app.
struct LibraryHandoffSection: View {
    let h: HandoffController?

    var body: some View {
        Section {
            if let h { rows(h) } else { Text(Words.nothingYet).foregroundStyle(.secondary) }
        } header: {
            Text(Words.Library.handOff)
        }
    }

    @ViewBuilder private func rows(_ h: HandoffController) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            scope(h)
            Text(h.folderPath).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
        }

        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(Words.Library.openFolderIn) {
                HStack(spacing: 10) {
                    appMenu(h)
                    // Not the default button: Return on this page belongs to the name and About fields, and must never open an app.
                    Button(Words.Library.open) { Task { await h.send() } }.buttonStyle(.borderedProminent).disabled(h.selectedTarget == nil)
                }
            }
            // With no app yet, the hint sits under the row it is about. It is a state, not the result of an action, so it is not the status line.
            if h.targets.isEmpty { Text(Words.Library.addAppFirst).font(.system(size: 13)).foregroundStyle(.secondary) }
        }

        VStack(alignment: .leading, spacing: 10) {
            Text(Words.Library.pointAgent)
            // No line limit: the box exists so the whole instruction is read before it is pasted. The prompt is capped at 560 characters.
            Text(h.promptPreview).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.quaternary))
            HStack(spacing: 8) {
                Button { h.copyPrompt() } label: { Label(Words.Library.copyPrompt, systemImage: "doc.on.doc") }
                Button { h.showInFinder() } label: { Label(Words.Library.showInFinder, systemImage: "folder") }
                Spacer(minLength: 0)
            }
            // Directly under the buttons that cause it. Only the two failures are red. It takes no height until it has something to say.
            if !h.status.isEmpty && !(h.targets.isEmpty && h.status == Words.Library.addAppFirst) {
                Text(h.status).font(.system(size: 13)).foregroundStyle(h.statusIsError ? Color(nsColor: .systemRed) : .secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }

        DisclosureGroup(Words.Library.inFolder) {
            VStack(alignment: .leading, spacing: 4) {
                entry("HANDOFF.md", Words.Library.folderLog); entry("items/", Words.Library.folderItems); entry("images/", Words.Library.folderImages)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        }.foregroundStyle(.secondary)
    }

    // MARK: What to share

    /// A native segmented control, wrapped because SwiftUI's `Picker` cannot grey one segment or fill the width. An empty scope is greyed here,
    /// and `choose` refuses it as well.
    private func scope(_ h: HandoffController) -> some View {
        HandoffScopeControl(
            choices: HandoffScope.allCases.map { s in
                // PRD 5.13: Story is a third choice. The log follows the story's order and headings. Off while the story is empty.
                (scope: s, title: "\(Self.title(s)) \(h.count(s))", enabled: h.count(s) > 0)
            },
            selected: h.scope, choose: { h.choose($0) })
        .frame(maxWidth: .infinity).frame(height: 28)
    }
    private static func title(_ s: HandoffScope) -> String {
        switch s { case .everything: Words.Library.everything; case .thisWeek: Words.Library.thisWeek; case .story: Words.Library.story }
    }

    private func entry(_ name: String, _ what: String) -> some View {
        HStack(spacing: 6) { Text(name).font(.system(size: 12, design: .monospaced)).foregroundStyle(.primary); Text(what).font(.system(size: 12)) }
    }

    // MARK: Open folder in

    /// One pop-up for the list the user keeps, so seven apps cannot grow the page. Add app and Remove live in it. With no app yet it is just Add app.
    @ViewBuilder private func appMenu(_ h: HandoffController) -> some View {
        if let current = h.selectedTarget {
            Menu {
                Picker("", selection: Binding<URL?>(get: { h.selected }, set: { url in if let t = h.targets.first(where: { $0.url == url }) { h.select(t) } })) {
                    ForEach(h.targets) { t in Label { Text(t.name) } icon: { Image(nsImage: Self.icon(t.url)) }.tag(Optional(t.url)) }
                }.pickerStyle(.inline).labelsHidden()
                Divider()
                Button(Words.Library.addApp) { h.addApp() }
                Button("\(Words.Library.remove) \(current.name)") { h.remove(current) }
            } label: {
                Label { Text(current.name) } icon: { Image(nsImage: Self.icon(current.url)) }
            }
            .fixedSize()
        } else {
            Button(Words.Library.addApp) { h.addApp() }
        }
    }

    /// The app's own icon at 16 points, on a copy so the shared system image is not resized. A missing app gets the system's generic icon.
    private static func icon(_ app: URL) -> NSImage {
        let i = NSWorkspace.shared.icon(forFile: app.path)
        let c = (i.copy() as? NSImage) ?? i
        c.size = NSSize(width: 16, height: 16)
        return c
    }
}

/// A native `NSSegmentedControl`, one segment per scope, equal widths, filling the width it is given. A segment with nothing in it is greyed.
private struct HandoffScopeControl: NSViewRepresentable {
    let choices: [(scope: HandoffScope, title: String, enabled: Bool)]
    let selected: HandoffScope
    let choose: (HandoffScope) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let c = NSSegmentedControl()
        c.trackingMode = .selectOne; c.segmentDistribution = .fillEqually
        c.target = context.coordinator; c.action = #selector(Coordinator.picked(_:))
        c.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return c
    }

    func updateNSView(_ c: NSSegmentedControl, context: Context) {
        context.coordinator.scopes = choices.map(\.scope); context.coordinator.choose = choose
        if c.segmentCount != choices.count { c.segmentCount = choices.count }
        for (i, ch) in choices.enumerated() { c.setLabel(ch.title, forSegment: i); c.setEnabled(ch.enabled, forSegment: i) }
        c.selectedSegment = choices.firstIndex { $0.scope == selected } ?? -1
    }

    /// Takes the width SwiftUI proposes. Without this the control keeps the width of its labels.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? nsView.intrinsicContentSize.width, height: nsView.intrinsicContentSize.height)
    }

    @MainActor final class Coordinator: NSObject {
        var scopes: [HandoffScope] = []
        var choose: (HandoffScope) -> Void = { _ in }
        @objc func picked(_ sender: NSSegmentedControl) {
            guard scopes.indices.contains(sender.selectedSegment) else { return }
            choose(scopes[sender.selectedSegment])
        }
    }
}
