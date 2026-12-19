import SwiftUI
import AppKit
import AnnoteCore

/// Themes (PRD 5.9): the project's items on a free canvas, grouped by fixed rules (`ThemeGrouper`). Each theme is a title with its items
/// scattered round it. Drag to move, pinch or Command-scroll to zoom, and the zoom pill's four stops zoom in steps. Hover an item and it
/// lifts, and thin lines join it to the few items it shares the most with (`ItemRelations`), in any theme. With the pointer on nothing, or the
/// whole canvas in view, there are no lines, and nothing ever fades. Click an item to open it.
///
/// Worked out again whenever an item is added, changed or deleted (owner, 2026-12-12), needs no local model, and is not edited: a name that
/// is recomputed cannot be kept, so there is no rename here and nothing to drag into another theme.
///
/// UNVERIFIED: the feel. Pinch, two-finger scroll and the drag were not run with a real trackpad: a shell cannot make one. The checks drive
/// the model with synthetic events and the shots tool draws it offscreen.
struct LibraryThemesView: View {
    let state: LibraryState
    @ObservedObject private var canvas: ThemeCanvasModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(state: LibraryState) { self.state = state; _canvas = ObservedObject(wrappedValue: state.canvas) }

    var body: some View {
        let themes = state.themes
        GeometryReader { g in
            ZStack {
                Dots(view: canvas.view).allowsHitTesting(false)
                if themes.isEmpty {
                    Text(Words.Library.noThemes).font(.system(size: 17)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if canvas.placed {
                    surface
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .background(CanvasEvents(model: canvas))
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 4).onChanged { canvas.drag($0.translation) }.onEnded { _ in canvas.endDrag() })
            .clipped()
            .onChange(of: g.size, initial: true) { _, size in canvas.sync(themes: themes, viewport: size, stop: state.themeStop.rawValue - 1) }
            .onChange(of: themes) { _, t in canvas.sync(themes: t, viewport: g.size, stop: state.themeStop.rawValue - 1) }
            .onAppear { canvas.animates = !reduceMotion && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !QuietWindows.on }
        }
    }

    // MARK: the canvas

    private var surface: some View {
        let byID = Dictionary(state.scopeItems.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let layout = canvas.layout, focus = canvas.focus, view = canvas.view
        return ZStack {
            Links(canvas: canvas, items: state.scopeItems)
            ForEach(canvas.shownCards(), id: \.card.id) { s in
                if let item = byID[s.card.id] { card(item, s, focused: focus.isFocused(item: item.id, in: layout)) }
            }
            ForEach(canvas.shownClusters(), id: \.themeID) { c in title(c, scale: view.scale) }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: focus)
    }

    private func card(_ item: Item, _ s: ThemeCanvasModel.Shown, focused: Bool) -> some View {
        let w = s.rect.width
        return ZStack(alignment: .top) {
            Group {
                if w < 44 { tiny(item, width: w) }
                else { LibraryItemCard(item: item, vault: state.model.vault, maxPixel: ThemeCanvasModel.pixelBucket(forWidth: w)).frame(width: w, height: s.rect.height) }
            }
            // Nothing fades while the pointer is on a card (owner, 2026-12-12). The card under it lifts, and its line darkens.
            .shadow(color: .black.opacity(focused ? 0.2 : 0), radius: focused ? 14 : 0, y: focused ? 5 : 0)
            .frame(width: w, height: s.rect.height)
            if w >= 140 {
                Text(item.hasNote ? item.note : LibraryGrouping.title(item)).font(.system(size: min(13, max(10.5, w * 0.05))))
                    .foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                    .frame(width: w, alignment: .topLeading).offset(y: s.rect.height + 6)
            }
        }
        .frame(width: w, height: s.rect.height, alignment: .top)
        .position(x: s.rect.midX, y: s.rect.midY)
        .onHover { over in
            if over { if !canvas.isDragging { canvas.focus = .item(item.id) } }
            else if canvas.focus == .item(item.id) { canvas.focus = .none }
        }
        .onTapGesture { if !canvas.justDragged { state.open(item: item.id) } }
        .modifier(LibraryAskMenu(state: state, id: item.id))
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel("#\(item.id) \(LibraryGrouping.title(item))")
        .accessibilityAction { state.open(item: item.id) }
    }

    /// An item too small to read, drawn light: its picture or a blank card. A real card at 30 points wide is mostly type nobody can see.
    @ViewBuilder private func tiny(_ item: Item, width w: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 2, style: .continuous)
        Group {
            if item.kind == .frame || item.kind == .image { LibraryItemImage(url: state.model.vault.shownImageURL(item), maxPixel: 128) }
            else { Color(nsColor: .controlBackgroundColor) }
        }
        .clipShape(shape).overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }

    private func title(_ c: ThemeCanvasLayout.Cluster, scale: CGFloat) -> some View {
        let count = canvas.layout.cluster(of: c.themeID)?.cards.count ?? 0
        let box = ThemeCanvasModel.titleBox(name: c.title, count: count, scale: scale)
        let at = canvas.view.toScreen(c.hub)
        return VStack(spacing: box.gap) {
            Text(c.title).font(.system(size: box.style.font, weight: .semibold)).multilineTextAlignment(.center).frame(width: box.style.wrap)
            Text(Words.Library.itemCount(count)).font(.system(size: box.style.countFont, design: .monospaced)).foregroundStyle(.secondary)
        }
        .fixedSize()
        .allowsHitTesting(false)
        .position(x: at.x, y: at.y)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(c.title), \(Words.Library.itemCount(count))")
    }
}

// MARK: layers

/// A quiet dot grid that moves with the canvas, as in the reference. Drawn in the world's own steps, so a pan slides it and a zoom spreads it.
/// Far out the dots would crowd, so the step doubles until they do not.
private struct Dots: View {
    let view: CanvasView
    var body: some View {
        Canvas { ctx, size in
            var step: CGFloat = 40
            while step * view.scale < 16 { step *= 2 }
            let s = step * view.scale
            guard s.isFinite, s > 0 else { return }
            var x = view.offset.x.truncatingRemainder(dividingBy: s); if x < 0 { x += s }
            let y0 = { () -> CGFloat in var y = view.offset.y.truncatingRemainder(dividingBy: s); if y < 0 { y += s }; return y }()
            let color = GraphicsContext.Shading.color(.secondary.opacity(0.3))
            while x < size.width {
                var y = y0
                while y < size.height { ctx.fill(Path(ellipseIn: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6)), with: color); y += s }
                x += s
            }
        }
    }
}

/// The lines from the item under the pointer to the items related to it (`ItemRelations`). Drawn from the model's own numbers, behind the
/// cards, so a card hides a line that passes under it. None while the pointer is on nothing, and none with the whole canvas in view.
private struct Links: View {
    @ObservedObject var canvas: ThemeCanvasModel
    let items: [Item]
    var body: some View {
        Canvas { ctx, _ in
            let view = canvas.view
            for l in canvas.links(items: items) {
                var p = Path(); p.move(to: view.toScreen(l.from)); p.addLine(to: view.toScreen(l.to))
                ctx.stroke(p, with: .color(.primary.opacity(0.6)), lineWidth: 1.2)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: pointer events

/// Scroll and pinch over the canvas, from a local event monitor, so they work wherever the pointer is on it and the cards above keep their
/// own hover and click. The view takes no mouse events itself. Two fingers move the canvas, a pinch zooms into the pointer, and Command or
/// Control with a scroll zooms too, for a mouse wheel.
private struct CanvasEvents: NSViewRepresentable {
    let model: ThemeCanvasModel
    func makeNSView(context: Context) -> EventView { let v = EventView(); v.model = model; return v }
    func updateNSView(_ v: EventView, context: Context) { v.model = model }
    static func dismantleNSView(_ v: EventView, coordinator: ()) { v.removeMonitor() }

    final class EventView: NSView {
        var model: ThemeCanvasModel?
        private var monitor: Any?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); removeMonitor(); if window != nil { install() } }
        deinit { removeMonitor() }
        func removeMonitor() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }

        private func install() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] e in
                // The event itself does not cross: only whether the canvas took it.
                let taken = MainActor.assumeIsolated { self?.handle(e) ?? false }
                return taken ? nil : e
            }
        }
        /// True when the event was on the canvas and moved it.
        private func handle(_ e: NSEvent) -> Bool {
            guard let model, e.window === window else { return false }
            let p = convert(e.locationInWindow, from: nil)
            guard bounds.contains(p) else { return false }
            if e.type == .magnify { model.zoom(by: 1 + e.magnification, about: p); return true }
            model.scroll(dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas,
                         zooming: e.modifierFlags.contains(.command) || e.modifierFlags.contains(.control), about: p)
            return true
        }
    }
}
