import CAnnoteCore
import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics

/// Turns a file the user chose or dropped into PNG bytes for an Image item (PRD 5.14). Pure: no AppKit, never writes to the source file.
/// Judged by content and never by file extension, so a PNG named .jpg is accepted and a text file named .png is refused.
///
/// PNG, JPEG, TIFF, GIF and BMP are decoded by the Rust core (`annote_core::image_import`). It has no HEIC decoder, so a HEIC or HEIF
/// picture is converted here with ImageIO, which is the one Mac-only part.
public enum ImageImport {
    /// PNG bytes for a file ImageIO can read as a whole image, or nil. Never writes to or moves `url`.
    public static func png(from url: URL) -> Data? {
        guard url.isFileURL else { return nil }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue,
           let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
           needsImageIO(src) {
            return pngFromImageIO(src)
        }
        let out = RustBridge.takeData(annote_image_png_from_file(url.path))
        return out.isEmpty ? nil : out
    }

    /// PNG bytes for image data ImageIO can read as a whole image, or nil.
    public static func png(from data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        if let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
           needsImageIO(src) {
            return pngFromImageIO(src)
        }
        let out = data.withUnsafeBytes { raw in
            RustBridge.takeData(annote_image_png_from_bytes(raw.baseAddress?.assumingMemoryBound(to: UInt8.self), raw.count))
        }
        return out.isEmpty ? nil : out
    }

    private static func needsImageIO(_ src: CGImageSource) -> Bool {
        guard CGImageSourceGetCount(src) > 0, let type = CGImageSourceGetType(src) as String? else { return false }
        if type == UTType.heic.identifier || type == UTType.heif.identifier { return true }
        if type != UTType.png.identifier,
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let profile = props[kCGImagePropertyProfileName] as? String,
           profile.contains("P3") {
            return true
        }
        return false
    }

    /// Frame 0 only, decoded whole so a damaged file fails here, upright (orientation applied), written as PNG. Size, colour space and
    /// transparency are kept.
    private static func pngFromImageIO(_ src: CGImageSource) -> Data? {
        guard let cg = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCache: false] as CFDictionary), cg.width > 0, cg.height > 0
        else { return nil }
        _ = cg.dataProvider?.data
        guard CGImageSourceGetStatusAtIndex(src, 0) == .statusComplete else { return nil }
        let upright = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                   kCGImageSourceThumbnailMaxPixelSize: max(cg.width, cg.height)] as CFDictionary) ?? cg
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, upright, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}

extension ImageImport {
    /// The file name without its extension, for the item's title. "Mock up v2.final.jpg" is "Mock up v2.final". An empty result is "Image".
    /// A name that is only a dot and an extension (".png") has no name, so it is "Image" too. Foundation reads it as a hidden file called ".png".
    public static func title(forFileName name: String) -> String {
        RustBridge.takeStringOrEmpty(annote_image_title_for_file_name(name))
    }
}
