import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics

/// Turns a file the user chose or dropped into PNG bytes for an Image item (PRD 5.14). Pure: no AppKit, never writes to the source file.
/// Judged by content and never by file extension, so a PNG named .jpg is accepted and a text file named .png is refused.
public enum ImageImport {
    /// PNG bytes for a file ImageIO can read as a whole image, or nil. Never writes to or moves `url`.
    public static func png(from url: URL) -> Data? {
        guard url.isFileURL else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue,
              let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(src) > 0, let type = CGImageSourceGetType(src) as String?
        else { return nil }
        // Frame 0 only (an animated GIF or a multi-page TIFF saves its first picture). Decode the whole image, so a damaged file fails here.
        guard let cg = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCache: false] as CFDictionary), cg.width > 0, cg.height > 0
        else { return nil }
        _ = cg.dataProvider?.data
        guard CGImageSourceGetStatusAtIndex(src, 0) == .statusComplete else { return nil }       // a cut-off JPEG says "incomplete" here
        if type == UTType.png.identifier {
            // A cut-off PNG still says "complete" and decodes with black rows. A whole one has an IEND chunk, and bytes may follow it.
            guard let bytes = try? Data(contentsOf: url, options: .mappedIfSafe), hasIEND(bytes) else { return nil }
            return bytes
        }
        // Orientation is applied, so the PNG is upright without the tag. Size, colour space and transparency are kept (checked).
        let upright = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                   kCGImageSourceThumbnailMaxPixelSize: max(cg.width, cg.height)] as CFDictionary) ?? cg
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, upright, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// PNG bytes for image data ImageIO can read as a whole image, or nil.
    public static func png(from data: Data) -> Data? {
        guard !data.isEmpty,
              let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(src) > 0, let type = CGImageSourceGetType(src) as String?
        else { return nil }
        guard let cg = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCache: false] as CFDictionary), cg.width > 0, cg.height > 0
        else { return nil }
        _ = cg.dataProvider?.data
        guard CGImageSourceGetStatusAtIndex(src, 0) == .statusComplete else { return nil }
        if type == UTType.png.identifier && hasIEND(data) {
            return data
        }
        let upright = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                   kCGImageSourceThumbnailMaxPixelSize: max(cg.width, cg.height)] as CFDictionary) ?? cg
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, upright, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// Walks the PNG chunks. True when it reaches IEND with every chunk inside the file.
    static func hasIEND(_ d: Data) -> Bool {
        guard d.count >= 20, d.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) else { return false }
        var i = d.startIndex + 8
        while i + 12 <= d.endIndex {
            let len = Int(d[i]) << 24 | Int(d[i + 1]) << 16 | Int(d[i + 2]) << 8 | Int(d[i + 3])
            guard i + 12 + len <= d.endIndex else { return false }
            if d[(i + 4)..<(i + 8)] == Data("IEND".utf8) { return true }
            i += 12 + len
        }
        return false
    }
}

extension ImageImport {
    /// The file name without its extension, for the item's title. "Mock up v2.final.jpg" is "Mock up v2.final". An empty result is "Image".
    /// A name that is only a dot and an extension (".png") has no name, so it is "Image" too. Foundation reads it as a hidden file called ".png".
    public static func title(forFileName name: String) -> String {
        var t = (name as NSString).deletingPathExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("."), !t.dropFirst().contains(".") , UTType(filenameExtension: String(t.dropFirst())) != nil { t = "" }
        return t.isEmpty ? "Image" : t
    }
}
