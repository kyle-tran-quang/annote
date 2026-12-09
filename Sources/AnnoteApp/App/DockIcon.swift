import AppKit
import AnnoteCore

/// The Dock icon (the owner's request). Annote is a menu bar app, so it has no Dock icon by default. While the Library window is open
/// the icon shows, unless "Show in Dock" in Settings is off. Closing the window takes it away again. The island, the menu bar icon and
/// the hotkey do not depend on it.
///
/// ASSUMED, not run here (this shell cannot look at a real Dock): that `setActivationPolicy(.regular)` shows the icon at once on an app
/// that launched as `.accessory` (LSUIElement), that going back to `.accessory` removes it, and that an open window keeps its place when
/// the policy changes. `LibraryWindowController.applyDock` brings the window forward again after a change, in case it does not.
@MainActor public enum DockIcon {
    /// The whole rule. A window is "open" from `show()` until it closes. A minimized one still counts: it sits in the Dock.
    static func policy(windowOpen: Bool, enabled: Bool) -> NSApplication.ActivationPolicy { windowOpen && enabled ? .regular : .accessory }

    /// The app icon, option 6a of designs/app-icon/6a-heavy-right.svg (the owner's pick): a heavy black A with a dot, on a white tile.
    /// Drawn here, in the SVG's own 1024 grid, so the Dock and the .icns that scripts/bundle.sh writes come from one place.
    /// The tile is 824 wide inside the 1024 canvas, the size macOS icons use, with room for the shadow. Its corners are the SVG's curve:
    /// a superellipse, |x|^5 + |y|^5 = 412^5 (fitted to the SVG's outline points, which agree to within 0.1 of a unit).
    nonisolated static func draw(in r: NSRect) {
        let u = r.width / 1024
        // The SVG's y runs down, AppKit's runs up.
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: r.minX + x * u, y: r.minY + (1024 - y) * u) }

        let tile = NSBezierPath()
        let steps = 720, half: CGFloat = 412, n: CGFloat = 5
        for i in 0...steps {
            let t = 2 * CGFloat.pi * CGFloat(i) / CGFloat(steps), c = cos(t), s = sin(t)
            let pt = p(512 + half * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n), 512 + half * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n))
            if i == 0 { tile.move(to: pt) } else { tile.line(to: pt) }
        }
        tile.close()

        NSGraphicsContext.saveGraphicsState()
        let lift = NSShadow()
        lift.shadowColor = NSColor.black.withAlphaComponent(0.18); lift.shadowBlurRadius = 28 * u; lift.shadowOffset = NSSize(width: 0, height: -10 * u)
        lift.set()
        NSColor.white.setFill(); tile.fill()
        NSGraphicsContext.restoreGraphicsState()

        drawA(ink: NSColor(srgbRed: 0x0b / 255, green: 0x0b / 255, blue: 0x0d / 255, alpha: 1), scale: u, at: p)

        // A hairline round the tile, as in the SVG.
        NSColor.black.withAlphaComponent(0.10).setStroke()
        tile.lineWidth = 2 * u; tile.stroke()
    }

    /// Where the A and its dot sit in the SVG's 1024 grid, edges of the round ends included. x runs right and y runs down, as in the SVG.
    nonisolated static let glyphBounds = CGRect(x: 284, y: 304.5, width: 456, height: 416)

    /// The A: two legs and a dot, in the SVG's own numbers. `at` turns an SVG point into a point on the page and `scale` is page units per
    /// SVG unit. Each leg is filled and stroked 44 wide with round joins, which is what rounds its ends. The dock icon and the menu bar
    /// mark both come through here, so the two cannot drift apart.
    nonisolated static func drawA(ink: NSColor, scale u: CGFloat, at p: (CGFloat, CGFloat) -> NSPoint) {
        ink.setFill(); ink.setStroke()
        let up: CGFloat = -13.5            // the SVG moves the whole glyph up by this much
        for leg in [[(474, 340), (486, 340), (318, 712), (306, 712)], [(474, 340), (550, 340), (718, 712), (642, 712)]] as [[(CGFloat, CGFloat)]] {
            let path = NSBezierPath()
            for (i, pt) in leg.enumerated() { if i == 0 { path.move(to: p(pt.0, pt.1 + up)) } else { path.line(to: p(pt.0, pt.1 + up)) } }
            path.close()
            path.lineWidth = 44 * u; path.lineJoinStyle = .round
            path.fill(); path.stroke()
        }
        let dot: CGFloat = 16 + 22             // the SVG's circle has radius 16 and the same 44 stroke, so 22 more
        let c = p(480, 626 + up)
        NSBezierPath(ovalIn: NSRect(x: c.x - dot * u, y: c.y - dot * u, width: 2 * dot * u, height: 2 * dot * u)).fill()
    }

    /// The menu bar mark: the same A and dot, black on clear, centred in a square. It is a template image, so macOS colours it for light,
    /// dark and the bar's own tint. `fill` is how much of the square the glyph's width takes (a menu bar icon leaves a little air).
    static func menuBarImage(size: CGFloat = 18, fill: CGFloat = 0.86) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            let b = glyphBounds, s = r.width * fill / b.width
            drawA(ink: .black, scale: s) { x, y in NSPoint(x: r.midX + (x - b.midX) * s, y: r.midY - (y - b.midY) * s) }
            return true
        }
        img.isTemplate = true
        return img
    }

    static func image(size: CGFloat = 512) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { r in draw(in: r); return true }
    }

    /// The icon as a PNG exactly `size` pixels square (not the screen's scale), or nil if it cannot be drawn.
    nonisolated static func png(size: Int) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        rep.size = NSSize(width: size, height: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    /// For looking at the menu bar mark: it drawn at 18 points (at 8 times), black on a light bar and white on a dark one, as macOS tints a
    /// template image. A picture of the mark, not of the real menu bar, which this shell cannot capture.
    public static func writeMenuBarPreview(to url: URL) throws {
        let scale = 8, side = 18 * scale, pad = 24
        let w = side * 2 + pad * 3, h = side + pad * 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { throw CocoaError(.fileWriteUnknown) }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
        let mark = menuBarImage(size: CGFloat(side))
        for (i, (bar, ink)) in [(NSColor(white: 0.93, alpha: 1), NSColor.black), (NSColor(white: 0.14, alpha: 1), NSColor.white)].enumerated() {
            let cell = NSRect(x: CGFloat(pad + i * (side + pad)), y: CGFloat(pad), width: CGFloat(side), height: CGFloat(side))
            bar.setFill(); NSRect(x: cell.minX - CGFloat(pad) / 2, y: 0, width: cell.width + CGFloat(pad), height: CGFloat(h)).fill()
            // A template image is only a shape. Tinting it is what the menu bar does: keep its alpha, replace its colour.
            let tinted = NSImage(size: mark.size, flipped: false) { r in mark.draw(in: r); ink.set(); r.fill(using: .sourceIn); return true }
            tinted.draw(in: cell)
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url)
    }

    /// The ten files `iconutil -c icns` wants. `scripts/bundle.sh` calls this through `Annote --render-icon <folder>`.
    public static func writeIconset(to dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let sizes: [(String, Int)] = [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                                      ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)]
        for (name, px) in sizes {
            guard let data = png(size: px) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: dir.appendingPathComponent("icon_\(name).png"))
        }
    }
}
