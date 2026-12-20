import CAnnoteCore
import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics

/// The pictures a person added as picture editor backgrounds (PRD 5.24). Plain files, like everything else here.
///
/// They live in `Custom backgrounds/` inside the save folder, next to the projects, so they travel with the log, follow a changed save
/// folder, and are in no project. The vault does not read the folder as a project: a project is a folder with a `project.json`, and this has
/// none. The name has a space in it on purpose. A project's folder is made by `Vault.folderName`, which only ever gives letters, digits and
/// dashes, so no project can have this name, even on a disk that ignores case.
///
/// A file is named `bg-<8 hex>.png` and nothing else is ever read or written. The name is the only thing stored in a saved look
/// (`PictureBackground.image`), so a hand edited default can never point outside this folder. Every added picture is converted to PNG on
/// the way in, as for an Image item, and a very large one is brought down to `maxSide` so a background never costs more than a screenshot does.
///
/// The rules and the file work are in the Rust core (`annote_core::background_library`). Moving a file to the Trash stays a callback, and a
/// HEIC picture is read with ImageIO (the core has no HEIC decoder), so those are the Mac-only parts.
public struct BackgroundLibrary: Sendable {
    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    /// Inside the save folder. The folder is made on the first add and not before.
    public static let folderName = "Custom backgrounds"
    public static func folder(in root: URL) -> URL { root.appendingPathComponent(folderName, isDirectory: true) }

    /// A picture used as a backdrop is never drawn wider than this, so a 12000 pixel photo does not make a 12000 pixel bitmap per render.
    public static let maxSide = 3000
    /// The tile in the grid. A page full of added pictures never decodes more than this each.
    public static let tilePixels = 240

    /// The only shape of name this library makes or reads: `bg-` and eight lower case hex digits, then `.png`.
    public static func isValid(_ name: String) -> Bool {
        annote_background_is_valid(name)
    }

    /// The file for a name, or nil when the name is not one of ours (it could be a path), or the file is gone.
    public func url(for name: String) -> URL? {
        RustBridge.takeString(annote_background_path_for(folder.path, name)).map { URL(fileURLWithPath: $0) }
    }

    /// Every added picture, oldest first, so a new one lands at the end of the row and nothing already there moves.
    public func names() -> [String] {
        RustBridge.takeStringOrEmpty(annote_background_names(folder.path)).split(separator: "\n").map(String.init)
    }

    public enum AddError: Error, Equatable { case notAnImage, cannotWrite }

    /// Reads `url` as an image (judged by its content, like every other image Annote takes in), shrinks it to `maxSide` if it is larger,
    /// and writes it as a new file. The original is never moved or changed. The new name is returned.
    /// The same picture added twice is one file: it is found by its bytes, so the grid never fills with copies.
    @discardableResult
    public func add(from url: URL) throws -> String {
        guard let png = Self.normalised(url) else { throw AddError.notAnImage }
        return try add(png: png)
    }

    @discardableResult
    public func add(png: Data) throws -> String {
        var out = AnnoteStr(ptr: nil)
        let code = png.withUnsafeBytes { raw in
            annote_background_add_png(folder.path, raw.baseAddress?.assumingMemoryBound(to: UInt8.self), raw.count, &out)
        }
        switch code {
        case 0:
            guard let name = RustBridge.takeString(out) else { throw AddError.cannotWrite }
            return name
        case 1: throw AddError.notAnImage
        default: throw AddError.cannotWrite
        }
    }

    /// Deletes one added picture. It goes to `trash` (the macOS Trash in the app), so a mistake can be undone from Finder. False when the
    /// name is not one of ours or the file is not there. Nothing outside this folder is ever touched.
    @discardableResult
    public func remove(_ name: String, trash: (URL) throws -> Void) -> Bool {
        withoutActuallyEscaping(trash) { escaping in
            let box = TrashBox(escaping)
            return withExtendedLifetime(box) {
                annote_background_remove(folder.path, name, { ctx, path in
                    guard let ctx, let path else { return false }
                    let box = Unmanaged<TrashBox>.fromOpaque(ctx).takeUnretainedValue()
                    do { try box.trash(URL(fileURLWithPath: String(cString: path))); return true } catch { return false }
                }, Unmanaged.passUnretained(box).toOpaque())
            }
        }
    }

    private final class TrashBox {
        let trash: (URL) throws -> Void
        init(_ trash: @escaping (URL) throws -> Void) { self.trash = trash }
    }

    /// PNG bytes for a picture file: read as a whole image (frame 0, upright), brought down to `maxSide` on its long side, never enlarged.
    /// Judged by content, not by file extension. nil for anything that is not a whole image.
    public static func normalised(_ url: URL) -> Data? {
        guard url.isFileURL else { return nil }
        let out = RustBridge.takeData(annote_background_normalised(url.path))
        if !out.isEmpty { return out }
        // The core has no HEIC decoder. ImageImport converts it, and ImageIO brings it down to `maxSide` in one decode.
        guard let png = ImageImport.png(from: url),
              let src = CGImageSourceCreateWithData(png as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let size = pixelSize(src) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceShouldCacheImmediately: true,
                                     kCGImageSourceThumbnailMaxPixelSize: min(max(Int(size.width), Int(size.height)), maxSide)]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    private static func pixelSize(_ src: CGImageSource) -> CGSize? {
        guard let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue, let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              w > 0, h > 0 else { return nil }
        return CGSize(width: w, height: h)
    }
}
