import AppKit
import AnnoteCore

/// The general pasteboard. Read only when the model asks, which is only in response to the hotkey or explicit paste. There is no change observer and no polling.
@MainActor public final class PasteboardClipboard: Clipboard {
    private let pasteboard: NSPasteboard
    public init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }
    public func readString() -> String? { pasteboard.string(forType: .string) }
    public func readImage() -> Data? {
        if let d = pasteboard.data(forType: .png), let png = ImageImport.png(from: d) { return png }
        if let d = pasteboard.data(forType: .tiff), let png = ImageImport.png(from: d) { return png }
        if let d = pasteboard.data(forType: NSPasteboard.PasteboardType("public.jpeg")), let png = ImageImport.png(from: d) { return png }
        if let d = pasteboard.data(forType: NSPasteboard.PasteboardType("public.heic")), let png = ImageImport.png(from: d) { return png }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            for u in urls {
                if let png = ImageImport.png(from: u) { return png }
            }
        }
        if let images = pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
           let img = images.first, let tiff = img.tiffRepresentation, let png = ImageImport.png(from: tiff) {
            return png
        }
        if let img = NSImage(pasteboard: pasteboard), let tiff = img.tiffRepresentation, let png = ImageImport.png(from: tiff) {
            return png
        }
        return nil
    }
    public func write(_ s: String) { pasteboard.clearContents(); pasteboard.setString(s, forType: .string) }
    /// One item holding the PNG bytes and the text, VERIFIED on this Mac (macOS 27.2) by reading back in the same process (PRD 5.17).
    /// The PNG is written as data, not as an NSImage, because an NSImage is written as TIFF only. UNVERIFIED: what a receiving app does.
    public func write(png: Data, text: String?) {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let text { item.setString(text, forType: .string) }
        pasteboard.writeObjects([item])
    }
}
