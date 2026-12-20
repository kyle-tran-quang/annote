import CAnnoteCore
import Foundation
import CoreGraphics

// The picture editor's look (PRD 5.24). Pure numbers: no AppKit, no drawing. `PictureRenderer` (in AnnoteApp) draws what this describes,
// and the live preview and the saved file both come from the same `layout(for:)`, so what is on screen is what lands in Downloads.
// The colour maths, the backdrops, the clamping and the layout are in the Rust core (`annote_core::picture`). This file keeps the Swift types.

private func coreRGB(_ c: RGB) -> AnnoteRgb { AnnoteRgb(r: c.r, g: c.g, b: c.b) }
private func coreSize(_ s: CGSize) -> AnnoteSize { AnnoteSize(width: Double(s.width), height: Double(s.height)) }
private func cgSize(_ s: AnnoteSize) -> CGSize { CGSize(width: CGFloat(s.width), height: CGFloat(s.height)) }

public struct RGB: Equatable, Sendable, Codable {
    public var r: Double, g: Double, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    /// 0xRRGGBB.
    public init(hex: UInt32) {
        let c = annote_picture_rgb_from_hex(hex)
        self.init(c.r, c.g, c.b)
    }
    /// Rec. 709 luma, 0 (black) to 1 (white). Only used to pick a hairline that shows on this colour.
    public var luma: Double { annote_picture_rgb_luma(coreRGB(self)) }

    /// A colour from OKLCH: perceptual lightness (0 to 1), chroma (0 is grey, about 0.04 is a tint, above 0.15 is vivid) and hue in degrees.
    /// The backdrops are written in these numbers because they say what a colour looks like. Hex does not: two hexes of the same chroma
    /// look equally loud, and two of different chroma do not. Maths is Bjorn Ottosson's OKLab. A value outside sRGB is clipped per channel,
    /// which no backdrop here reaches (a check holds their chroma down).
    public init(L: Double, C: Double, H: Double) {
        let c = annote_picture_rgb_from_oklch(L, C, H)
        self.init(c.r, c.g, c.b)
    }

    /// The same colour as OKLCH. Hue means nothing when chroma is near 0.
    public var oklch: (L: Double, C: Double, H: Double) {
        let k = annote_picture_rgb_oklch(coreRGB(self))
        return (k.l, k.c, k.h)
    }
}

/// One backdrop: a linear gradient with up to a few soft glows over it. The glows are what make a flat gradient read as a surface.
/// Points are in the unit square with the origin at the top left.
public struct Backdrop: Equatable, Sendable {
    public struct Stop: Equatable, Sendable {
        public var color: RGB, at: Double
        public init(_ color: RGB, at: Double) { self.color = color; self.at = at }
    }
    public struct Glow: Equatable, Sendable {
        /// Centre in the unit square. `radius` is a fraction of the canvas's longer side.
        public var x: Double, y: Double, radius: Double
        public var color: RGB, alpha: Double
        public init(x: Double, y: Double, radius: Double, color: RGB, alpha: Double) { self.x = x; self.y = y; self.radius = radius; self.color = color; self.alpha = alpha }
    }
    public var from: CGPoint, to: CGPoint
    public var stops: [Stop]
    public var glows: [Glow]
    /// Film grain laid over the gradient, as a strength from 0 (none) to 1. A smooth gradient in 8 bits shows steps, most of all a dark one,
    /// and grain hides them and gives the surface some tooth. A flat colour has none, so it stays exactly the colour that was chosen.
    public var grain: Double
    /// The colour the picture's shadow is drawn in. Black on every backdrop makes a tinted one look dirty. A dark shade of the backdrop's own hue
    /// looks like the same light falling on the same surface.
    public var shadow: RGB
    public init(from: CGPoint, to: CGPoint, stops: [Stop], glows: [Glow] = [], grain: Double = 0, shadow: RGB = RGB(0, 0, 0)) {
        self.from = from; self.to = to; self.stops = stops; self.glows = glows; self.grain = grain; self.shadow = shadow
    }

    /// True for a pale backdrop. A dark hairline shows on it, and a light one on a dark backdrop.
    public var isLight: Bool {
        let list = stops.map { AnnoteStop(color: coreRGB($0.color), at: $0.at) }
        return list.withUnsafeBufferPointer { annote_picture_backdrop_is_light($0.baseAddress, $0.count) }
    }

    /// `steps` stops from `a` to `b`, mixed in OKLCH (the hue takes the short way round) and eased, so the gradient leaves and arrives
    /// gently. A straight line between two stops shows its two ends as faint bands. This does not. A grey end has no hue, so it takes the other's.
    public static func ramp(_ a: RGB, _ b: RGB, steps: Int = 7) -> [Stop] {
        let n = max(steps, 2)
        var buf = [AnnoteStop](repeating: AnnoteStop(color: AnnoteRgb(r: 0, g: 0, b: 0), at: 0), count: n)
        let count = buf.withUnsafeMutableBufferPointer { annote_picture_ramp(coreRGB(a), coreRGB(b), Int64(steps), $0.baseAddress, n) }
        return buf.prefix(count).map { Stop(RGB($0.color.r, $0.color.g, $0.color.b), at: $0.at) }
    }

    /// The backdrop the core describes as JSON (`annote_picture_backdrop_json`). A plain pale ground if the text cannot be read.
    fileprivate static func fromCore(kind: Int32, text: String, color: RGB) -> Backdrop {
        let json = RustBridge.takeStringOrEmpty(annote_picture_backdrop_json(kind, text, coreRGB(color)))
        func num(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
        func point(_ v: Any?) -> CGPoint { let p = v as? [String: Any]; return CGPoint(x: num(p?["x"]), y: num(p?["y"])) }
        func rgb(_ v: Any?) -> RGB { let p = v as? [String: Any]; return RGB(num(p?["r"]), num(p?["g"]), num(p?["b"])) }
        guard let data = json.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            let pale = RGB(L: 0.93, C: 0, H: 90)
            return Backdrop(from: CGPoint(x: 0.5, y: 0), to: CGPoint(x: 0.5, y: 1), stops: [.init(pale, at: 0), .init(pale, at: 1)])
        }
        let stops = (o["stops"] as? [[String: Any]] ?? []).map { Stop(rgb($0), at: num($0["at"])) }
        let glows = (o["glows"] as? [[String: Any]] ?? []).map { Glow(x: num($0["x"]), y: num($0["y"]), radius: num($0["radius"]), color: rgb($0), alpha: num($0["alpha"])) }
        return Backdrop(from: point(o["from"]), to: point(o["to"]), stops: stops, glows: glows, grain: num(o["grain"]), shadow: rgb(o["shadow"]))
    }
}

public enum PictureBackground: Equatable, Sendable, Codable {
    case preset(Preset)
    case color(RGB)
    /// A picture the person added (PRD 5.24). `name` is the file's name in the backgrounds folder (`BackgroundLibrary`), never a path.
    case image(String)

    /// The swatches, in the order they are drawn. The colour well and the added pictures follow them.
    ///
    /// Written in OKLCH, because it says what a colour looks like. The set is held to one rule, checked: no stop and no glow goes past
    /// chroma 0.075. The earlier set had blues and pinks at 0.15 to 0.23 and looked like every other gradient on the web. These are
    /// tinted neutrals: one hue family each (a glow may drift 30 degrees from its gradient, never across the wheel), light from above, a
    /// little grain, and a shadow in a dark shade of the backdrop's own hue.
    public enum Preset: String, CaseIterable, Sendable, Codable {
        case mist, paper, sand, clay, sage, fog, graphite, midnight, forest, umber, black

        /// A name from an earlier build reads as the preset that stands in for it (the core knows the list). An unknown name is Mist.
        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Preset(rawValue: RustBridge.takeStringOrEmpty(annote_picture_preset_from_stored(raw))) ?? .mist
        }

        /// Spoken only (VoiceOver and the tooltip). A swatch draws no word.
        public var title: String { RustBridge.takeStringOrEmpty(annote_picture_preset_title(rawValue)) }

        public var backdrop: Backdrop { Backdrop.fromCore(kind: 0, text: rawValue, color: RGB(0, 0, 0)) }
    }

    public var backdrop: Backdrop {
        switch self {
        case .preset(let p): return p.backdrop
        case .color(let c): return Backdrop.fromCore(kind: 1, text: "", color: c)
        // The picture itself is drawn by the renderer from the file. This is what stands in when the file cannot be read: a plain pale ground.
        case .image: return Backdrop.fromCore(kind: 2, text: "", color: RGB(0, 0, 0))
        }
    }
}

public enum PictureSize: String, CaseIterable, Sendable, Codable {
    case auto, wide, standard, square, custom
    /// Width over height. nil for Auto (the picture and its padding decide) and Custom (the person types it).
    public var ratio: CGFloat? {
        var r = 0.0
        return annote_picture_size_ratio(rawValue, &r) ? CGFloat(r) : nil
    }
}

/// The picture editor's controls. Every slider runs 0 to 100, like the owner's reference.
public struct PictureStyle: Equatable, Sendable, Codable {
    public var background: PictureBackground = .preset(.mist)
    public var padding = 40.0, corners = 30.0, shadow = 50.0, softness = 50.0, distance = 50.0
    public var size: PictureSize = .auto
    public var customWidth = 1600, customHeight = 1000

    public static let sliderRange = 0.0...100.0
    /// One side of the saved file never goes past this, so a huge screenshot with a lot of padding cannot ask for a bitmap of hundreds of megabytes (6144 squared is about 150 MB).
    public static let maxSide: CGFloat = 6144
    public static let customRange = 64...6144

    public init() {}

    /// Kept between launches so the look is set once. A value that cannot be read gives the default, never an error.
    public static let defaultsKey = "pictureStyle"
    public static func stored(in defaults: UserDefaults) -> PictureStyle {
        guard let data = defaults.data(forKey: defaultsKey), let s = try? JSONDecoder().decode(PictureStyle.self, from: data) else { return PictureStyle() }
        return s.clamped()
    }
    public func store(in defaults: UserDefaults) {
        if self == PictureStyle() { defaults.removeObject(forKey: Self.defaultsKey) }
        else if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }

    /// The style as the core reads it. The strings live only for `body`. A name with a NUL in it would be cut short by C, so it is
    /// handed over as an empty (invalid) name instead.
    private func withCore<T>(_ body: (UnsafePointer<AnnotePictureStyle>) -> T) -> T {
        var kind: Int32 = 0
        var text = ""
        var color = AnnoteRgb(r: 0, g: 0, b: 0)
        switch background {
        case .preset(let p): kind = 0; text = p.rawValue
        case .color(let c): kind = 1; color = coreRGB(c)
        case .image(let n): kind = 2; text = n.utf8.contains(0) ? "" : n
        }
        return text.withCString { t in
            size.rawValue.withCString { s in
                var c = AnnotePictureStyle(background_kind: kind, background_text: t, background_color: color, padding: padding, corners: corners,
                                           shadow: shadow, softness: softness, distance: distance, size: s,
                                           custom_width: Int64(customWidth), custom_height: Int64(customHeight))
                return body(&c)
            }
        }
    }

    /// Out of range values (a typed size, a hand edited default) are pulled in.
    public func clamped() -> PictureStyle {
        let k = withCore { annote_picture_style_clamped($0) }
        var s = self
        s.padding = k.padding; s.corners = k.corners; s.shadow = k.shadow; s.softness = k.softness; s.distance = k.distance
        s.customWidth = Int(k.custom_width); s.customHeight = Int(k.custom_height)
        // A name that is not one this app makes could be a path. A hand edited default never reaches outside the backgrounds folder.
        if k.background_reset { s.background = PictureStyle().background }
        return s
    }

    /// Where everything goes for a picture of `picture` pixels. All numbers are pixels of the saved file, with the origin at the top left.
    /// Padding, corners and the shadow are fractions of the picture as it is drawn, so one setting looks the same on a small and a large picture.
    public func layout(for picture: CGSize) -> PictureLayout {
        let l = withCore { annote_picture_style_layout($0, coreSize(picture)) }
        return PictureLayout(canvas: cgSize(l.canvas),
                             picture: CGRect(x: CGFloat(l.picture.x), y: CGFloat(l.picture.y), width: CGFloat(l.picture.width), height: CGFloat(l.picture.height)),
                             radius: CGFloat(l.radius), shadowAlpha: CGFloat(l.shadow_alpha), shadowBlur: CGFloat(l.shadow_blur), shadowOffset: CGFloat(l.shadow_offset))
    }
}

public struct PictureLayout: Equatable, Sendable {
    public var canvas: CGSize
    public var picture: CGRect
    public var radius: CGFloat
    /// The soft shadow. A second, tighter one is drawn under it from these (a quarter of the blur and offset, 70% of the strength).
    public var shadowAlpha: CGFloat, shadowBlur: CGFloat, shadowOffset: CGFloat
}

private final class TakenBox {
    let isTaken: (String) -> Bool
    init(_ isTaken: @escaping (String) -> Bool) { self.isTaken = isTaken }
}

/// Where an edited picture is saved and what it is called. Pure, so a check can try the naming without touching the disk.
public enum PictureExport {
    /// "Annote 112.png", then "Annote 112 2.png", "Annote 112 3.png" when the name is taken. The item number leads, like every comment.
    public static func fileName(for id: Int, isTaken: (String) -> Bool) -> String {
        withoutActuallyEscaping(isTaken) { escaping in
            let box = TakenBox(escaping)
            let name = withExtendedLifetime(box) {
                annote_picture_export_file_name(Int64(id), { ctx, name in
                    guard let ctx, let name else { return false }
                    return Unmanaged<TakenBox>.fromOpaque(ctx).takeUnretainedValue().isTaken(String(cString: name))
                }, Unmanaged.passUnretained(box).toOpaque())
            }
            return RustBridge.takeStringOrEmpty(name)
        }
    }
    /// 1,586 x 1,026 as the editor reads it out: thousands separated, a plain x between (the same as an Image item's size).
    public static func readout(_ size: CGSize) -> String {
        RustBridge.takeStringOrEmpty(annote_picture_readout(coreSize(size)))
    }
}
