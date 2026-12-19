import AppKit
import ImageIO

/// Item images, downsampled while they are read. The grid never loads a full size image: ImageIO decodes straight to a thumbnail.
/// `maxPixel` is bucketed by the caller (one value per zoom stop), so cards of one stop share one cache entry.
public final class LibraryThumbnailCache: @unchecked Sendable {
    public static let shared = LibraryThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()
    public init(megabytes: Int = 96) { cache.totalCostLimit = megabytes * 1_000_000 }

    private func key(_ url: URL, _ px: Int) -> NSString { "\(url.path)|\(px)" as NSString }
    public func cached(_ url: URL, maxPixel: Int) -> NSImage? { cache.object(forKey: key(url, maxPixel)) }

    /// Decodes off the main thread. nil when the file is missing or is not an image.
    public func image(_ url: URL, maxPixel: Int) async -> NSImage? {
        if let hit = cached(url, maxPixel: maxPixel) { return hit }
        let cg: CGImage? = await Task.detached(priority: .utility) { Self.decode(url, maxPixel: maxPixel) }.value
        guard let cg else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(img, forKey: key(url, maxPixel), cost: cg.width * cg.height * 4)
        return img
    }

    /// The picture's own size in pixels as it is shown (a turned picture is swapped), read from the file's header without decoding it.
    /// nil when the file is missing or is not an image.
    public static func pixelSize(of url: URL) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        let turned = (5...8).contains((p[kCGImagePropertyOrientation] as? Int) ?? 1)
        return turned ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    static func decode(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,   // never trust an embedded thumbnail: it may be a different size
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }
}
