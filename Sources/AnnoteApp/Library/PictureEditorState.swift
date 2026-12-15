import AppKit
import Observation
import AnnoteCore

/// The picture editor on the item page (PRD 5.24). The pencil on a Frame or Image opens it, Back or the close icon leaves it.
///
/// Two ways out, and they differ in where the styled picture goes:
/// - **Save** puts it in the note. The item then shows the styled picture on its page, its card and in Copy image. The picture as it was
///   saved is never changed: the styled one is a second file beside it (`Vault.setEdited`), and the editor always starts from the saved one,
///   so styling again never stacks one backdrop on another.
/// - **Save to Downloads** writes a new PNG there and leaves the item alone.
///
/// The look is the person's own and is kept between launches. The preview is a smaller render of the same drawing both saves come from
/// (`PictureRenderer`). It is drawn on a background task, newest request wins, so dragging a slider never waits on a render.
@MainActor @Observable
public final class PictureEditorState {
    public enum Phase: Equatable, Sendable { case idle, saving, saved(String), failed }

    public let itemID: Int
    private let url: URL
    private let defaults: UserDefaults
    private let downloads: URL
    /// Writes the styled picture into the note, or takes it out with nil. Set by the Library to `AppModel.setEditedPicture`. A check can answer it.
    @ObservationIgnored var putInNote: (Int, Data?) -> Bool = { _, _ in false }
    /// The folder of added backgrounds. nil in a bare editor (a check that does not need them), which then has none.
    @ObservationIgnored private var library: BackgroundLibrary?
    @ObservationIgnored private var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    public var style: PictureStyle { didSet { if style != oldValue { styleChanged() } } }
    public private(set) var preview: NSImage?
    /// True while the picture on screen is a quick, half size draw. It is that only while values are still arriving (a slider being dragged),
    /// and is replaced by a sharp one as soon as they stop.
    public private(set) var previewIsDraft = false
    public private(set) var phase: Phase = .idle
    /// True when the save that failed was Save (the note), false when it was Save to Downloads. The two name different folders.
    public private(set) var failedInNote = false
    /// The red line under the buttons: what failed and which folder to check. nil when nothing failed.
    public var failureText: String? {
        guard phase == .failed else { return nil }
        return failedInNote ? Words.Library.pictureNoteFailed : Words.Library.pictureSaveFailed
    }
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

    /// The added pictures, oldest first, for the grid. Read from the folder, never stored, so the grid cannot disagree with the disk.
    public private(set) var added: [String] = []
    /// A picture could not be added (it is not an image, or the folder cannot be written). Told once, in the editor's footer, then cleared.
    public private(set) var addFailed = false
    /// The item already shows a styled picture. "Use original picture" is offered only then.
    public private(set) var hasEdit: Bool
    /// The picture as it was saved, drawn behind an added background. Loaded with the backdrop, never more than `BackgroundLibrary.maxSide` wide.
    @ObservationIgnored private var backdropImage: CGImage?
    @ObservationIgnored private var backdropName: String?

    public init(itemID: Int, url: URL, defaults: UserDefaults, downloads: URL = PictureEditorState.downloadsFolder,
                library: BackgroundLibrary? = nil, hasEdit: Bool = false) {
        self.itemID = itemID; self.url = url; self.defaults = defaults; self.downloads = downloads; self.library = library; self.hasEdit = hasEdit
        style = PictureStyle.stored(in: defaults)
        outputSize = PictureSource.pixelSize(of: url).map { style.layout(for: $0).canvas }
        refreshAdded()
        Task { await prepare() }
    }

    nonisolated public static var downloadsFolder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
    }

    public var isDefault: Bool { style == PictureStyle() }
    public var canSave: Bool { outputSize != nil && phase != .saving }

    public func reset() { style = PictureStyle() }

    /// For checks: where the Trash would be, answered with a folder of their own.
    func useTrash(_ t: @escaping (URL) throws -> Void) { trash = t }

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

    // MARK: added backgrounds

    private func refreshAdded() { added = library?.names() ?? [] }
    public var canAddBackground: Bool { library != nil }

    /// A picture file becomes a background and is chosen. The file is read as a whole image first, so a text file named .png is refused,
    /// and it is copied: the original is never moved or changed. The same picture twice is one background (found by its bytes).
    /// Runs off the main thread, since a large photo takes a moment to shrink.
    @discardableResult
    public func addBackground(from file: URL) async -> Bool {
        guard let library else { return false }
        let result: Result<String, Error> = await Task.detached(priority: .userInitiated) { Result { try library.add(from: file) } }.value
        switch result {
        case .success(let name): addFailed = false; refreshAdded(); style.background = .image(name); return true
        case .failure: addFailed = true; return false
        }
    }

    /// Takes an added background away. It goes to the Trash, so a mistake is one step to undo in Finder. If it was the chosen one, the
    /// editor falls back to the first backdrop, so the preview never points at a file that is gone. False for a name that is not ours.
    @discardableResult
    public func removeBackground(_ name: String) -> Bool {
        guard let library, library.remove(name, trash: trash) else { return false }
        if style.background == .image(name) { style.background = PictureStyle().background }
        if backdropName == name { backdropImage = nil; backdropName = nil }
        refreshAdded()
        return true
    }

    /// The file of an added background, for its tile. nil when it is gone.
    public func backgroundURL(_ name: String) -> URL? { library?.url(for: name) }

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

    /// The picture behind the screenshot, for an added background: read once and kept until another one is chosen.
    private func loadBackdropImage() async -> CGImage? {
        guard case .image(let name) = style.background, let library else { backdropImage = nil; backdropName = nil; return nil }
        if backdropName == name, let img = backdropImage { return img }
        let img = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let u = library.url(for: name) else { return nil }
            return LibraryThumbnailCache.decode(u, maxPixel: BackgroundLibrary.maxSide)
        }.value
        backdropImage = img; backdropName = img == nil ? nil : name
        return img
    }

    /// How much smaller a draft is drawn than the sharp preview, per side. A quarter of the pixels, so about a quarter of the time.
    public static let draftFraction: CGFloat = 0.5

    /// Draws the preview. At most one render runs at a time, and the loop below does the rest.
    public func render() {
        guard source != nil, !rendering else { if rendering { dirty = true }; return }
        rendering = true
        renderTask = Task { [weak self] in await self?.renderLoop() }
    }

    /// Every finished picture is shown, even when a newer value is already waiting, so a dragged slider moves the preview as fast as it can
    /// be drawn. (The first version threw a frame away whenever a newer value had arrived. A slider sends one every 16 ms and a draw took
    /// longer, so nothing reached the screen until the drag ended: measured 0 pictures in 1.5 s of dragging.)
    ///
    /// When a value arrives while a picture is being drawn, values are coming faster than a sharp picture can be made, so the next ones are
    /// drafts: a quarter of the pixels. When they stop, one sharp picture follows. A single change, or slow ones, are never drafts.
    private func renderLoop() async {
        defer { rendering = false }
        var draft = false
        repeat {
            dirty = false
            guard let source else { return }
            let style = style
            let bg = await loadBackdropImage()
            // The saved file is `canvas` pixels. The preview is that scaled to what fits the box at 2x, and never wider than `previewSide`.
            let canvas = style.layout(for: source.trueSize).canvas
            let fit = min(1, 2 * min(fitting.width / canvas.width, fitting.height / canvas.height), Self.previewSide / max(canvas.width, canvas.height))
            let scale = draft ? fit * Self.draftFraction : fit
            let image = await Task.detached(priority: .userInitiated) { () -> NSImage? in
                guard let cg = PictureRenderer.render(source: source.image, trueSize: source.trueSize, style: style, scale: scale, backdropImage: bg) else { return nil }
                return NSImage(cgImage: cg, size: NSSize(width: canvas.width, height: canvas.height))
            }.value
            if closed { return }
            if let image { preview = image; previewIsDraft = draft }
            if dirty { draft = true } else if draft { draft = false; dirty = true }
        } while dirty
    }

    // MARK: save

    /// The styled picture at full size, as PNG bytes. nil when the picture or the backdrop cannot be read or drawn.
    private func renderFull() async -> Data? {
        let url = url, style = style
        var bg: CGImage?
        if case .image(let name) = style.background, let library {
            bg = await Task.detached(priority: .userInitiated) { library.url(for: name).flatMap { LibraryThumbnailCache.decode($0, maxPixel: BackgroundLibrary.maxSide) } }.value
        }
        let backdrop = bg
        return await Task.detached(priority: .userInitiated) { () -> Data? in
            guard let src = PictureSource.load(url, maxPixel: nil),
                  let img = PictureRenderer.render(source: src.image, trueSize: src.trueSize, style: style, backdropImage: backdrop) else { return nil }
            return PictureRenderer.png(img)
        }.value
    }

    /// **Save**: puts the styled picture in the note. Nothing is written to Downloads. The saved picture is not changed. True when the item
    /// now shows the styled picture. The editor is left by the caller on true.
    @discardableResult
    public func saveToNote() async -> Bool {
        guard canSave else { return false }
        phase = .saving
        guard let png = await renderFull(), putInNote(itemID, png) else { failedInNote = true; phase = .failed; return false }
        hasEdit = true
        phase = .idle
        return true
    }

    /// **Use original picture**: the note shows the picture as it was saved again, and the styled file goes to the Trash.
    @discardableResult
    public func useOriginal() -> Bool {
        guard hasEdit, putInNote(itemID, nil) else { return false }
        hasEdit = false
        return true
    }

    /// **Save to Downloads**: writes the picture, at full size, to Downloads as a new file. Never overwrites: a taken name gets a number.
    /// The item and its picture are left alone. True when the file is written.
    @discardableResult
    public func save() async -> Bool {
        guard canSave else { return false }
        phase = .saving
        let folder = downloads, id = itemID
        let png = await renderFull()
        let name: String? = await Task.detached(priority: .userInitiated) { () -> String? in
            guard let data = png else { return nil }
            let fm = FileManager.default
            let file = PictureExport.fileName(for: id) { fm.fileExists(atPath: folder.appendingPathComponent($0).path) }
            do { try data.write(to: folder.appendingPathComponent(file), options: .withoutOverwriting); return file } catch { return nil }
        }.value
        if let name { phase = .saved(name); settle(after: 2); return true }
        failedInNote = false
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
