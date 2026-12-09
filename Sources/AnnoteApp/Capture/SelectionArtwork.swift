import AppKit
import AnnoteCore

/// What the selection overlay draws (PRD 5.3). Plain CoreGraphics so a script can render it into a bitmap and look at it.
/// All rects are in the view's own coordinates: points, origin at the bottom left, like a default NSView.
enum SelectionArtwork {
    /// The hover outline is 2 pt white with a soft dark edge, so it shows on a white page and on a black one.
    static let hoverWidth: CGFloat = 2, hoverRadius: CGFloat = 10
    static let dragWidth: CGFloat = 1.5

    struct Layout: Equatable {
        var hover: CGRect?
        var drag: CGRect?
        var label: CGRect?
        var text: String?
        /// Everything this layout can touch, with room for the soft edge. Used to repaint only what changed.
        var extent: CGRect {
            let u = [hover, drag, label].compactMap { $0 }.reduce(CGRect.null) { $0.union($1) }
            return u.isNull ? .null : u.insetBy(dx: -10, dy: -10)
        }
    }

    static let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    static let labelInset = CGSize(width: 9, height: 4)

    static func layout(hover: CGRect?, drag: CGRect?, text: String?, in bounds: CGRect) -> Layout {
        var l = Layout()
        if let hover, hover.intersects(bounds) { l.hover = hover }
        if let drag, drag.intersects(bounds) {
            l.drag = drag
            if let text {
                l.text = text
                let t = (text as NSString).size(withAttributes: [.font: labelFont])
                let w = ceil(t.width) + labelInset.width * 2, h = ceil(t.height) + labelInset.height * 2
                let gap: CGFloat = 8, edge: CGFloat = 4
                // Below the box, right aligned. Above it when there is no room. Inside it as the last resort.
                var o = CGPoint(x: drag.maxX - w, y: drag.minY - gap - h)
                if o.y < bounds.minY + edge {
                    o.y = drag.maxY + gap
                    if o.y + h > bounds.maxY - edge { o = CGPoint(x: drag.maxX - w - gap, y: drag.minY + gap) }
                }
                o.x = min(max(o.x, bounds.minX + edge), max(bounds.minX + edge, bounds.maxX - w - edge))
                l.label = CGRect(x: o.x, y: o.y, width: w, height: h)
            }
        }
        return l
    }

    /// `reset` is the part of the view to repaint from nothing. It gets a near-clear fill, not a clear one: the window server
    /// lets mouse events fall through pixels that are fully clear, and the overlay has to catch them (see OverlayPanel).
    static func draw(in ctx: CGContext, layout: Layout, reset: CGRect? = nil) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if let reset {
            ctx.setBlendMode(.copy)
            ctx.setFillColor(CGColor(gray: 0, alpha: catchAlpha))
            ctx.fill(reset)
            ctx.setBlendMode(.normal)
        }
        let edge = CGColor(gray: 0, alpha: 0.6)
        if let r = layout.hover {
            // The line sits inside the window's own edge, so it is not cut off when the window fills the screen.
            let path = CGPath(roundedRect: r.insetBy(dx: hoverWidth / 2, dy: hoverWidth / 2), cornerWidth: hoverRadius, cornerHeight: hoverRadius, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 5, color: edge)
            ctx.setStrokeColor(.white); ctx.setLineWidth(hoverWidth)
            ctx.addPath(path); ctx.strokePath()
            ctx.restoreGState()
        }
        if let r = layout.drag {
            ctx.setFillColor(CGColor(gray: 1, alpha: 0.08)); ctx.fill(r)
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 4, color: edge)
            ctx.setStrokeColor(.white); ctx.setLineWidth(dragWidth)
            ctx.stroke(r.insetBy(dx: dragWidth / 2, dy: dragWidth / 2))
            ctx.restoreGState()
        }
        if let r = layout.label, let text = layout.text {
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.78))
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: r.height / 2, cornerHeight: r.height / 2, transform: nil)); ctx.fillPath()
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            (text as NSString).draw(at: CGPoint(x: r.minX + labelInset.width, y: r.minY + labelInset.height),
                                    withAttributes: [.font: labelFont, .foregroundColor: NSColor.white])
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// The fill of the overlay window where nothing is drawn. Not zero, or clicks go through (see OverlayPanel).
    static let catchAlpha: CGFloat = 0.01
}
