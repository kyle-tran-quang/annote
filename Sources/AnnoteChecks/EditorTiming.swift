import AppKit
import SwiftUI
import AnnoteCore
@testable import AnnoteApp

/// `AnnoteChecks --time-editor`: how long the picture editor's drawing takes, piece by piece, on a screenshot of a real size.
/// Not a check (it has no pass or fail). It answers "where does the lag come from" with numbers, so the fix goes where the time is.
/// Run it from a RELEASE build (`-c release -Xswiftc -enable-testing`): a debug build is several times slower in the pixel loops and
/// would blame the wrong thing.
@MainActor func editorTiming() {
    func ms(_ f: () -> Void) -> Double { let t = DispatchTime.now().uptimeNanoseconds; f(); return Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6 }
    func median(_ n: Int, _ f: () -> Void) -> Double { f(); return (0..<n).map { _ in ms(f) }.sorted()[n / 2] }

    // A Retina screenshot: 2880 x 1800, with enough detail that a scale of it is real work.
    let w = 2880, h = 1800
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: PictureRenderer.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(gray: 0.97, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    var seed: UInt64 = 7
    func r() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat((seed >> 33) % 1000) / 1000 }
    for _ in 0..<600 { ctx.setFillColor(CGColor(red: r(), green: r(), blue: r(), alpha: 1)); ctx.fill(CGRect(x: r() * CGFloat(w), y: r() * CGFloat(h), width: 20 + r() * 300, height: 10 + r() * 80)) }
    let shot = ctx.makeImage()!
    let trueSize = CGSize(width: w, height: h)
    // What the editor decodes for its preview: 1800 on the long side.
    let small = PictureSource.load({ () -> URL in
        let u = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-timing-\(UUID().uuidString).png")
        try? PictureRenderer.png(shot)?.write(to: u); return u
    }(), maxPixel: PictureEditorState.previewPixels)!

    var style = PictureStyle()
    style.background = .preset(.sand); style.padding = 40; style.corners = 40; style.shadow = 60; style.softness = 50; style.distance = 50
    let canvas = style.layout(for: trueSize).canvas
    // The preview: the box is about 900 x 600 points, drawn at 2x, so it is the canvas scaled down to about 1800 wide.
    let scale = min(1, 2 * min(900 / canvas.width, 600 / canvas.height))
    print(String(format: "canvas %.0f x %.0f, preview scale %.3f -> %.0f x %.0f px", canvas.width, canvas.height, scale, canvas.width * scale, canvas.height * scale))

    func render(_ s: PictureStyle, _ k: CGFloat = scale) { _ = PictureRenderer.render(source: small.image, trueSize: small.trueSize, style: s, scale: k) }
    print(String(format: "preview render, Sand with shadow and grain:     %6.1f ms", median(9) { render(style) }))
    var noShadow = style; noShadow.shadow = 0
    print(String(format: "  same with the shadow off:                    %6.1f ms", median(9) { render(noShadow) }))
    var black = noShadow; black.background = .preset(.black)
    print(String(format: "  Black, no shadow (no grain, flat ground):    %6.1f ms", median(9) { render(black) }))
    var flat = PictureStyle(); flat.background = .preset(.black); flat.shadow = 0
    let bw = Int((canvas.width * scale).rounded()), bh = Int((canvas.height * scale).rounded())
    let g = CGContext(data: nil, width: bw, height: bh, bitsPerComponent: 8, bytesPerRow: 0, space: PictureRenderer.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.setFillColor(CGColor(gray: 0.5, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: bw, height: bh))
    print(String(format: "grain alone on a %d x %d bitmap:               %6.1f ms", bw, bh, median(9) { PictureRenderer.addGrain(0.4, to: g) }))
    // The grain loop before it used a lookup table, kept here word for word, to prove the faster one writes the same bytes.
    func oldGrain(_ strength: Double, to ctx: CGContext) {
        guard strength > 0, let base = ctx.data else { return }
        let w = ctx.width, h = ctx.height, bpr = ctx.bytesPerRow
        let p = base.assumingMemoryBound(to: UInt8.self)
        let k = min(max(strength, 0), 1) * PictureRenderer.grainLevels / 0.408
        for y in 0..<h {
            let row = p + y * bpr
            for x in 0..<w {
                let px = row + x * 4
                guard px[3] == 255 else { continue }
                var z = UInt32(truncatingIfNeeded: x) &* 0x9E3779B1 ^ UInt32(truncatingIfNeeded: y) &* 0x85EBCA77
                z ^= z >> 15; z = z &* 0x2C1B3C6D; z ^= z >> 12; z = z &* 0x297A2D39; z ^= z >> 15
                let u1 = Double(z & 0xFFFF) / 65535, u2 = Double(z >> 16) / 65535
                let d = Int(((u1 + u2 - 1) * k).rounded())
                if d == 0 { continue }
                px[0] = UInt8(min(max(Int(px[0]) + d, 0), 255))
                px[1] = UInt8(min(max(Int(px[1]) + d, 0), 255))
                px[2] = UInt8(min(max(Int(px[2]) + d, 0), 255))
            }
        }
    }
    func gray(_ v: CGFloat) -> CGContext {
        let c = CGContext(data: nil, width: bw, height: bh, bitsPerComponent: 8, bytesPerRow: 0, space: PictureRenderer.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(gray: v, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: bw, height: bh)); return c
    }
    var identical = true, compared = 0
    for (v, strength) in [(0.5, 0.4), (0.1, 1.0), (0.97, 0.25), (0.02, 0.45), (0.9, 0.0)] as [(CGFloat, Double)] {
        let a = gray(v), b = gray(v)
        oldGrain(strength, to: a); PictureRenderer.addGrain(strength, to: b)
        let n = a.bytesPerRow * a.height
        if memcmp(a.data!, b.data!, n) != 0 { identical = false }
        compared += n
    }
    print("new grain loop writes the same bytes as the old one: \(identical) (\(compared / 1_000_000) MB compared over 5 cases)")
    print(String(format: "grain, old loop:                                %6.1f ms", median(9) { oldGrain(0.4, to: g) }))
    print(String(format: "grain, new loop:                                %6.1f ms", median(9) { PictureRenderer.addGrain(0.4, to: g) }))
    print(String(format: "full size render (what Save writes), 1x:       %6.1f ms", median(3) { _ = PictureRenderer.render(source: shot, trueSize: trueSize, style: style, scale: 1) }))
    print(String(format: "11 swatches, 120 x 80 (the grid's body):       %6.1f ms", median(9) { for p in PictureBackground.Preset.allCases { _ = PictureRenderer.swatch(p.backdrop, width: 120, height: 80) } }))
    print(String(format: "1 swatch:                                      %6.1f ms", median(9) { _ = PictureRenderer.swatch(PictureBackground.Preset.sand.backdrop, width: 120, height: 80) }))
    let img = PictureRenderer.render(source: small.image, trueSize: small.trueSize, style: style, scale: scale)!
    print(String(format: "NSImage wrap of the result:                    %6.1f ms", median(9) { _ = NSImage(cgImage: img, size: NSSize(width: canvas.width, height: canvas.height)) }))
    print(String(format: "layout math alone:                             %6.3f ms", median(99) { _ = style.layout(for: trueSize) }))
    print(String(format: "a different slider value each time (4 renders): %6.1f ms", median(5) { for v in [10.0, 30, 50, 70] { var s = style; s.padding = v; render(s) } }))
    print(String(format: "draft (half size) preview render:               %6.1f ms", median(9) { render(style, scale * PictureEditorState.draftFraction) }))
    var wide = style; wide.padding = 70
    print(String(format: "sharp, padding 70 (a bigger canvas):            %6.1f ms", median(9) { render(wide) }))
    print(String(format: "draft, padding 70:                              %6.1f ms", median(9) { render(wide, scale * PictureEditorState.draftFraction) }))
    // ---- a drag, as the real editor sees it: a new value every 16 ms for 1.5 s ----
    let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-timing-shot-\(UUID().uuidString).png")
    try? PictureRenderer.png(shot)?.write(to: file)
    let suite = "timing-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    let ed = PictureEditorState(itemID: 1, url: file, defaults: defaults)
    func spin(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
    for _ in 0..<200 { spin(0.02); if ed.preview != nil { break } }
    ed.style.background = .preset(.sand); ed.style.shadow = 60; spin(0.4)

    var published = 0, last: ObjectIdentifier? = ed.preview.map { ObjectIdentifier($0) }
    var firstChange: Date?, firstPublish: Date?
    let start = Date()
    var v = 10.0, up = true, nextTick = start
    while Date().timeIntervalSince(start) < 1.5 {
        if Date() >= nextTick {
            v += up ? 2 : -2; if v >= 90 { up = false }; if v <= 10 { up = true }
            if firstChange == nil { firstChange = Date() }
            ed.style.padding = v; nextTick = nextTick.addingTimeInterval(0.016)
        }
        spin(0.002)
        if let p = ed.preview, ObjectIdentifier(p) != last { published += 1; last = ObjectIdentifier(p); if firstPublish == nil { firstPublish = Date() } }
    }
    print(String(format: "\ndrag for 1.5 s, 94 value changes: %d previews reached the screen%@", published,
                 firstPublish.flatMap { f in firstChange.map { String(format: ", first one %.0f ms after the first change", f.timeIntervalSince($0) * 1000) } } ?? ", none"))
    spin(0.4)
    print("after the drag stops, the preview is the last value: \(ed.preview != nil)")

    // ---- what a value change costs on the main thread: the style write, and SwiftUI re-evaluating the column ----
    print(String(format: "style.store (UserDefaults write per tick):     %6.3f ms", median(99) { ed.style.store(in: defaults) }))
    let rig = LibRig(); defer { rig.cleanup() }
    let st = LibraryState(model: rig.model)
    let host = NSHostingView(rootView: PictureEditorPanel(state: st, editor: ed).frame(width: 380, height: 900))
    host.frame = NSRect(x: 0, y: 0, width: 380, height: 900); host.layoutSubtreeIfNeeded()
    spin(0.3)
    var k = 20.0
    let tick = median(15) { k += 3; ed.style.padding = k.truncatingRemainder(dividingBy: 90) + 5; spin(0.001); host.layoutSubtreeIfNeeded() }
    print(String(format: "one slider tick through the column (SwiftUI):   %6.1f ms  (includes the 1 ms spin)", tick))
    ed.stop()
}
