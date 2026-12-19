import SwiftUI
import AnnoteCore

/// Get a model (PRD 5.12). Opened from Settings and from the Ask pane when Ollama is running with nothing installed.
/// A list of sizes (one marked as the fit for this Mac), a field for any other name, and one bar for the download that is running.
/// Ollama does the downloading from its own library into its own store. This sheet only asks, shows the bar, and can stop it.
/// System controls only. Every word comes from `Words`.
struct GetModelSheet: View {
    let hub: ModelHub
    let close: () -> Void
    @State private var typed = ""
    @State private var removing: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(Words.Library.getModel).font(.system(size: 22, weight: .semibold))
                Spacer()
                Button(Words.close, action: close).keyboardShortcut(.cancelAction)
            }
            if let message = runtimeMessage { Text(message).font(.system(size: 13)).foregroundStyle(.secondary) }
            VStack(spacing: 0) {
                ForEach(Array(hub.suggestions.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Divider().padding(.horizontal, 12) }
                    row(tag: s.tag, detail: s.size, marked: s.tag == hub.recommendedTag, bytes: Self.approxBytes(s))
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary))
            HStack(spacing: 8) {
                TextField(Words.Library.modelTagPlaceholder, text: $typed).textFieldStyle(.roundedBorder).onSubmit { getTyped() }
                Button(Words.Library.get) { getTyped() }.disabled(ModelCatalog.validTag(typed) == nil || hub.blocker(for: typed) != nil)
            }
            if !typed.isEmpty, ModelCatalog.validTag(typed) == nil { Text(Words.Library.downloadNotFound).font(.system(size: 12)).foregroundStyle(Color(nsColor: .systemRed)) }
            else { Text(Words.Library.modelTagHint).font(.system(size: 12)).foregroundStyle(.secondary) }
            progress
            installed
            Spacer(minLength: 0)
        }
        .padding(24).frame(width: 480, height: 540, alignment: .topLeading)
        .onAppear { Task { await hub.refresh() } }
        .alert(removing.map { Words.Library.removeAsk($0) } ?? "", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button(Words.cancel, role: .cancel) { removing = nil }
            Button(Words.Library.remove, role: .destructive) { if let n = removing { Task { await hub.remove(n) } }; removing = nil }
        }
    }

    /// Why Get is off, in words. nil when a download can start.
    private var runtimeMessage: String? {
        switch hub.report.ollama {
        case .ready, .noModel: nil
        case .notFound: Words.Library.noLocalModel
        case .notRunning: Words.Library.startToAsk
        case .cannotReach: Words.Library.cannotReachModel
        case .appleOff, .appleDownloading: nil
        }
    }

    private func row(tag: String, detail: String, marked: Bool, bytes: Int64) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tag).font(.system(size: 13, design: .monospaced))
                    if marked { Text(Words.Library.modelRecommended).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.accentColor) }
                }
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if installedNames.contains(tag) { Text(Words.Library.installed).font(.system(size: 12)).foregroundStyle(.secondary) }
            else { Button(Words.Library.get) { hub.get(tag) }.disabled(hub.blocker(for: tag, approxBytes: bytes) != nil) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var installedNames: Set<String> { if case .ready(let m) = hub.report.ollama { Set(m.map(\.name)) } else { [] } }

    private func getTyped() {
        guard let name = ModelCatalog.validTag(typed), hub.blocker(for: name) == nil else { return }
        hub.get(name); typed = ""
    }

    /// The bar while a download runs, and the reason when one did not finish. Cancel stops it. Nothing here asks a question.
    @ViewBuilder private var progress: some View {
        switch hub.download {
        case .idle: EmptyView()
        case .running(let tag, let t):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(Words.Library.gettingModel) \(tag)").font(.system(size: 13))
                    Spacer()
                    Button(Words.cancel) { hub.cancelDownload() }
                }
                ProgressView(value: t.fraction).progressViewStyle(.linear)
                    .accessibilityLabel("\(Words.Library.gettingModel) \(tag)").accessibilityValue(Words.Library.percentDone(t.percent))
            }
        case .failed(_, let why):
            Text(why == .notFound ? Words.Library.downloadNotFound : Words.Library.downloadStopped)
                .font(.system(size: 12)).foregroundStyle(Color(nsColor: .systemRed)).fixedSize(horizontal: false, vertical: true)
        case .finished(let tag):
            Text(tag).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
        }
    }

    /// The models Ollama has, each with Remove. A model is several GB, so Remove asks first.
    @ViewBuilder private var installed: some View {
        if case .ready(let models) = hub.report.ollama, !models.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(Words.Library.localModel).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                ForEach(models) { m in
                    HStack {
                        Text(m.name).font(.system(size: 13, design: .monospaced))
                        Text(m.sizeText).font(.system(size: 12)).foregroundStyle(.secondary)
                        Spacer()
                        Button(Words.Library.remove) { removing = m.name }
                    }
                }
                if let f = hub.removeFailed { Text(Words.Library.removeFailed).font(.system(size: 12)).foregroundStyle(Color(nsColor: .systemRed)).id(f) }
            }
        }
    }

    /// The top of the size range on the library page, in bytes. Used only to say "not enough space" before a download starts.
    static func approxBytes(_ s: ModelSuggestion) -> Int64 {
        let top = s.size.split(separator: " ").compactMap { Double($0) }.last ?? 0
        return Int64(top * 1_000_000_000)
    }
}
