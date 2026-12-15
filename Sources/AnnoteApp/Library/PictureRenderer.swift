import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import AnnoteCore

/// Draws a picture on its backdrop (PRD 5.24). One drawing path for the live preview and the saved file: the preview is the same draw at a
/// smaller `scale`, so what is on screen is what lands in Downloads. Core Graphics only, no views, so a check can read the pixels back.
///
/// Coordinates are the layout's: pixels of the saved file, origin at the top left. The context is flipped once, here, and the picture is
/// flipped back for its own draw (Core Graphics draws an image upside down in a flipped context).
/// ASSUMED, and checked by reading pixels back: the shadow offset is in the bitmap's own space (y up), so a positive distance goes down.
enum PictureRenderer {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func cg(_ c: RGB, _ a: Double = 1) -> CGColor { CGColor(colorSpace: colorSpace, components: [c.r, c.g, c.b, a])! }

    /// `source` may be smaller than `trueSize` (a preview decodes a smaller copy). `trueSize` is what the layout and the saved file go by.
    /// `scale` is 1 for the saved file and less for a preview. nil when the bitmap cannot be made.
    static func render(source: CGImage, trueSize: CGSize, style: PictureStyle, scale: CGFloat = 1, backdropImage: CGImage? = nil) -> CGImage? {
        let layout = style.layout(for: trueSize)
        let k = max(0.01, scale)
        let w = max(1, Int((layout.canvas.width * k).rounded())), h = max(1, Int((layout.canvas.height * k).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        // Top left origin, in the layout's pixels. `k` makes it the preview's size.
        ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: k, y: -k)
        let canvas = CGRect(origin: .zero, size: layout.canvas)
        let backdrop = style.background.backdrop
        // A picture added as a background, when there is one to draw. Without it (the file is gone) the plain ground stands in.
        if case .image = style.background, let bg = backdropImage { drawCover(bg, in: canvas, ctx) } else { drawBackdrop(backdrop, in: canvas, ctx) }
        // Grain goes on the backdrop only, before the shadow and the picture are drawn, so the screenshot itself is never touched.
        if backdrop.grain > 0, !isPicture(style.background) { addGrain(backdrop.grain, to: ctx) }
        drawShadows(layout, scale: k, tint: backdrop.shadow, ctx)
        let path = CGPath(roundedRect: layout.picture, cornerWidth: layout.radius, cornerHeight: layout.radius, transform: nil)
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.translateBy(x: layout.picture.minX, y: layout.picture.maxY); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: layout.picture.width, height: layout.picture.height))
        ctx.restoreGState()
        // A hairline so a pale picture on a pale backdrop still has an edge.
        let light = isPicture(style.background) ? backdropImage.map(Self.isLightPicture) ?? true : backdrop.isLight
        ctx.setStrokeColor(light ? CGColor(gray: 0, alpha: 0.10) : CGColor(gray: 1, alpha: 0.16))
        ctx.setLineWidth(max(1, max(layout.canvas.width, layout.canvas.height) / 1500))
        ctx.addPath(path); ctx.strokePath()
        return ctx.makeImage()
    }

    private static func drawBackdrop(_ b: Backdrop, in r: CGRect, _ ctx: CGContext) {
        ctx.saveGState(); ctx.clip(to: r)
        let stops = b.stops.isEmpty ? [Backdrop.Stop(RGB(1, 1, 1), at: 0), Backdrop.Stop(RGB(1, 1, 1), at: 1)] : b.stops
        let colors = stops.map { cg($0.color) } as CFArray
        let at = stops.map { CGFloat($0.at) }
        if let g = CGGradient(colorsSpace: colorSpace, colors: colors, locations: at) {
            ctx.drawLinearGradient(g, start: CGPoint(x: r.minX + b.from.x * r.width, y: r.minY + b.from.y * r.height),
                                   end: CGPoint(x: r.minX + b.to.x * r.width, y: r.minY + b.to.y * r.height),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        let long = max(r.width, r.height)
        for glow in b.glows {
            guard let g = CGGradient(colorsSpace: colorSpace, colors: [cg(glow.color, glow.alpha), cg(glow.color, 0)] as CFArray, locations: [0, 1]) else { continue }
            let c = CGPoint(x: r.minX + glow.x * r.width, y: r.minY + glow.y * r.height)
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: glow.radius * long, options: [])
        }
        ctx.restoreGState()
    }

    /// Two shadows, a wide soft one and a tight one under it. The shape is drawn far off the canvas and its shadow is moved back with the
    /// offset, so only the shadow lands on the canvas. A picture with see-through pixels never shows a dark fill through itself.
    private static func drawShadows(_ l: PictureLayout, scale k: CGFloat, tint: RGB, _ ctx: CGContext) {
        guard l.shadowAlpha > 0.001 else { return }
        let far = max(l.canvas.width, l.canvas.height) * 4
        let path = CGPath(roundedRect: l.picture.offsetBy(dx: far, dy: 0), cornerWidth: l.radius, cornerHeight: l.radius, transform: nil)
        // Base space is the bitmap's, in pixels: the distances are scaled by `k` by hand, and "down" is negative.
        func layer(blur: CGFloat, offset: CGFloat, alpha: CGFloat) {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: -far * k, height: -offset * k), blur: blur * k, color: cg(tint, alpha))
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.addPath(path); ctx.fillPath()
            ctx.restoreGState()
        }
        layer(blur: l.shadowBlur, offset: l.shadowOffset, alpha: l.shadowAlpha)
        layer(blur: l.shadowBlur / 4, offset: l.shadowOffset / 4, alpha: l.shadowAlpha * 0.7)
    }

    private static func isPicture(_ b: PictureBackground) -> Bool { if case .image = b { return true }; return false }

    /// An added picture, scaled to cover the canvas and centred, as `background-size: cover` does. Never stretched, never left with an edge.
    private static func drawCover(_ img: CGImage, in r: CGRect, _ ctx: CGContext) {
        let iw = CGFloat(img.width), ih = CGFloat(img.height)
        guard iw > 0, ih > 0 else { return }
        let k = max(r.width / iw, r.height / ih)
        let w = iw * k, h = ih * k
        ctx.saveGState(); ctx.clip(to: r)
        ctx.interpolationQuality = .high
        // The context is flipped (top left origin), and Core Graphics draws an image upside down in a flipped context, so flip it back.
        ctx.translateBy(x: r.midX - w / 2, y: r.midY + h / 2); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
    }

    /// Mean lightness of a picture, from a 16 pixel version of it. Picks the hairline's colour, so it need not be exact.
    static func isLightPicture(_ img: CGImage) -> Bool {
        guard let c = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let d = { c.interpolationQuality = .medium; c.draw(img, in: CGRect(x: 0, y: 0, width: 16, height: 16)); return c.data?.assumingMemoryBound(to: UInt8.self) }()
        else { return true }
        var sum = 0.0
        for i in 0..<256 { sum += (0.2126 * Double(d[i * 4]) + 0.7152 * Double(d[i * 4 + 1]) + 0.0722 * Double(d[i * 4 + 2])) / 255 }
        return sum / 256 > 0.6
    }

    /// Grey grain, added in place to a bitmap that holds only the backdrop. `strength` is 0 to 1, and 1 is a standard deviation of
    /// `grainLevels` steps out of 255. It is added to the pixels (the same step on red, green and blue), not drawn as a layer: a layer of
    /// mid grey would darken a light backdrop and lift a dark one, and the backdrops are tuned in lightness. This one has a mean of zero,
    /// so it changes how a surface feels and not what colour it is. It breaks up the faint steps a smooth gradient has in 8 bits.
    ///
    /// The noise is a hash of the pixel's own position, so there is no tile to repeat, the same backdrop always gets the same grain, and a
    /// preview and the saved file have the same amount of it per pixel (the specks themselves differ, as the bitmaps are different sizes).
    /// Only fully opaque pixels are touched: an edge pixel with a partial coverage would otherwise go out of range for premultiplied colour.
    static let grainLevels = 6.0
    static func addGrain(_ strength: Double, to ctx: CGContext) {
        guard strength > 0, let base = ctx.data else { return }
        let w = ctx.width, h = ctx.height, bpr = ctx.bytesPerRow
        let p = base.assumingMemoryBound(to: UInt8.self)
        // Two uniform draws summed make a triangular spread with a standard deviation of 0.408, so this scales it to the strength asked for.
        // The sum of the two 16 bit draws is 0...131070, and the step is (sum - 65535) * k / 65535 rounded. `table` holds that step for every
        // sum, so the loop does one lookup per pixel and no floating point. Same numbers as computing it per pixel, built once per call.
        let k = min(max(strength, 0), 1) * grainLevels / 0.408
        let table = (0..<131071).map { Int8(clamping: Int(((Double($0) - 65535) / 65535 * k).rounded())) }
        table.withUnsafeBufferPointer { t in
            for y in 0..<h {
                let row = p + y * bpr
                let yh = UInt32(truncatingIfNeeded: y) &* 0x85EBCA77
                for x in 0..<w {
                    let px = row + x * 4
                    guard px[3] == 255 else { continue }
                    var z = UInt32(truncatingIfNeeded: x) &* 0x9E3779B1 ^ yh
                    z ^= z >> 15; z = z &* 0x2C1B3C6D; z ^= z >> 12; z = z &* 0x297A2D39; z ^= z >> 15
                    let d = Int(t[Int(z & 0xFFFF) + Int(z >> 16)])
                    if d == 0 { continue }
                    px[0] = UInt8(truncatingIfNeeded: min(max(Int(px[0]) + d, 0), 255))
                    px[1] = UInt8(truncatingIfNeeded: min(max(Int(px[1]) + d, 0), 255))
                    px[2] = UInt8(truncatingIfNeeded: min(max(Int(px[2]) + d, 0), 255))
                }
            }
        }
    }

    /// A swatch for the backdrop grid: the same gradient and glows the saved file gets, so a tile never promises a look the picture will not have.
    static func swatch(_ b: Backdrop, width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)
        drawBackdrop(b, in: CGRect(x: 0, y: 0, width: width, height: height), ctx)
        if b.grain > 0 { addGrain(b.grain, to: ctx) }
        return ctx.makeImage()
    }

    /// A swatch for an added picture: the picture, covering the tile.
    static func swatch(picture: CGImage, width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)
        drawCover(picture, in: CGRect(x: 0, y: 0, width: width, height: height), ctx)
        return ctx.makeImage()
    }

    /// PNG bytes for a rendered picture.
    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}

/// A picture read for the editor. `trueSize` is the file's own pixel size. `image` may be a smaller copy for the preview.
struct PictureSource {
    var image: CGImage
    var trueSize: CGSize

    static func pixelSize(of url: URL) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue, let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              w > 0, h > 0 else { return nil }
        return CGSize(width: w, height: h)
    }

    /// `maxPixel` nil reads the whole picture (the saved file). A number reads a copy that size, for the preview.
    static func load(_ url: URL, maxPixel: Int?) -> PictureSource? {
        guard let size = pixelSize(of: url) else { return nil }
        if let maxPixel, max(size.width, size.height) > CGFloat(maxPixel), let img = LibraryThumbnailCache.decode(url, maxPixel: maxPixel) {
            return PictureSource(image: img, trueSize: size)
        }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return PictureSource(image: img, trueSize: size)
    }
}
