import AppKit
import SwiftUI
import AnnoteCore
@testable import AnnoteApp

/// The picture editor (PRD 5.24) and the quiet item column. Pure numbers, then real pixels read back from the renderer, then the editor's
/// state, with Downloads pointed at a temp folder. No window is shown and no key is posted. What none of them can say is how the sliders
/// feel under a real pointer, how the swatches look, or what the system's colour panel does: a person in the real window settles those.
@MainActor func pictureEditorChecks() {
    typealias L = Words.Library
    let fm = FileManager.default

    /// RGBA of one pixel, read from the rendered image. `x` and `y` are from the top left.
    func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int, a: Int) {
        guard let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: PictureRenderer.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (0, 0, 0, 0) }
        ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
        guard let d = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return (0, 0, 0, 0) }
        return (Int(d[0]), Int(d[1]), Int(d[2]), Int(d[3]))
    }
    /// A source picture: red in the top half, blue in the bottom half, so a flip shows.
    func source(_ w: Int, _ h: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: PictureRenderer.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: h / 2, width: w, height: h - h / 2))     // y up: the top half
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h / 2))
        return ctx.makeImage()!
    }
    func near(_ a: Int, _ b: Int, _ tol: Int = 3) -> Bool { abs(a - b) <= tol }

    // ---------- layout ----------
    do {
        let pic = CGSize(width: 1000, height: 600)
        var s = PictureStyle(); s.padding = 0; s.size = .auto
        var l = s.layout(for: pic)
        libCheck("editor layout: no padding, Auto is the picture itself", l.canvas == pic && l.picture == CGRect(origin: .zero, size: pic))
        s.padding = 40; l = s.layout(for: pic)
        libCheck("editor layout: padding grows the canvas and keeps the picture centred", l.canvas.width > 1000 && l.canvas.height > 600 && l.picture.midX == l.canvas.width / 2 && l.picture.midY == l.canvas.height / 2, "\(l)")
        libCheck("editor layout: padding is the same on every side", l.picture.minX == l.picture.minY && l.canvas.width - l.picture.maxX == l.picture.minX && l.canvas.height - l.picture.maxY == l.picture.minY, "\(l)")
        let small = s.layout(for: CGSize(width: 500, height: 300))
        libCheck("editor layout: the same setting looks the same on a picture half the size", abs(small.canvas.width / 500 - l.canvas.width / 1000) < 0.02, "\(small.canvas) \(l.canvas)")
        for (size, r) in [(PictureSize.wide, 16.0 / 9), (.standard, 4.0 / 3), (.square, 1.0)] {
            s.size = size; s.padding = 40; l = s.layout(for: pic)
            libCheck("editor layout: \(size) has its ratio", abs(l.canvas.width / l.canvas.height - r) < 0.01, "\(l.canvas)")
            libCheck("editor layout: \(size) never crops the picture and keeps it centred", l.picture.minX >= 0 && l.picture.minY >= 0 && l.picture.maxX <= l.canvas.width && l.picture.maxY <= l.canvas.height && abs(l.picture.midX - l.canvas.width / 2) <= 1 && abs(l.picture.midY - l.canvas.height / 2) <= 1, "\(l)")
        }
        s.size = .custom; s.customWidth = 1600; s.customHeight = 1000; l = s.layout(for: pic)
        libCheck("editor layout: Custom is exactly the size typed", l.canvas == CGSize(width: 1600, height: 1000), "\(l.canvas)")
        libCheck("editor layout: Custom fits the picture inside, in proportion", l.picture.minX >= 0 && l.picture.maxX <= 1600 && l.picture.minY >= 0 && l.picture.maxY <= 1000 && abs(l.picture.width / l.picture.height - 1000.0 / 600) < 0.02, "\(l.picture)")
        s.customWidth = 100; s.customHeight = 4000; l = s.layout(for: pic)
        libCheck("editor layout: a tall thin Custom still fits", l.canvas == CGSize(width: 100, height: 4000) && l.picture.maxX <= 100 && l.picture.width >= 1)
        s.size = .auto; s.padding = 100; l = s.layout(for: CGSize(width: 12000, height: 8000))
        libCheck("editor layout: a huge picture is held to the side limit, all together", max(l.canvas.width, l.canvas.height) <= PictureStyle.maxSide && l.picture.maxX <= l.canvas.width && l.picture.maxY <= l.canvas.height, "\(l)")
        s.size = .custom; s.customWidth = 99_999; s.customHeight = -5; l = s.layout(for: pic)
        libCheck("editor layout: a typed size outside the range is pulled in", l.canvas.width == CGFloat(PictureStyle.customRange.upperBound) && l.canvas.height == CGFloat(PictureStyle.customRange.lowerBound), "\(l.canvas)")
        var bad = PictureStyle(); bad.padding = .nan; bad.shadow = 400; bad.corners = -9
        libCheck("editor layout: NaN and out of range sliders are clamped", { let c = bad.clamped(); return c.padding == 0 && c.shadow == 100 && c.corners == 0 }())
        libCheck("editor layout: a zero size picture does not divide by zero", PictureStyle().layout(for: .zero).canvas.width >= 1)
        var sh = PictureStyle(); sh.shadow = 0
        libCheck("editor layout: shadow 0 draws no shadow", sh.layout(for: pic).shadowAlpha == 0)
        var rnd = PictureStyle(); rnd.corners = 100
        libCheck("editor layout: corners never pass half the short side", rnd.layout(for: CGSize(width: 40, height: 20)).radius <= 10)
        libCheck("editor layout: the readout is thousands separated with a plain x", PictureExport.readout(CGSize(width: 1586, height: 1026)) == "1,586 x 1,026", PictureExport.readout(CGSize(width: 1586, height: 1026)))
    }

    // ---------- the backdrops ----------
    do {
        let all = PictureBackground.Preset.allCases
        libCheck("backdrops: there are eleven presets, plus the colour well", all.count == 11)
        libCheck("backdrops: every preset has a name for VoiceOver and the tooltip", all.allSatisfy { !$0.title.isEmpty } && Set(all.map(\.title)).count == all.count)
        libCheck("backdrops: every preset has at least two stops, in order, inside 0 to 1", all.allSatisfy { p in let s = p.backdrop.stops; return s.count >= 2 && s.map(\.at) == s.map(\.at).sorted() && s.allSatisfy { (0...1).contains($0.at) } })
        libCheck("backdrops: no two presets are the same", all.allSatisfy { a in all.filter { $0.backdrop == a.backdrop }.count == 1 })
        libCheck("backdrops: light and dark are told apart (Paper is light, Black is dark)", PictureBackground.Preset.paper.backdrop.isLight && !PictureBackground.Preset.black.backdrop.isLight && !PictureBackground.Preset.midnight.backdrop.isLight)
        libCheck("backdrops: every preset draws a swatch", all.allSatisfy { PictureRenderer.swatch($0.backdrop, width: 40, height: 28) != nil })
        libCheck("backdrops: a chosen colour is a flat fill of that colour", { if case .color(let c) = PictureBackground.color(RGB(0.2, 0.4, 0.6)) { let b = PictureBackground.color(c).backdrop; return b.stops.allSatisfy { $0.color == RGB(0.2, 0.4, 0.6) } && b.glows.isEmpty }; return false }())
        libCheck("backdrops: the swatch is the same picture the file gets (Black reads black at the corner)", { guard let s = PictureRenderer.swatch(PictureBackground.Preset.black.backdrop, width: 40, height: 28) else { return false }; let p = pixel(s, 1, 1); return p.r < 20 && p.g < 20 && p.b < 20 }())
    }

    // ---------- the pixels ----------
    do {
        let src = source(200, 100), size = CGSize(width: 200, height: 100)
        var s = PictureStyle(); s.background = .color(RGB(0, 1, 0)); s.padding = 50; s.corners = 0; s.shadow = 0; s.size = .auto
        let l = s.layout(for: size)
        let first = PictureRenderer.render(source: src, trueSize: size, style: s)
        libCheck("render: the picture draws", first != nil)
        if let img = first {
        libCheck("render: the bitmap is the layout's size", img.width == Int(l.canvas.width) && img.height == Int(l.canvas.height), "\(img.width)x\(img.height) vs \(l.canvas)")
        let corner = pixel(img, 1, 1)
        libCheck("render: the corner is the backdrop", near(corner.r, 0) && near(corner.g, 255) && near(corner.b, 0) && corner.a == 255, "\(corner)")
        let cx = Int(l.picture.midX), top = Int(l.picture.minY) + 8, bottom = Int(l.picture.maxY) - 8
        let t = pixel(img, cx, top), b = pixel(img, cx, bottom)
        libCheck("render: the picture is the right way up (red on top, blue below)", t.r > 240 && t.b < 15 && b.b > 240 && b.r < 15, "top \(t) bottom \(b)")
        libCheck("render: the picture is not scaled (its pixels are 1 to 1)", img.width - Int(2 * l.picture.minX) == 200, "\(img.width) \(l.picture)")
        }

        // corners: with a big radius the picture's own corner shows the backdrop
        s.corners = 100; s.padding = 20
        let lr = s.layout(for: size)
        if let r = PictureRenderer.render(source: src, trueSize: size, style: s) {
            let c = pixel(r, Int(lr.picture.minX) + 1, Int(lr.picture.minY) + 1), mid = pixel(r, Int(lr.picture.midX), Int(lr.picture.midY))
            libCheck("render: a rounded corner cuts the picture and shows the backdrop", c.g > 200 && c.r < 60, "\(c)")
            libCheck("render: the middle is still the picture", mid.r > 200 || mid.b > 200, "\(mid)")
        }

        // shadow: darker under the picture than at the same distance above it, and none when off
        var sd = PictureStyle(); sd.background = .color(RGB(1, 1, 1)); sd.padding = 60; sd.corners = 0; sd.shadow = 100; sd.softness = 40; sd.distance = 100
        let ls = sd.layout(for: size)
        if let r = PictureRenderer.render(source: src, trueSize: size, style: sd) {
            let below = pixel(r, Int(ls.picture.midX), Int(ls.picture.maxY) + 4), above = pixel(r, Int(ls.picture.midX), Int(ls.picture.minY) - 4)
            libCheck("render: the shadow falls below the picture, not above it (distance pushes it down)", below.r < above.r - 15, "below \(below) above \(above) layout \(ls)")
            libCheck("render: the shadow is soft, not black", below.r > 40, "\(below)")
            let far = pixel(r, 1, r.height - 2)
            libCheck("render: far from the picture the backdrop is clean", far.r > 245 && far.g > 245, "\(far)")
        }
        sd.shadow = 0
        if let r = PictureRenderer.render(source: src, trueSize: size, style: sd) {
            let ls0 = sd.layout(for: size), p = pixel(r, Int(ls0.picture.midX), Int(ls0.picture.maxY) + 4)
            libCheck("render: with the shadow at 0 the backdrop is untouched next to the picture", p.r > 245 && p.g > 245, "\(p)")
        }

        // gradient: a preset's top and bottom differ
        var g = PictureStyle(); g.background = .preset(.midnight); g.padding = 100
        if let r = PictureRenderer.render(source: src, trueSize: size, style: g) {
            // Midnight runs from the top left, where the light is, to the bottom right.
            let top = pixel(r, 2, 2), bot = pixel(r, r.width - 3, r.height - 3)
            libCheck("render: Midnight is lighter at the top left than at the bottom right", top.r + top.g + top.b > bot.r + bot.g + bot.b + 30, "top \(top) bottom \(bot)")
        }

        // preview = a smaller render of the same drawing
        if let full = PictureRenderer.render(source: src, trueSize: size, style: s), let half = PictureRenderer.render(source: src, trueSize: size, style: s, scale: 0.5) {
            libCheck("preview: a half scale render is half the size", abs(half.width * 2 - full.width) <= 2 && abs(half.height * 2 - full.height) <= 2, "\(half.width) \(full.width)")
            let a = pixel(full, Int(lr.picture.midX), Int(lr.picture.minY) + 8), c = pixel(half, Int(lr.picture.midX / 2), Int(lr.picture.minY / 2) + 4)
            libCheck("preview: the same picture shows in the same place at half size", near(a.r, c.r, 12) && near(a.b, c.b, 12), "\(a) \(c)")
        }
        // a preview decoded smaller than the file still draws the file's layout
        let tiny = source(100, 50)
        if let r = PictureRenderer.render(source: tiny, trueSize: size, style: s, scale: 1) {
            libCheck("preview: a smaller decoded copy is drawn at the file's size, so the layout matches", r.width == Int(s.layout(for: size).canvas.width), "\(r.width)")
        }
        libCheck("png: a render encodes to PNG bytes that read back at the same size", { guard let r = PictureRenderer.render(source: src, trueSize: size, style: PictureStyle()), let d = PictureRenderer.png(r), let back = NSBitmapImageRep(data: d) else { return false }; return back.pixelsWide == r.width && back.pixelsHigh == r.height }())
    }

    // ---------- keeping the look ----------
    do {
        let suite = "annote-lib-\(UUID().uuidString)"; let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        libCheck("keep: nothing stored is the default", PictureStyle.stored(in: d) == PictureStyle())
        var s = PictureStyle(); s.background = .preset(.fog); s.padding = 12; s.size = .wide; s.store(in: d)
        libCheck("keep: a stored look comes back as it was", PictureStyle.stored(in: d) == s)
        var c = PictureStyle(); c.background = .color(RGB(0.1, 0.2, 0.3)); c.customWidth = 800; c.store(in: d)
        libCheck("keep: a chosen colour and a typed size come back", PictureStyle.stored(in: d) == c)
        PictureStyle().store(in: d)
        libCheck("keep: storing the default clears the key", d.data(forKey: PictureStyle.defaultsKey) == nil)
        d.set(Data("not json".utf8), forKey: PictureStyle.defaultsKey)
        libCheck("keep: a damaged value gives the default and no crash", PictureStyle.stored(in: d) == PictureStyle())
        var wild = PictureStyle(); wild.padding = 5000
        if let data = try? JSONEncoder().encode(wild) { d.set(data, forKey: PictureStyle.defaultsKey) }
        libCheck("keep: a stored value out of range is pulled in on the way back", PictureStyle.stored(in: d).padding == 100)
    }

    // ---------- file names ----------
    do {
        libCheck("name: Annote then the number", PictureExport.fileName(for: 112) { _ in false } == "Annote 112.png")
        libCheck("name: a taken name gets 2, then 3", PictureExport.fileName(for: 112) { $0 == "Annote 112.png" } == "Annote 112 2.png" && PictureExport.fileName(for: 112) { ["Annote 112.png", "Annote 112 2.png"].contains($0) } == "Annote 112 3.png")
        libCheck("name: it always ends, even if everything is taken", PictureExport.fileName(for: 1) { _ in true }.hasSuffix(".png"))
    }

    // ---------- the editor's state ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let downloads = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-downloads-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: downloads, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: downloads) }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let items = rig.model.items.filter { $0.project == h }
        let pic = items.first { $0.kind == .frame }!, text = items.first { $0.kind == .text }, note = items.first { $0.kind == .note }, other = items.first { $0.id != pic.id && $0.kind == .image }!

        libCheck("editor: a Frame and an Image with a picture can be edited", st.canEditPicture(pic) && st.canEditPicture(other))
        libCheck("editor: a Text, Build or Note has no picture to edit", [text, note, items.first { $0.kind == .build }].compactMap { $0 }.allSatisfy { !st.canEditPicture($0) })
        libCheck("editor: the pencil on an item with no picture opens nothing", { if let t = text { return !st.beginEditing(t.id) && st.editor == nil }; return true }())
        libCheck("editor: it is closed to start with", st.editor == nil)
        st.open(item: pic.id)
        libCheck("editor: the pencil opens it for the open item", st.beginEditing(pic.id) && st.editor?.itemID == pic.id)
        let ed = st.editor!
        libCheck("editor: it starts from the stored look (the default here)", ed.style == PictureStyle() && ed.isDefault)
        libCheck("editor: the output size is known from the picture file", ed.outputSize != nil && ed.outputSize!.width >= 960, "\(String(describing: ed.outputSize))")
        ed.style.padding = 10
        libCheck("editor: a slider changes the style and the output size", ed.style.padding == 10 && !ed.isDefault)
        libCheck("editor: it is kept between launches", PictureStyle.stored(in: rig.defaults).padding == 10)
        ed.reset()
        libCheck("editor: Reset to default goes back and clears the stored look", ed.isDefault && rig.defaults.data(forKey: PictureStyle.defaultsKey) == nil)
        libCheck("editor: opening it again for the same item keeps the same editor", st.beginEditing(pic.id) && st.editor === ed)

        // it never changes the item
        let before = rig.model.items.first { $0.id == pic.id }!
        let bytes = try? Data(contentsOf: rig.model.vault.imageURL(before)!)
        ed.style.background = .preset(.graphite)
        libCheck("editor: editing changes neither the item nor its picture", rig.model.items.first { $0.id == pic.id } == before && (try? Data(contentsOf: rig.model.vault.imageURL(before)!)) == bytes)

        // leaving ends it
        st.open(item: other.id)
        libCheck("editor: opening another item ends it", st.editor == nil)
        st.beginEditing(other.id); st.closeItem()
        libCheck("editor: closing the page ends it", st.editor == nil)
        st.open(item: pic.id); st.beginEditing(pic.id); st.select(project: rig.model.projects.first { $0.name == "Studio" }!.id)
        libCheck("editor: switching project ends it", st.editor == nil)
        rig.model.libraryProject = h; st.projectChanged()
        st.open(item: pic.id); st.beginEditing(pic.id); st.showSettings()
        libCheck("editor: opening Settings ends it", st.editor == nil); st.leaveSettings()
        st.open(item: pic.id); st.beginEditing(pic.id); st.windowClosed()
        libCheck("editor: closing the window ends it", st.editor == nil)
        st.open(item: pic.id); st.beginEditing(pic.id); st.deleteItem(pic.id)
        libCheck("editor: deleting the item ends it", st.editor == nil)
        rig.model.undoLast()
        let pic2 = rig.model.items.first { $0.id == pic.id }!

        // the colour tile
        ed.reset()
        ed.pick(NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        libCheck("colour: a colour from the panel becomes the backdrop, in sRGB", { if case .color(let c) = ed.style.background { return abs(c.r - 0.2) < 0.01 && abs(c.g - 0.4) < 0.01 && abs(c.b - 0.6) < 0.01 }; return false }())
        ed.pick(NSColor(calibratedWhite: 0.5, alpha: 1))
        libCheck("colour: a grey from another colour space is read, not dropped", { if case .color(let c) = ed.style.background { return abs(c.r - c.g) < 0.02 && c.r > 0.3 && c.r < 0.7 }; return false }())
        ed.chooseColor()
        libCheck("colour: in a check run the system panel is never shown", !NSColorPanel.shared.isVisible)
        ed.reset()
        libCheck("colour: Reset to default puts the first backdrop back", ed.style.background == .preset(.mist))

        // note and editor never share the column
        st.open(item: pic2.id); st.beginEditing(pic2.id)
        st.beginNote(pic2.id)
        libCheck("editor: clicking the note closes the editor", st.editor == nil && st.noteEditingID == pic2.id)
        st.noteDraft = "typed before the pencil"
        libCheck("editor: the pencil saves a note being typed and opens the editor", st.beginEditing(pic2.id) && st.editor != nil && st.noteEditingID == nil && rig.model.items.first { $0.id == pic2.id }?.note == "typed before the pencil")
        // arrows
        let c = LibraryWindowController(model: rig.model)
        c.show(); c.window?.setContentSize(NSSize(width: 1180, height: 760))
        defer { c.window?.close(); UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary") }
        c.state.open(item: pic2.id); c.state.beginEditing(pic2.id)
        libCheck("editor: the arrows are not taken from the sliders", !c.handleArrow(keyCode: 124, flags: [], isKey: true) && c.state.selectedID == pic2.id)
        c.state.endEditing()
        libCheck("editor: once it is closed the arrows move between notes again", c.handleArrow(keyCode: 124, flags: [], isKey: true))

        // save, with Downloads pointed at a temp folder
        let saver = PictureEditorState(itemID: pic2.id, url: rig.model.vault.imageURL(pic2)!, defaults: rig.defaults, downloads: downloads)
        saver.style.background = .color(RGB(0, 1, 0)); saver.style.padding = 20; saver.style.shadow = 0; saver.style.corners = 0
        var ok = false, again = false, name = ""
        var done = false
        Task { @MainActor in ok = await saver.save(); if case .saved(let n) = saver.phase { name = n }; again = await saver.save(); done = true }
        let deadline = Date().addingTimeInterval(20)
        while !done && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        libCheck("save: it writes a file and says which", ok && name == "Annote \(pic2.id).png", name)
        let files = ((try? fm.contentsOfDirectory(atPath: downloads.path)) ?? []).sorted()
        libCheck("save: a second save makes a second file and never overwrites", again && files == ["Annote \(pic2.id) 2.png", "Annote \(pic2.id).png"], "\(files)")
        if let first = files.first(where: { !$0.contains(" 2") }), let rep = NSBitmapImageRep(data: (try? Data(contentsOf: downloads.appendingPathComponent(first))) ?? Data()) {
            let want = saver.style.layout(for: PictureSource.pixelSize(of: rig.model.vault.imageURL(pic2)!)!).canvas
            libCheck("save: the file is a PNG at the full output size", rep.pixelsWide == Int(want.width) && rep.pixelsHigh == Int(want.height), "\(rep.pixelsWide)x\(rep.pixelsHigh) vs \(want)")
            if let cg = rep.cgImage { let p = pixel(cg, 1, 1); libCheck("save: it carries the chosen backdrop", p.g > 240 && p.r < 15, "\(p)") }
        } else { libCheck("save: the file reads back as an image", false) }
        libCheck("save: the item's own picture is untouched", (try? Data(contentsOf: rig.model.vault.imageURL(pic2)!)) != nil && rig.model.items.first { $0.id == pic2.id }?.image == pic2.image)

        // a folder that cannot be written says so and nothing is half written
        let gone = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")
        let failing = PictureEditorState(itemID: pic2.id, url: rig.model.vault.imageURL(pic2)!, defaults: rig.defaults, downloads: gone)
        var failedOK = true, finished = false
        Task { @MainActor in failedOK = await failing.save(); finished = true }
        let d2 = Date().addingTimeInterval(20)
        while !finished && Date() < d2 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        libCheck("save: a folder that cannot be written fails, says so, and can be tried again", !failedOK && failing.phase == .failed && failing.canSave)
        rig.defaults.removeObject(forKey: PictureStyle.defaultsKey)

        // a missing picture file
        let missing = PictureEditorState(itemID: 1, url: URL(fileURLWithPath: "/nonexistent.png"), defaults: rig.defaults, downloads: downloads)
        libCheck("editor: a picture that cannot be read leaves Save off", !missing.canSave && missing.outputSize == nil)
        missing.stop(); saver.stop(); failing.stop()
    }

    // ---------- the quiet column (words and rows) ----------
    do {
        let strings = [L.rowDate, L.rowItem, L.editPicture, L.customColor, L.editTitle, L.background, L.pictureSection, L.sizeSection, L.padding, L.corners, L.shadow, L.softness, L.distance,
                       L.sizeAuto, L.size169, L.size43, L.size11, L.sizeCustom, L.sizeWidth, L.sizeHeight, L.resetToDefault, L.saveToDownloads, L.savedToDownloads, L.pictureSaveFailed]
        libCheck("editor words: every new string is held to the banned list", strings.allSatisfy { Words.everyString.contains($0) })
        libCheck("editor words: nothing uses an em dash, a middot or a symbol", (strings + PictureBackground.Preset.allCases.map(\.title)).allSatisfy { s in !Words.banned.contains { $0.count == 1 && s.lowercased().contains($0) } })
        libCheck("editor words: the save failure is an error, 12 to 20 words", Words.errors.contains { $0.0 == "pictureSaveFailed" } && (12...20).contains(Words.count(L.pictureSaveFailed)), "\(Words.count(L.pictureSaveFailed))")
        libCheck("editor words: the row label says Date, because Annote never says capture", L.rowDate == "Date" && !strings.contains { $0.lowercased().contains("capture") })
        // The editor shows these at once. The Library's own limit is for the timeline, so the editor has a budget of its own.
        let visible = [L.editTitle, L.background, L.pictureSection, L.padding, L.corners, L.shadow, L.softness, L.distance, L.sizeSection, L.sizeAuto, L.size169, L.size43, L.size11, L.sizeCustom, L.resetToDefault, L.saveToDownloads]
        libCheck("editor words: the editor shows 24 words or fewer at once", visible.reduce(0) { $0 + Words.count($1) } <= 24, "\(visible.reduce(0) { $0 + Words.count($1) })")
    }
}
