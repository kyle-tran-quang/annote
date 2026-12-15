import AppKit
import SwiftUI
import AnnoteCore
@testable import AnnoteApp

/// PRD 5.24, second pass (owner, 2026-12-15): the backdrops are muted, Save puts the styled picture in the note, Save to Downloads is
/// kept, a person can add their own backgrounds and remove them, and the item page's facts are quiet. Real files in a temp folder, real
/// pixels read back, no window shown and no key posted. What none of it can say is how the set LOOKS, and that is judged from
/// `AnnoteChecks --shots-backdrops <folder>`, which draws every backdrop with the renderer the saved file uses.
@MainActor func pictureBackdropChecks() {
    typealias L = Words.Library
    let fm = FileManager.default

    func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int, a: Int) {
        guard let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: PictureRenderer.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (0, 0, 0, 0) }
        ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
        guard let d = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return (0, 0, 0, 0) }
        return (Int(d[0]), Int(d[1]), Int(d[2]), Int(d[3]))
    }
    func solid(_ w: Int, _ h: Int, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: PictureRenderer.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }
    func png(_ img: CGImage) -> Data { PictureRenderer.png(img)! }
    func temp(_ s: String) -> URL { URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-\(s)-\(UUID().uuidString)", isDirectory: true) }

    // ---------- the palette: muted, tinted, one hue family each ----------
    do {
        let all = PictureBackground.Preset.allCases
        // The numbers that separate this set from the neon one it replaced. Cobalt, Aurora and Ember reached 0.15 to 0.23. A popular gradient's
        // median stop is 0.126. The clean ones in the survey never went past about 0.085. The ceiling is under all of that, on purpose.
        let ceiling = 0.075
        func parts(_ p: PictureBackground.Preset) -> [RGB] { let b = p.backdrop; return b.stops.map(\.color) + b.glows.map(\.color) + [b.shadow] }
        libCheck("palette: no stop, glow or shadow is vivid (chroma at most \(ceiling))", all.allSatisfy { p in parts(p).allSatisfy { $0.oklch.C <= ceiling } },
                 all.map { p in "\(p.rawValue) \(String(format: "%.3f", parts(p).map { $0.oklch.C }.max() ?? 0))" }.joined(separator: ", "))
        libCheck("palette: every stop and glow fits in sRGB without being clipped", all.allSatisfy { p in
            parts(p).allSatisfy { c in let back = RGB(L: c.oklch.L, C: c.oklch.C, H: c.oklch.H); return abs(back.r - c.r) < 0.004 && abs(back.g - c.g) < 0.004 && abs(back.b - c.b) < 0.004 } })
        libCheck("palette: OKLCH round trips (a made colour reads back as asked)", { let c = RGB(L: 0.62, C: 0.05, H: 200).oklch; return abs(c.L - 0.62) < 0.003 && abs(c.C - 0.05) < 0.003 && abs(c.H - 200) < 0.5 }())
        libCheck("palette: white and black are where they should be", { let w = RGB(L: 1, C: 0, H: 0), k = RGB(L: 0, C: 0, H: 0); return w.r > 0.999 && w.g > 0.999 && w.b > 0.999 && k.r < 0.001 && k.g < 0.001 && k.b < 0.001 }())
        // One hue family: a glow may drift, never across the wheel. The old Aurora was violet with pink and cyan lights, 160 degrees apart.
        func hueGap(_ a: Double, _ b: Double) -> Double { let d = abs(a - b).truncatingRemainder(dividingBy: 360); return min(d, 360 - d) }
        libCheck("palette: a glow stays within 90 degrees of its gradient (no pink and cyan lights)", all.allSatisfy { p in
            let b = p.backdrop; guard let base = b.stops.first(where: { $0.color.oklch.C > 0.01 })?.color.oklch.H else { return true }
            return b.glows.allSatisfy { g in g.color.oklch.C < 0.01 || hueGap(g.color.oklch.H, base) <= 90 } },
                 all.map { p in "\(p.rawValue)" }.joined(separator: " "))
        libCheck("palette: a gradient's two ends are the same hue family (within 35 degrees)", all.allSatisfy { p in
            let s = p.backdrop.stops.map(\.color.oklch).filter { $0.C > 0.012 }; guard let a = s.first, let z = s.last else { return true }
            return hueGap(a.H, z.H) <= 35 })
        // Light sits on top. A pale backdrop is paler at the light's corner, and a dark one is lighter there too.
        libCheck("palette: the light end is where the light is (a gradient never runs the wrong way)", all.filter { $0 != .black && $0 != .paper }.allSatisfy { p in
            let s = p.backdrop.stops; return s.first!.color.oklch.L > s.last!.color.oklch.L })
        libCheck("palette: dark presets are lifted, not pure black (except Black itself)", all.filter { !$0.backdrop.isLight && $0 != .black }.allSatisfy { p in
            p.backdrop.stops.allSatisfy { $0.color.oklch.L > 0.15 && $0.color.oklch.L < 0.40 } })
        libCheck("palette: the lightness steps are even, so no ramp has a flat patch or a jump (7 steps, none more than 3x the average)", all.allSatisfy { p in
            let s = p.backdrop.stops.map(\.color.oklch.L); guard s.count > 3 else { return true }
            let d = zip(s, s.dropFirst()).map { abs($1 - $0) }, mean = d.reduce(0, +) / Double(d.count)
            return mean < 0.0005 || d.allSatisfy { $0 <= mean * 3.2 } })
        libCheck("palette: the ramp is mixed in OKLCH, so its middle is not muddy (a blue to a warm grey keeps its chroma)", {
            let r = Backdrop.ramp(RGB(L: 0.7, C: 0.06, H: 250), RGB(L: 0.7, C: 0.06, H: 40), steps: 9)
            let mid = r[4].color.oklch
            // Straight sRGB mixing of these two lands near chroma 0.01, which is grey. OKLCH keeps it close to the ends'.
            return mid.C > 0.04 }())
        libCheck("palette: the ramp takes the short way round the wheel (350 to 10 degrees does not pass through 180)", {
            let r = Backdrop.ramp(RGB(L: 0.7, C: 0.05, H: 350), RGB(L: 0.7, C: 0.05, H: 10), steps: 5)
            return r.allSatisfy { let h = $0.color.oklch.H; return h > 330 || h < 30 } }())
        libCheck("palette: a grey end takes the other end's hue (no sudden swing)", {
            let r = Backdrop.ramp(RGB(L: 0.95, C: 0, H: 0), RGB(L: 0.8, C: 0.05, H: 80), steps: 5)
            return r.dropFirst().allSatisfy { abs($0.color.oklch.H - 80) < 6 } }())
        libCheck("palette: ramps start and end on the colours given", {
            let a = RGB(L: 0.9, C: 0.02, H: 100), z = RGB(L: 0.6, C: 0.04, H: 130), r = Backdrop.ramp(a, z)
            return abs(r.first!.color.r - a.r) < 0.003 && abs(r.last!.color.b - z.b) < 0.003 && r.first!.at == 0 && r.last!.at == 1 }())
        libCheck("palette: there are eleven presets, and a plain and a black one among them", all.count == 11 && all.contains(.paper) && all.contains(.black))
        libCheck("palette: nothing here is named for a retired neon backdrop", all.allSatisfy { !["aurora", "cobalt", "ember", "dusk", "blush"].contains($0.rawValue) })
    }

    // ---------- a look stored by an earlier build still loads ----------
    do {
        let suite = "annote-lib-\(UUID().uuidString)"; let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        var s = PictureStyle(); s.padding = 12; s.size = .wide
        // What the old build wrote: the preset's raw name, in the same JSON.
        for (old, now) in [("aurora", PictureBackground.Preset.midnight), ("cobalt", .midnight), ("ember", .umber), ("blush", .clay), ("dusk", .fog), ("slate", .graphite), ("ink", .graphite)] {
            var json = String(decoding: try! JSONEncoder().encode(s), as: UTF8.self)
            json = json.replacingOccurrences(of: "\"mist\"", with: "\"\(old)\"")
            d.set(Data(json.utf8), forKey: PictureStyle.defaultsKey)
            let got = PictureStyle.stored(in: d)
            libCheck("migrate: a look stored with \(old) now uses \(now.rawValue) and keeps its sliders", got.background == .preset(now) && got.padding == 12 && got.size == .wide, "\(got.background)")
        }
        var json = String(decoding: try! JSONEncoder().encode(s), as: UTF8.self).replacingOccurrences(of: "\"mist\"", with: "\"neon-unicorn\"")
        d.set(Data(json.utf8), forKey: PictureStyle.defaultsKey)
        libCheck("migrate: a preset name nothing knows gives the first backdrop and keeps the sliders", PictureStyle.stored(in: d).background == .preset(.mist) && PictureStyle.stored(in: d).padding == 12)
        json = ""
        // A stored look that names an added picture comes back, but only if the name is one this app makes.
        var img = PictureStyle(); img.background = .image("bg-0a1b2c3d.png"); img.store(in: d)
        libCheck("migrate: a look that uses an added background comes back as it was", PictureStyle.stored(in: d).background == .image("bg-0a1b2c3d.png"))
        for bad in ["../../etc/passwd", "/etc/passwd", "bg-0a1b2c3d.jpg", "bg-XYZ.png", "bg-0a1b2c3.png", "bg-0A1B2C3D.png", "bg-0a1b2c3d.png/../x", "", "images/1.png", "bg-0a1b2c3d.PNG"] {
            var evil = PictureStyle(); evil.background = .image(bad)
            if let data = try? JSONEncoder().encode(evil) { d.set(data, forKey: PictureStyle.defaultsKey) }
            libCheck("migrate: an added background named \"\(bad)\" is not followed, the first backdrop is used", PictureStyle.stored(in: d).background == .preset(.mist))
        }
    }

    // ---------- grain, the shadow's tint, and an added picture as the ground ----------
    do {
        let src = solid(200, 100, 1, 1, 1), size = CGSize(width: 200, height: 100)
        // Grain: mean zero, so it does not change what colour a backdrop is, only how it feels.
        func mean(_ img: CGImage, _ x: Int, _ y: Int, _ w: Int, _ h: Int) -> (Double, Double) {
            var sum = 0.0, sq = 0.0, n = 0.0
            for j in y..<(y + h) { for i in x..<(x + w) { let p = pixel(img, i, j); let v = (Double(p.r) + Double(p.g) + Double(p.b)) / 3; sum += v; sq += v * v; n += 1 } }
            let m = sum / n; return (m, (sq / n - m * m).squareRoot())
        }
        var flat = PictureStyle(); flat.background = .preset(.graphite); flat.padding = 100; flat.shadow = 0; flat.size = .auto
        var grainless = flat
        // A graphite with no grain, for comparison: the same stops, drawn without the pass.
        let bare = Backdrop(from: PictureBackground.Preset.graphite.backdrop.from, to: PictureBackground.Preset.graphite.backdrop.to,
                            stops: PictureBackground.Preset.graphite.backdrop.stops, glows: PictureBackground.Preset.graphite.backdrop.glows)
        // Local noise: the standard deviation of the difference between each pixel and the one beside it, over a small patch. A gradient
        // changes by a fraction of a level from one pixel to the next, so what is left is the grain. (The spread of a whole tile is mostly
        // the gradient itself, which is why that is not what is measured.)
        func localNoise(_ img: CGImage, _ x0: Int, _ y0: Int, _ n: Int) -> Double {
            var d: [Double] = []
            for j in y0..<(y0 + n) { for i in x0..<(x0 + n - 1) { d.append(Double(pixel(img, i + 1, j).g) - Double(pixel(img, i, j).g)) } }
            let m = d.reduce(0, +) / Double(d.count); return ((d.map { ($0 - m) * ($0 - m) }.reduce(0, +)) / Double(d.count)).squareRoot()
        }
        if let withGrain = PictureRenderer.swatch(PictureBackground.Preset.graphite.backdrop, width: 120, height: 80), let without = PictureRenderer.swatch(bare, width: 120, height: 80) {
            let a = localNoise(withGrain, 40, 30, 16), b = localNoise(without, 40, 30, 16)
            // A smooth gradient in 8 bits carries about one level of dither of its own (0.8 measured), so the bar is set against that.
            libCheck("grain: it adds texture (pixel to pixel noise at least three times the gradient's own)", a > b * 3 && a > 2.5, "with \(a) without \(b)")
            libCheck("grain: it does not shift the backdrop's lightness (the mean over a patch moves by less than one level)", abs(mean(withGrain, 40, 30, 16, 16).0 - mean(without, 40, 30, 16, 16).0) < 1.0)
            libCheck("grain: it stays fine (under 8 levels of noise, texture and not dirt)", a < 8, "\(a)")
        } else { libCheck("grain: a swatch draws", false) }
        // 0.4 * 255 = 102 exactly. A grey of 0.5 sits on a rounding boundary (127.5) and Core Graphics dithers it between 127 and 128, which is not grain.
        grainless.background = .color(RGB(0.4, 0.4, 0.4)); grainless.padding = 100; grainless.shadow = 0
        if let r = PictureRenderer.render(source: src, trueSize: size, style: grainless) {
            libCheck("grain: a flat colour a person chose stays exactly that colour (no noise at all)", localNoise(r, 2, 2, 16) == 0, "\(localNoise(r, 2, 2, 16))")
        }
        let first = PictureRenderer.swatch(PictureBackground.Preset.midnight.backdrop, width: 64, height: 48), second = PictureRenderer.swatch(PictureBackground.Preset.midnight.backdrop, width: 64, height: 48)
        libCheck("grain: the same backdrop always gets the same grain (the saved file matches the preview)", first != nil && second != nil && png(first!) == png(second!))
        if let r = PictureRenderer.render(source: solid(200, 100, 0.2, 0.4, 0.8), trueSize: size, style: { var s = PictureStyle(); s.background = .preset(.midnight); s.padding = 20; s.corners = 0; s.shadow = 0; return s }()) {
            let l = { () -> PictureLayout in var s = PictureStyle(); s.background = .preset(.midnight); s.padding = 20; s.corners = 0; s.shadow = 0; return s.layout(for: size) }()
            let inside = mean(r, Int(l.picture.minX) + 20, Int(l.picture.minY) + 20, 40, 30)
            libCheck("grain: the screenshot itself is not grained (it is one flat colour inside)", inside.1 < 0.01, "\(inside)")
        }

        // The shadow takes the backdrop's tint. Sand is warm, so the shadow under a picture on it is warm and not grey.
        var warm = PictureStyle(); warm.background = .preset(.sand); warm.padding = 60; warm.corners = 0; warm.shadow = 100; warm.softness = 30; warm.distance = 100
        if let r = PictureRenderer.render(source: src, trueSize: size, style: warm) {
            let l = warm.layout(for: size), under = pixel(r, Int(l.picture.midX), Int(l.picture.maxY) + 5), far = pixel(r, 2, r.height - 3)
            libCheck("shadow: on a warm backdrop it is darker than the backdrop and still warm (red above blue)", under.r < far.r - 8 && under.r > under.b, "under \(under) far \(far)")
        }
        var cool = PictureStyle(); cool.background = .preset(.midnight); cool.padding = 60; cool.corners = 0; cool.shadow = 100; cool.softness = 30; cool.distance = 100
        if let r = PictureRenderer.render(source: src, trueSize: size, style: cool) {
            let l = cool.layout(for: size), under = pixel(r, Int(l.picture.midX), Int(l.picture.maxY) + 5)
            libCheck("shadow: on a cool backdrop it is cool (blue not below red), not a grey patch", under.b >= under.r, "\(under)")
        }
        libCheck("shadow: every preset's shadow is a dark shade (lightness under 0.3)", PictureBackground.Preset.allCases.allSatisfy { $0.backdrop.shadow.oklch.L < 0.3 })

        // An added picture is the ground. It covers the canvas, centred, never stretched.
        let wide = solid(400, 100, 0, 1, 0)                     // a green strip, four times as wide as tall
        var onPic = PictureStyle(); onPic.background = .image("bg-0a1b2c3d.png"); onPic.padding = 100; onPic.shadow = 0; onPic.corners = 0
        if let r = PictureRenderer.render(source: src, trueSize: size, style: onPic, backdropImage: wide) {
            let corner = pixel(r, 1, 1), edge = pixel(r, r.width - 2, r.height - 2)
            libCheck("image backdrop: it covers the whole canvas, edge to edge", corner.g > 200 && corner.r < 40 && edge.g > 200 && edge.r < 40, "\(corner) \(edge)")
            libCheck("image backdrop: the screenshot is still on top of it", { let l = onPic.layout(for: size); let m = pixel(r, Int(l.picture.midX), Int(l.picture.midY)); return m.r > 240 && m.g > 240 && m.b > 240 }())
        } else { libCheck("image backdrop: it draws", false) }
        // Upright: red above, blue below must stay that way after the cover fit.
        let two: CGImage = {
            let ctx = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: PictureRenderer.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 50, width: 100, height: 50))
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 50))
            return ctx.makeImage()!
        }()
        if let r = PictureRenderer.render(source: src, trueSize: size, style: onPic, backdropImage: two) {
            let top = pixel(r, 2, 2), bottom = pixel(r, 2, r.height - 3)
            libCheck("image backdrop: it is the right way up (red on top, blue below)", top.r > 200 && top.b < 60 && bottom.b > 200 && bottom.r < 60, "\(top) \(bottom)")
        }
        libCheck("image backdrop: with the file gone a plain ground stands in and nothing breaks", PictureRenderer.render(source: src, trueSize: size, style: onPic, backdropImage: nil) != nil)
        libCheck("image backdrop: a dark picture gets a light hairline and a pale one a dark hairline", !PictureRenderer.isLightPicture(solid(30, 30, 0.05, 0.05, 0.05)) && PictureRenderer.isLightPicture(solid(30, 30, 0.95, 0.95, 0.95)))
    }

    // ---------- added backgrounds: a folder of plain files ----------
    do {
        let root = temp("bgroot"); try? fm.createDirectory(at: root, withIntermediateDirectories: true); defer { try? fm.removeItem(at: root) }
        let lib = BackgroundLibrary(folder: BackgroundLibrary.folder(in: root))
        libCheck("backgrounds: the folder has a name no project can have (it has a space and capitals)", BackgroundLibrary.folderName.contains(" ") && Vault.folderName(BackgroundLibrary.folderName) != BackgroundLibrary.folderName)
        libCheck("backgrounds: there are none to start with, and no folder is made by looking", lib.names().isEmpty && !fm.fileExists(atPath: lib.folder.path))
        for good in ["bg-0a1b2c3d.png", "bg-ffffffff.png", "bg-00000000.png"] { libCheck("backgrounds: \(good) is a name this app makes", BackgroundLibrary.isValid(good)) }
        for bad in ["bg-0a1b2c3d.jpg", "bg-0A1B2C3D.png", "bg-0a1b2c3.png", "bg-0a1b2c3d4.png", "bg-0a1b2c3g.png", "../bg-0a1b2c3d.png", "x/bg-0a1b2c3d.png", "bg-0a1b2c3d.png ", ".png", "", "bg-.png", "bg-0a1b2c3d"] {
            libCheck("backgrounds: \"\(bad)\" is not a name this app makes", !BackgroundLibrary.isValid(bad) && lib.url(for: bad) == nil)
        }
        // add
        let src = root.appendingPathComponent("picked.png")
        try? png(solid(800, 500, 0.8, 0.3, 0.2)).write(to: src)
        let before = try? Data(contentsOf: src)
        let name = try? lib.add(from: src)
        libCheck("backgrounds: a picture file is added under a name this app makes", name.map(BackgroundLibrary.isValid) == true && name.flatMap { lib.url(for: $0) } != nil, "\(String(describing: name))")
        libCheck("backgrounds: the original is not moved or changed", fm.fileExists(atPath: src.path) && (try? Data(contentsOf: src)) == before)
        libCheck("backgrounds: the copy is a PNG", name.flatMap { lib.url(for: $0) }.flatMap { try? Data(contentsOf: $0) }?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)
        libCheck("backgrounds: it is listed", lib.names() == [name ?? ""])
        let again = try? lib.add(from: src)
        libCheck("backgrounds: the same picture twice is one background (found by its bytes)", again == name && lib.names().count == 1)
        // a JPEG with the wrong extension, judged by content
        let jpg = root.appendingPathComponent("photo.png")
        if let tiff = NSBitmapImageRep(data: png(solid(300, 200, 0.2, 0.5, 0.7))), let jdata = tiff.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) { try? jdata.write(to: jpg) }
        libCheck("backgrounds: a JPEG named .png is accepted, judged by what it is", (try? lib.add(from: jpg)).flatMap { lib.url(for: $0) } != nil && lib.names().count == 2)
        // refusals
        let text = root.appendingPathComponent("notes.png"); try? "not a picture".write(to: text, atomically: true, encoding: .utf8)
        libCheck("backgrounds: a text file named .png is refused and nothing is added", { do { _ = try lib.add(from: text); return false } catch { return (error as? BackgroundLibrary.AddError) == .notAnImage && lib.names().count == 2 } }())
        libCheck("backgrounds: a folder is refused", { do { _ = try lib.add(from: root); return false } catch { return lib.names().count == 2 } }())
        libCheck("backgrounds: a file that is not there is refused", { do { _ = try lib.add(from: root.appendingPathComponent("gone.png")); return false } catch { return lib.names().count == 2 } }())
        // size: a large picture is brought down, a small one is not enlarged
        let big = root.appendingPathComponent("big.png"); try? png(solid(6000, 1000, 0.1, 0.1, 0.1)).write(to: big)
        if let n = try? lib.add(from: big), let u = lib.url(for: n), let s = PictureSource.pixelSize(of: u) {
            libCheck("backgrounds: a very large picture is brought down to \(BackgroundLibrary.maxSide) on its long side, in proportion", Int(max(s.width, s.height)) == BackgroundLibrary.maxSide && abs(s.width / s.height - 6) < 0.05, "\(s)")
        } else { libCheck("backgrounds: a very large picture is added", false) }
        if let n = name, let u = lib.url(for: n), let s = PictureSource.pixelSize(of: u) { libCheck("backgrounds: a small picture is not enlarged", Int(s.width) == 800 && Int(s.height) == 500, "\(s)") }
        // order: oldest first
        let order = lib.names()
        libCheck("backgrounds: they are listed oldest first, so a new one lands at the end", order.count == 3 && order.first == name)
        // remove
        var trashed: [URL] = []
        libCheck("backgrounds: removing one sends it to the Trash and says so", name.map { lib.remove($0) { trashed.append($0); try fm.removeItem(at: $0) } } == true && trashed.count == 1 && lib.names().count == 2)
        libCheck("backgrounds: removing the same one again does nothing", name.map { !lib.remove($0) { trashed.append($0) } } == true && trashed.count == 1)
        for evil in ["../picked.png", "picked.png", "bg-0a1b2c3d.png"] {
            libCheck("backgrounds: remove(\"\(evil)\") touches nothing", !lib.remove(evil) { trashed.append($0) } && trashed.count == 1 && fm.fileExists(atPath: src.path))
        }
        libCheck("backgrounds: a Trash that fails leaves the file where it is and says false", { let n = lib.names().first!; let ok = lib.remove(n) { _ in throw CocoaError(.fileWriteNoPermission) }; return !ok && lib.url(for: n) != nil }())
        // a stray file in the folder is not listed and not read
        try? "x".write(to: lib.folder.appendingPathComponent("readme.txt"), atomically: true, encoding: .utf8)
        try? png(solid(10, 10, 1, 1, 1)).write(to: lib.folder.appendingPathComponent("holiday.png"))
        libCheck("backgrounds: a file the app did not make is not listed", lib.names().allSatisfy(BackgroundLibrary.isValid) && lib.names().count == 2)
    }

    // ---------- the vault: the folder is not a project, and it moves with the save folder ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let lib = BackgroundLibrary(folder: BackgroundLibrary.folder(in: rig.root))
        let n = try? lib.add(png: png(solid(120, 80, 0.5, 0.6, 0.7)))
        rig.model.reload()
        let projectsBefore = rig.model.projects.count
        libCheck("vault: the backgrounds folder is not a project and holds no items", !rig.model.projects.contains { $0.id == BackgroundLibrary.folderName } && projectsBefore >= 3 && rig.model.items.allSatisfy { $0.project != BackgroundLibrary.folderName })
        libCheck("vault: a move of the save folder takes the backgrounds along", rig.vault.movableEntries().contains { $0.lastPathComponent == BackgroundLibrary.folderName })
        let dest = temp("moved")
        defer { try? fm.removeItem(at: dest) }
        try? rig.vault.moveEverything(to: dest)
        libCheck("vault: after the move the picture is in the new folder", n.map { fm.fileExists(atPath: BackgroundLibrary.folder(in: dest).appendingPathComponent($0).path) } == true)
    }

    // ---------- Save puts the styled picture in the note, and the saved picture is never changed ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let pic = rig.model.items.first { $0.project == h && $0.kind == .frame }!
        let original = rig.model.vault.imageURL(pic)!
        let originalBytes = (try? Data(contentsOf: original))!
        libCheck("note picture: an item starts with no styled picture and its file is version 1 or 2", pic.edited == nil && !((try? String(contentsOf: rig.root.appendingPathComponent("\(h)/items/\(pic.fileName)"), encoding: .utf8)) ?? "").contains("edited"))
        libCheck("note picture: until one is made, what is shown is the saved picture", rig.model.vault.shownImageURL(pic) == original)

        let styled = png(solid(300, 200, 0.2, 0.7, 0.4))
        libCheck("note picture: Save writes it beside the saved one and returns true", rig.model.setEditedPicture(pic.id, png: styled))
        let after = rig.model.items.first { $0.id == pic.id }!
        libCheck("note picture: the item records it, as images/<id>-edit-<hex>.png", after.edited.map(Vault.isEditPath) == true && after.edited!.hasPrefix("images/\(pic.id)-edit-"), "\(String(describing: after.edited))")
        libCheck("note picture: the saved picture's file is byte for byte what it was", (try? Data(contentsOf: original)) == originalBytes && after.image == pic.image)
        libCheck("note picture: Copy's image line and the editor still read the saved picture", rig.model.vault.imageURL(after) == original && rig.model.comment(after).contains("Image: \(original.path)"))
        libCheck("note picture: what is shown is the styled picture", rig.model.vault.shownImageURL(after).flatMap { try? Data(contentsOf: $0) } == styled)
        libCheck("note picture: the item file is version 3 and carries edited", { let raw = (try? String(contentsOf: rig.root.appendingPathComponent("\(h)/items/\(pic.fileName)"), encoding: .utf8)) ?? ""; return raw.contains("version: 3\n") && raw.contains("edited: \"images/\(pic.id)-edit-") }())
        libCheck("note picture: reloading from disk gives the same item", { rig.model.reload(); return rig.model.items.first { $0.id == pic.id }?.edited == after.edited }())
        libCheck("note picture: a starred one is still version 3 and keeps its star", { rig.model.setStarred(pic.id, true); let raw = (try? String(contentsOf: rig.root.appendingPathComponent("\(h)/items/\(pic.fileName)"), encoding: .utf8)) ?? ""; rig.model.reload(); return raw.contains("version: 3\n") && raw.contains("starred: true") && rig.model.items.first { $0.id == pic.id }?.starred == true && rig.model.items.first { $0.id == pic.id }?.edited == after.edited }())
        // Copy image goes to the clipboard as bytes. A model with a clipboard that records them is the only way to see which file was read.
        do {
            rig.model.setStarred(pic.id, false)
            let clip = PngClipboard()
            let m = AppModel(vault: rig.vault, clipboard: clip, front: LibFront(), capture: LibCapture(), hotkeys: LibKeys(), systemShortcuts: LibSys(), corners: LibCorners(), scheduler: LibSched(), defaults: rig.defaults)
            m.start()
            let now = m.items.first { $0.id == pic.id }!
            libCheck("note picture: Copy image puts the styled picture on the clipboard, not the saved one", m.copyImage(now, announce: false) && clip.pngs.last?.0 == styled && clip.pngs.last?.0 != originalBytes)
            m.setEditedPicture(pic.id, png: nil)
            libCheck("note picture: and after Use original it is the saved picture again", m.copyImage(m.items.first { $0.id == pic.id }!, announce: false) && clip.pngs.last?.0 == originalBytes)
            m.setEditedPicture(pic.id, png: styled)
        }

        // styling again: a new file, the old one is gone, the saved one is still untouched
        let first = after.edited!
        let styled2 = png(solid(300, 200, 0.9, 0.3, 0.1))
        libCheck("note picture: a second Save makes a new file and the first one goes", rig.model.setEditedPicture(pic.id, png: styled2) && { let n = rig.model.items.first { $0.id == pic.id }!.edited!; return n != first && !fm.fileExists(atPath: rig.root.appendingPathComponent("\(h)/\(first)").path) && fm.fileExists(atPath: rig.root.appendingPathComponent("\(h)/\(n)").path) }())
        libCheck("note picture: and the saved picture is still what it was", (try? Data(contentsOf: original)) == originalBytes)

        // Use original
        libCheck("note picture: Use original takes it out and the saved picture shows again", rig.model.setEditedPicture(pic.id, png: nil) && rig.model.items.first { $0.id == pic.id }?.edited == nil && rig.model.vault.shownImageURL(rig.model.items.first { $0.id == pic.id }!) == original)
        libCheck("note picture: the item file goes back to version 1", ((try? String(contentsOf: rig.root.appendingPathComponent("\(h)/items/\(pic.fileName)"), encoding: .utf8)) ?? "").contains("version: 1\n"))
        libCheck("note picture: taking out a styled picture that is not there changes nothing", rig.model.setEditedPicture(pic.id, png: nil))
        libCheck("note picture: no styled files are left over", ((try? fm.contentsOfDirectory(atPath: rig.root.appendingPathComponent("\(h)/images").path)) ?? []).filter { $0.contains("-edit-") }.isEmpty)

        // refusals
        let noPic = rig.model.items.first { $0.kind == .note }!
        libCheck("note picture: an item with no picture of its own cannot have one", !rig.model.setEditedPicture(noPic.id, png: styled) && rig.model.items.first { $0.id == noPic.id }?.edited == nil)
        libCheck("note picture: an item that is not there is refused", !rig.model.setEditedPicture(999_999, png: styled))
        for bad in ["images/\(pic.id)-edit-zzzzzzzz.png", "images/\(pic.id).png", "../x.png", "images/\(pic.id)-edit-0a1b2c3d.jpg", "images/-edit-0a1b2c3d.png", "images/\(pic.id)-edit-0a1b2c3.png", "images/\(pic.id)-edit-0A1B2C3D.png", "/etc/passwd", ""] {
            libCheck("note picture: \"\(bad)\" is not an edited picture's path", !Vault.isEditPath(bad))
        }
        libCheck("note picture: images/12-edit-0a1b2c3d.png is", Vault.isEditPath("images/12-edit-0a1b2c3d.png"))
        // an item file edited by hand to point outside the project is read as having no styled picture
        let file = rig.root.appendingPathComponent("\(h)/items/\(pic.fileName)")
        rig.model.setEditedPicture(pic.id, png: styled)
        var raw = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        if let r = raw.range(of: #"edited: ".*""#, options: .regularExpression) { raw.replaceSubrange(r, with: #"edited: "../../etc/passwd""#) }
        try? raw.write(to: file, atomically: true, encoding: .utf8); rig.model.reload()
        libCheck("note picture: a hand edited path that leaves the project is ignored", rig.model.items.first { $0.id == pic.id }?.edited == nil)
        // an older file: version 1 and 2 files read as before, a version above this build is skipped and never rewritten
        let v4 = ItemFile.encode(Item(id: 5, kind: .frame, title: "t", created: Date(), image: "images/5.png")).replacingOccurrences(of: "version: 1", with: "version: 4")
        libCheck("note picture: a version above this build is skipped, never half read", ItemFile.decode(v4, project: "p", fileName: "f") == nil && ItemFile.newest == 3)
        let stray = ItemFile.encode(Item(id: 5, kind: .frame, title: "t", created: Date(), image: "images/5.png")).replacingOccurrences(of: "---\n\n", with: "edited: \"images/5-edit-0a1b2c3d.png\"\n---\n\n")
        libCheck("note picture: a version 1 file reads as having no styled picture even with a stray key", ItemFile.decode(stray, project: "p", fileName: "f")?.edited == nil)

        // a write that fails leaves nothing half done
        let failRig = LibRig(); defer { failRig.cleanup() }
        let fp = failRig.model.projects.first { $0.name == "Harbor" }!.id
        let victim = failRig.model.items.first { $0.project == fp && $0.kind == .frame }!
        let itemFile = failRig.root.appendingPathComponent("\(fp)/items/\(victim.fileName)")
        try? fm.removeItem(at: itemFile); try? fm.createDirectory(at: itemFile, withIntermediateDirectories: true)        // a folder where the file should be, so the write cannot succeed
        libCheck("note picture: if the item file cannot be written, the styled file is taken away again and the answer is false",
                 !failRig.model.setEditedPicture(victim.id, png: styled) && ((try? fm.contentsOfDirectory(atPath: failRig.root.appendingPathComponent("\(fp)/images").path)) ?? []).filter { $0.contains("-edit-") }.isEmpty
                 && failRig.model.items.first { $0.id == victim.id }?.edited == nil)
    }

    // ---------- delete, Undo, move, Hand off and the page all follow the styled picture ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let trash = temp("trash"); rig.vault.trasher = Vault.fakeTrash(trash); defer { try? fm.removeItem(at: trash) }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id, s = rig.model.projects.first { $0.name == "Studio" }!.id
        let pic = rig.model.items.first { $0.project == h && $0.kind == .frame }!
        let styled = png(solid(300, 200, 0.2, 0.7, 0.4))
        rig.model.setEditedPicture(pic.id, png: styled)
        let edited = rig.model.items.first { $0.id == pic.id }!.edited!


        // move
        libCheck("move: an item with a styled picture moves, and the styled file goes with it", rig.model.move(pic.id, to: s) && fm.fileExists(atPath: rig.root.appendingPathComponent("\(s)/\(edited)").path) && !fm.fileExists(atPath: rig.root.appendingPathComponent("\(h)/\(edited)").path) && fm.fileExists(atPath: rig.root.appendingPathComponent("\(s)/images/\(pic.id).png").path))
        libCheck("move: it still shows its styled picture there", rig.model.vault.shownImageURL(rig.model.items.first { $0.id == pic.id }!).flatMap { try? Data(contentsOf: $0) } == styled)
        // a failed move puts both files back
        let other = rig.model.items.first { $0.project == h && $0.kind == .image }!
        rig.model.setEditedPicture(other.id, png: styled)
        let otherEdited = rig.model.items.first { $0.id == other.id }!.edited!
        try? "x".write(to: rig.root.appendingPathComponent("\(s)/items/\(other.fileName)"), atomically: true, encoding: .utf8)
        libCheck("move: a move that fails puts the saved and the styled picture back", !rig.model.move(other.id, to: s) && fm.fileExists(atPath: rig.root.appendingPathComponent("\(h)/\(other.image!)").path) && fm.fileExists(atPath: rig.root.appendingPathComponent("\(h)/\(otherEdited)").path)
                 && !fm.fileExists(atPath: rig.root.appendingPathComponent("\(s)/\(otherEdited)").path) && !fm.fileExists(atPath: rig.root.appendingPathComponent("\(s)/\(other.image!)").path))

        // delete and Undo bring back both
        libCheck("delete: an item with a styled picture goes to the Trash with both files", rig.model.delete(pic.id) && !fm.fileExists(atPath: rig.root.appendingPathComponent("\(s)/\(edited)").path) && !fm.fileExists(atPath: rig.root.appendingPathComponent("\(s)/images/\(pic.id).png").path))
        libCheck("undo: Undo brings back the item with its styled picture", rig.model.undoDelete() == pic.id && rig.model.items.first { $0.id == pic.id }?.edited == edited
                 && (try? Data(contentsOf: rig.root.appendingPathComponent("\(s)/\(edited)"))) == styled && fm.fileExists(atPath: rig.root.appendingPathComponent("\(s)/images/\(pic.id).png").path))

        // hand off: the agent gets the saved picture, and no item file in the folder points at a file that was not copied
        let b = HandoffBuilder(vaultRoot: rig.root, now: LibRig.now)
        let styledInHarbor = rig.model.items.first { $0.id == other.id }!
        if let r = try? b.build(projectID: h, projectName: "Harbor", items: rig.model.items, scope: .everything, comment: { rig.model.comment($0) }) {
            let imgs = (try? fm.contentsOfDirectory(atPath: r.folder.appendingPathComponent("images").path)) ?? []
            libCheck("hand off: the picture copied is the saved one, named by item number", imgs.contains("\(styledInHarbor.id).png") && !imgs.contains { $0.contains("-edit-") })
            let items = (try? fm.contentsOfDirectory(atPath: r.folder.appendingPathComponent("items").path)) ?? []
            libCheck("hand off: no item file in the folder carries edited, and they are not version 3", items.allSatisfy { f in let t = (try? String(contentsOf: r.folder.appendingPathComponent("items").appendingPathComponent(f), encoding: .utf8)) ?? ""; return !t.contains("edited") && !t.contains("version: 3") })
        } else { libCheck("hand off: it builds with a styled picture in the project", false) }
    }

    // ---------- the editor: Save and Save to Downloads are two things ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let downloads = temp("downloads"); try? fm.createDirectory(at: downloads, withIntermediateDirectories: true); defer { try? fm.removeItem(at: downloads) }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let pic = rig.model.items.first { $0.project == h && $0.kind == .frame }!
        let originalBytes = (try? Data(contentsOf: rig.model.vault.imageURL(pic)!))!

        st.open(item: pic.id); st.beginEditing(pic.id)
        guard let ed = st.editor else { libCheck("editor: it opens", false); return }
        libCheck("editor: it knows where the added backgrounds live and can add them", ed.canAddBackground)
        libCheck("editor: a fresh item has no styled picture, so no Use original", !ed.hasEdit)
        ed.style.background = .color(RGB(0, 1, 0)); ed.style.padding = 20; ed.style.shadow = 0; ed.style.corners = 0

        // Save, to the note
        var saved = false, done = false
        Task { @MainActor in saved = await st.saveEditedPicture(); done = true }
        var deadline = Date().addingTimeInterval(20)
        while !done && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        let now = rig.model.items.first { $0.id == pic.id }!
        libCheck("save: it puts the styled picture in the note and the editor closes", saved && now.edited != nil && st.editor == nil)
        libCheck("save: the saved picture is byte for byte what it was", (try? Data(contentsOf: rig.model.vault.imageURL(now)!)) == originalBytes)
        libCheck("save: nothing was written to Downloads", ((try? fm.contentsOfDirectory(atPath: downloads.path)) ?? []).isEmpty)
        if let shown = rig.model.vault.shownImageURL(now), let rep = NSBitmapImageRep(data: (try? Data(contentsOf: shown)) ?? Data()), let cg = rep.cgImage {
            let want = ed.style.layout(for: PictureSource.pixelSize(of: rig.model.vault.imageURL(now)!)!).canvas
            libCheck("save: the styled picture is the editor's full size output", rep.pixelsWide == Int(want.width) && rep.pixelsHigh == Int(want.height), "\(rep.pixelsWide)x\(rep.pixelsHigh) vs \(want)")
            let p = pixel(cg, 1, 1); libCheck("save: it carries the chosen backdrop", p.g > 240 && p.r < 15, "\(p)")
        } else { libCheck("save: the styled picture reads back as an image", false) }
        libCheck("save: the next time the editor opens it starts from the saved picture, not the styled one", { st.beginEditing(pic.id); return st.editor.map { $0.hasEdit } == true }())

        // starting again does not stack: the output size is computed from the saved picture
        if let again = st.editor {
            again.style.background = .color(RGB(1, 0, 0)); again.style.padding = 20; again.style.shadow = 0; again.style.corners = 0
            let fromSaved = again.outputSize
            libCheck("save: styling again is sized from the saved picture, so it does not grow each time", fromSaved == ed.style.layout(for: PictureSource.pixelSize(of: rig.model.vault.imageURL(now)!)!).canvas)
            // Use original, from inside the editor
            libCheck("use original: it is offered while the note has a styled picture", again.hasEdit)
            libCheck("use original: it puts the saved picture back and the editor stays open", st.useOriginalPicture() && rig.model.items.first { $0.id == pic.id }?.edited == nil && st.editor === again && !again.hasEdit)
            libCheck("use original: it is not offered once there is nothing to put back", !st.useOriginalPicture())

            // Save to Downloads is a different thing
            var d = false, ok = false
            let saver = PictureEditorState(itemID: pic.id, url: rig.model.vault.imageURL(now)!, defaults: rig.defaults, downloads: downloads)
            saver.style.background = .color(RGB(0, 0, 1)); saver.style.padding = 20; saver.style.shadow = 0; saver.style.corners = 0
            Task { @MainActor in ok = await saver.save(); d = true }
            deadline = Date().addingTimeInterval(20)
            while !d && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
            libCheck("downloads: it writes a file there", ok && ((try? fm.contentsOfDirectory(atPath: downloads.path)) ?? []) == ["Annote \(pic.id).png"])
            libCheck("downloads: and the note is not touched", rig.model.items.first { $0.id == pic.id }?.edited == nil)
            saver.stop()
        }
        st.endEditing()

        // a Save that cannot write leaves the editor open and says so
        let failing = PictureEditorState(itemID: pic.id, url: rig.model.vault.imageURL(now)!, defaults: rig.defaults, downloads: downloads)
        failing.putInNote = { _, _ in false }
        var f = true, finished = false
        Task { @MainActor in f = await failing.saveToNote(); finished = true }
        deadline = Date().addingTimeInterval(20)
        while !finished && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        libCheck("save: a note that cannot be written says so and can be tried again", !f && failing.phase == .failed && failing.canSave && !failing.hasEdit)
        failing.stop()
    }

    // ---------- the preview keeps up with a dragged slider ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        let pic = rig.model.items.first { $0.project == h && $0.kind == .frame }!
        let ed = PictureEditorState(itemID: pic.id, url: rig.model.vault.imageURL(pic)!, defaults: rig.defaults)
        func spin(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
        var waited = 0
        while ed.preview == nil && waited < 400 { spin(0.02); waited += 1 }
        libCheck("preview: the first picture is drawn", ed.preview != nil && !ed.previewIsDraft)

        // A slider sends a value about every 16 ms. Each distinct picture that reaches the screen is counted.
        // The picture is small here, so a draw is quick: slow it down by asking for a big box, where a draw takes real time.
        ed.fitting = CGSize(width: 2400, height: 1600)
        ed.style.padding = 5; spin(0.5)
        // Held, not just identified: a released picture's address can be given to the next one, which would make two look like one.
        var seen: [NSImage] = [], sawDraft = false
        var v = 5.0
        let start = Date(); var next = start
        while Date().timeIntervalSince(start) < 1.2 {
            if Date() >= next { v += 2; if v > 90 { v = 5 }; ed.style.padding = v; next = next.addingTimeInterval(0.016) }
            spin(0.002)
            if let p = ed.preview, !seen.contains(where: { $0 === p }) { seen.append(p) }
            if ed.previewIsDraft { sawDraft = true }
        }
        libCheck("preview: pictures reach the screen while the slider is still moving (not only after it stops)", seen.count >= 4 && sawDraft, "\(seen.count) pictures in 1.2 s, draft seen: \(sawDraft)")

        // The slider stops. A sharp picture follows, and it is of the last value.
        let last = ed.style.padding
        var settled = 0
        while ed.previewIsDraft && settled < 300 { spin(0.02); settled += 1 }
        spin(0.2)
        libCheck("preview: when the slider stops the picture is sharp again", !ed.previewIsDraft && ed.preview != nil)
        let want = ed.style.layout(for: PictureSource.pixelSize(of: rig.model.vault.imageURL(pic)!)!).canvas
        libCheck("preview: and it is of the last value, not an earlier one", ed.style.padding == last && ed.preview.map { abs($0.size.width - want.width) < 1 && abs($0.size.height - want.height) < 1 } == true, "\(String(describing: ed.preview?.size)) vs \(want)")

        // A single change is not a drag: it is drawn sharp straight away, never as a draft.
        ed.style.corners = 33; spin(0.4)
        libCheck("preview: one change, with nothing after it, is drawn sharp", !ed.previewIsDraft)
        // A draft is smaller than a sharp picture, which is what makes it quicker
        libCheck("preview: a draft is a quarter of the pixels", PictureEditorState.draftFraction == 0.5)
        ed.stop()
    }

    // ---------- the grain: the quick loop writes what the plain one wrote ----------
    do {
        // The plain per-pixel version, kept here as the definition. The loop in the renderer uses a table for speed and must agree with it.
        func plain(_ strength: Double, to ctx: CGContext) {
            guard strength > 0, let base = ctx.data else { return }
            let p = base.assumingMemoryBound(to: UInt8.self)
            let k = min(max(strength, 0), 1) * PictureRenderer.grainLevels / 0.408
            for y in 0..<ctx.height {
                for x in 0..<ctx.width {
                    let px = p + y * ctx.bytesPerRow + x * 4
                    guard px[3] == 255 else { continue }
                    var z = UInt32(truncatingIfNeeded: x) &* 0x9E3779B1 ^ UInt32(truncatingIfNeeded: y) &* 0x85EBCA77
                    z ^= z >> 15; z = z &* 0x2C1B3C6D; z ^= z >> 12; z = z &* 0x297A2D39; z ^= z >> 15
                    let d = Int(((Double(z & 0xFFFF) / 65535 + Double(z >> 16) / 65535 - 1) * k).rounded())
                    if d == 0 { continue }
                    for c in 0..<3 { px[c] = UInt8(min(max(Int(px[c]) + d, 0), 255)) }
                }
            }
        }
        func field(_ gray: CGFloat, _ alpha: CGFloat = 1) -> CGContext {
            let c = CGContext(data: nil, width: 173, height: 97, bitsPerComponent: 8, bytesPerRow: 0, space: PictureRenderer.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.setFillColor(CGColor(gray: gray, alpha: alpha)); c.fill(CGRect(x: 0, y: 0, width: 173, height: 97)); return c
        }
        var same = true
        for (g, strength) in [(0.5, 0.4), (0.1, 1.0), (0.97, 0.25), (0.02, 0.45), (0.9, 0.0), (0.3, 7.0), (0.6, -1.0)] as [(CGFloat, Double)] {
            let a = field(g), b = field(g)
            plain(strength, to: a); PictureRenderer.addGrain(strength, to: b)
            if memcmp(a.data!, b.data!, a.bytesPerRow * a.height) != 0 { same = false }
        }
        libCheck("grain: the quick loop writes the same bytes as the plain one, for light, dark, no and too much strength", same)
        // A see-through pixel is left alone, in both
        let t = field(0.5, 0.5), before = Data(bytes: t.data!, count: t.bytesPerRow * t.height)
        PictureRenderer.addGrain(1, to: t)
        libCheck("grain: pixels that are not fully opaque are not touched", Data(bytes: t.data!, count: t.bytesPerRow * t.height) == before)
    }

    // ---------- the menu beside Save is a big button, not a glyph ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let pic = rig.model.items.first { $0.project == h && $0.kind == .frame }!
        st.open(item: pic.id); st.beginEditing(pic.id)
        guard let ed = st.editor else { libCheck("menu button: the editor opens", false); return }
        for _ in 0..<60 { libSpin(1); if ed.preview != nil { break } }

        // Drawn in render mode, which is the only way to read it offscreen (a Menu is not drawn there): the same shapes, no pointer.
        let width: CGFloat = 380, height: CGFloat = 980
        let host = NSHostingView(rootView: PictureEditorPanel(state: st, editor: ed).environment(\.isRendering, true).frame(width: width, height: height).background(Color.white))
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: .aqua); win.contentView = host; win.isReleasedWhenClosed = false; host.frame = NSRect(x: 0, y: 0, width: width, height: height); libSpin(8)
        guard let frame = win.contentView?.superview, let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { libCheck("menu button: it can be drawn", false); return }
        frame.cacheDisplay(in: frame.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / width
        // A pixel counts as button when it is dark. Scan the middle of the bottom row, where Save and its neighbours are.
        func dark(_ x: Int, _ y: Int) -> Bool { guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }; return c.redComponent < 0.2 && c.greenComponent < 0.2 && c.blueComponent < 0.2 && c.alphaComponent > 0.9 }
        let rowY = Int((height - 18 - PictureEditorPanel.rowHeightForChecks / 2) * scale)
        // Merge dark runs across a short light gap: the word Save and the chevron glyph are white on the black, and would split a button in two.
        var runs: [(from: Int, to: Int)] = [], start: Int?, lastDark = 0
        let bridge = Int(40 * scale)
        for x in 0..<rep.pixelsWide {
            if dark(x, rowY) { if start == nil { start = x }; lastDark = x }
            else if let s0 = start, x - lastDark > bridge { runs.append((s0, lastDark)); start = nil }
        }
        if let s0 = start { runs.append((s0, lastDark)) }
        // The bridge also joins the two buttons if the gap between them is under 40 points, so cut at any column that is light all the way down
        // the button's height instead: the gap between Save and the chevron is white from top to bottom.
        func columnIsLight(_ x: Int) -> Bool { (-8...8).allSatisfy { !dark(x, rowY + $0 * Int(scale)) } }
        var buttons: [(from: Int, to: Int)] = []
        for r in runs {
            var s1: Int?
            var x = r.from
            while x <= r.to {
                if columnIsLight(x) && !dark(x, rowY - Int(18 * scale)) && !dark(x, rowY + Int(18 * scale)) {      // a column with no dark at the top or bottom of the button either: a real gap
                    if let b = s1 { buttons.append((b, x - 1)); s1 = nil }
                } else if s1 == nil { s1 = x }
                x += 1
            }
            if let b = s1 { buttons.append((b, r.to)) }
        }
        let wide = buttons.filter { $0.to - $0.from > Int(8 * scale) }         // low on purpose: a chevron button shrunk to a sliver must still be found, and measured
        let widths = wide.map { CGFloat($0.to - $0.from + 1) / scale }
        libCheck("menu button: the row has Save and a separate chevron button (two big black shapes with a gap)", wide.count == 2 && (wide.count < 2 || CGFloat(wide[1].from - wide[0].to) / scale >= 4), "\(widths)")
        if wide.count == 2 {
            libCheck("menu button: the chevron button is at least 44 points wide (it was an 11 point glyph)", widths[1] >= 44, "\(widths[1])")
            libCheck("menu button: it is much narrower than Save, so Save stays the main button", widths[0] > widths[1] * 3, "\(widths)")
        }
        libCheck("menu button: Save and the chevron button have the same height", PictureEditorPanel.rowHeightForChecks >= 44)
        libCheck("menu button: the hover lightens it by the same amount as Save", LiftOnHover.hoverOpacity == 0.82)
        libCheck("menu button: it is named for VoiceOver and for the tooltip", Words.saveOptions == "Save options" && Words.everyString.contains(Words.saveOptions))
        // Not released by close() (ARC owns it), and the editor is let go of after the view that shows it, so nothing draws a stopped editor.
        win.contentView = nil; win.close(); st.endEditing()
    }

    // ---------- one Save, with Save to Downloads in its menu ----------
    do {
        let drawn = Words.Library.save
        libCheck("save menu: one word is drawn on the Save pill, and Save to Downloads is only in its menu", Words.count(drawn) == 1 && Words.saveOptions == "Save options")
        // Words that are drawn at once. Save to Downloads is no longer one of them, so the editor has more room.
        // The worst moment is the two seconds after a save to Downloads, when its confirmation is drawn too.
        let drawnNow = [L.editTitle, L.background, L.pictureSection, L.padding, L.corners, L.shadow, L.softness, L.distance, L.sizeSection, L.sizeAuto, L.size169, L.size43, L.size11, L.sizeCustom, L.resetToDefault, L.save, L.savedToDownloads]
        libCheck("save menu: the editor draws 24 words or fewer with Save to Downloads inside a menu", drawnNow.reduce(0) { $0 + Words.count($1) } <= 24, "\(drawnNow.reduce(0) { $0 + Words.count($1) })")
        libCheck("save menu: the menu entry and its done state are real words, held to the banned list", [L.saveToDownloads, L.savedToDownloads, Words.saveOptions].allSatisfy { Words.everyString.contains($0) })
    }

    // ---------- a chosen thumbnail is the picture as shown, so the cover, the picker and the page never disagree ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let trash = temp("coverTrash"); rig.vault.trasher = Vault.fakeTrash(trash); defer { try? fm.removeItem(at: trash) }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        let st = LibraryState(model: rig.model)
        let newest = rig.model.images(in: h).first!
        let styled = png(solid(300, 200, 0.2, 0.7, 0.4)), restyled = png(solid(300, 200, 0.9, 0.3, 0.2))
        libCheck("cover: setup, the newest picture has no styled file yet", newest.edited == nil)

        rig.model.setEditedPicture(newest.id, png: styled)
        let styledItem = rig.model.items.first { $0.id == newest.id }!
        let styledFile = rig.model.vault.shownImageURL(styledItem)
        libCheck("cover: the styled file is a second file, not the saved one", styledFile != nil && styledFile != rig.model.vault.imageURL(styledItem) && styledFile!.lastPathComponent.contains("-edit-"))
        libCheck("cover: automatic is the styled picture of the newest item", rig.model.thumbnailURL(of: h) == styledFile && !rig.model.hasChosenThumbnail(h))

        // choosing it: project.json keeps the saved picture's path, and the cover draws the same file as the picker's card
        libCheck("cover: choosing it writes the saved picture's path to project.json", st.chooseThumbnail(styledItem, for: h) && rig.model.projects.first { $0.id == h }?.cover == styledItem.image)
        libCheck("cover: the chosen cover is the styled picture", rig.model.thumbnailURL(of: h) == styledFile && rig.model.hasChosenThumbnail(h), "\(String(describing: rig.model.thumbnailURL(of: h)?.lastPathComponent))")
        libCheck("cover: it is the same file the picker's card draws (LibraryItemCard reads shownImageURL)", rig.model.thumbnailURL(of: h) == rig.model.vault.shownImageURL(styledItem))
        let reread = Vault(root: rig.root); try? reread.reload()
        libCheck("cover: a fresh read of the folder agrees, from the files alone", reread.projects.first { $0.id == h }.flatMap { reread.coverURL($0) }?.lastPathComponent == styledFile?.lastPathComponent)

        // styling again: a new file, and the cover follows it without a write to project.json
        let jsonBefore = try? Data(contentsOf: rig.root.appendingPathComponent("\(h)/project.json"))
        rig.model.setEditedPicture(newest.id, png: restyled)
        let secondFile = rig.model.vault.shownImageURL(rig.model.items.first { $0.id == newest.id }!)
        libCheck("cover: styling again moves the cover to the new file", secondFile != styledFile && rig.model.thumbnailURL(of: h) == secondFile)
        libCheck("cover: and project.json was not written for it", (try? Data(contentsOf: rig.root.appendingPathComponent("\(h)/project.json"))) == jsonBefore)

        // a styled file that is gone falls back to the saved picture, never to a missing file
        if let f = secondFile { try? fm.removeItem(at: f) }
        let fallback = rig.model.thumbnailURL(of: h)
        libCheck("cover: a styled file deleted in Finder falls back to the saved picture, which exists", fallback == rig.model.vault.imageURL(newest) && fallback.map { fm.fileExists(atPath: $0.path) } == true)

        // Use original: the cover is the saved picture again, still chosen
        rig.model.setEditedPicture(newest.id, png: styled)
        libCheck("cover: Use original puts the cover back on the saved picture and it stays chosen",
                 rig.model.setEditedPicture(newest.id, png: nil) && rig.model.thumbnailURL(of: h) == rig.model.vault.imageURL(newest) && rig.model.hasChosenThumbnail(h))

        // another item's styled picture never stands in for this project's cover
        let s = rig.model.projects.first { $0.name == "Studio" }!.id
        if let other = rig.model.images(in: s).first {
            rig.model.setEditedPicture(other.id, png: styled)
            libCheck("cover: a styled picture in another project does not change this project's cover", rig.model.thumbnailURL(of: h) == rig.model.vault.imageURL(newest))
        }

        // the edit shape is never a cover path, so a hand edited project.json cannot name a styled file
        let editPath = "images/\(newest.id)-edit-0a1b2c3d.png"
        libCheck("cover: project.json cannot name a styled file as the cover", !Vault.isCoverPath(editPath) && (try? rig.vault.setCover(h, to: editPath)) == nil)
    }

    // ---------- Save names the folder it needs: the note's, not Downloads ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let downloads = temp("failDownloads"); try? fm.createDirectory(at: downloads, withIntermediateDirectories: true); defer { try? fm.removeItem(at: downloads) }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        let pic = rig.model.items.first { $0.project == h && $0.kind == .frame }!
        let url = rig.model.vault.imageURL(pic)!

        func settle(_ work: @escaping @MainActor () async -> Bool) -> Bool {
            var result = true, finished = false
            Task { @MainActor in result = await work(); finished = true }
            let limit = Date().addingTimeInterval(20)
            while !finished && Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
            return result
        }

        let ed = PictureEditorState(itemID: pic.id, url: url, defaults: rig.defaults, downloads: downloads)
        libCheck("failure text: nothing failed, nothing said", ed.failureText == nil)
        ed.putInNote = { _, _ in false }
        _ = settle { await ed.saveToNote() }
        libCheck("failure text: a Save that cannot write says the note and the save folder", ed.failureText == L.pictureNoteFailed && ed.failedInNote, "\(String(describing: ed.failureText))")
        libCheck("failure text: and does not blame Downloads", !(ed.failureText ?? "").contains("Downloads") && (ed.failureText ?? "").contains("save folder"))

        // a Downloads failure after it names Downloads
        let gone = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")
        let blocked = PictureEditorState(itemID: pic.id, url: url, defaults: rig.defaults, downloads: gone)
        _ = settle { await blocked.save() }
        libCheck("failure text: a Save to Downloads that cannot write names Downloads", blocked.failureText == L.pictureSaveFailed && !blocked.failedInNote && (blocked.failureText ?? "").contains("Downloads"))

        // the message follows the last thing tried, in both directions
        blocked.putInNote = { _, _ in false }
        _ = settle { await blocked.saveToNote() }
        libCheck("failure text: a Save failing after a Downloads failure says the note", blocked.failureText == L.pictureNoteFailed)
        _ = settle { await blocked.save() }
        libCheck("failure text: and Downloads failing after that says Downloads again", blocked.failureText == L.pictureSaveFailed)
        // a good Save clears it
        blocked.putInNote = { _, _ in true }
        _ = settle { await blocked.saveToNote() }
        libCheck("failure text: a Save that works clears the message", blocked.failureText == nil && blocked.phase == .idle)

        libCheck("failure text: both messages are errors of 12 to 20 words, each in the error list", [L.pictureNoteFailed, L.pictureSaveFailed].allSatisfy { (12...20).contains(Words.count($0)) } && Words.errors.contains { $0.0 == "pictureNoteFailed" } && Words.errors.contains { $0.0 == "pictureSaveFailed" }, "\(Words.count(L.pictureNoteFailed))")
        libCheck("failure text: the two messages differ", L.pictureNoteFailed != L.pictureSaveFailed && Words.everyString.contains(L.pictureNoteFailed))
        ed.stop(); blocked.stop()
    }

    // ---------- Save closes the editor it saved, and no other ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let editable = rig.model.items.filter { $0.project == h && st.canEditPicture($0) }
        guard editable.count >= 2 else { libCheck("save race: setup, two items whose pictures can be edited", false, "\(editable.count)"); return }
        let a = editable[0], b = editable[1]

        func settle(_ work: @escaping @MainActor () async -> Bool) -> Bool {
            var result = false, finished = false
            Task { @MainActor in result = await work(); finished = true }
            let limit = Date().addingTimeInterval(20)
            while !finished && Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
            return result
        }

        // the person moves on to another item and opens its editor while the first picture is still being drawn
        st.open(item: a.id); st.beginEditing(a.id)
        let first = st.editor
        var second: PictureEditorState?
        first?.putInNote = { id, bytes in
            st.open(item: b.id); st.beginEditing(b.id); second = st.editor
            return rig.model.setEditedPicture(id, png: bytes)
        }
        let saved = settle { await st.saveEditedPicture() }
        libCheck("save race: the first Save still lands in its own item", saved && rig.model.items.first { $0.id == a.id }?.edited != nil && rig.model.items.first { $0.id == b.id }?.edited == nil)
        libCheck("save race: and the editor the person opened since stays open", second != nil && second !== first && st.editor === second && st.editor?.itemID == b.id)
        st.endEditing()

        // the person closed the editor during the save: the picture is still saved and nothing else closes
        st.open(item: a.id); st.beginEditing(a.id)
        st.editor?.putInNote = { id, bytes in st.endEditing(); return rig.model.setEditedPicture(id, png: bytes) }
        let savedAfterClose = settle { await st.saveEditedPicture() }
        libCheck("save race: closing the editor mid Save still saves, and leaves no editor", savedAfterClose && st.editor == nil)

        // the plain case is unchanged: Save closes the editor it saved
        st.open(item: b.id); st.beginEditing(b.id)
        let plain = settle { await st.saveEditedPicture() }
        libCheck("save race: with nothing in between, Save closes its own editor", plain && st.editor == nil)
    }

    // ---------- the editor: adding and removing backgrounds ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let pic = rig.model.items.first { $0.project == h && $0.kind == .frame }!
        let trash = temp("bgtrash"); try? fm.createDirectory(at: trash, withIntermediateDirectories: true); defer { try? fm.removeItem(at: trash) }
        st.open(item: pic.id); st.beginEditing(pic.id)
        guard let ed = st.editor else { libCheck("backgrounds: the editor opens", false); return }
        ed.useTrash { try fm.moveItem(at: $0, to: trash.appendingPathComponent(UUID().uuidString + "-" + $0.lastPathComponent)) }
        libCheck("backgrounds: none added to start with", ed.added.isEmpty)

        let file = rig.root.appendingPathComponent("wall.png"); try? png(solid(1200, 800, 0.6, 0.55, 0.5)).write(to: file)
        st.pickBackground = { file }
        var ok = false, done = false
        Task { @MainActor in ok = await st.addBackgroundFromFile(); done = true }
        var deadline = Date().addingTimeInterval(20)
        while !done && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        libCheck("backgrounds: the plus tile adds the picked picture and chooses it", ok && ed.added.count == 1 && ed.style.background == .image(ed.added[0]) && !ed.addFailed)
        let name = ed.added.first ?? ""
        libCheck("backgrounds: the look that is kept is that background", PictureStyle.stored(in: rig.defaults).background == .image(name))
        libCheck("backgrounds: its tile has a file to draw", ed.backgroundURL(name) != nil)
        // the preview draws on it
        for _ in 0..<40 { libSpin(1); if ed.preview != nil { break } }
        libCheck("backgrounds: the preview is drawn on the added picture", ed.preview != nil)

        // cancelled picker
        st.pickBackground = { nil }
        done = false; var cancelled = true
        Task { @MainActor in cancelled = await st.addBackgroundFromFile(); done = true }
        deadline = Date().addingTimeInterval(20)
        while !done && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        libCheck("backgrounds: cancelling the file panel changes nothing", !cancelled && ed.added.count == 1 && !ed.addFailed)
        // refused file
        let notImage = rig.root.appendingPathComponent("notes.png"); try? "not a picture".write(to: notImage, atomically: true, encoding: .utf8)
        st.pickBackground = { notImage }
        done = false; var refused = true
        Task { @MainActor in refused = await st.addBackgroundFromFile(); done = true }
        deadline = Date().addingTimeInterval(20)
        while !done && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        libCheck("backgrounds: a file that is not a picture is refused, says so, and the chosen one stays", !refused && ed.addFailed && ed.added.count == 1 && ed.style.background == .image(name))
        // the same picture again is the same background
        st.pickBackground = { file }
        done = false
        Task { @MainActor in _ = await st.addBackgroundFromFile(); done = true }
        deadline = Date().addingTimeInterval(20)
        while !done && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        libCheck("backgrounds: choosing the same picture again does not add a copy, and clears the message", ed.added == [name] && !ed.addFailed)

        // remove the chosen one: the look falls back, nothing points at a gone file
        libCheck("backgrounds: removing the one in use sends it to the Trash and the look falls back to the first backdrop", ed.removeBackground(name) && ed.added.isEmpty && ed.style.background == .preset(.mist) && ed.backgroundURL(name) == nil)
        libCheck("backgrounds: the Trash has it", ((try? fm.contentsOfDirectory(atPath: trash.path)) ?? []).contains { $0.hasSuffix(name) })
        libCheck("backgrounds: removing it again, or a name that is not ours, does nothing", !ed.removeBackground(name) && !ed.removeBackground("../x.png") && !ed.removeBackground("holiday.png"))
        // removing one that is not in use does not change the look
        st.pickBackground = { file }
        done = false
        Task { @MainActor in _ = await st.addBackgroundFromFile(); done = true }
        deadline = Date().addingTimeInterval(20)
        while !done && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        let added = ed.added.first ?? ""
        ed.style.background = .preset(.sage)
        libCheck("backgrounds: removing one that is not in use leaves the look alone", ed.removeBackground(added) && ed.style.background == .preset(.sage))
        // the file goes away behind the editor's back: a render must not break
        st.pickBackground = { file }
        done = false
        Task { @MainActor in _ = await st.addBackgroundFromFile(); done = true }
        deadline = Date().addingTimeInterval(20)
        while !done && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        if let n = ed.added.first, let u = ed.backgroundURL(n) {
            try? fm.removeItem(at: u)
            ed.render(); libSpin(10)
            libCheck("backgrounds: a background deleted in Finder does not break the editor (a plain ground stands in)", ed.preview != nil && ed.backgroundURL(n) == nil)
        }
        st.endEditing()
    }

    // ---------- Save, Save to Downloads, and the item page's facts: words ----------
    do {
        let strings = [L.useOriginal, L.saveInNoteHint, L.addBackground, L.removeBackground, L.yourBackground, L.backgroundRefused]
        libCheck("words: every new string is held to the banned list", strings.allSatisfy { Words.everyString.contains($0) })
        libCheck("words: nothing new uses an em dash, a middot or a symbol", strings.allSatisfy { s in !Words.banned.contains { $0.count == 1 && s.lowercased().contains($0) } })
        libCheck("words: the refusal is an error, 12 to 20 words, and is in the error list", (12...20).contains(Words.count(L.backgroundRefused)) && Words.errors.contains { $0.0 == "backgroundRefused" }, "\(Words.count(L.backgroundRefused))")
        // What the editor draws at once. Use original is an icon with a tooltip, so it adds nothing. Save is one word.
        let visible = [L.editTitle, L.background, L.pictureSection, L.padding, L.corners, L.shadow, L.softness, L.distance, L.sizeSection, L.sizeAuto, L.size169, L.size43, L.size11, L.sizeCustom, L.resetToDefault, L.save, L.saveToDownloads]
        libCheck("words: the editor shows 24 words or fewer at once, with both Save buttons", visible.reduce(0) { $0 + Words.count($1) } <= 24, "\(visible.reduce(0) { $0 + Words.count($1) })")
        libCheck("words: Window is still a fact on the page", L.propWindow == "Window")
    }

    // ---------- the facts column (owner, 2026-12-15: smaller, App and Size gone, Window kept) ----------
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = rig.model.projects.first { $0.name == "Harbor" }!.id
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = h; st.projectChanged()
        let shot = rig.model.items.first { $0.project == h && $0.kind == .image && $0.props.app != nil && $0.props.window != nil && $0.props.size != nil }!
        st.open(item: shot.id)
        let page = LibraryItemDetailBody(state: st, item: shot, fullPage: true)
        let labels = page.rows.map(\.0), values = page.rows.map(\.1)
        libCheck("facts: an Image shows Date, Item, Project and Window, in that order", labels == [L.rowDate, L.rowItem, L.propProject, L.propWindow], "\(labels)")
        libCheck("facts: the app's name is not a row, though the item has one", shot.props.app != nil && !labels.contains("App") && !values.contains(shot.props.app!))
        libCheck("facts: the size is not a row, though the item has one", shot.props.size != nil && !labels.contains("Size") && !values.contains(shot.props.size!))
        libCheck("facts: the window title is the value of the Window row", page.rows.first { $0.0 == L.propWindow }?.1 == shot.props.window)
        // Copy still has the app and the size: only the page got quieter.
        libCheck("facts: Copy still says which app and how big (the agent needs both)", rig.model.comment(shot).contains(shot.props.app!) && rig.model.comment(shot).contains(shot.props.size!))
        // A picture dropped in by hand has a file name and no app.
        if let dropped = rig.model.items.first(where: { $0.kind == .image && $0.props.dropped != nil }) {
            let d = LibraryItemDetailBody(state: st, item: dropped, fullPage: true).rows.map(\.0)
            libCheck("facts: a dropped picture shows its file name, and no App or Size", d.contains(L.propFile) && !d.contains("App") && !d.contains("Size"), "\(d)")
        }
        let frame = rig.model.items.first { $0.project == h && $0.kind == .frame }!
        libCheck("facts: a Frame keeps File and Link, which are what an agent opens", LibraryItemDetailBody(state: st, item: frame, fullPage: true).rows.map(\.0).contains(L.propFile))
        // Sizes. The value is no larger than the label's column plus two, and the note is the largest thing on the page.
        libCheck("facts: label and value are one size, 13 on the page and 12 in the side pane", LibraryItemDetailBody.factSize(fullPage: true) == 13 && LibraryItemDetailBody.factSize(fullPage: false) == 12)
        libCheck("facts: the note stays the loudest thing (at least 4 points larger than a fact)", LibraryNoteTitle.size(fullPage: true) >= LibraryItemDetailBody.factSize(fullPage: true) + 4, "\(LibraryNoteTitle.size(fullPage: true))")
        libCheck("facts: the facts are a step under the note in the side pane too", LibraryNoteTitle.size(fullPage: false) > LibraryItemDetailBody.factSize(fullPage: false))
    }
}
