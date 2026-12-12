import AppKit
import Observation
import AnnoteCore

/// The picture editor on the item page (PRD 5.24). The pencil on a Frame or Image opens it, Back or the close icon leaves it. It never
/// changes the item or its picture: Save writes a new PNG to Downloads. The look is the person's own and is kept between launches.
///
/// The preview is a smaller render of the same drawing the saved file comes from (`PictureRenderer`). It is drawn on a background task,
/// newest request wins, so dragging a slider never waits on a render.
@MainActor @Observable
public final class PictureEditorState {
    public enum Phase: Equatable, Sendable { case idle, saving, saved(String), failed }

    public let itemID: Int
    private let url: URL
    private let defaults: UserDefaults
    private let downloads: URL
    public var style: PictureStyle { didSet { if style != oldValue { styleChanged() } } }
    public private(set) var preview: NSImage?
    public private(set) var phase: Phase = .idle
    /// The size the saved file will have, for the readout under the sliders. nil when the picture cannot be read.
    public private(set) var outputSize: CGSize?
    @ObservationIgnored private var source: PictureSource?
    /// The picture file could not be read. The preview says so, and Save stays off.
    public private(set) var unreadable = false
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var rendering = false
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var closed = false
    /// Where the preview is drawn, in points. A render is `fitting` this big at 2x.
    @ObservationIgnored public var fitting = CGSize(width: 900, height: 600)
    @ObservationIgnored private lazy var colorTarget = ColorPanelTarget { [weak self] c in self?.pick(c) }
    /// The panel is the app's one shared panel, and it cannot be asked who it points at, so the last editor to take it is kept here.
    @MainActor private static weak var panelOwner: ColorPanelTarget?
    public var isSaved: Bool { if case .saved = phase { return true }; return false }

    /// The preview decodes the picture at this size, and is never drawn wider than `previewSide`.
    public static let previewPixels = 1800
    public static let previewSide: CGFloat = 2400
    public init(itemID: Int, url: URL, defaults: UserDefaults, downloads: URL = PictureEditorState.downloadsFolder) {
        self.itemID = itemID; self.url = url; self.defaults = defaults; self.downloads = downloads
        style = PictureStyle.stored(in: defaults)
        outputSize = PictureSource.pixelSize(of: url).map { style.layout(for: $0).canvas }
        Task { await prepare() }
    }

    nonisolated public static var downloadsFolder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
    }

    public var isDefault: Bool { style == PictureStyle() }
    public var canSave: Bool { outputSize != nil && phase != .saving }

    public func reset() { style = PictureStyle() }

    // MARK: the colour tile

    /// A colour from the system panel becomes the backdrop. Taken as sRGB, which is what the renderer draws in.
    public func pick(_ color: NSColor) {
        guard let c = color.usingColorSpace(.sRGB) else { return }
        style.background = .color(RGB(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)))
    }
    /// Opens the shared colour panel, pointed at this editor. It starts on the current colour and writes as the person moves through it.
    /// Through `QuietWindows`, so a check never shows it.
    public func chooseColor() {
        let start: NSColor
        if case .color(let c) = style.background { start = NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1) } else { start = .white }
        let target = colorTarget
        if QuietWindows.showColorPanel({ panel in
            panel.showsAlpha = false; panel.isContinuous = true; panel.color = start
            panel.setTarget(target); panel.setAction(#selector(ColorPanelTarget.changed(_:)))
        }) { Self.panelOwner = target }
    }
    /// The panel is shared with the whole app. Leaving the editor lets go of it, but only if it is still pointed at this editor.
    private func releaseColorPanel() {
        guard Self.panelOwner === colorTarget else { return }
        Self.panelOwner = nil
        let p = NSColorPanel.shared
        p.setTarget(nil); p.setAction(nil); p.orderOut(nil)
    }

    // MARK: preview

    private func prepare() async {
        let url = url
        let loaded = await Task.detached(priority: .userInitiated) { PictureSource.load(url, maxPixel: Self.previewPixels) }.value
        guard let loaded else { source = nil; outputSize = nil; unreadable = true; return }
        source = loaded
        outputSize = style.layout(for: loaded.trueSize).canvas
        render()
    }

    private func styleChanged() {
        style.store(in: defaults)
        if let s = source { outputSize = style.layout(for: s.trueSize).canvas }
        if case .saved = phase { phase = .idle }
        render()
    }

    /// Draws the preview. At most one render runs at a time. A request that arrives meanwhile marks it dirty, and the loop draws again from
    /// the newest style, so a slider dragged fast costs a few renders, not one for every tick, and an old picture never lands after a new one.
    public func render() {
        guard source != nil, !rendering else { if rendering { dirty = true }; return }
        rendering = true
        renderTask = Task { [weak self] in await self?.renderLoop() }
    }

    private func renderLoop() async {
        defer { rendering = false }
        repeat {
            dirty = false
            guard let source else { return }
            let style = style
            // The saved file is `canvas` pixels. The preview is that scaled to what fits the box at 2x, and never wider than `previewSide`.
            let canvas = style.layout(for: source.trueSize).canvas
            let scale = min(1, 2 * min(fitting.width / canvas.width, fitting.height / canvas.height), Self.previewSide / max(canvas.width, canvas.height))
            let image = await Task.detached(priority: .userInitiated) { () -> NSImage? in
                guard let cg = PictureRenderer.render(source: source.image, trueSize: source.trueSize, style: style, scale: scale) else { return nil }
                return NSImage(cgImage: cg, size: NSSize(width: canvas.width, height: canvas.height))
            }.value
            if closed { return }
            if !dirty { preview = image ?? preview }
        } while dirty
    }

    // MARK: save

    /// Writes the picture, at full size, to Downloads as a new file. Never overwrites: a taken name gets a number. True when the file is written.
    @discardableResult
    public func save() async -> Bool {
        guard canSave else { return false }
        phase = .saving
        let url = url, style = style, folder = downloads, id = itemID
        let name: String? = await Task.detached(priority: .userInitiated) { () -> String? in
            guard let src = PictureSource.load(url, maxPixel: nil),
                  let img = PictureRenderer.render(source: src.image, trueSize: src.trueSize, style: style),
                  let data = PictureRenderer.png(img) else { return nil }
            let fm = FileManager.default
            let file = PictureExport.fileName(for: id) { fm.fileExists(atPath: folder.appendingPathComponent($0).path) }
            do { try data.write(to: folder.appendingPathComponent(file), options: .withoutOverwriting); return file } catch { return nil }
        }.value
        if let name { phase = .saved(name); settle(after: 2); return true }
        phase = .failed
        return false
    }

    /// "Saved to Downloads" stays on the button for a moment, then it is the Save button again. A second save in between makes a second file.
    private func settle(after seconds: Double) {
        let was = phase
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if let self, self.phase == was { self.phase = .idle }
        }
    }

    func stop() { releaseColorPanel(); closed = true; renderTask?.cancel(); renderTask = nil }
}

/// The colour panel sends its action to an NSObject, and the editor state is not one.
@MainActor final class ColorPanelTarget: NSObject {
    private let onChange: (NSColor) -> Void
    init(_ onChange: @escaping (NSColor) -> Void) { self.onChange = onChange }
    @objc func changed(_ sender: NSColorPanel) { onChange(sender.color) }
}
