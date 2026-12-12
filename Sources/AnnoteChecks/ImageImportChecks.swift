import AppKit
import ImageIO
import UniformTypeIdentifiers
import AnnoteCore
@testable import AnnoteApp

// Checks for adding images by hand (PRD 5.14). Fixtures are drawn here, with invented content, and written to a temp folder.
// Each refusal is its own check so a failure names the case. The conversion checks compare against ImageIO's own decode of the source.

private let importPNGSignature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

/// A solid image of `w` by `h` pixels with the left half `left` and the right half `right`, so a swapped or flattened result shows.
private func importPixels(_ w: Int, _ h: Int, left: (UInt8, UInt8, UInt8, UInt8), right: (UInt8, UInt8, UInt8, UInt8), colorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!) -> CGImage {
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    for y in 0..<h { for x in 0..<w {
        let c = x < w / 2 ? left : right, i = (y * w + x) * 4
        // premultiplied, as CoreGraphics expects
        let a = Int(c.3)
        bytes[i] = UInt8(Int(c.0) * a / 255); bytes[i + 1] = UInt8(Int(c.1) * a / 255); bytes[i + 2] = UInt8(Int(c.2) * a / 255); bytes[i + 3] = c.3
    } }
    let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return ctx.makeImage()!
}

private func importWrite(_ image: CGImage, as type: UTType, to url: URL, properties: [CFString: Any] = [:]) {
    let d = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, image, properties as CFDictionary)
    CGImageDestinationFinalize(d)
}

/// The pixel at (x, y) as straight RGBA, from an image drawn into a known colour space.
private func importPixel(_ data: Data, x: Int, y: Int) -> (r: Int, g: Int, b: Int, a: Int)? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
    var px = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
    return (Int(px[0]), Int(px[1]), Int(px[2]), Int(px[3]))
}
private func importSize(_ data: Data) -> (w: Int, h: Int)? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
          let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
    return (w, h)
}

@MainActor func imageImportChecks() {
    let fm = FileManager.default
    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-import-\(UUID().uuidString)", isDirectory: true)
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    func file(_ name: String) -> URL { dir.appendingPathComponent(name) }

    let red: (UInt8, UInt8, UInt8, UInt8) = (255, 0, 0, 255), blue: (UInt8, UInt8, UInt8, UInt8) = (0, 0, 255, 255)
    let base = importPixels(40, 20, left: red, right: blue)

    // ---- a PNG comes back as its own bytes ----
    importWrite(base, as: .png, to: file("plain.png"))
    let plainBytes = try! Data(contentsOf: file("plain.png"))
    libCheck("import: a PNG source returns exactly its own bytes", ImageImport.png(from: file("plain.png")) == plainBytes)

    // ---- other formats become PNG of the same size, with the same pixels ----
    importWrite(importPixels(40, 20, left: red, right: blue), as: .jpeg, to: file("shot.jpg"), properties: [kCGImageDestinationLossyCompressionQuality: 1.0])
    importWrite(base, as: .tiff, to: file("shot.tiff"))
    importWrite(base, as: .bmp, to: file("shot.bmp"))
    importWrite(base, as: .gif, to: file("shot.gif"))
    for (name, exact) in [("shot.jpg", false), ("shot.tiff", true), ("shot.bmp", true), ("shot.gif", false)] {
        let out = ImageImport.png(from: file(name))
        libCheck("import: \(name) comes out as a PNG", out.map { $0.prefix(8) == importPNGSignature } ?? false)
        libCheck("import: \(name) keeps its size", out.flatMap(importSize).map { $0.w == 40 && $0.h == 20 } ?? false)
        if let out, let l = importPixel(out, x: 5, y: 10), let r = importPixel(out, x: 35, y: 10) {
            let tol = exact ? 3 : 40          // JPEG and GIF are lossy or palette based
            libCheck("import: \(name) keeps its colours, red on the left and blue on the right", l.r > 255 - tol && l.b < tol && r.b > 255 - tol && r.r < tol, "\(l) \(r)")
        } else { libCheck("import: \(name) can be read back", false) }
    }
    if let heic = CGImageDestinationCreateWithURL(file("shot.heic") as CFURL, UTType.heic.identifier as CFString, 1, nil) {
        CGImageDestinationAddImage(heic, base, nil)
        if CGImageDestinationFinalize(heic) {
            let out = ImageImport.png(from: file("shot.heic"))
            libCheck("import: shot.heic comes out as a PNG of the same size", out.map { $0.prefix(8) == importPNGSignature } ?? false && out.flatMap(importSize).map { $0.w == 40 && $0.h == 20 } ?? false)
        } else { print("      import: this Mac could not write a HEIC fixture, so HEIC was NOT checked") }
    }

    // ---- transparency is kept, not flattened onto a colour ----
    importWrite(importPixels(40, 20, left: (255, 0, 0, 128), right: (0, 0, 0, 0)), as: .tiff, to: file("alpha.tiff"))
    if let out = ImageImport.png(from: file("alpha.tiff")), let l = importPixel(out, x: 5, y: 10), let r = importPixel(out, x: 35, y: 10) {
        libCheck("import: a half transparent left side stays between clear and solid, and the clear right side stays clear", l.a > 0 && l.a < 255 && r.a == 0, "\(l) \(r)")
    } else { libCheck("import: the alpha fixture converts", false) }

    // ---- a wide gamut colour space is kept ----
    if let p3 = CGColorSpace(name: CGColorSpace.displayP3) {
        importWrite(importPixels(40, 20, left: red, right: blue, colorSpace: p3), as: .tiff, to: file("p3.tiff"))
        if let out = ImageImport.png(from: file("p3.tiff")), let src = CGImageSourceCreateWithData(out as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            libCheck("import: a Display P3 picture keeps a P3 colour space", (img.colorSpace?.name as String?)?.contains("P3") ?? false, "\(String(describing: img.colorSpace?.name))")
        } else { libCheck("import: the P3 fixture converts", false) }
    }

    // ---- orientation is applied: tag 6 turns a 40 x 20 picture into 20 x 40 ----
    importWrite(importPixels(40, 20, left: red, right: blue), as: .jpeg, to: file("turned.jpg"), properties: [kCGImagePropertyOrientation: 6, kCGImageDestinationLossyCompressionQuality: 1.0])
    if let out = ImageImport.png(from: file("turned.jpg")), let sz = importSize(out) {
        libCheck("import: a JPEG tagged orientation 6 comes out upright, 20 x 40", sz.w == 20 && sz.h == 40, "\(sz)")
    } else { libCheck("import: the turned JPEG converts", false) }

    // ---- an animated GIF gives its first picture ----
    do {
        let d = CGImageDestinationCreateWithURL(file("anim.gif") as CFURL, UTType.gif.identifier as CFString, 3, nil)!
        for c in [red, (0, 255, 0, 255), blue] as [(UInt8, UInt8, UInt8, UInt8)] { CGImageDestinationAddImage(d, importPixels(20, 20, left: c, right: c), nil) }
        CGImageDestinationFinalize(d)
        if let out = ImageImport.png(from: file("anim.gif")), let p = importPixel(out, x: 10, y: 10) {
            libCheck("import: an animated GIF gives its first picture, which is red and not the last one", p.r > 200 && p.b < 60, "\(p)")
        } else { libCheck("import: the animated GIF converts", false) }
    }

    // ---- what is refused. One check each, so a failure names the case ----
    try! "this is not a picture".write(to: file("text.png"), atomically: true, encoding: .utf8)
    libCheck("import refuses: a text file named .png", ImageImport.png(from: file("text.png")) == nil)
    fm.createFile(atPath: file("empty.png").path, contents: Data())
    libCheck("import refuses: an empty file", ImageImport.png(from: file("empty.png")) == nil)
    try! "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"/>".write(to: file("vector.svg"), atomically: true, encoding: .utf8)
    libCheck("import refuses: an SVG", ImageImport.png(from: file("vector.svg")) == nil)
    try! "%PDF-1.4\n%%EOF\n".write(to: file("doc.pdf"), atomically: true, encoding: .utf8)
    libCheck("import refuses: a PDF", ImageImport.png(from: file("doc.pdf")) == nil)
    libCheck("import refuses: a path that does not exist", ImageImport.png(from: file("not-there.png")) == nil)
    try? fm.createDirectory(at: file("a-folder.png"), withIntermediateDirectories: true)
    libCheck("import refuses: a folder, even one named .png", ImageImport.png(from: file("a-folder.png")) == nil)
    libCheck("import refuses: a web address", ImageImport.png(from: URL(string: "https://example.com/a.png")!) == nil)
    // A cut-off file. A PNG without its end, and a JPEG without its end, must not become an item with black rows.
    let cutPNG = plainBytes.prefix(plainBytes.count - 20)
    try! cutPNG.write(to: file("cut.png"))
    libCheck("import refuses: a PNG that stops before its end", ImageImport.png(from: file("cut.png")) == nil)
    let jpegBytes = try! Data(contentsOf: file("shot.jpg"))
    try! jpegBytes.prefix(jpegBytes.count / 2).write(to: file("cut.jpg"))
    libCheck("import refuses: a JPEG that stops half way", ImageImport.png(from: file("cut.jpg")) == nil)
    // A PNG whose header claims 60000 x 60000. Decoding it would ask for about 14 GB.
    var huge = plainBytes
    let wBytes: [UInt8] = [0, 0, 0xEA, 0x60]
    huge.replaceSubrange(16..<20, with: wBytes); huge.replaceSubrange(20..<24, with: wBytes)
    try! huge.write(to: file("huge.png"))
    libCheck("import refuses: a PNG header that claims 60000 x 60000 pixels, without trying to decode it", ImageImport.png(from: file("huge.png")) == nil)

    // ---- judged by content, not by name ----
    try! plainBytes.write(to: file("really-a-png.jpg"))
    libCheck("import accepts: a PNG named .jpg", ImageImport.png(from: file("really-a-png.jpg")) == plainBytes)
    var trailing = plainBytes; trailing.append(Data(repeating: 0, count: 5000))
    try! trailing.write(to: file("trailing.png"))
    libCheck("import accepts: a whole PNG with 5000 bytes after its end", ImageImport.png(from: file("trailing.png")) != nil)

    // ---- the source is never touched ----
    let before = try! fm.attributesOfItem(atPath: file("shot.tiff").path)
    let bytesBefore = try! Data(contentsOf: file("shot.tiff"))
    _ = ImageImport.png(from: file("shot.tiff"))
    let after = try! fm.attributesOfItem(atPath: file("shot.tiff").path)
    libCheck("import: the source keeps its bytes, its date and its place", (try! Data(contentsOf: file("shot.tiff"))) == bytesBefore && (before[.modificationDate] as? Date) == (after[.modificationDate] as? Date))
    try? fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file("shot.bmp").path)
    libCheck("import: a read-only source still converts", ImageImport.png(from: file("shot.bmp")) != nil)

    // ---- private data is dropped when a file is re-encoded ----
    importWrite(base, as: .jpeg, to: file("geo.jpg"), properties: [
        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 51.5, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 0.1, kCGImagePropertyGPSLongitudeRef: "W"],
        kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "private-comment-xyz"]])
    if let src = CGImageSourceCreateWithURL(file("geo.jpg") as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
        libCheck("import: the GPS fixture really carries a location (so the next check can fail)", p[kCGImagePropertyGPSDictionary] != nil)
    }
    if let out = ImageImport.png(from: file("geo.jpg")), let src = CGImageSourceCreateWithData(out as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
        libCheck("import: a JPEG's location and comment are not carried into the PNG", p[kCGImagePropertyGPSDictionary] == nil && out.range(of: Data("private-comment-xyz".utf8)) == nil)
    } else { libCheck("import: the geo-tagged JPEG converts", false) }

    // ---- the title ----
    libCheck("import title: the file name without its extension", ImageImport.title(forFileName: "Mock up v2.final.jpg") == "Mock up v2.final")
    libCheck("import title: a name that is only an extension is Image", ImageImport.title(forFileName: ".png") == "Image" && ImageImport.title(forFileName: "") == "Image")

}

// MARK: - the model and the Library's state

/// Writes a small picture to `dir` and returns its URL.
@MainActor private func importFixture(_ dir: URL, _ name: String, type: UTType = .jpeg) -> URL {
    let url = dir.appendingPathComponent(name)
    importWrite(importPixels(40, 20, left: (200, 30, 30, 255), right: (30, 30, 200, 255)), as: type, to: url)
    return url
}

@MainActor func imageImportStateChecks() async {
    let fm = FileManager.default
    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-import-state-\(UUID().uuidString)", isDirectory: true)
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }

    // ---- the model: items land in the project in view, which is not the active one ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let viewing = rig.model.projects.first { $0.name == "Harbor" }!.id
        let active = rig.model.projects.first { $0.id != viewing }!.id
        rig.model.setActive(active)
        let a = importFixture(dir, "Mock up v2.final.jpg"), b = importFixture(dir, "second.tiff", type: .tiff), c = importFixture(dir, "third.bmp", type: .bmp)
        let bytesBefore = try! Data(contentsOf: a)
        let before = rig.model.items.count, nextBefore = (rig.model.items.map(\.id).max() ?? 0)
        let r = await rig.model.addImages([a, b, c], to: viewing)
        libCheck("import model: three files give three items, in order, with consecutive numbers", r.added.count == 3 && r.added == Array((nextBefore + 1)...(nextBefore + 3)) && rig.model.items.count == before + 3, "\(r)")
        let first = rig.model.items.first { $0.id == r.added[0] }!
        libCheck("import model: the item is an Image in the project in view, not the active project", first.kind == .image && first.project == viewing && first.project != rig.model.activeProject)
        libCheck("import model: its title is the file name without the extension, and dropped holds the name with it", first.title == "Mock up v2.final" && first.props.dropped == "Mock up v2.final.jpg")
        libCheck("import model: no app, no window, no note, and the date is when it was added", first.props.app == nil && first.props.window == nil && first.note.isEmpty && first.created == rig.model.now())
        let png = rig.vault.imageURL(first).flatMap { try? Data(contentsOf: $0) }
        libCheck("import model: the picture is saved as images/<id>.png", png?.prefix(8) == importPNGSignature && rig.vault.imageURL(first)?.lastPathComponent == "\(first.id).png")
        libCheck("import model: the original is not changed or moved", (try? Data(contentsOf: a)) == bytesBefore)
        libCheck("import model: all three show under No note in the Summary", r.added.allSatisfy { id in rig.model.items.first { $0.id == id }?.note.isEmpty ?? false })
        let fresh = Vault(root: rig.root); try? fresh.reload()
        libCheck("import model: a fresh Vault rebuilds the items from disk", r.added.allSatisfy { id in fresh.item(id).map { $0.kind == .image && $0.props.dropped != nil } ?? false })
        libCheck("import model: the copy comment names the file and the saved picture exactly", rig.model.comment(first) == "#\(first.id) Image file \"Mock up v2.final.jpg\"\nImage: \(rig.root.path)/\(viewing)/images/\(first.id).png", rig.model.comment(first))
    }

    // ---- a mix: images and a text file ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let p = rig.model.projects.first { $0.name == "Harbor" }!.id
        let imagesDir = rig.root.appendingPathComponent(p).appendingPathComponent("images")
        let filesBefore = ((try? fm.contentsOfDirectory(atPath: imagesDir.path)) ?? []).count, itemsBefore = rig.model.items.count
        let text = dir.appendingPathComponent("notes.png"); try! "not a picture".write(to: text, atomically: true, encoding: .utf8)
        let r = await rig.model.addImages([importFixture(dir, "m1.jpg"), text, importFixture(dir, "m2.jpg")], to: p)
        let filesAfter = ((try? fm.contentsOfDirectory(atPath: imagesDir.path)) ?? []).count
        libCheck("import model: two images and one text file give two items and one refusal", r.added.count == 2 && r.refused == 1 && r.failed == 0 && rig.model.items.count == itemsBefore + 2, "\(r)")
        libCheck("import model: the refused file leaves no stray picture on disk", filesAfter == filesBefore + 2, "\(filesBefore) -> \(filesAfter)")
        let none = await rig.model.addImages([text], to: p)
        libCheck("import model: only refused files add nothing and use no item number", none.added.isEmpty && none.refused == 1 && rig.model.items.count == itemsBefore + 2)
        let gone = await rig.model.addImages([importFixture(dir, "g.jpg")], to: "no-such-project")
        libCheck("import model: an unknown project adds nothing", gone.added.isEmpty && gone.refused == 1)
    }

    // ---- the Library's state ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let a = rig.model.projects.first { $0.name == "Harbor" }!.id
        rig.model.libraryProject = a
        let st = LibraryState(model: rig.model)
        var activations = 0; st.activate = { activations += 1 }
        let sched = rig.model.scheduler as! LibSched

        // Eligibility.
        libCheck("import state: allowed in a project's timeline", st.canAddImages)
        st.mode = .themes; let inThemes = st.canAddImages; st.mode = .timeline
        st.showSettings(); let onSettings = st.canAddImages; st.leaveSettings()
        rig.model.libraryProject = nil; st.projectChanged(); let onAll = st.canAddImages
        rig.model.libraryProject = a; st.projectChanged()
        libCheck("import state: not allowed in Themes, on Settings or on All projects", !inThemes && !onSettings && !onAll)
        let itemsBefore = rig.model.items.count
        rig.model.libraryProject = nil; st.projectChanged()
        await st.addImages([importFixture(dir, "x.jpg")])
        libCheck("import state: a drop on All projects adds nothing", rig.model.items.count == itemsBefore)
        rig.model.libraryProject = a; st.projectChanged()

        // One file, the user has not typed: it opens its note field and the app comes forward.
        rig.model.secondsSinceKey = { 5.0 }
        st.query = "something"
        await st.addImages([importFixture(dir, "one.jpg")])
        let newest = rig.model.items.max { $0.id < $1.id }!
        libCheck("import state: one file is selected and asked to open its note field", st.selectedID == newest.id && st.focusNoteID == newest.id)
        libCheck("import state: a search is cleared so the new item is not hidden", st.query == "")
        libCheck("import state: the app comes forward when the user had not typed", activations == 1)
        libCheck("import state: the note field is asked for once", st.consumeNoteFocus(newest.id) && !st.consumeNoteFocus(newest.id))

        // One file, the user typed half a second ago: the note field still opens, but the keyboard is not taken.
        rig.model.secondsSinceKey = { 0.5 }
        await st.addImages([importFixture(dir, "two.jpg")])
        libCheck("import state: a drop never takes the keyboard from someone who just typed", activations == 1, "\(activations)")

        // Several files: nothing is selected or focused.
        st.selectedID = nil; _ = st.consumeNoteFocus(rig.model.items.map(\.id).max()!)
        await st.addImages([importFixture(dir, "p.jpg"), importFixture(dir, "q.jpg")])
        libCheck("import state: several files select nothing and focus nothing", st.selectedID == nil && st.focusNoteID == nil)

        // The refusal shows, then clears by itself, and does not follow the user to another project.
        let text = dir.appendingPathComponent("refuse.png"); try! "no".write(to: text, atomically: true, encoding: .utf8)
        await st.addImages([text])
        libCheck("import state: a refused file shows the message", st.importMessage == Words.Library.imagesRefused)
        sched.pending["import"]?()
        libCheck("import state: the message clears by itself", st.importMessage == nil)

        // Arrange takes Add too (owner, 2026-12-12). What is added there goes to the end of the story, so it is not left under "Not placed".
        st.mode = .arrange; st.arrange.load()
        let storyBefore = st.arrange.shown.entries
        await st.addImages([importFixture(dir, "arr1.jpg"), importFixture(dir, "arr2.jpg")])
        let arranged = rig.model.items.filter { $0.project == a }.sorted { $0.id > $1.id }.prefix(2).map(\.id).sorted()
        libCheck("import state: images added in Arrange go to the end of the story, in order",
                 st.arrange.shown.entries == storyBefore + arranged.map { .item($0) } && Set(st.arrange.notPlaced.map(\.id)).isDisjoint(with: arranged), "\(st.arrange.shown.entries)")
        st.mode = .timeline
        let inTimeline = rig.model.items.filter { $0.project == a }.map(\.id).max()!
        await st.addImages([importFixture(dir, "tl1.jpg")])
        let tlID = rig.model.items.filter { $0.project == a }.map(\.id).max()!
        libCheck("import state: an image added in the timeline is not placed in the story", tlID > inTimeline && !st.arrange.shown.contains(tlID))
        st.mode = .themes; st.mode = .timeline

        // Paste screenshot from clipboard
        let testPng = ImageImport.png(from: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]))!
        rig.clip.image = testPng
        let countBefore = rig.model.items.filter { $0.project == a }.count
        let pastedID = await rig.model.addScreenshotFromClipboard(to: a)
        libCheck("clipboard screenshot: item is added", pastedID != nil && rig.model.items.filter { $0.project == a }.count == countBefore + 1)
        if let id = pastedID, let it = rig.model.items.first(where: { $0.id == id }) {
            libCheck("clipboard screenshot: kind is image and title is Screenshot", it.kind == .image && it.title == Words.screenshot)
            libCheck("clipboard screenshot: props has app Clipboard", it.props.app == "Clipboard")
        }
        let pastedState = await st.pasteImageFromClipboard()
        libCheck("clipboard screenshot: pasteImageFromClipboard succeeds", pastedState)
        await st.addImages([text]); rig.model.libraryProject = rig.model.projects.first { $0.id != a }!.id; st.projectChanged()
        libCheck("import state: the message does not follow the user to another project", st.importMessage == nil && sched.pending["import"] == nil)

        // Moving to another project while a file is read: it still goes to the project it was dropped on, and nothing opens in the other one.
        rig.model.libraryProject = a; st.projectChanged(); st.selectedID = nil
        let other = rig.model.projects.first { $0.id != a }!.id
        let inA = rig.model.items.filter { $0.project == a }.count, inOther = rig.model.items.filter { $0.project == other }.count
        let late = Task { await st.addImages([importFixture(dir, "late.jpg")]) }
        // The task takes the project in view (A) when it starts. Wait until its file has been written to A, then click the other project
        // while the task is still finishing. Bounded, so a broken add fails the check and does not hang the run.
        var spins = 0
        while rig.model.items.filter({ $0.project == a }).count == inA && spins < 400 { await Task.yield(); spins += 1 }
        rig.model.libraryProject = other; st.projectChanged()          // the user clicks another project
        await late.value
        libCheck("import state: a file dropped on one project lands there, even if the user moves on", rig.model.items.filter { $0.project == a }.count == inA + 1 && rig.model.items.filter { $0.project == other }.count == inOther)
        libCheck("import state: nothing is selected or focused in the project the user moved to", st.selectedID == nil && st.focusNoteID == nil)

        rig.model.libraryProject = a; st.projectChanged()

        // The picker is injected, so no panel opens.
        var picked = 0; st.pickImages = { picked += 1; return [importFixture(dir, "picked.jpg")] }
        let before = rig.model.items.count
        await st.addImages(st.pickImages())
        libCheck("import state: files from the picker are added", picked == 1 && rig.model.items.count == before + 1)
    }

    // ---- an image onto an existing Note (owner, 2026-12-09): the note keeps its place, it does not make a new item ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let p = rig.model.projects.first { $0.name == "Harbor" }!.id
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = p; st.projectChanged()
        _ = rig.model.addNote("Keep the grey nav.", to: p)
        let note = rig.model.items.first { $0.project == p && $0.kind == .note && $0.title == "Keep the grey nav." }!
        rig.model.setStarred(note.id, true)
        let file = importFixture(dir, "grey nav.jpg"), bytesBefore = try! Data(contentsOf: file)
        let countBefore = rig.model.items.count

        libCheck("attach: a Note with no picture can take one", rig.model.canAttachImage(to: note.id))
        st.pickImage = { file }
        await st.addImageFromMenu(card: note.id)
        let after = rig.model.items.first { $0.id == note.id }!
        libCheck("attach: no new item is made", rig.model.items.count == countBefore && rig.model.items.filter { $0.project == p && $0.title == "Keep the grey nav." }.count == 1)
        libCheck("attach: the note keeps its number, date, title, note and star", after.id == note.id && after.created == note.created && after.title == note.title && after.note == "Keep the grey nav." && after.starred)
        libCheck("attach: it now has the picture, as an Image item that remembers the file name", after.kind == .image && after.image == "images/\(note.id).png" && after.props.dropped == "grey nav.jpg")
        libCheck("attach: the picture is a real PNG on disk", rig.vault.imageURL(after).flatMap { try? Data(contentsOf: $0) }?.prefix(8) == importPNGSignature)
        libCheck("attach: the original file is not changed", (try? Data(contentsOf: file)) == bytesBefore)
        libCheck("attach: Copy now names the file and the picture, and keeps the note", rig.model.comment(after) == "#\(note.id) Image file \"grey nav.jpg\"\nImage: \(rig.root.path)/\(p)/images/\(note.id).png\nNote: Keep the grey nav.", rig.model.comment(after))
        libCheck("attach: the picture can be copied with the note", rig.model.copyImage(after, withNote: true))
        let fresh = Vault(root: rig.root); try? fresh.reload()
        libCheck("attach: a fresh Vault rebuilds it from disk", fresh.item(note.id).map { $0.kind == .image && $0.image == "images/\(note.id).png" && $0.note == "Keep the grey nav." && $0.starred && $0.created == note.created } ?? false)
        libCheck("attach: it no longer takes a second picture", !rig.model.canAttachImage(to: note.id))

        // A card that already has a picture still gets a new Image item from the same menu, as before.
        let again = importFixture(dir, "another.jpg"); st.pickImages = { [again] }; st.pickImage = { again }
        let n1 = rig.model.items.count
        await st.addImageFromMenu(card: note.id)
        libCheck("attach: a card that has a picture still adds a new Image item", rig.model.items.count == n1 + 1 && rig.model.items.first { $0.id == note.id }?.props.dropped == "grey nav.jpg")
        // No card (the bottom right Add, a drop) is always a new Image item.
        _ = rig.model.addNote("Plain note.", to: p)
        let plain = rig.model.items.first { $0.title == "Plain note." }!
        let n2 = rig.model.items.count
        await st.addImageFromMenu()
        libCheck("attach: the bottom right Add, with no card, adds a new Image item and leaves a Note alone", rig.model.items.count == n2 + 1 && rig.model.items.first { $0.id == plain.id }?.kind == .note)

        // A file that is not an image changes nothing and says so.
        let text = dir.appendingPathComponent("not an image.png"); try! Data("hello".utf8).write(to: text)
        st.pickImage = { text }
        let n3 = rig.model.items.count
        await st.addImageFromMenu(card: plain.id)
        let kept = rig.model.items.first { $0.id == plain.id }!
        libCheck("attach: a file that is not an image leaves the note as it was", kept.kind == .note && kept.image == nil && rig.model.items.count == n3)
        libCheck("attach: and the refusal is shown", st.importMessage == Words.Library.imagesRefused)
        st.clearImportMessage()
        // Cancelling the file panel does nothing.
        st.pickImage = { nil }
        await st.addImageFromMenu(card: plain.id)
        libCheck("attach: cancelling the file panel changes nothing", rig.model.items.first { $0.id == plain.id }?.kind == .note && st.importMessage == nil)
        // Only a Note takes it. A Text item keeps its kind and its quote, so its Copy comment is not lost.
        let textItem = try! rig.vault.add(kind: .text, title: "Quote", props: Props(site: "example.com", quote: "A line."), note: "", project: p, created: rig.model.now()); rig.model.refresh()
        libCheck("attach: a Text item cannot take one, so it gets a new Image item instead", !rig.model.canAttachImage(to: textItem.id))
        libCheck("attach: a missing item changes nothing", !rig.model.canAttachImage(to: 999_999))
        let r = await rig.model.attachImage(file, to: 999_999)
        libCheck("attach: a missing item counts as neither added nor refused", r.added.isEmpty && r.refused == 0 && r.failed == 0)
    }

    // ---- the drop: file addresses are read from the providers, in order, and everything else is skipped ----
    do {
        let f1 = dir.appendingPathComponent("d1.jpg"), f2 = dir.appendingPathComponent("d2.jpg"), f3 = dir.appendingPathComponent("d3.jpg")
        let providers: [NSItemProvider] = [
            NSItemProvider(object: f1 as NSURL),
            NSItemProvider(item: Data([1, 2, 3]) as NSData, typeIdentifier: UTType.png.identifier),      // picture data with no file, as a browser gives
            NSItemProvider(object: f2 as NSURL),
            NSItemProvider(object: URL(string: "https://example.com/a.png")! as NSURL),                  // a web address
            NSItemProvider(object: f3 as NSURL),
        ]
        let urls = await LibraryDrop.fileURLs(from: providers)
        libCheck("import drop: three files, in order, out of five providers", urls.map(\.path) == [f1, f2, f3].map(\.path), "\(urls.map(\.lastPathComponent))")
        let onlyData = await LibraryDrop.fileURLs(from: [NSItemProvider(item: Data([1]) as NSData, typeIdentifier: UTType.png.identifier)])
        libCheck("import drop: picture data with no file gives nothing", onlyData.isEmpty)

        // Dropping photos/images as raw data alongside files
        let validPng = ImageImport.png(from: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]))!
        let mixedProviders: [NSItemProvider] = [
            NSItemProvider(object: f1 as NSURL),
            NSItemProvider(item: validPng as NSData, typeIdentifier: UTType.png.identifier),
        ]
        let dropped = await LibraryDrop.droppedItems(from: mixedProviders)
        libCheck("import drop: file and raw image data both read", dropped.count == 2)
    }

    // ---- the words ----
    libCheck("import words: the refusal is an error, so it must be 12 to 20 words", Words.errors.contains { $0.0 == "imagesRefused" } && (12...20).contains(Words.count(Words.Library.imagesRefused)), "\(Words.count(Words.Library.imagesRefused))")
    // PRD 5.16: "Image" in the Add menu replaces "Add images", so there is one door. The older words stay registered for the banned word check.
    libCheck("import words: the Add menu is a counted state (Note, Image, Screenshot) and every word passes the banned word check",
             Words.libraryBudgets.contains { $0.strings.contains(Words.Library.menuImage) && $0.strings.contains(Words.Library.menuScreenshot) } && Words.everyString.contains(Words.Library.add) && Words.everyString.contains(Words.Library.addImages) && Words.everyString.contains(Words.Library.menuScreenshot))
}
