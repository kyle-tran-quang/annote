import SwiftUI
import AppKit
import AnnoteCore

/// Pinch to zoom the picture on the item page, and two fingers to move between items (owner, 2026-12-18). The geometry and the counting are
/// `PictureZoom` and `SwipeTracker` in AnnoteCore. This is what holds them for the page: one model for as long as the page is up, so the
/// swipe that opened an item is remembered while the fingers are still down and while its momentum runs out. A new item starts whole
/// (`itemChanged`).
///
/// Two fingers do one thing at a time. Whole picture: a sideways swipe opens the next item (left) or the previous one (right), the same two
/// steps as the Right and Left arrows. Zoomed in: two fingers move the picture and never change item, so a pan that reaches an edge does not
/// turn the page by accident. Pinch back out, or double tap with two fingers, to get the swipe back.
///
/// UNVERIFIED: the feel. Nothing here has been driven by a trackpad: a shell cannot make a pinch or a two-finger scroll for a window. The
/// checks drive this model with the numbers those events carry (`PictureZoomChecks`). ASSUMED, by the same limit: that a pinch and a scroll
/// do not arrive together, that `phase` and `momentumPhase` are filled in as documented, and that the finger direction read from
/// `isDirectionInvertedFromDevice` matches what a person expects with natural scrolling off.
@MainActor final class PictureZoomModel: ObservableObject {
    @Published private(set) var zoom = PictureZoom()
    /// True once the picture has been pulled in past `sharpFrom`. Then it is decoded at a larger size, and stays so until the item changes,
    /// so a pinch back out does not decode it again.
    @Published private(set) var sharp = false
    /// How far in the picture is before its larger decode is wanted. ASSUMED: the 1800 pixel decode is clean at a little over this.
    static let sharpFrom: CGFloat = 1.5
    static let sharpPixels = 4096
    static let smartScale: CGFloat = 2.5

    /// What a swipe does. The page sets it to "open the neighbour". Never sees a step while the picture is zoomed in.
    var step: (Int) -> Void = { _ in }
    /// Whether there is an item in that direction. With none, the picture gives only a little and springs back, and no step is counted.
    var canStep: (Int) -> Bool = { _ in true }
    /// How far the whole picture is held from rest while two fingers are down (owner, 2026-12-20): it follows the fingers up to the swipe
    /// distance, where the step fires, or a third of that at an end with nowhere to go. It springs back when the fingers lift without a step.
    @Published private(set) var drag: CGFloat = 0
    /// True while `drag` is going back to rest: the page animates that move and nothing else, so following the fingers is never delayed.
    @Published private(set) var settling = false
    /// False under Reduce Motion: the picture then stays put and a swipe only steps.
    var followsFingers = true
    /// Whether each direction has an item, asked once per gesture and not once per event.
    private var reach: [Int: Bool] = [:]
    private func canStepCached(_ s: Int) -> Bool {
        if let r = reach[s] { return r }
        let r = canStep(s); reach[s] = r; return r
    }
    /// True while the row is held by the fingers: it is then moved with no animation of its own.
    var following: Bool { drag != 0 && !settling }
    private var net: CGFloat = 0
    private var held = false
    /// The fingers have lifted: the rest of a flick is momentum, so the row is let go sooner if no more of it arrives.
    private var lifted = false
    /// Pixel sizes of the neighbours' pictures, so drawing them while the row moves does not read a file header per event.
    private var neighbourSizes: [URL: CGSize] = [:]
    func neighbourSize(of url: URL) -> CGSize? {
        if let s = neighbourSizes[url] { return s }
        guard let s = LibraryThumbnailCache.pixelSize(of: url) else { return nil }
        neighbourSizes[url] = s
        return s
    }
    private var lastScroll: TimeInterval = -.infinity
    private var lastWall: TimeInterval = 0
    private var watchdog: Task<Void, Never>?
    private(set) var viewport: CGSize = .zero
    private var tracker = SwipeTracker()
    private var memo: (url: URL, size: CGSize?)?
    private var pinchOn = false
    private var pinchAt: TimeInterval = 0

    // MARK: the picture

    /// The picture's pixel size, read once from its header. nil when it cannot be read: the page then draws it as it always did, with no zoom.
    func pixelSize(of url: URL) -> CGSize? {
        if let memo, memo.url == url { return memo.size }
        let s = LibraryThumbnailCache.pixelSize(of: url)
        memo = (url, s)
        return s
    }
    /// For AnnoteChecks: say what the picture's size is without a file.
    func load(pixels: CGSize?, viewport: CGSize) {
        memo = (URL(fileURLWithPath: "/dev/null"), pixels)
        resized(to: viewport)
    }
    /// Another item is open: it starts whole and at the usual decode. The swipe is NOT forgotten. A swipe that opened this item is still going
    /// if the fingers are down, and a tracker made new here would count the rest of that drag as a second swipe and skip an item.
    func itemChanged(to id: Int) {
        // The remembered picture size stays: it is keyed by the file's URL, so another item's file reads its own, and clearing it here would
        // leave `content` at zero, and a pinch doing nothing, until the next draw.
        forItem = id; zoom = PictureZoom(); sharp = false; pinchOn = false; reach = [:]
        // A pull still in hand when the item changed another way (an arrow key) goes back to rest, animated.
        settleDrag()
    }
    /// The item the zoom belongs to. The stage draws a zoom only for its own item, so the frame between an item changing and `itemChanged`
    /// running does not draw the new picture at the old one's zoom. nil until the first item is seen.
    private(set) var forItem: Int?
    func zoom(for id: Int) -> PictureZoom { forItem == nil || forItem == id ? zoom : PictureZoom() }
    /// The picture fitted whole in the box, which is the size every zoom is a multiple of. Zero while it is not known.
    var content: CGSize {
        guard let s = memo?.size, s.height > 0 else { return .zero }
        return PictureZoom.fitted(aspect: s.width / s.height, in: viewport)
    }
    /// The decode size to ask for: the usual one, and a larger one once zoomed in, never more than the picture has.
    func decodePixels(base: Int) -> Int {
        guard sharp, let s = memo?.size else { return base }
        return max(base, min(Self.sharpPixels, Int(max(s.width, s.height))))
    }
    func resized(to size: CGSize) {
        viewport = size
        zoom = zoom.clamped(content: content, in: size)
    }

    // MARK: a pinch

    /// `magnification` is the event's own (0.1 is ten percent bigger). `about` is measured from the middle of the box. The fingers lifting
    /// settles a zoom that is nearly the whole picture back onto it.
    func pinch(_ magnification: CGFloat, about p: CGPoint, at time: TimeInterval, began: Bool, ended: Bool) {
        if began { pinchOn = true; settling = false; drag = 0 }
        pinchAt = time
        if ended { pinchOn = false }
        guard content.width > 0 else { return }
        zoom = zoom.zoomed(by: 1 + magnification, about: p, content: content, in: viewport)
        if zoom.scale > Self.sharpFrom { sharp = true }
        if ended { zoom = zoom.settled() }
    }
    /// A pinch is "on" from its first event to its last. A last event that never came cannot leave it on: it lapses after a moment.
    func pinching(at time: TimeInterval) -> Bool { pinchOn && time - pinchAt < 0.5 }

    /// The two finger double tap (smart zoom): in to a fixed size at the fingers, or back out to the whole picture.
    func smartZoom(about p: CGPoint) {
        guard content.width > 0 else { return }
        if zoom.isZoomed { zoom = PictureZoom(); return }
        zoom = zoom.zoomed(by: Self.smartScale, about: p, content: content, in: viewport)
        sharp = sharp || zoom.scale > Self.sharpFrom
    }

    // MARK: two fingers

    /// One scroll event. `dx` and `dy` are the event's own, which follow the person's scroll direction setting: zoomed in the picture moves
    /// with them, as any scrolled view does. `fingerDX` is the same sideways move turned into the fingers' own direction, so a swipe means
    /// the same whichever way the setting is. True when the picture took the event, so it is not passed on.
    /// `ended` is the fingers lifting (the event's ended or cancelled phase): a picture that was pulled and did not step springs back.
    @discardableResult
    func scroll(dx: CGFloat, dy: CGFloat, fingerDX: CGFloat, at time: TimeInterval, began: Bool, momentum: Bool, ended: Bool = false) -> Bool {
        guard !pinching(at: time) else { return false }
        if zoom.isZoomed {
            tracker.reset()
            if drag != 0 { settleDrag() }
            zoom = zoom.panned(by: CGSize(width: dx, height: dy), content: content, in: viewport)
            return true
        }
        if began || time - lastScroll > SwipeTracker.pause { net = 0; held = false; lifted = false; reach = [:] }
        lastScroll = time; lastWall = ProcessInfo.processInfo.systemUptime
        if let s = tracker.feed(dx: fingerDX, dy: dy, at: time, began: began, momentum: momentum) {
            held = true
            // The pull is let go in the same turn as the item changes. The row is laid out by item, so the pictures carry on from where the
            // fingers left them to their new places as one motion. With no item that way it only springs back.
            settleDrag()
            if canStepCached(s) { step(s) }
            return true
        }
        // Momentum goes on a gesture that is in hand (`net` is not zero) and never starts one: the tail of an old swipe must not pull the row.
        if followsFingers, tracker.isSideways, !held, fingerDX != 0, !momentum || net != 0 { follow(fingerDX) }
        if ended {
            lifted = true
            // A short pull with no flick behind it is let go at once. A longer one may still be carried over the line by momentum.
            if abs(net) < 25 { settleDrag() }
        }
        return tracker.isSideways
    }

    private func follow(_ fingerDX: CGFloat) {
        net += fingerDX
        let limit = SwipeTracker.distance
        let v = max(-limit, min(limit, net))
        // At the distance where the swipe commits the row is half way across, as with photos on a phone. With no item that way it gives a third.
        let value = (canStepCached(net < 0 ? 1 : -1) ? v : v * 0.3) / limit * max(viewport.width, 1) * 0.5
        if settling { settling = false }
        drag = value
        // A last event that never came (the fingers lifted outside the stage) cannot leave the picture off to one side: it lets go after a pause.
        if watchdog == nil {
            watchdog = Task { @MainActor [weak self] in
                while let self, self.drag != 0 {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    if ProcessInfo.processInfo.systemUptime - self.lastWall > (self.lifted ? 0.15 : 0.6) { self.settleDrag() }
                }
                self?.watchdog = nil
            }
        }
    }
    private func settleDrag() {
        net = 0
        guard drag != 0 else { return }
        settling = true; drag = 0
    }
}

/// The picture on the item page, on a stage: fitted whole, zoomable with a pinch, and the two finger swipe between items. A kind with no
/// picture (a quote, a list of files, a note) is drawn by `plain` and only swipes.
///
/// Motion (owner, 2026-12-20): like paging through photos on a phone. The previous, current and next items sit side by side in one row. Two
/// fingers move the whole row with them, so the next picture is seen coming in under the fingers. When the swipe commits, or an arrow key is
/// pressed, the item changes and every picture goes on to its new place from where it is, in one spring: nothing is cut, nothing fades. A pull
/// that does not commit springs back. Each picture is keyed by its item, so the one that is the neighbour is the same view when it becomes
/// the current one. UNVERIFIED: the feel, as above. Not driven by a trackpad.
struct LibraryPictureStage<Plain: View>: View {
    let state: LibraryState
    let item: Item
    /// The picture to draw and zoom. nil for a kind with no picture, or one whose file is gone.
    let url: URL?
    private let plain: (Item) -> Plain
    @StateObject private var zoomer: PictureZoomModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The space between two pictures in the row.
    private static var gap: CGFloat { 24 }
    private struct Slot: Identifiable { let item: Item; let rel: Int; var id: Int { item.id } }
    private struct Motion: Equatable { var id: Int; var drag: CGFloat }
    /// Following the fingers is never animated, so the row is never behind them. Everything else (a step, an arrow key, a spring back) is.
    private var animation: Animation? {
        reduceMotion || zoomer.following ? nil : .spring(response: 0.4, dampingFraction: 0.88)
    }

    /// The picture file of an item, or nil for a kind with no picture or one whose file is gone.
    private func pictureURL(_ it: Item) -> URL? {
        guard it.image != nil || it.kind == .frame, let u = state.model.vault.shownImageURL(it), FileManager.default.fileExists(atPath: u.path) else { return nil }
        return u
    }
    /// Decodes the pictures a step or two either side of this one at the size the page draws, so the next item is there when it slides in.
    private func prefetch() {
        for n in [-2, -1, 1, 2] {
            guard let id = state.neighbour(of: item.id, n), let next = state.model.items.first(where: { $0.id == id }), let u = pictureURL(next) else { continue }
            Task { _ = await LibraryThumbnailCache.shared.image(u, maxPixel: 1800) }
        }
    }

    /// `zoomer` is for AnnoteChecks, which hands in a model so it can set the zoom and look at what is drawn. The page passes nothing.
    init(state: LibraryState, item: Item, url: URL?, zoomer: PictureZoomModel? = nil, @ViewBuilder plain: @escaping (Item) -> Plain) {
        self.state = state; self.item = item; self.url = url; self.plain = plain
        _zoomer = StateObject(wrappedValue: zoomer ?? PictureZoomModel())
    }

    /// One item's face. The same view for an item whether it is the current one or a neighbour, so it is not rebuilt when it becomes the
    /// current one, and its move to the middle is one animation. Only the current one is zoomed.
    @ViewBuilder private func face(_ it: Item, in box: CGSize) -> some View {
        let current = it.id == item.id
        if let u = current ? url : pictureURL(it) {
            let px = current ? zoomer.pixelSize(of: u) : zoomer.neighbourSize(of: u)
            let fit = px.flatMap { s in s.height > 0 ? PictureZoom.fitted(aspect: s.width / s.height, in: box) : nil }
            let z = current ? zoomer.zoom(for: it.id) : PictureZoom()
            LibraryItemImage(url: u, maxPixel: current ? zoomer.decodePixels(base: 1800) : 1800, contentMode: .fit, backdrop: false)
                .frame(width: fit?.width, height: fit?.height)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                .scaleEffect(z.scale)
                .offset(x: z.offset.x, y: z.offset.y)
        } else {
            plain(it)
        }
    }

    var body: some View {
        GeometryReader { g in
            let strip = state.carousel(for: item)
            let k = strip.firstIndex { $0.id == item.id }
            let slots: [Slot] = k.map { k in
                (-1...1).compactMap { r in strip.indices.contains(k + r) ? Slot(item: r == 0 ? item : strip[k + r], rel: r) : nil }
            } ?? [Slot(item: item, rel: 0)]
            let pitch = g.size.width + Self.gap
            ZStack {
                ForEach(slots) { slot in
                    face(slot.item, in: g.size)
                        .frame(width: g.size.width, height: g.size.height)
                        .offset(x: CGFloat(slot.rel) * pitch + zoomer.drag)
                        .accessibilityHidden(slot.rel != 0)
                        .transition(.identity)
                }
            }
            .animation(animation, value: Motion(id: item.id, drag: zoomer.drag))
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
            // The right-click menu is on the stage and not on the picture, so its "Copied" note stays the same size and in view however far the
            // picture is zoomed. The cost: a right-click on the empty space round the picture opens it too.
            .contentShape(Rectangle())
            .modifier(ItemImageCopyMenu(state: state, item: item))
            .onAppear {
                zoomer.step = { [weak state = state] n in _ = state?.openNeighbour(n) }
                zoomer.canStep = { [weak state = state] n in
                    guard let state, let id = state.selectedID else { return false }
                    return state.neighbour(of: id, n) != nil
                }
                zoomer.followsFingers = !reduceMotion
                zoomer.resized(to: g.size); zoomer.itemChanged(to: item.id); prefetch()
            }
            .onChange(of: g.size) { _, s in zoomer.resized(to: s) }
            .onChange(of: item.id) { _, id in zoomer.itemChanged(to: id); prefetch() }
            .onChange(of: reduceMotion) { _, r in zoomer.followsFingers = !r }
        }
        .background(PictureEvents(model: zoomer))
    }
}

/// Pinch and two-finger scroll over the stage, from a local event monitor, as on the Themes canvas: the view takes no mouse events itself, so
/// the picture's right-click menu and everything else keep their own. Only events whose pointer is inside the stage are looked at, so the
/// strip under it and the note beside it scroll as they always did.
private struct PictureEvents: NSViewRepresentable {
    let model: PictureZoomModel
    func makeNSView(context: Context) -> EventView { let v = EventView(); v.model = model; return v }
    func updateNSView(_ v: EventView, context: Context) { v.model = model }
    static func dismantleNSView(_ v: EventView, coordinator: ()) { v.removeMonitor() }

    final class EventView: NSView {
        var model: PictureZoomModel?
        private var monitor: Any?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); removeMonitor(); if window != nil { install() } }
        deinit { removeMonitor() }
        func removeMonitor() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }

        private func install() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify, .smartMagnify]) { [weak self] e in
                let taken = MainActor.assumeIsolated { self?.handle(e) ?? false }
                return taken ? nil : e
            }
        }
        /// True when the event was on the stage and the picture took it.
        private func handle(_ e: NSEvent) -> Bool {
            guard let model, e.window === window else { return false }
            let p = convert(e.locationInWindow, from: nil)
            guard bounds.contains(p) else { return false }
            let c = CGPoint(x: p.x - bounds.midX, y: p.y - bounds.midY)
            switch e.type {
            case .magnify:
                model.pinch(e.magnification, about: c, at: e.timestamp, began: e.phase.contains(.began), ended: e.phase.contains(.ended) || e.phase.contains(.cancelled))
                return true
            case .smartMagnify:
                model.smartZoom(about: c); return true
            case .scrollWheel:
                // A wheel is not two fingers: only a trackpad (or a Magic Mouse) pans or swipes.
                guard e.hasPreciseScrollingDeltas else { return false }
                // The deltas follow the scroll direction setting. For a swipe the fingers' own direction is wanted, so turn it back when the setting is off.
                let finger = e.isDirectionInvertedFromDevice ? e.scrollingDeltaX : -e.scrollingDeltaX
                return model.scroll(dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, fingerDX: finger, at: e.timestamp,
                                    began: e.phase.contains(.began) || e.phase.contains(.mayBegin), momentum: !e.momentumPhase.isEmpty,
                                    ended: e.phase.contains(.ended) || e.phase.contains(.cancelled))
            default:
                return false
            }
        }
    }
}
