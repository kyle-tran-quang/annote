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
    static func render(source: CGImage, trueSize: CGSize, style: PictureStyle, scale: CGFloat = 1) -> CGImage? {
        let layout = style.layout(for: trueSize)
        let k = max(0.01, scale)
        let w = max(1, Int((layout.canvas.width * k).rounded())), h = max(1, Int((layout.canvas.height * k).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        // Top left origin, in the layout's pixels. `k` makes it the preview's size.
        ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: k, y: -k)
        let canvas = CGRect(origin: .zero, size: layout.canvas)
        drawBackdrop(style.background.backdrop, in: canvas, ctx)
        drawShadows(layout, scale: k, ctx)
        let path = CGPath(roundedRect: layout.picture, cornerWidth: layout.radius, cornerHeight: layout.radius, transform: nil)
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.translateBy(x: layout.picture.minX, y: layout.picture.maxY); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: layout.picture.width, height: layout.picture.height))
        ctx.restoreGState()
        // A hairline so a pale picture on a pale backdrop still has an edge.
        let light = style.background.backdrop.isLight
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
    private static func drawShadows(_ l: PictureLayout, scale k: CGFloat, _ ctx: CGContext) {
        guard l.shadowAlpha > 0.001 else { return }
        let far = max(l.canvas.width, l.canvas.height) * 4
        let path = CGPath(roundedRect: l.picture.offsetBy(dx: far, dy: 0), cornerWidth: l.radius, cornerHeight: l.radius, transform: nil)
        // Base space is the bitmap's, in pixels: the distances are scaled by `k` by hand, and "down" is negative.
        func layer(blur: CGFloat, offset: CGFloat, alpha: CGFloat) {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: -far * k, height: -offset * k), blur: blur * k, color: CGColor(gray: 0, alpha: alpha))
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.addPath(path); ctx.fillPath()
            ctx.restoreGState()
        }
        layer(blur: l.shadowBlur, offset: l.shadowOffset, alpha: l.shadowAlpha)
        layer(blur: l.shadowBlur / 4, offset: l.shadowOffset / 4, alpha: l.shadowAlpha * 0.7)
    }

    /// A swatch for the backdrop grid: the same gradient and glows the saved file gets, so a tile never promises a look the picture will not have.
    static func swatch(_ b: Backdrop, width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)
        drawBackdrop(b, in: CGRect(x: 0, y: 0, width: width, height: height), ctx)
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
