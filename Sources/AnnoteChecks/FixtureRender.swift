import AppKit
import CoreGraphics
import ImageIO
import AnnoteCore
@testable import AnnoteApp

// Render fixtures (windows-port-plan.md, sub-task 4). Unlike the other fixtures these are pictures: the REAL `PictureRenderer` draws a fixed set of
// cases and its PNGs are the reference the Rust renderer is judged against (core/src/tests_render.rs). Every input is generated here from
// plain numbers, so nothing is read from the machine. The Rust test reads `core/fixtures/render/cases.json`, the sources in `src/`, and the
// Mac output in `out/`. The grain hash is also written out as exact numbers (`grain.json`), because that part must match bit for bit.

/// A synthetic source from a per pixel function. The colours are premultiplied, and alpha is only ever 0 or 255, so no rounding is involved.
private func syntheticImage(_ width: Int, _ height: Int, _ pixel: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) -> CGImage {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: PictureRenderer.colorSpace,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let p = ctx.data!.assumingMemoryBound(to: UInt8.self)      // row 0 of the buffer is the top row
    for y in 0..<height { for x in 0..<width {
        let (r, g, b, a) = pixel(x, y), i = (y * width + x) * 4
        p[i] = r; p[i + 1] = g; p[i + 2] = b; p[i + 3] = a
    } }
    return ctx.makeImage()!
}

private func decodePNG(_ data: Data) -> CGImage {
    let src = CGImageSourceCreateWithData(data as CFData, nil)!
    return CGImageSourceCreateImageAtIndex(src, 0, nil)!
}

private struct RenderCase {
    var name: String
    var style = PictureStyle()
    var trueSize: CGSize
    var scale: CGFloat = 1
    var source: String
    var backdropImage: String? = nil
}

private func renderStyleJSON(_ s: PictureStyle) -> [String: Any] {
    var bg: [String: Any]
    switch s.background {
    case .preset(let p): bg = ["kind": "preset", "preset": p.rawValue]
    case .color(let c): bg = ["kind": "color", "r": c.r, "g": c.g, "b": c.b]
    case .image(let n): bg = ["kind": "image", "name": n]
    }
    return ["background": bg, "padding": s.padding, "corners": s.corners, "shadow": s.shadow, "softness": s.softness, "distance": s.distance,
            "size": s.size.rawValue, "custom_width": s.customWidth, "custom_height": s.customHeight]
}

func fixtureRender(_ w: FixtureWriter) {
    // Sources. Each is written as a PNG and then read back, so Swift draws from exactly the bytes the Rust test decodes.
    let generated: [(String, CGImage)] = [
        // Half red, half blue, so a flip shows.
        ("redblue", syntheticImage(160, 100) { _, y in y < 50 ? (255, 0, 0, 255) : (0, 0, 255, 255) }),
        // Red grows to the right, green downward, blue fixed. The top left 40 x 40 is fully transparent.
        ("gradient", syntheticImage(120, 120) { x, y in
            if x < 40 && y < 40 { return (0, 0, 0, 0) }
            return (UInt8(x * 255 / 119), UInt8(y * 255 / 119), 128, 255) }),
        // 8 pixel squares.
        ("checker", syntheticImage(64, 40) { x, y in ((x / 8) + (y / 8)) % 2 == 0 ? (230, 230, 230, 255) : (40, 40, 40, 255) }),
        // The added backdrop: orange left, teal right, so the cover crop and its centring show.
        ("bg", syntheticImage(200, 120) { x, _ in x < 100 ? (230, 120, 30, 255) : (20, 140, 150, 255) }),
    ]
    var images: [String: CGImage] = [:]
    for (name, img) in generated {
        let png = PictureRenderer.png(img)!
        w.bytes("render/src/\(name).png", png)
        images[name] = decodePNG(png)
    }

    func s(_ f: (inout PictureStyle) -> Void) -> PictureStyle { var st = PictureStyle(); f(&st); return st }
    let rb = CGSize(width: 160, height: 100)
    var cases: [RenderCase] = []
    for p in PictureBackground.Preset.allCases {
        cases.append(RenderCase(name: "preset-\(p.rawValue)", style: s { $0.background = .preset(p) }, trueSize: rb, source: "redblue"))
    }
    cases += [
        RenderCase(name: "colour", style: s { $0.background = .color(RGB(0.2, 0.4, 0.6)) }, trueSize: rb, source: "redblue"),
        RenderCase(name: "size-wide", style: s { $0.size = .wide }, trueSize: rb, source: "redblue"),
        RenderCase(name: "size-standard", style: s { $0.size = .standard; $0.background = .preset(.sand) }, trueSize: rb, source: "redblue"),
        RenderCase(name: "size-square", style: s { $0.size = .square; $0.background = .preset(.sage) }, trueSize: rb, source: "redblue"),
        RenderCase(name: "size-custom-wide", style: s { $0.size = .custom; $0.customWidth = 300; $0.customHeight = 180; $0.background = .preset(.fog) }, trueSize: rb, source: "redblue"),
        RenderCase(name: "size-custom-tall", style: s { $0.size = .custom; $0.customWidth = 140; $0.customHeight = 260; $0.background = .preset(.paper) }, trueSize: rb, source: "redblue"),
        RenderCase(name: "padding-0-corners-0", style: s { $0.padding = 0; $0.corners = 0; $0.shadow = 0 }, trueSize: rb, source: "redblue"),
        RenderCase(name: "padding-100-corners-100", style: s { $0.padding = 100; $0.corners = 100; $0.background = .preset(.graphite) }, trueSize: rb, source: "redblue"),
        RenderCase(name: "shadow-0", style: s { $0.shadow = 0 }, trueSize: rb, source: "redblue"),
        RenderCase(name: "shadow-max", style: s { $0.shadow = 100; $0.softness = 100; $0.distance = 100; $0.padding = 70 }, trueSize: rb, source: "redblue"),
        RenderCase(name: "scale-0.5", style: PictureStyle(), trueSize: rb, scale: 0.5, source: "redblue"),
        RenderCase(name: "scale-0.25", style: PictureStyle(), trueSize: rb, scale: 0.25, source: "redblue"),
        // A preview: the source is a smaller copy (160 x 100) of a 640 x 400 picture, and the layout goes by the true size.
        RenderCase(name: "preview-decode", style: s { $0.background = .preset(.midnight) }, trueSize: CGSize(width: 640, height: 400), scale: 0.25, source: "redblue"),
        RenderCase(name: "true-size-larger", style: PictureStyle(), trueSize: CGSize(width: 320, height: 200), scale: 0.5, source: "redblue"),
        RenderCase(name: "transparent-source", style: s { $0.background = .preset(.mist) }, trueSize: CGSize(width: 120, height: 120), source: "gradient"),
        RenderCase(name: "checker-source", style: s { $0.background = .preset(.clay) }, trueSize: CGSize(width: 64, height: 40), source: "checker"),
        // The name is one the library would make (BackgroundLibrary.isValid), or `clamped()` would swap the backdrop for the default.
        RenderCase(name: "image-backdrop", style: s { $0.background = .image("bg-0a1b2c3d.png") }, trueSize: rb, source: "redblue", backdropImage: "bg"),
        RenderCase(name: "image-backdrop-missing", style: s { $0.background = .image("bg-0a1b2c3d.png") }, trueSize: rb, source: "redblue", backdropImage: nil),
    ]

    var json: [[String: Any]] = []
    for c in cases {
        let img = PictureRenderer.render(source: images[c.source]!, trueSize: c.trueSize, style: c.style, scale: c.scale, backdropImage: c.backdropImage.map { images[$0]! })!
        w.bytes("render/out/\(c.name).png", PictureRenderer.png(img)!)
        json.append(["name": c.name, "style": renderStyleJSON(c.style), "true_size": [Double(c.trueSize.width), Double(c.trueSize.height)], "scale": Double(c.scale),
                     "source": c.source, "backdrop_image": orNull(c.backdropImage),
                     "output": ["png": "out/\(c.name).png", "width": img.width, "height": img.height]])
    }
    w.json("render/cases.json", [
        "note": "Real PictureRenderer output on a Mac. `source` and `backdrop_image` name files in src/ (src/<name>.png). `output.png` is in out/, and width and height are exact. The Rust renderer draws with a different rasteriser, so its pixels are compared with a tolerance (core/src/tests_render.rs), not byte for byte. `style` writes every PictureStyle field: background kind (preset, color with r g b 0 to 1, or image with the library name), padding, corners, shadow, softness, distance, size (auto, wide, standard, square, custom), custom_width, custom_height.",
        "cases": json])

    // Grain: what addGrain adds to a flat mid grey opaque bitmap, per pixel, red minus 128 (the step is the same on red, green and blue).
    var grain: [[String: Any]] = []
    let gw = 64, gh = 3
    for strength in [0.25, 1.0] {
        let ctx = CGContext(data: nil, width: gw, height: gh, bitsPerComponent: 8, bytesPerRow: 0, space: PictureRenderer.colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self), bpr = ctx.bytesPerRow
        for y in 0..<gh { for x in 0..<gw { let i = y * bpr + x * 4; p[i] = 128; p[i + 1] = 128; p[i + 2] = 128; p[i + 3] = 255 } }
        PictureRenderer.addGrain(strength, to: ctx)
        var rows: [[Int]] = []
        for y in 0..<gh {
            var row: [Int] = []
            for x in 0..<gw {
                let i = y * bpr + x * 4
                precondition(p[i] == p[i + 1] && p[i + 1] == p[i + 2] && p[i + 3] == 255, "grain moved the channels apart")
                row.append(Int(p[i]) - 128)
            }
            rows.append(row)
        }
        grain.append(["strength": strength, "rows": rows])
    }
    w.json("render/grain.json", [
        "note": "addGrain on a flat opaque (128, 128, 128) bitmap, 64 x 3. `rows[y][x]` is red minus 128, the same on red, green and blue. Compare exactly: the noise is an integer hash of the position and a table of rounded steps.",
        "width": gw, "height": gh, "cases": grain])
}
